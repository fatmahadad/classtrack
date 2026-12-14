import { WorkerHttpError } from "./errors";
import {
  buildDocumentPath,
  FirestoreRestClient,
} from "./firestore-rest";

type Firestore = Pick<FirestoreRestClient,
  | "getDocument"
  | "getDocumentSnapshot"
  | "createDocumentIfAbsent"
  | "deleteDocumentIfClassOpen"
  | "completeDeletionRequestIfRecordAbsent"
  | "updateDocumentIfVersion">;

type DeleteOutcome = "deleted" | "already-absent";
type DeleteResult = {
  status: "deleted";
  outcome: DeleteOutcome;
  requestId: string;
  recordId: string;
  userId: string;
} | {
  status: "superseded";
  outcome: "record-changed";
  requestId: string;
  recordId: string;
  userId: string;
};

export async function deleteAttendanceRecord(
  input: { recordId?: unknown; requestId?: unknown },
  uid: string,
  firestore: Firestore,
): Promise<DeleteResult> {
  if (!uid) throw new WorkerHttpError("unauthenticated", "Sign in again to delete this record.");
  if (typeof input.recordId !== "string" || !input.recordId.trim()) {
    throw new WorkerHttpError("invalid-argument", "An attendance record is required.");
  }
  const recordId = input.recordId.trim();
  const requestId = validateRequestId(input.requestId);
  const path = buildDocumentPath("attendance_records", recordId);
  const requestPath = buildDocumentPath("attendance_record_deletion_requests", requestId);

  let requestSnapshot = await firestore.getDocumentSnapshot(requestPath);
  if (!requestSnapshot) {
    const recordSnapshot = await firestore.getDocumentSnapshot(path);
    const claim = recordSnapshot
      ? await claimForExistingRecord(recordSnapshot.data, recordSnapshot.updateTime, recordId, uid, requestId, firestore)
      : claimForAbsentRecord(recordId, uid, requestId);
    try {
      await firestore.createDocumentIfAbsent(requestPath, claim);
    } catch (error) {
      // A competing request using this requestId may have created the claim.
      // Always resume the stored claim rather than choosing a new target state.
      requestSnapshot = await firestore.getDocumentSnapshot(requestPath);
      if (!requestSnapshot) throw error;
    }
    requestSnapshot ??= await firestore.getDocumentSnapshot(requestPath);
    if (!requestSnapshot) {
      throw new WorkerHttpError("upstream-unavailable", "The deletion request could not be recorded.");
    }
  }

  assertMatchingRequest(requestSnapshot.data, uid, recordId, requestId);
  return resumeClaim(
    requestSnapshot,
    path,
    requestPath,
    uid,
    recordId,
    requestId,
    firestore,
  );
}

async function claimForExistingRecord(
  record: Record<string, unknown>,
  updateTime: string,
  recordId: string,
  uid: string,
  requestId: string,
  firestore: Firestore,
): Promise<Record<string, unknown>> {
  assertOwnRecord(record, recordId, uid);
  const classId = await trustedClassId(record, firestore);
  return {
    userId: uid,
    recordId,
    requestId,
    status: "pending",
    targetState: "present",
    targetUpdateTime: updateTime,
    classId,
  };
}

function claimForAbsentRecord(recordId: string, uid: string, requestId: string): Record<string, unknown> {
  assertRecordIdBelongsToUser(recordId, uid);
  return {
    userId: uid,
    recordId,
    requestId,
    status: "pending",
    targetState: "absent",
    targetUpdateTime: null,
  };
}

async function trustedClassId(
  record: Record<string, unknown>,
  firestore: Firestore,
): Promise<string> {
  const recordClassId = optionalClassId(record.classId);
  if (record.classId !== undefined && recordClassId === null) {
    throw new WorkerHttpError(
      "failed-precondition",
      "This attendance record has an invalid class reference and needs manual review.",
    );
  }
  const session = typeof record.sessionId === "string"
    ? await firestore.getDocument(buildDocumentPath("attendance_sessions", record.sessionId))
    : null;
  const sessionClassId = session ? optionalClassId(session.classId) : null;
  if (session && sessionClassId === null) {
    throw new WorkerHttpError("failed-precondition", "The attendance session has an invalid class reference.");
  }
  if (recordClassId && sessionClassId && recordClassId !== sessionClassId) {
    throw new WorkerHttpError("failed-precondition", "The attendance record and session refer to different classes.");
  }
  const classId = sessionClassId ?? recordClassId;
  if (!classId) {
    throw new WorkerHttpError(
      "failed-precondition",
      "This older attendance record has no session or trusted class reference. It was preserved for manual review.",
    );
  }
  return classId;
}

