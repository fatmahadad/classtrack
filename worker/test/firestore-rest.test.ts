import { describe, expect, it, vi } from "vitest";
import {
  buildDocumentPath,
  FirestoreRestClient,
  fromFirestoreFields,
  toFirestoreFields,
} from "../src/firestore-rest";

const env = {
  FIREBASE_PROJECT_ID: "demo-classtrack",
  FIREBASE_CLIENT_EMAIL: "not-used@example.com",
  FIREBASE_PRIVATE_KEY: "not-used",
};

const token = "google-oauth-token";

function response(body: unknown, status = 200): Response {
  return new Response(JSON.stringify(body), { status });
}

function client(fetchMock: typeof fetch): FirestoreRestClient {
  return new FirestoreRestClient(env, {
    fetchImpl: fetchMock,
    getAccessToken: async () => token,
  });
}

describe("Firestore REST value conversion", () => {
  it("converts supported Firestore values and missing fields", () => {
    const fields = fromFirestoreFields({
      string: { stringValue: "text" },
      boolean: { booleanValue: true },
      integer: { integerValue: "42" },
      double: { doubleValue: 2.5 },
      timestamp: { timestampValue: "2026-10-04T00:00:00.000Z" },
      nullValue: { nullValue: null },
      map: { mapValue: { fields: { nested: { stringValue: "value" } } } },
      array: { arrayValue: { values: [{ booleanValue: false }] } },
    });

    expect(fields).toMatchObject({
      string: "text",
      boolean: true,
      integer: 42,
      double: 2.5,
      nullValue: null,
      map: { nested: "value" },
      array: [false],
    });
    expect(fields.timestamp).toEqual(new Date("2026-10-04T00:00:00.000Z"));
    expect(fields.missing).toBeUndefined();
  });

  it("preserves unsafe integers as bigint and rejects unsafe number input", () => {
    expect(fromFirestoreFields({
      value: { integerValue: "9007199254740993" },
    }).value).toBe(9007199254740993n);
    expect(() => toFirestoreFields({ value: Number.MAX_SAFE_INTEGER + 1 }))
      .toThrow("Unsafe integers");
  });

  it("encodes JavaScript values without using a client timestamp for server fields", () => {
    expect(toFirestoreFields({
      text: "value",
      count: 3,
      decimal: 1.25,
      active: true,
      empty: null,
      when: new Date("2026-10-04T00:00:00.000Z"),
      nested: { key: "value" },
      list: ["value", false],
    })).toMatchObject({
      text: { stringValue: "value" },
      count: { integerValue: "3" },
      decimal: { doubleValue: 1.25 },
      active: { booleanValue: true },
      empty: { nullValue: null },
      when: { timestampValue: "2026-10-04T00:00:00.000Z" },
      nested: { mapValue: { fields: { key: { stringValue: "value" } } } },
      list: { arrayValue: { values: [{ stringValue: "value" }, { booleanValue: false }] } },
    });
  });

  it("validates document paths", () => {
    expect(buildDocumentPath("classrooms", "class-1", "students", "user-1"))
      .toBe("classrooms/class-1/students/user-1");
    expect(() => buildDocumentPath("classrooms", "class-1", "students"))
      .toThrow("document path");
    expect(() => buildDocumentPath("classrooms", "class/1")).toThrow("document path");
  });
});

