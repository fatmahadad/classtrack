import { describe, expect, it } from "vitest";
import worker, {
  fetchWithDependencies,
  resetFirebaseJwksCacheForTests,
} from "../src/index";
import { WorkerHttpError } from "../src/errors";

const env = {
  FIREBASE_PROJECT_ID: "demo-classtrack",
  FIREBASE_CLIENT_EMAIL: "test@example.invalid",
  FIREBASE_PRIVATE_KEY: "not-a-real-key",
};

const claims = {
  userId: "firebase-user",
  aud: env.FIREBASE_PROJECT_ID,
  iss: `https://securetoken.google.com/${env.FIREBASE_PROJECT_ID}`,
  exp: Math.floor(Date.now() / 1000) + 3600,
  iat: Math.floor(Date.now() / 1000),
};

function request(
  path: string,
  body?: unknown,
  headers: Record<string, string> = {},
): Request {
  return new Request(`https://example.test${path}`, {
    method: "POST",
    headers: { "content-type": "application/json", ...headers },
    body: body === undefined ? undefined : JSON.stringify(body),
  });
}

function dependencies(
  getDocument: (path: string) => Promise<Record<string, unknown> | null> =
    async (path) => {
      if (path.startsWith("attendance_sessions/")) {
        return {
          classId: "class-1",
          latitude: 30,
          longitude: 31,
          radiusMeters: 100,
          expiresAt: new Date(Date.now() + 60_000),
          className: "Class",
          mode: "punchIn",
        };
      }
      if (path.includes("/students/")) {
        return { userId: "firebase-user", name: "Student", studentId: "S1" };
      }
      return { name: "Student", studentId: "S1" };
    },
    createDocumentIfClassOpen = async () => undefined,
  ) {
  return {
    verifyFirebaseIdToken: async () => claims,
    firestore: { getDocument, createDocumentIfClassOpen },
  };
}