async function resumeClaim(
  claimSnapshot: { data: Record<string, unknown>; updateTime: string },
  path: string,
  requestPath: string,
  uid: string,
  recordId: string,
  requestId: string,
  firestore: Firestore,
): Promise<DeleteResult> {
  const claim = claimSnapshot.data;
  const state = claim.status;
  if (state === "completed") {
    return resultFromClaim(claim, uid, recordId, requestId);
  }
  if (state === "superseded") {
    if (claim.outcome !== "record-changed") {
      throw new WorkerHttpError("failed-precondition", "The saved deletion request has an invalid result.");
    }
    return { status: "superseded", outcome: "record-changed", requestId, recordId, userId: uid };
  }
  if (state !== "pending") {
    throw new WorkerHttpError("failed-precondition", "The saved deletion request has an invalid state.");
  }

  if (claim.targetState === "absent") {
    const current = await firestore.getDocumentSnapshot(path);
    if (current) {
      return markSuperseded(claimSnapshot, requestPath, recordId, uid, requestId, firestore);
    }
    return completeAsAbsent(
      claimSnapshot, path, requestPath, uid, recordId, requestId, firestore,
    );
  }
  if (claim.targetState !== "present" || typeof claim.targetUpdateTime !== "string" ||
      typeof claim.classId !== "string") {
    throw new WorkerHttpError("failed-precondition", "The saved deletion request is incomplete.");
  }

  const recordSnapshot = await firestore.getDocumentSnapshot(path);
  if (!recordSnapshot) {
    return completeAsAbsent(
      claimSnapshot, path, requestPath, uid, recordId, requestId, firestore,
    );
  }
  assertOwnRecord(recordSnapshot.data, recordId, uid);
  if (recordSnapshot.updateTime !== claim.targetUpdateTime) {
    return markSuperseded(claimSnapshot, requestPath, recordId, uid, requestId, firestore);
  }

  const classId = await trustedClassId(recordSnapshot.data, firestore);
  if (classId !== claim.classId) {
    return markSuperseded(claimSnapshot, requestPath, recordId, uid, requestId, firestore);
  }

  const completed = completionFields(uid, recordId, requestId, "deleted", classId);
  try {
    await firestore.deleteDocumentIfClassOpen(
      classId,
      path,
      recordSnapshot.updateTime,
      requestPath,
      claimSnapshot.updateTime,
      completed,
    );
    return resultFromClaim(completed, uid, recordId, requestId);
  } catch (error) {
    const latestClaim = await firestore.getDocumentSnapshot(requestPath);
    if (latestClaim) {
      assertMatchingRequest(latestClaim.data, uid, recordId, requestId);
      if (latestClaim.data.status === "completed") {
        return resultFromClaim(latestClaim.data, uid, recordId, requestId);
      }
      if (latestClaim.data.status === "superseded") {
        return supersededResult(uid, recordId, requestId);
      }
    }

    const latestRecord = await firestore.getDocumentSnapshot(path);
    if (!latestRecord) {
      const currentClaim = latestClaim ?? claimSnapshot;
      return completeAsAbsent(
        currentClaim, path, requestPath, uid, recordId, requestId, firestore,
      );
    }
    if (latestRecord.updateTime !== claim.targetUpdateTime) {
      return markSuperseded(
        latestClaim ?? claimSnapshot,
        requestPath,
        recordId,
        uid,
        requestId,
        firestore,
      );
    }
    throw error;
  }
}

