import { describe, expect, it } from "vitest";
import { deleteAttendanceRecord } from "../src/delete-attendance-record";
import { WorkerHttpError } from "../src/errors";
import type { FirestoreRestClient } from "../src/firestore-rest";

const uid = "student-uid";
const recordId = `session-1_${uid}`;
const requestId = "delete-request-000000000001";
const recordPath = `attendance_records/${recordId}`;
const markerCollection = "attendance_record_deletion_requests/";
const markerPath = `${markerCollection}${requestId}`;

type Snapshot = { data: Record<string, unknown>; updateTime: string };

function memoryFirestore(initialRecord: Record<string, unknown> | null) {
  let record: Snapshot | null = initialRecord
    ? { data: initialRecord, updateTime: "record-v1" }
    : null;
  const markers = new Map<string, Snapshot>();
  let session: Record<string, unknown> | null = { classId: "class-1" };
  let commitCount = 0;
  let failBeforeCommit = false;
  let loseDeleteResponse = false;
  let recreateOnAbsentCompletion = false;
  let changeRecordAfterClaim = false;

  const firestore = {
    getDocument: async (path: string) => path === "attendance_sessions/session-1" ? session : null,
    getDocumentSnapshot: async (path: string) => {
      if (path === recordPath) return record;
      if (path.startsWith(markerCollection)) return markers.get(path) ?? null;
      return null;
    },
    createDocumentIfAbsent: async (path: string, fields: Record<string, unknown>) => {
      if (markers.has(path)) throw new WorkerHttpError("already-recorded", "exists", 409);
      markers.set(path, { data: { ...fields }, updateTime: "marker-v1" });
      if (changeRecordAfterClaim) {
        record = {
          data: { userId: uid, sessionId: "session-1", classId: "class-1" },
          updateTime: "record-v2",
        };
      }
    },
    deleteDocumentIfClassOpen: async (
      _classId: string,
      path: string,
      recordVersion: string,
      idempotencyPath: string,
      markerVersion: string,
      fields: Record<string, unknown>,
    ) => {
      if (failBeforeCommit) throw new Error("commit failed before applying writes");
      const marker = markers.get(idempotencyPath);
      if (path !== recordPath || !markers.has(idempotencyPath) ||
          !record || record.updateTime !== recordVersion ||
          !marker || marker.updateTime !== markerVersion) {
        throw new Error("precondition failed");
      }
      commitCount++;
      record = null;
      markers.set(idempotencyPath, { data: { ...fields }, updateTime: `marker-${commitCount + 1}` });
      if (loseDeleteResponse) throw new Error("timeout after commit");
    },
    completeDeletionRequestIfRecordAbsent: async (
      path: string,
      idempotencyPath: string,
      markerVersion: string,
      fields: Record<string, unknown>,
    ) => {
      if (recreateOnAbsentCompletion) {
        record = {
          data: { userId: uid, sessionId: "session-1", classId: "class-1" },
          updateTime: "record-v2",
        };
      }
      const marker = markers.get(idempotencyPath);
      if (path !== recordPath || record ||
          !marker || marker.updateTime !== markerVersion) throw new Error("precondition failed");
      markers.set(idempotencyPath, { data: { ...fields }, updateTime: "marker-completed" });
    },
    updateDocumentIfVersion: async (
      path: string,
      markerVersion: string,
      fields: Record<string, unknown>,
    ) => {
      const marker = markers.get(path);
      if (!marker || marker.updateTime !== markerVersion) return;
      markers.set(path, { data: { ...marker.data, ...fields }, updateTime: "marker-superseded" });
    },
  } as Pick<FirestoreRestClient,
    "getDocument" | "getDocumentSnapshot" | "createDocumentIfAbsent" |
    "deleteDocumentIfClassOpen" | "completeDeletionRequestIfRecordAbsent" |
    "updateDocumentIfVersion">;

  return {
    firestore,
    get record() { return record?.data ?? null; },
    get marker() { return markers.get(markerPath)?.data ?? null; },
    markerFor(id: string) { return markers.get(`${markerCollection}${id}`)?.data ?? null; },
    get commitCount() { return commitCount; },
    setSession(value: Record<string, unknown> | null) { session = value; },
    setFailBeforeCommit(value: boolean) { failBeforeCommit = value; },
    setLoseDeleteResponse(value: boolean) { loseDeleteResponse = value; },
    setRecreateOnAbsentCompletion(value: boolean) { recreateOnAbsentCompletion = value; },
    setChangeRecordAfterClaim(value: boolean) { changeRecordAfterClaim = value; },
    recreateRecord(data = { userId: uid, sessionId: "session-1", classId: "class-1" }) {
      record = { data, updateTime: "record-v2" };
    },
  };
}