describe("ClassTrack Worker routes", () => {
  it("keeps the Cloudflare server time endpoint public", async () => {
    const response = await worker.fetch(
      new Request("https://example.test/api/getServerTime", { method: "GET" }),
      env,
    );

    expect(response.status).toBe(200);
    expect(response.headers.get("access-control-allow-origin")).toBe("*");
    const body = await response.json() as { serverTimeMillis: number; serverTimeIso: string };
    expect(new Date(body.serverTimeIso).getTime()).toBe(body.serverTimeMillis);
  });

  it("returns 401 without Authorization", async () => {
    const response = await worker.fetch(request("/api/submitPunchIn"), env);
    expect(response.status).toBe(401);
    await expect(response.json()).resolves.toMatchObject({ error: "unauthenticated" });
  });

  it("returns 401 for an invalid Firebase ID token", async () => {
    const response = await worker.fetch(
      request("/api/submitPunchIn", {}, { Authorization: "Bearer invalid-token" }),
      env,
    );
    expect(response.status).toBe(401);
  });

  it("passes the verified UID to submitPunchIn and returns 200", async () => {
    const response = await fetchWithDependencies(
      request("/api/submitPunchIn", {
        sessionId: "session-1",
        latitude: 30,
        longitude: 31,
        accuracyMeters: 0,
        uid: "attacker-value",
      }),
      env,
      dependencies(),
    );
    expect(response.status).toBe(200);
    await expect(response.json()).resolves.toMatchObject({ status: "present" });
  });

  it("returns 409 for an already-recorded attendance", async () => {
    const response = await fetchWithDependencies(
      request("/api/submitPunchIn", {
        sessionId: "session-1", latitude: 30, longitude: 31, accuracyMeters: 0,
      }),
      env,
      dependencies(undefined, async () => {
        throw new WorkerHttpError("already-recorded", "Already recorded.");
      }),
    );
    expect(response.status).toBe(409);
    await expect(response.json()).resolves.toMatchObject({ error: "already-recorded" });
  });

  it("maps invalid JSON and invalid business input to 400", async () => {
    const invalidJson = new Request("https://example.test/api/submitPunchIn", {
      method: "POST",
      body: "{",
    });
    const invalidJsonResponse = await fetchWithDependencies(
      invalidJson, env, dependencies(),
    );
    expect(invalidJsonResponse.status).toBe(400);

    const invalidBodyResponse = await fetchWithDependencies(
      request("/api/submitPunchIn", { sessionId: "" }), env, dependencies(),
    );
    expect(invalidBodyResponse.status).toBe(400);
  });

  it.each([
    ["not-found", 404],
    ["permission-denied", 403],
    ["deadline-exceeded", 410],
    ["upstream-unavailable", 503],
  ] as const)("maps %s to HTTP %i", async (code, status) => {
    const response = await fetchWithDependencies(
      request("/api/submitPunchIn", {
        sessionId: "session-1", latitude: 30, longitude: 31, accuracyMeters: 0,
      }),
      env,
      dependencies(async () => {
        throw new WorkerHttpError(code, "Test error.");
      }),
    );
    expect(response.status).toBe(status);
    await expect(response.json()).resolves.toMatchObject({ error: code });
  });

  it("maps unexpected failures to 500 without exposing details", async () => {
    const response = await fetchWithDependencies(
      request("/api/submitPunchIn", {
        sessionId: "session-1", latitude: 30, longitude: 31, accuracyMeters: 0,
      }),
      env,
      dependencies(async () => {
        throw new Error("secret internal detail");
      }),
    );
    expect(response.status).toBe(500);
    await expect(response.text()).resolves.not.toContain("secret internal detail");
  });

  it("keeps unknown routes at 404 and unsupported methods at 405", async () => {
    const unknown = await worker.fetch(
      new Request("https://example.test/api/unknown", { method: "POST" }), env,
    );
    expect(unknown.status).toBe(404);

    const unsupported = await worker.fetch(
      new Request("https://example.test/api/submitPunchIn", { method: "GET" }), env,
    );
    expect(unsupported.status).toBe(405);
  });

  it("keeps OPTIONS and handles the quiz route", async () => {
    const options = await worker.fetch(
      new Request("https://example.test/api/submitPunchIn", { method: "OPTIONS" }), env,
    );
    expect(options.status).toBe(204);
    expect(options.headers.get("access-control-allow-methods")).toContain("OPTIONS");

    const quiz = await fetchWithDependencies(
      request("/api/submitQuizAttendance", {}), env, dependencies(),
    );
    expect(quiz.status).toBe(400);
  });

  it("submits a quiz using the verified UID, session quizId, and atomic attendance record", async () => {
    const paths: string[] = [];
    let createdPath = "";
    let createdFields: Record<string, unknown> = {};
    const response = await fetchWithDependencies(
      request("/api/submitQuizAttendance", {
        sessionId: "session-1", answers: [0, 1, 2, 3, 0],
        latitude: 30, longitude: 31, accuracyMeters: 0,
      }, { Authorization: "Bearer test" }),
      env,
      {
        verifyFirebaseIdToken: async () => claims,
        firestore: {
          getDocument: async (path) => {
            paths.push(path);
            if (path === "attendance_sessions/session-1") return {
              classId: "class-1", latitude: 30, longitude: 31,
              radiusMeters: 100, expiresAt: new Date(Date.now() + 60_000),
              mode: "quiz", quizId: "quiz-1", className: "Class",
            };
            if (path === "users/firebase-user") return { studentId: "S1", name: "Student" };
            if (path === "classrooms/class-1/students/S1") {
              return { userId: "firebase-user", studentId: "S1", name: "Student" };
            }
            if (path === "quizzes/quiz-1") return {
              classId: "class-1",
              questions: [0, 1, 2, 3, 0].map((correctIndex) => ({
                options: ["A", "B", "C", "D"], correctIndex,
              })),
            };
            return null;
          },
          createDocumentIfClassOpen: async (_classId, path, fields) => {
            createdPath = path;
            createdFields = fields;
          },
        },
      },
    );
    expect(response.status).toBe(200);
    await expect(response.json()).resolves.toMatchObject({ status: "present", score: 5 });
    expect(paths).toContain("attendance_sessions/session-1");
    expect(paths).toContain("quizzes/quiz-1");
    expect(paths).toContain("users/firebase-user");
    expect(createdPath).toBe("attendance_records/session-1_firebase-user");
    expect(createdFields).toMatchObject({
      score: 5,
      userId: "firebase-user",
      classId: "class-1",
    });
  });

  it("returns a clear not-found response for an absent quiz session", async () => {
    const response = await fetchWithDependencies(
      request("/api/submitQuizAttendance", {
        sessionId: "missing", answers: [0, 1, 2, 3, 0],
        latitude: 30, longitude: 31, accuracyMeters: 0,
      }),
      env,
      dependencies(async () => null),
    );
    expect(response.status).toBe(404);
    await expect(response.json()).resolves.toMatchObject({
      error: "not-found", message: "This attendance session could not be found.",
    });
  });

  it("checks location and reserves a quiz attempt before showing questions", async () => {
    const requested: string[] = [];
    let reservationPath = "";
    const response = await fetchWithDependencies(
      request("/api/startQuiz", {
        sessionId: "session-1", latitude: 30, longitude: 31, accuracyMeters: 0,
      }),
      env,
      {
        verifyFirebaseIdToken: async () => claims,
        firestore: {
          getDocument: async (path) => {
            requested.push(path);
            if (path === "attendance_sessions/session-1") return {
              classId: "class-1", teacherId: "teacher-1", latitude: 30,
              longitude: 31, radiusMeters: 100,
              expiresAt: new Date(Date.now() + 60_000), mode: "quiz", quizId: "quiz-1",
            };
            if (path === "users/firebase-user") return { studentId: "S1" };
            if (path === "classrooms/class-1/students/S1") {
              return { userId: "firebase-user", studentId: "S1" };
            }
            if (path === "quizzes/quiz-1") return {
              classId: "class-1", questions: [{ type: "definition", correctAnswer: "reference" }],
            };
            return null;
          },
          createDocumentIfClassOpen: async (_classId, path) => { reservationPath = path; },
        },
      },
    );
    expect(response.status).toBe(200);
    await expect(response.json()).resolves.toMatchObject({ status: "opened" });
    expect(requested).toContain("attendance_sessions/session-1");
    expect(requested).toContain("users/firebase-user");
    expect(requested).toContain("quizzes/quiz-1");
    expect(reservationPath).toBe("quiz_attempts/session-1_firebase-user");
  });

  it("checks quiz history through the authenticated Worker for missing Firestore records", async () => {
    const paths: string[] = [];
    const response = await fetchWithDependencies(
      request("/api/quizStatus", { sessionId: "session-1" }),
      env,
      {
        verifyFirebaseIdToken: async () => claims,
        firestore: {
          getDocument: async (path) => {
            paths.push(path);
            return path.startsWith("attendance_records/")
              ? { userId: "firebase-user", sessionId: "session-1", score: 2, scoreTotal: 5 }
              : null;
          },
          createDocumentIfClassOpen: async () => undefined,
        },
      },
    );
    expect(response.status).toBe(200);
    await expect(response.json()).resolves.toMatchObject({
      status: "already-recorded", score: 2, scoreTotal: 5,
    });
    expect(paths).toEqual(["attendance_records/session-1_firebase-user"]);
  });

  it("rejects quiz start when the atomic class deletion fence rejects the commit", async () => {
    let attemptedClassId = "";
    const response = await fetchWithDependencies(
      request("/api/startQuiz", {
        sessionId: "session-1", latitude: 30, longitude: 31, accuracyMeters: 0,
      }),
      env,
      {
        verifyFirebaseIdToken: async () => claims,
        firestore: {
          getDocument: async (path) => {
            if (path === "attendance_sessions/session-1") return {
              classId: "class-1", latitude: 30, longitude: 31, radiusMeters: 100,
              expiresAt: new Date(Date.now() + 60_000), mode: "quiz", quizId: "quiz-1",
            };
            if (path === "users/firebase-user") return { studentId: "S1" };
            if (path === "classrooms/class-1/students/S1") return {
              userId: "firebase-user", studentId: "S1",
            };
            if (path === "quizzes/quiz-1") return {
              questions: [{ question: "Q", options: ["A", "B"], correctIndex: 0 }],
            };
            return null;
          },
          createDocumentIfClassOpen: async (classId) => {
            attemptedClassId = classId;
            throw new WorkerHttpError("failed-precondition", "Class deletion is in progress.");
          },
        },
      },
    );
    expect(response.status).toBe(412);
    expect(attemptedClassId).toBe("class-1");
  });

  it("rejects quiz submission when the atomic class deletion fence rejects the commit", async () => {
    let attemptedClassId = "";
    const response = await fetchWithDependencies(
      request("/api/submitQuizAttendance", {
        sessionId: "session-1", answers: [0],
        latitude: 30, longitude: 31, accuracyMeters: 0,
      }),
      env,
      {
        verifyFirebaseIdToken: async () => claims,
        firestore: {
          getDocument: async (path) => {
            if (path === "attendance_sessions/session-1") return {
              classId: "class-1", latitude: 30, longitude: 31, radiusMeters: 100,
              expiresAt: new Date(Date.now() + 60_000), mode: "quiz", quizId: "quiz-1",
            };
            if (path === "users/firebase-user") return { studentId: "S1" };
            if (path === "classrooms/class-1/students/S1") return {
              userId: "firebase-user", studentId: "S1", name: "Student",
            };
            if (path === "quizzes/quiz-1") return {
              questions: [{ type: "multipleChoice", options: ["A", "B"], correctIndex: 0 }],
            };
            return null;
          },
          createDocumentIfClassOpen: async (classId) => {
            attemptedClassId = classId;
            throw new WorkerHttpError("failed-precondition", "Class deletion is in progress.");
          },
        },
      },
    );
    expect(response.status).toBe(412);
    expect(attemptedClassId).toBe("class-1");
  });

  it("rejects grading when the atomic class deletion fence rejects the update", async () => {
    let attemptedClassId = "";
    const response = await fetchWithDependencies(
      request("/api/gradeQuiz", { sessionId: "session-1", studentUid: "student-1", score: 1 }),
      env,
      {
        verifyFirebaseIdToken: async () => ({ ...claims, userId: "teacher-1" }),
        firestore: {
          getDocument: async (path) => {
            if (path === "users/teacher-1") return { role: "teacher" };
            if (path === "attendance_sessions/session-1") return {
              classId: "class-1", mode: "quiz", teacherId: "teacher-1", quizId: "quiz-1",
            };
            if (path === "quizzes/quiz-1") return {
              questions: [{ type: "definition", correctAnswer: "reference" }],
            };
            if (path === "attendance_records/session-1_student-1") return {
              sessionId: "session-1", userId: "student-1", needsGrading: true,
            };
            return null;
          },
          createDocumentIfClassOpen: async () => undefined,
          updateDocumentIfClassOpen: async (classId) => {
            attemptedClassId = classId;
            throw new WorkerHttpError("failed-precondition", "Class deletion is in progress.");
          },
        },
      },
    );
    expect(response.status).toBe(412);
    expect(attemptedClassId).toBe("class-1");
  });

  it("returns the verified deletion outcome and identity from the HTTP route", async () => {
    const recordId = "session-1_firebase-user";
    const requestId = "delete-request-route-00000001";
    const recordPath = `attendance_records/${recordId}`;
    const markerPath = `attendance_record_deletion_requests/${requestId}`;
    let record: { data: Record<string, unknown>; updateTime: string } | null = {
      data: { userId: "firebase-user", sessionId: "session-1", classId: "class-1" },
      updateTime: "record-version-1",
    };
    let marker: { data: Record<string, unknown>; updateTime: string } | null = null;
    const response = await fetchWithDependencies(
      request("/api/deleteAttendanceRecord", { recordId, requestId }),
      env,
      {
        verifyFirebaseIdToken: async () => claims,
        firestore: {
          getDocument: async (path) => path === "attendance_sessions/session-1"
            ? { classId: "class-1" }
            : null,
          createDocumentIfClassOpen: async () => undefined,
          getDocumentSnapshot: async (path) => path === recordPath
            ? record
            : path === markerPath ? marker : null,
          createDocumentIfAbsent: async (_path, fields) => {
            marker = { data: { ...fields }, updateTime: "marker-version-1" };
          },
          deleteDocumentIfClassOpen: async (
            _classId, _path, _recordUpdateTime, _markerPath, _markerUpdateTime, fields,
          ) => {
            record = null;
            marker = { data: { ...fields }, updateTime: "marker-version-2" };
          },
          completeDeletionRequestIfRecordAbsent: async () => undefined,
          updateDocumentIfVersion: async () => undefined,
        },
      },
    );
    expect(response.status).toBe(200);
    await expect(response.json()).resolves.toEqual({
      status: "deleted",
      outcome: "deleted",
      userId: "firebase-user",
      recordId,
      requestId,
    });
  });

  it("returns a confirmed superseded response bound to the original request", async () => {
    const recordId = "session-1_firebase-user";
    const requestId = "delete-request-superseded-0001";
    const recordPath = `attendance_records/${recordId}`;
    const markerPath = `attendance_record_deletion_requests/${requestId}`;
    let record: { data: Record<string, unknown>; updateTime: string } | null = {
      data: { userId: "firebase-user", sessionId: "session-1", classId: "class-1" },
      updateTime: "record-version-1",
    };
    let marker: { data: Record<string, unknown>; updateTime: string } | null = null;
    const response = await fetchWithDependencies(
      request("/api/deleteAttendanceRecord", { recordId, requestId }),
      env,
      {
        verifyFirebaseIdToken: async () => claims,
        firestore: {
          getDocument: async (path) => path === "attendance_sessions/session-1"
            ? { classId: "class-1" }
            : null,
          createDocumentIfClassOpen: async () => undefined,
          getDocumentSnapshot: async (path) => path === recordPath
            ? record
            : path === markerPath ? marker : null,
          createDocumentIfAbsent: async (_path, fields) => {
            marker = { data: { ...fields }, updateTime: "marker-version-1" };
            record = {
              data: { userId: "firebase-user", sessionId: "session-1", classId: "class-1" },
              updateTime: "record-version-2",
            };
          },
          deleteDocumentIfClassOpen: async () => { throw new Error("Must not delete changed record"); },
          completeDeletionRequestIfRecordAbsent: async () => { throw new Error("Must not complete absent"); },
          updateDocumentIfVersion: async (_path, _version, fields) => {
            if (marker) marker = { data: { ...marker.data, ...fields }, updateTime: "marker-version-2" };
          },
        },
      },
    );

    expect(response.status).toBe(409);
    await expect(response.json()).resolves.toEqual({
      status: "superseded",
      outcome: "record-changed",
      userId: "firebase-user",
      recordId,
      requestId,
    });
    expect(record?.updateTime).toBe("record-version-2");
  });

  it("supports variable question counts and leaves written answers for the teacher", async () => {
    let record: Record<string, unknown> = {};
    const response = await fetchWithDependencies(
      request("/api/submitQuizAttendance", {
        sessionId: "session-1", answers: [1, true, "A written definition"],
        latitude: 30, longitude: 31, accuracyMeters: 0,
      }),
      env,
      {
        verifyFirebaseIdToken: async () => claims,
        firestore: {
          getDocument: async (path) => {
            if (path === "attendance_sessions/session-1") return {
              classId: "class-1", latitude: 30, longitude: 31,
              radiusMeters: 100, expiresAt: new Date(Date.now() + 60_000),
              mode: "quiz", quizId: "quiz-1", className: "Class",
            };
            if (path === "users/firebase-user") return { studentId: "S1" };
            if (path === "classrooms/class-1/students/S1") {
              return { userId: "firebase-user", studentId: "S1", name: "Student" };
            }
            if (path === "quizzes/quiz-1") return {
              classId: "class-1",
              questions: [
                { type: "multipleChoice", options: ["x", "y"], correctIndex: 1 },
                { type: "trueFalse", correctAnswer: "true" },
                { type: "definition", correctAnswer: "reference" },
              ],
            };
            return null;
          },
          createDocumentIfClassOpen: async (_classId, _path, fields) => { record = fields; },
        },
      },
    );
    expect(response.status).toBe(200);
    await expect(response.json()).resolves.toMatchObject({
      status: "present", score: 2, scoreTotal: 3, autoScore: 2, autoTotal: 2,
      writtenTotal: 1, writtenScore: null, needsGrading: true,
    });
    expect(record).toMatchObject({
      score: 2, scoreTotal: 3, autoScore: 2, writtenTotal: 1, writtenScore: null,
      needsGrading: true,
      answers: [1, true, "A written definition"],
    });
  });

  it("lets the owning teacher mark the written part of a submission", async () => {
    let updated: Record<string, unknown> = {};
    const response = await fetchWithDependencies(
      request("/api/gradeQuiz", { sessionId: "session-1", studentUid: "student-1", score: 1 }),
      env,
      {
        verifyFirebaseIdToken: async () => ({ ...claims, userId: "teacher-1" }),
        firestore: {
          getDocument: async (path) => {
            if (path === "users/teacher-1") return { role: "teacher" };
            if (path === "attendance_sessions/session-1") {
              return { classId: "class-1", mode: "quiz", teacherId: "teacher-1", quizId: "quiz-1" };
            }
            if (path === "quizzes/quiz-1") return { questions: [
              { type: "multipleChoice", options: ["A", "B"], correctIndex: 0 },
              { type: "definition", correctAnswer: "reference" },
            ] };
            if (path === "attendance_records/session-1_student-1") return {
              sessionId: "session-1", userId: "student-1", needsGrading: true, autoScore: 1,
            };
            return null;
          },
          createDocumentIfClassOpen: async () => undefined,
          updateDocumentIfClassOpen: async (_classId, _path, fields) => { updated = fields; },
        },
      },
    );
    expect(response.status).toBe(200);
    await expect(response.json()).resolves.toMatchObject({
      status: "graded", score: 2, scoreTotal: 2, autoScore: 1, writtenScore: 1,
    });
    expect(updated).toMatchObject({
      score: 2, scoreTotal: 2, writtenScore: 1, needsGrading: false, graded: true,
    });
  });

  it("refuses to grade a written answer without a mark from the teacher", async () => {
    let updated: Record<string, unknown> = {};
    const response = await fetchWithDependencies(
      request("/api/gradeQuiz", { sessionId: "session-1", studentUid: "student-1" }),
      env,
      {
        verifyFirebaseIdToken: async () => ({ ...claims, userId: "teacher-1" }),
        firestore: {
          getDocument: async (path) => {
            if (path === "users/teacher-1") return { role: "teacher" };
            if (path === "attendance_sessions/session-1") return {
              classId: "class-1", mode: "quiz", teacherId: "teacher-1", quizId: "quiz-1",
            };
            if (path === "quizzes/quiz-1") return { questions: [
              { type: "definition", correctAnswer: "An explanation of a concept" },
            ] };
            if (path === "attendance_records/session-1_student-1") return {
              sessionId: "session-1", userId: "student-1", needsGrading: true,
              answers: ["A clear explanation about one concept"],
            };
            return null;
          },
          createDocumentIfClassOpen: async () => undefined,
          updateDocumentIfClassOpen: async (_classId, _path, fields) => { updated = fields; },
        },
      },
    );
    expect(response.status).toBe(400);
    await expect(response.json()).resolves.toMatchObject({ error: "invalid-argument" });
    expect(updated).toEqual({});
  });

  it("validates a signed Firebase token before route handling", async () => {
    const now = Math.floor(Date.now() / 1000);
    const header = encode({ alg: "RS256", kid: "test-key", typ: "JWT" });
    const payload = encode({
      aud: claims.aud,
      iss: claims.iss,
      sub: claims.userId,
      iat: now,
      exp: now + 3600,
    });
    const keyPair = await crypto.subtle.generateKey(
      { name: "RSASSA-PKCS1-v1_5", modulusLength: 2048,
        publicExponent: new Uint8Array([1, 0, 1]), hash: "SHA-256" },
      true, ["sign", "verify"],
    ) as CryptoKeyPair;
    const publicKey = await crypto.subtle.exportKey("jwk", keyPair.publicKey);
    (publicKey as JsonWebKey & { kid: string }).kid = "test-key";
    const signature = await crypto.subtle.sign(
      "RSASSA-PKCS1-v1_5", keyPair.privateKey,
      new TextEncoder().encode(`${header}.${payload}`),
    );
    const token = `${header}.${payload}.${base64Url(signature)}`;
    const originalFetch = globalThis.fetch;
    globalThis.fetch = async () => new Response(JSON.stringify({ keys: [publicKey] }));
    resetFirebaseJwksCacheForTests();
    try {
      const response = await fetchWithDependencies(
        request("/api/submitPunchIn", {
          sessionId: "session-1", latitude: 30, longitude: 31, accuracyMeters: 0,
        }, { Authorization: `Bearer ${token}` }),
        env,
        { firestore: dependencies().firestore },
      );
      expect(response.status).toBe(200);
    } finally {
      globalThis.fetch = originalFetch;
    }
  });
});

function encode(value: unknown): string {
  return btoa(JSON.stringify(value))
    .replace(/\+/g, "-").replace(/\//g, "_").replace(/=+$/, "");
}

function base64Url(value: ArrayBuffer): string {
  const bytes = new Uint8Array(value);
  let binary = "";
  for (const byte of bytes) binary += String.fromCharCode(byte);
  return btoa(binary).replace(/\+/g, "-").replace(/\//g, "_").replace(/=+$/, "");
}