async function completeAsAbsent(
  claimSnapshot: { data: Record<string, unknown>; updateTime: string },
  path: string,
  requestPath: string,
  uid: string,
  recordId: string,
  requestId: string,
  firestore: Firestore,
): Promise<DeleteResult> {
  const completed = completionFields(uid, recordId, requestId, "already-absent");
  try {
    await firestore.completeDeletionRequestIfRecordAbsent(
      path,
      requestPath,
      claimSnapshot.updateTime,
      completed,
    );
    return resultFromClaim(completed, uid, recordId, requestId);
  } catch (error) {
    const latestClaim = await firestore.getDocumentSnapshot(requestPath);
    if (latestClaim) {
      assertMatchingRequest(latestClaim.data, uid, recordId, requestId);
      if (latestClaim.data.status === "completed") {
        return resultFromClaim(latestClaim.data, uid, recordId, requestId);
      }
      if (latestClaim.data.status === "superseded") {
        return supersededResult(uid, recordId, requestId);
      }
    }
    const latestRecord = await firestore.getDocumentSnapshot(path);
    if (latestRecord && claimSnapshot.data.targetState === "absent") {
      return markSuperseded(
        latestClaim ?? claimSnapshot,
        requestPath,
        recordId,
        uid,
        requestId,
        firestore,
      );
    }
    throw error;
  }
}

async function markSuperseded(
  claimSnapshot: { data: Record<string, unknown>; updateTime: string },
  requestPath: string,
  recordId: string,
  uid: string,
  requestId: string,
  firestore: Firestore,
): Promise<DeleteResult> {
  assertMatchingRequest(claimSnapshot.data, uid, recordId, requestId);
  if (claimSnapshot.data.status === "pending") {
    await firestore.updateDocumentIfVersion(requestPath, claimSnapshot.updateTime, {
      status: "superseded",
      outcome: "record-changed",
    });
  }
  const latest = await firestore.getDocumentSnapshot(requestPath);
  if (!latest) {
    throw new WorkerHttpError("upstream-unavailable", "The deletion request result could not be verified.");
  }
  assertMatchingRequest(latest.data, uid, recordId, requestId);
  if (latest.data.status === "superseded" && latest.data.outcome === "record-changed") {
    return supersededResult(uid, recordId, requestId);
  }
  if (latest.data.status === "completed") {
    return resultFromClaim(latest.data, uid, recordId, requestId);
  }
  throw new WorkerHttpError("failed-precondition", "The deletion request changed while it was being resolved.");
}

function supersededResult(uid: string, recordId: string, requestId: string): DeleteResult {
  return { status: "superseded", outcome: "record-changed", requestId, recordId, userId: uid };
}

function completionFields(
  uid: string,
  recordId: string,
  requestId: string,
  outcome: DeleteOutcome,
  classId?: string,
): Record<string, unknown> {
  return {
    userId: uid,
    recordId,
    requestId,
    status: "completed",
    outcome,
    ...(classId ? { classId } : {}),
  };
}

function resultFromClaim(
  claim: Record<string, unknown>,
  uid: string,
  recordId: string,
  requestId: string,
): DeleteResult {
  assertMatchingRequest(claim, uid, recordId, requestId);
  if (claim.status !== "completed" ||
      (claim.outcome !== "deleted" && claim.outcome !== "already-absent")) {
    throw new WorkerHttpError("failed-precondition", "The deletion request has not completed.");
  }
  return {
    status: "deleted",
    outcome: claim.outcome,
    userId: uid,
    recordId,
    requestId,
  };
}

function assertOwnRecord(record: Record<string, unknown>, recordId: string, uid: string): void {
  if (record.userId !== uid || recordId !== `${String(record.sessionId)}_${uid}`) {
    throw new WorkerHttpError("permission-denied", "You can only delete your own attendance history.");
  }
}

function assertRecordIdBelongsToUser(recordId: string, uid: string): void {
  if (!recordId.endsWith(`_${uid}`) || recordId.length <= uid.length + 1) {
    throw new WorkerHttpError("permission-denied", "You can only delete your own attendance history.");
  }
}

function validateRequestId(value: unknown): string {
  if (typeof value !== "string" || !/^[A-Za-z0-9_-]{16,128}$/.test(value)) {
    throw new WorkerHttpError("invalid-argument", "A valid deletion request ID is required.");
  }
  return value;
}

function optionalClassId(value: unknown): string | null {
  if (typeof value !== "string" || !value || value !== value.trim() ||
      value === "." || value === ".." || value.includes("/")) return null;
  return value;
}

function assertMatchingRequest(
  request: Record<string, unknown>,
  uid: string,
  recordId: string,
  requestId: string,
): void {
  if (request.userId !== uid || request.recordId !== recordId ||
      request.requestId !== requestId) {
    throw new WorkerHttpError(
      "permission-denied",
      "This deletion request ID belongs to a different operation.",
    );
  }
}