describe("deleteAttendanceRecord idempotency", () => {
  it("records an explicit completion marker when the record is absent", async () => {
    const db = memoryFirestore(null);
    const result = await deleteAttendanceRecord({ recordId, requestId }, uid, db.firestore);
    expect(result).toMatchObject({ status: "deleted", outcome: "already-absent", userId: uid, recordId, requestId });
    expect(db.marker).toMatchObject({ status: "completed", outcome: "already-absent", userId: uid, recordId, requestId });
    expect(db.commitCount).toBe(0);
  });

  it("does not delete a record recreated after an already-absent request", async () => {
    const db = memoryFirestore(null);
    await deleteAttendanceRecord({ recordId, requestId }, uid, db.firestore);
    db.recreateRecord();
    const replay = await deleteAttendanceRecord({ recordId, requestId }, uid, db.firestore);
    expect(replay.outcome).toBe("already-absent");
    expect(db.record).not.toBeNull();
    expect(db.commitCount).toBe(0);
  });

  it("replays a committed deletion after a lost response without deleting a newer record", async () => {
    const db = memoryFirestore({ userId: uid, sessionId: "session-1", classId: "class-1" });
    db.setLoseDeleteResponse(true);
    const first = await deleteAttendanceRecord({ recordId, requestId }, uid, db.firestore);
    expect(first.outcome).toBe("deleted");
    db.recreateRecord();
    const replay = await deleteAttendanceRecord({ recordId, requestId }, uid, db.firestore);
    expect(replay.outcome).toBe("deleted");
    expect(db.record).not.toBeNull();
    expect(db.commitCount).toBe(1);
  });

  it("rejects reuse of a request ID by another authenticated user", async () => {
    const db = memoryFirestore(null);
    await deleteAttendanceRecord({ recordId, requestId }, uid, db.firestore);
    await expect(deleteAttendanceRecord({ recordId, requestId }, "other-user", db.firestore))
      .rejects.toMatchObject({ code: "permission-denied" });
  });

  it("does not report success when a commit fails before marker completion", async () => {
    const db = memoryFirestore({ userId: uid, sessionId: "session-1", classId: "class-1" });
    db.setFailBeforeCommit(true);
    await expect(deleteAttendanceRecord({ recordId, requestId }, uid, db.firestore)).rejects.toThrow("commit failed");
    expect(db.marker).toMatchObject({ status: "pending" });
    expect(db.record).not.toBeNull();
  });

  it("preserves legacy records that have no trustworthy class reference", async () => {
    const db = memoryFirestore({ userId: uid, sessionId: "session-1" });
    db.setSession(null);
    await expect(deleteAttendanceRecord({ recordId, requestId }, uid, db.firestore))
      .rejects.toMatchObject({ code: "failed-precondition" });
    expect(db.record).not.toBeNull();
    expect(db.marker).toBeNull();
    expect(db.commitCount).toBe(0);
  });

  it("serializes concurrent deliveries with one request ID through the marker precondition", async () => {
    const db = memoryFirestore({ userId: uid, sessionId: "session-1", classId: "class-1" });
    const results = await Promise.all([
      deleteAttendanceRecord({ recordId, requestId }, uid, db.firestore),
      deleteAttendanceRecord({ recordId, requestId }, uid, db.firestore),
    ]);
    expect(results.map((result) => result.outcome)).toEqual(["deleted", "deleted"]);
    expect(db.marker).toMatchObject({ status: "completed", outcome: "deleted", requestId });
    expect(db.commitCount).toBe(1);
  });

  it("makes a present-record claim win an in-flight absent observation", async () => {
    let marker: Snapshot | null = null;
    let record: Snapshot | null = null;
    let releaseAbsentCreate!: () => void;
    let signalAbsentCreate!: () => void;
    const absentCreateStarted = new Promise<void>((resolve) => { signalAbsentCreate = resolve; });
    const absentCreateGate = new Promise<void>((resolve) => { releaseAbsentCreate = resolve; });
    const db = {
      getDocument: async (path: string) => path === "attendance_sessions/session-1"
        ? { classId: "class-1" }
        : null,
      getDocumentSnapshot: async (path: string) => path === markerPath
        ? marker
        : path === recordPath ? record : null,
      createDocumentIfAbsent: async (_path: string, fields: Record<string, unknown>) => {
        if (fields.targetState === "absent") {
          signalAbsentCreate();
          await absentCreateGate;
        }
        if (marker) throw new Error("marker already exists");
        marker = { data: { ...fields }, updateTime: "marker-v1" };
      },
      deleteDocumentIfClassOpen: async (
        _classId: string,
        _path: string,
        recordVersion: string,
        _markerPath: string,
        markerVersion: string,
        fields: Record<string, unknown>,
      ) => {
        if (!record || record.updateTime !== recordVersion || !marker || marker.updateTime !== markerVersion) {
          throw new Error("precondition failed");
        }
        record = null;
        marker = { data: { ...fields }, updateTime: "marker-completed" };
      },
      completeDeletionRequestIfRecordAbsent: async (
        _path: string,
        _markerPath: string,
        markerVersion: string,
        fields: Record<string, unknown>,
      ) => {
        if (record || !marker || marker.updateTime !== markerVersion) throw new Error("precondition failed");
        marker = { data: { ...fields }, updateTime: "marker-completed" };
      },
      updateDocumentIfVersion: async (
        _path: string,
        markerVersion: string,
        fields: Record<string, unknown>,
      ) => {
        if (marker?.updateTime === markerVersion) {
          marker = { data: { ...marker.data, ...fields }, updateTime: "marker-superseded" };
        }
      },
    } as Pick<FirestoreRestClient,
      "getDocument" | "getDocumentSnapshot" | "createDocumentIfAbsent" |
      "deleteDocumentIfClassOpen" | "completeDeletionRequestIfRecordAbsent" |
      "updateDocumentIfVersion">;

    const absentPathRequest = deleteAttendanceRecord({ recordId, requestId }, uid, db);
    await absentCreateStarted;
    record = { data: { userId: uid, sessionId: "session-1", classId: "class-1" }, updateTime: "record-v1" };
    const presentPathRequest = deleteAttendanceRecord({ recordId, requestId }, uid, db);
    const presentResult = await presentPathRequest;
    releaseAbsentCreate();
    const absentObservedResult = await absentPathRequest;

    expect(presentResult.outcome).toBe("deleted");
    expect(absentObservedResult.outcome).toBe("deleted");
    expect(marker).toMatchObject({ data: { status: "completed", outcome: "deleted", requestId } });
    expect(record).toBeNull();
  });

  it("does not let an absent claim delete a record that appears before completion", async () => {
    const db = memoryFirestore(null);
    db.setRecreateOnAbsentCompletion(true);
    await expect(deleteAttendanceRecord({ recordId, requestId }, uid, db.firestore))
      .resolves.toMatchObject({ status: "superseded", outcome: "record-changed" });
    expect(db.record).not.toBeNull();
    expect(db.commitCount).toBe(0);
    expect(db.marker).toMatchObject({ status: "superseded", outcome: "record-changed" });
  });

  it("returns confirmed superseded identity and permits a distinct new request", async () => {
    const nextRequestId = "delete-request-000000000099";
    const db = memoryFirestore({ userId: uid, sessionId: "session-1", classId: "class-1" });
    db.setChangeRecordAfterClaim(true);

    const oldResult = await deleteAttendanceRecord({ recordId, requestId }, uid, db.firestore);
    expect(oldResult).toEqual({
      status: "superseded",
      outcome: "record-changed",
      userId: uid,
      recordId,
      requestId,
    });
    expect(db.marker).toMatchObject({ status: "superseded", requestId });

    db.setChangeRecordAfterClaim(false);
    const newResult = await deleteAttendanceRecord(
      { recordId, requestId: nextRequestId }, uid, db.firestore,
    );
    expect(newResult).toMatchObject({ status: "deleted", outcome: "deleted", requestId: nextRequestId });
    expect(db.markerFor(requestId)).toMatchObject({ status: "superseded", requestId });
    expect(db.markerFor(nextRequestId)).toMatchObject({ status: "completed", outcome: "deleted" });
    expect(db.record).toBeNull();
  });
});