describe("FirestoreRestClient", () => {
  it("gets an existing document and sends only the Google OAuth token", async () => {
    const fetchMock = vi.fn(async (input: RequestInfo | URL, init?: RequestInit) => {
      expect(String(input)).toContain(
        "/projects/demo-classtrack/databases/(default)/documents/users/user-1",
      );
      expect(init?.headers).toMatchObject({
        authorization: `Bearer ${token}`,
      });
      expect(JSON.stringify(init?.headers)).not.toContain("firebase-id-token");
      return response({
        name: "projects/demo-classtrack/databases/(default)/documents/users/user-1",
        updateTime: "2026-10-04T00:00:00Z",
        fields: { name: { stringValue: "Student" } },
      });
    });
    await expect(client(fetchMock).getDocument(
      buildDocumentPath("users", "user-1"),
    )).resolves.toEqual({ name: "Student" });
  });

  it("returns null for a missing document", async () => {
    const fetchMock = vi.fn(async () => response({}, 404));
    await expect(client(fetchMock).getDocument(
      buildDocumentPath("users", "missing"),
    )).resolves.toBeNull();
  });

  it("deletes a Firestore document at the requested path", async () => {
    const fetchMock = vi.fn(async (input: RequestInfo | URL, init?: RequestInit) => {
      expect(String(input)).toContain(
        "/documents/attendance_records/session-1_user-1",
      );
      expect(init?.method).toBe("DELETE");
      return new Response(null, { status: 200 });
    });
    await client(fetchMock).deleteDocument(
      buildDocumentPath("attendance_records", "session-1_user-1"),
    );
    expect(fetchMock).toHaveBeenCalledTimes(1);
  });

  it.each([
    ["UNAUTHENTICATED", 401, "unauthenticated"],
    ["PERMISSION_DENIED", 403, "permission-denied"],
    ["RESOURCE_EXHAUSTED", 429, "upstream-unavailable"],
    ["UNAVAILABLE", 503, "upstream-unavailable"],
    ["DEADLINE_EXCEEDED", 504, "upstream-unavailable"],
  ] as const)("maps Firestore %s", async (status, httpStatus, code) => {
    const fetchMock = vi.fn(async () => response({
      error: { status, message: "upstream failure" },
    }, httpStatus));
    await expect(client(fetchMock).getDocument(
      buildDocumentPath("users", "user-1"),
    )).rejects.toMatchObject({ firestoreStatus: status, status: httpStatus, code });
  });

  it("rejects malformed Firestore responses", async () => {
    const fetchMock = vi.fn(async () => response("not-an-object"));
    await expect(client(fetchMock).getDocument(
      buildDocumentPath("users", "user-1"),
    )).rejects.toMatchObject({ code: "upstream-unavailable" });
  });

  it("creates atomically with exists=false and a server timestamp transform", async () => {
    let sentBody = "";
    const fetchMock = vi.fn(async (_input: RequestInfo | URL, init?: RequestInit) => {
      sentBody = String(init?.body);
      return response({commitTime: "2026-10-04T00:00:00Z"});
    });
    await client(fetchMock).createDocumentIfAbsent(
      buildDocumentPath("attendance_records", "session-1_user-1"),
      { status: "present", userId: "user-1" },
      ["submittedAt"],
    );
    const body = JSON.parse(sentBody) as {
      writes: Array<{
        currentDocument: { exists: boolean };
        updateTransforms: Array<{ fieldPath: string; setToServerValue: string }>;
      }>;
    };
    expect(body.writes[0].currentDocument.exists).toBe(false);
    expect(body.writes[0].updateTransforms).toEqual([{
      fieldPath: "submittedAt",
      setToServerValue: "REQUEST_TIME",
    }]);
    expect(sentBody).not.toContain("google-oauth-token");
    expect(sentBody).not.toContain("private-key");
  });

  it("distinguishes create-if-absent precondition failure as already-recorded", async () => {
    const fetchMock = vi.fn(async () => response({
      error: { status: "FAILED_PRECONDITION", message: "exists" },
    }, 400));
    await expect(client(fetchMock).createDocumentIfAbsent(
      buildDocumentPath("attendance_records", "session-1_user-1"),
      { status: "present" },
    )).rejects.toMatchObject({
      code: "already-recorded",
      status: 409,
      isCreateIfAbsentConflict: true,
    });
  });

  it("does not classify a non-create precondition as already-recorded", async () => {
    const fetchMock = vi.fn(async () => response({
      error: { status: "FAILED_PRECONDITION", message: "invalid request" },
    }, 400));
    await expect(client(fetchMock).getDocument(
      buildDocumentPath("users", "user-1"),
    )).rejects.toMatchObject({
      code: "internal",
      isCreateIfAbsentConflict: false,
    });
  });

  it("commits a class-scoped write with a compare-and-set deletion fence", async () => {
    let bodyText = "";
    const fetchMock = vi.fn(async (input: RequestInfo | URL, init?: RequestInit) => {
      if (init?.method === "GET") {
        return response({
          name: "projects/demo-classtrack/databases/(default)/documents/classrooms/class-1",
          updateTime: "2026-10-04T00:00:00Z",
          fields: { deleting: { booleanValue: false } },
        });
      }
      bodyText = String(init?.body);
      return response({ commitTime: "2026-10-04T00:00:01Z" });
    });

    await client(fetchMock).createDocumentIfClassOpen(
      "class-1",
      buildDocumentPath("attendance_records", "session-1_user-1"),
      { sessionId: "session-1", userId: "user-1" },
      ["submittedAt"],
    );

    const body = JSON.parse(bodyText) as {
      writes: Array<{
        update?: { name: string; fields: Record<string, unknown> };
        updateMask?: { fieldPaths: string[] };
        currentDocument?: { exists?: boolean; updateTime?: string };
        updateTransforms?: Array<{ fieldPath: string; setToServerValue: string }>;
      }>;
    };
    expect(body.writes).toHaveLength(2);
    expect(body.writes[0]).toMatchObject({
      update: {
        name: expect.stringContaining("/documents/classrooms/class-1"),
        fields: { deleting: { booleanValue: false } },
      },
      updateMask: { fieldPaths: ["deleting"] },
      currentDocument: { updateTime: "2026-10-04T00:00:00Z" },
    });
    expect(body.writes[1]).toMatchObject({
      currentDocument: { exists: false },
      updateTransforms: [{ fieldPath: "submittedAt", setToServerValue: "REQUEST_TIME" }],
    });
  });

  it("stores rejected attempts with the same class deletion fence and create-only precondition", async () => {
    let bodyText = "";
    const fetchMock = vi.fn(async (_input: RequestInfo | URL, init?: RequestInit) => {
      if (init?.method === "GET") {
        return response({
          name: "projects/demo-classtrack/databases/(default)/documents/classrooms/class-1",
          updateTime: "2026-10-04T00:00:00Z",
          fields: {deleting: {booleanValue: false}},
        });
      }
      bodyText = String(init?.body);
      return response({commitTime: "2026-10-04T00:00:01Z"});
    });

    await client(fetchMock).createRejectedAttemptIfClassOpen(
      "class-1",
      buildDocumentPath("attendance_attempts", "session-1_user-1"),
      {userId: "user-1", status: "rejected"},
      ["attemptedAt"],
    );

    const body = JSON.parse(bodyText) as {writes: Array<Record<string, unknown>>};
    expect(body.writes).toHaveLength(2);
    expect(body.writes[0]).toMatchObject({
      updateMask: {fieldPaths: ["deleting"]},
      currentDocument: {updateTime: "2026-10-04T00:00:00Z"},
    });
    expect(body.writes[1]).toMatchObject({
      update: {name: expect.stringContaining("/documents/attendance_attempts/session-1_user-1")},
      currentDocument: {exists: false},
      updateTransforms: [{fieldPath: "attemptedAt", setToServerValue: "REQUEST_TIME"}],
    });
  });

  it("rejects a late class-scoped write when the deletion lock wins the race", async () => {
    let deleting = false;
    let updateTime = "2026-10-04T00:00:00Z";
    let commitAttempts = 0;
    const fetchMock = vi.fn(async (input: RequestInfo | URL, init?: RequestInit) => {
      if (init?.method === "GET") {
        return response({
          name: "projects/demo-classtrack/databases/(default)/documents/classrooms/class-1",
          updateTime,
          fields: { deleting: { booleanValue: deleting } },
        });
      }
      commitAttempts++;
      deleting = true;
      updateTime = "2026-10-04T00:00:02Z";
      return response({ error: { status: "FAILED_PRECONDITION", message: "update time changed" } }, 400);
    });

    await expect(client(fetchMock).createDocumentIfClassOpen(
      "class-1",
      buildDocumentPath("quiz_attempts", "session-1_user-1"),
      { userId: "user-1" },
    )).rejects.toMatchObject({ code: "failed-precondition" });
    expect(commitAttempts).toBe(1);
  });

  it("retries a concurrent class-scoped write against a fresh class version", async () => {
    let updateTime = "2026-10-04T00:00:00Z";
    let commitAttempts = 0;
    const fetchMock = vi.fn(async (_input: RequestInfo | URL, init?: RequestInit) => {
      if (init?.method === "GET") {
        return response({
          name: "projects/demo-classtrack/databases/(default)/documents/classrooms/class-1",
          updateTime,
          fields: { deleting: { booleanValue: false } },
        });
      }
      commitAttempts++;
      if (commitAttempts === 1) {
        updateTime = "2026-10-04T00:00:01Z";
        return response({ error: { status: "FAILED_PRECONDITION", message: "update time changed" } }, 400);
      }
      return response({ commitTime: "2026-10-04T00:00:02Z" });
    });

    await client(fetchMock).createDocumentIfClassOpen(
      "class-1",
      buildDocumentPath("attendance_records", "session-1_user-1"),
      { userId: "user-1" },
    );
    expect(commitAttempts).toBe(2);
  });

  it("atomically deletes a record and creates a retry marker under the class fence", async () => {
    let commitBody: Record<string, unknown> | undefined;
    const fetchMock = vi.fn(async (_input: RequestInfo | URL, init?: RequestInit) => {
      if (init?.method === "GET") {
        return response({
          name: "projects/demo-classtrack/databases/(default)/documents/classrooms/class-1",
          updateTime: "2026-10-04T00:00:00Z",
          fields: { deleting: { booleanValue: false } },
        });
      }
      commitBody = JSON.parse(String(init?.body)) as Record<string, unknown>;
      return response({ commitTime: "2026-10-04T00:00:01Z" });
    });

    await client(fetchMock).deleteDocumentIfClassOpen(
      "class-1",
      buildDocumentPath("attendance_records", "session-1_user-1"),
      "2026-10-04T00:00:00Z",
      buildDocumentPath("attendance_record_deletion_requests", "request-1234567890abcdef"),
      "2026-10-04T00:00:00Z",
      { recordId: "session-1_user-1", userId: "user-1", requestId: "request-1234567890abcdef", classId: "class-1", status: "completed", outcome: "deleted" },
    );

    const writes = commitBody?.writes as Array<Record<string, unknown>>;
    expect(writes).toHaveLength(3);
    expect(writes[0]).toMatchObject({
      updateMask: { fieldPaths: ["deleting"] },
      currentDocument: { updateTime: "2026-10-04T00:00:00Z" },
    });
    expect(writes[1]).toMatchObject({
      delete: expect.stringContaining("/documents/attendance_records/session-1_user-1"),
      currentDocument: { updateTime: "2026-10-04T00:00:00Z" },
    });
    expect(writes[2]).toMatchObject({
      update: {
        name: expect.stringContaining("/documents/attendance_record_deletion_requests/request-1234567890abcdef"),
        fields: {
          status: { stringValue: "completed" },
          userId: { stringValue: "user-1" },
        },
      },
      currentDocument: { updateTime: "2026-10-04T00:00:00Z" },
    });
  });

  it("completes an absent-record request only while the record remains absent", async () => {
    let commitBody: Record<string, unknown> | undefined;
    const fetchMock = vi.fn(async (_input: RequestInfo | URL, init?: RequestInit) => {
      commitBody = JSON.parse(String(init?.body)) as Record<string, unknown>;
      return response({ commitTime: "2026-10-04T00:00:01Z" });
    });
    await client(fetchMock).completeDeletionRequestIfRecordAbsent(
      buildDocumentPath("attendance_records", "session-1_user-1"),
      buildDocumentPath("attendance_record_deletion_requests", "request-1234567890abcdef"),
      "2026-10-04T00:00:00Z",
      {
        userId: "user-1",
        recordId: "session-1_user-1",
        requestId: "request-1234567890abcdef",
        status: "completed",
        outcome: "already-absent",
      },
    );
    const writes = commitBody?.writes as Array<Record<string, unknown>>;
    expect(writes).toHaveLength(2);
    expect(writes[0]).toMatchObject({
      delete: expect.stringContaining("/documents/attendance_records/session-1_user-1"),
      currentDocument: { exists: false },
    });
    expect(writes[1]).toMatchObject({
      update: {
        name: expect.stringContaining("/documents/attendance_record_deletion_requests/request-1234567890abcdef"),
      },
      currentDocument: { updateTime: "2026-10-04T00:00:00Z" },
    });
  });
});
