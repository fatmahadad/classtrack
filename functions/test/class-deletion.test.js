const assert = require("node:assert/strict");
const {test, before, beforeEach, after} = require("node:test");

const PROJECT_ID = "demo-classtrack";
const FUNCTIONS_HOST = "http://127.0.0.1:5001";
const AUTH_HOST = "http://127.0.0.1:9099";
const FIRESTORE_HOST = "127.0.0.1:8080";
process.env.GCLOUD_PROJECT = PROJECT_ID;
process.env.FIREBASE_CONFIG = JSON.stringify({projectId: PROJECT_ID});
process.env.FIRESTORE_EMULATOR_HOST = FIRESTORE_HOST;
const {initializeApp, getApps} = require("firebase-admin/app");
const {getFirestore, FieldValue, Timestamp} = require("firebase-admin/firestore");
const {createClassDeletionService} = require("../class-deletion");
const {createAttendanceRecord} = require("../attendance-write");

const app = getApps()[0] || initializeApp({projectId: PROJECT_ID});
const db = getFirestore(app);
let teacherToken;
let otherTeacherToken;
let studentToken;
let teacherUid;
let otherTeacherUid;
let studentUid;
const uniqueId = (name) => `${name}-${process.pid}-${Date.now().toString(36)}`;

async function createAuthUser(email) {
  const endpoint = (method) => `${AUTH_HOST}/identitytoolkit.googleapis.com/v1/accounts:${method}?key=fake-api-key`;
  let response = await fetch(endpoint("signUp"), {
    method: "POST", headers: {"content-type": "application/json"},
    body: JSON.stringify({email, password: "safe-test-password-123", returnSecureToken: true}),
  });
  let data = await response.json();
  if (!response.ok && data.error?.message === "EMAIL_EXISTS") {
    response = await fetch(endpoint("signInWithPassword"), {
      method: "POST", headers: {"content-type": "application/json"},
      body: JSON.stringify({email, password: "safe-test-password-123", returnSecureToken: true}),
    });
    data = await response.json();
  }
  assert.equal(response.ok, true, JSON.stringify(data));
  return {uid: data.localId, token: data.idToken};
}

before(async () => {
  const [teacher, other, student] = await Promise.all([
    createAuthUser("owner@demo.invalid"), createAuthUser("other@demo.invalid"),
    createAuthUser("student@demo.invalid"),
  ]);
  teacherUid = teacher.uid;
  otherTeacherUid = other.uid;
  teacherToken = teacher.token;
  otherTeacherToken = other.token;
  studentToken = student.token;
  studentUid = student.uid;
});

beforeEach(async () => {
  const cleared = await fetch(`http://${FIRESTORE_HOST}/emulator/v1/projects/${PROJECT_ID}/databases/(default)/documents`, {method: "DELETE"});
  assert.equal(cleared.ok, true, `Firestore emulator reset failed: ${cleared.status}`);
  await Promise.all([
    db.doc(`users/${teacherUid}`).set({role: "teacher"}),
    db.doc(`users/${otherTeacherUid}`).set({role: "teacher"}),
    db.doc(`users/${studentUid}`).set({role: "student"}),
  ]);
});

after(async () => {
  await app.delete();
});

async function callable(token, data) {
  return callableFunction("requestClassDeletion", token, data);
}

async function callableFunction(functionName, token, data) {
  const response = await fetch(`${FUNCTIONS_HOST}/${PROJECT_ID}/us-central1/${functionName}`, {
    method: "POST",
    headers: {"content-type": "application/json", ...(token ? {authorization: `Bearer ${token}`} : {})},
    body: JSON.stringify({data}),
  });
  return {httpStatus: response.status, body: await response.json()};
}

async function makeClass(classId, ownerUid = teacherUid, studentCount = 0) {
  await db.doc(`classrooms/${classId}`).set({ownerId: ownerUid, name: classId, studentCount});
}

async function waitForJob(classId, statuses, timeoutMs = 60000) {
  const deadline = Date.now() + timeoutMs;
  while (Date.now() < deadline) {
    const snapshot = await db.doc(`class_deletion_jobs/${classId}`).get();
    if (snapshot.exists && statuses.includes(snapshot.get("status"))) return snapshot.data();
    await new Promise((resolve) => setTimeout(resolve, 150));
  }
  const last = await db.doc(`class_deletion_jobs/${classId}`).get();
  assert.fail(`Timed out waiting for ${classId}: ${JSON.stringify(last.data())}`);
}

async function seedRoster(classId, records) {
  for (let start = 0; start < records.length; start += 400) {
    const batch = db.batch();
    for (const record of records.slice(start, start + 400)) {
      batch.set(db.doc(`classrooms/${classId}/students/${record.id}`), record.data);
    }
    await batch.commit();
  }
}

test("rejects unauthenticated and student deletion requests", async () => {
  const classId = uniqueId("auth-check");
  await makeClass(classId);
  const unauthenticated = await callable(null, {classId});
  assert.equal(unauthenticated.body.error.status, "UNAUTHENTICATED");
  const student = await callable(studentToken, {classId});
  assert.equal(student.body.error.status, "PERMISSION_DENIED");
  assert.equal((await db.doc(`classrooms/${classId}`).get()).exists, true);
});

test("rejects non-owner and missing class requests", async () => {
  const classId = uniqueId("owner-check");
  await makeClass(classId);
  const nonOwner = await callable(otherTeacherToken, {classId});
  assert.equal(nonOwner.body.error.status, "PERMISSION_DENIED");
  const missing = await callable(teacherToken, {classId: "missing-class"});
  assert.equal(missing.body.error.status, "NOT_FOUND");
  assert.equal((await db.doc(`class_deletion_jobs/${classId}`).get()).exists, false);
});

test("trusted attendance writer rejects a class that is already locked", async () => {
  const classId = uniqueId("attendance-locked");
  await makeClass(classId);
  await db.doc(`classrooms/${classId}`).update({deleting: true});
  const session = {id: "locked-session", classId, className: "Class", mode: "quiz"};

  await assert.rejects(
    createAttendanceRecord(db, session, studentUid, 0, 1),
    (error) => error.code === "failed-precondition",
  );
  assert.equal((await db.doc(`attendance_records/${session.id}_${studentUid}`).get()).exists, false);
});

test("trusted attendance writer persists the classId from its server session", async () => {
  const classId = uniqueId("attendance-class-id");
  await makeClass(classId);
  await db.doc(`users/${studentUid}`).set({role: "student", name: "Student", studentId: "S-1"});
  await db.doc(`classrooms/${classId}/students/${studentUid}`).set({
    userId: studentUid, studentId: "S-1", name: "Student",
  });
  const session = {id: "class-id-session", classId, className: "Class", mode: "punchIn"};

  const result = await createAttendanceRecord(db, session, studentUid, 0, null);
  assert.deepEqual(result, {created: true});
  const record = await db.doc(`attendance_records/${session.id}_${studentUid}`).get();
  assert.equal(record.get("classId"), classId);
});

test("outside-area attempts are recorded separately and never overwrite accepted attendance", async () => {
  const classId = uniqueId("rejected-attempt");
  const sessionId = uniqueId("rejected-session");
  await makeClass(classId);
  await db.doc(`classrooms/${classId}/students/${studentUid}`).set({
    userId: studentUid, studentId: "S1", status: "allowed",
  });
  await db.doc(`attendance_sessions/${sessionId}`).set({
    classId, teacherId: teacherUid, latitude: 30, longitude: 31,
    radiusMeters: 50, mode: "punchIn", closed: false,
    expiresAt: Timestamp.fromMillis(Date.now() + 60_000),
  });
  const outside = {
    sessionId, latitude: 31, longitude: 31, accuracyMeters: 0,
  };
  const rejected = await callableFunction("submitPunchIn", studentToken, outside);
  assert.equal(rejected.body.error.status, "PERMISSION_DENIED");
  const attemptPath = `attendance_attempts/${sessionId}_${studentUid}`;
  assert.equal((await db.doc(attemptPath).get()).get("status"), "rejected");
  assert.equal((await db.doc(`attendance_records/${sessionId}_${studentUid}`).get()).exists, false);

  const accepted = await callableFunction("submitPunchIn", studentToken, {
    ...outside, latitude: 30, longitude: 31,
  });
  assert.equal(accepted.body.result.status, "present");
  const acceptedPath = `attendance_records/${sessionId}_${studentUid}`;
  const acceptedBefore = (await db.doc(acceptedPath).get()).data();
  const retriedRejected = await callableFunction("submitPunchIn", studentToken, outside);
  assert.equal(retriedRejected.body.error.status, "PERMISSION_DENIED");
  assert.deepEqual((await db.doc(acceptedPath).get()).data(), acceptedBefore);
});

test("legacy attendance callables reject writes after the deletion lock", async () => {
  const classId = uniqueId("legacy-locked");
  await makeClass(classId);
  await db.doc(`classrooms/${classId}`).update({deleting: true});
  await db.doc(`classrooms/${classId}/students/${studentUid}`).set({
    userId: studentUid, studentId: "S-1", name: "Student",
  });
  const punchSessionId = `${classId}-punch`;
  const quizSessionId = `${classId}-quiz-session`;
  const expiresAt = Timestamp.fromMillis(Date.now() + 60_000);
  const commonSession = {
    classId, className: classId, teacherId: teacherUid,
    latitude: 30, longitude: 31, radiusMeters: 100,
    closed: false, expiresAt,
  };
  await Promise.all([
    db.doc(`attendance_sessions/${punchSessionId}`).set({
      ...commonSession, mode: "punchIn",
    }),
    db.doc(`attendance_sessions/${quizSessionId}`).set({
      ...commonSession, mode: "quiz", quizId: `${classId}-quiz`,
    }),
    db.doc(`quizzes/${classId}-quiz`).set({
      classId, teacherId: teacherUid,
      questions: Array.from({length: 5}, () => ({correctIndex: 0})),
    }),
  ]);

  const [punch, quiz] = await Promise.all([
    callableFunction("submitPunchIn", studentToken, {
      sessionId: punchSessionId, classId: "client-supplied-wrong-class",
      latitude: 30, longitude: 31, accuracyMeters: 0,
    }),
    callableFunction("submitQuizAttendance", studentToken, {
      sessionId: quizSessionId, classId: "client-supplied-wrong-class",
      answers: [0, 0, 0, 0, 0],
      latitude: 30, longitude: 31, accuracyMeters: 0,
    }),
  ]);
  assert.equal(punch.body.error.status, "FAILED_PRECONDITION");
  assert.equal(quiz.body.error.status, "FAILED_PRECONDITION");
  assert.equal((await db.doc(`attendance_records/${punchSessionId}_${studentUid}`).get()).exists, false);
  assert.equal((await db.doc(`attendance_records/${quizSessionId}_${studentUid}`).get()).exists, false);
});

test("legacy attendance callables persist classId from their loaded sessions", async () => {
  const classId = uniqueId("legacy-class-id");
  await makeClass(classId);
  await db.doc(`classrooms/${classId}/students/${studentUid}`).set({
    userId: studentUid, studentId: "S-1", name: "Student",
  });
  const punchSessionId = `${classId}-punch`;
  const quizSessionId = `${classId}-quiz-session`;
  const expiresAt = Timestamp.fromMillis(Date.now() + 60_000);
  const common = {
    classId, className: "Class", teacherId: teacherUid,
    latitude: 30, longitude: 31, radiusMeters: 100,
    closed: false, expiresAt,
  };
  await Promise.all([
    db.doc(`attendance_sessions/${punchSessionId}`).set({...common, mode: "punchIn"}),
    db.doc(`attendance_sessions/${quizSessionId}`).set({
      ...common, mode: "quiz", quizId: `${classId}-quiz`,
    }),
    db.doc(`quizzes/${classId}-quiz`).set({
      classId, teacherId: teacherUid,
      questions: Array.from({length: 5}, () => ({correctIndex: 0})),
    }),
  ]);

  const [punch, quiz] = await Promise.all([
    callableFunction("submitPunchIn", studentToken, {
      sessionId: punchSessionId, classId: "client-supplied-wrong-class",
      latitude: 30, longitude: 31, accuracyMeters: 0,
    }),
    callableFunction("submitQuizAttendance", studentToken, {
      sessionId: quizSessionId, classId: "client-supplied-wrong-class",
      answers: [0, 0, 0, 0, 0],
      latitude: 30, longitude: 31, accuracyMeters: 0,
    }),
  ]);
  assert.equal(punch.body.result.status, "present");
  assert.equal(quiz.body.result.status, "present");
  assert.equal((await db.doc(`attendance_records/${punchSessionId}_${studentUid}`).get()).get("classId"), classId);
  assert.equal((await db.doc(`attendance_records/${quizSessionId}_${studentUid}`).get()).get("classId"), classId);
});

test("trusted attendance write and deletion lock serialize without a post-lock record", async () => {
  const classId = uniqueId("attendance-race");
  await makeClass(classId);
  const classRef = db.doc(`classrooms/${classId}`);
  const session = {id: "race-session", classId, className: "Class", mode: "punchIn"};
  const [writeResult] = await Promise.allSettled([
    createAttendanceRecord(db, session, studentUid, 0, null),
    db.runTransaction(async (transaction) => {
      const classSnapshot = await transaction.get(classRef);
      transaction.update(classRef, {deleting: true});
      assert.equal(classSnapshot.get("deleting"), undefined);
    }),
  ]);
  const classSnapshot = await classRef.get();
  const recordSnapshot = await db.doc(`attendance_records/${session.id}_${studentUid}`).get();
  assert.equal(classSnapshot.get("deleting"), true);
  if (recordSnapshot.exists) {
    assert.equal(writeResult.status, "fulfilled");
    const recordTime = recordSnapshot.createTime;
    const lockTime = classSnapshot.updateTime;
    assert.ok(recordTime.seconds < lockTime.seconds ||
      (recordTime.seconds === lockTime.seconds && recordTime.nanoseconds <= lockTime.nanoseconds));
  } else {
    assert.equal(writeResult.status, "rejected");
    assert.equal(writeResult.reason.code, "failed-precondition");
  }
});

test("owner request creates one job and deletes linked/unlinked children while preserving attendance", async () => {
  const classId = uniqueId("basic-delete");
  await makeClass(classId, teacherUid, 1);
  await seedRoster(classId, [
    {id: "linked", data: {studentId: "S1", userId: "student-linked", status: "allowed"}},
    {id: "allowed", data: {studentId: "S2", status: "allowed"}},
  ]);
  await db.doc("quizzes/delete-q").set({classId, teacherId: teacherUid});
  await db.doc("attendance_sessions/delete-s").set({classId, teacherId: teacherUid});
  await db.doc("attendance_attempts/delete-s_student-linked").set({
    classId, sessionId: "delete-s", userId: "student-linked", status: "rejected",
  });
  await db.doc("attendance_records/keep-record").set({sessionId: "delete-s", userId: "student-linked"});
  const result = await callable(teacherToken, {classId});
  assert.equal(result.body.result.jobId, classId);
  const job = await waitForJob(classId, ["completed", "needs-attention", "failed"]);
  assert.equal(job.status, "completed");
  assert.equal((await db.doc(`classrooms/${classId}`).get()).exists, false);
  assert.equal((await db.doc(`classrooms/${classId}/students/linked`).get()).exists, false);
  assert.equal((await db.doc(`classrooms/${classId}/students/allowed`).get()).exists, false);
  assert.equal((await db.doc("quizzes/delete-q").get()).exists, false);
  assert.equal((await db.doc("attendance_sessions/delete-s").get()).exists, false);
  assert.equal((await db.doc("attendance_attempts/delete-s_student-linked").get()).exists, false);
  assert.equal((await db.doc("attendance_records/keep-record").get()).exists, true);
});

test("concurrent owner requests reuse the same deletion job", async () => {
  const classId = uniqueId("concurrent-delete");
  await makeClass(classId);
  const requests = await Promise.all(Array.from({length: 5}, () => callable(teacherToken, {classId})));
  assert.ok(requests.every((item) => item.body.result?.jobId === classId));
  const job = await waitForJob(classId, ["completed", "needs-attention", "failed"]);
  assert.equal(job.status, "completed");
  const jobs = await db.collection("class_deletion_jobs").where("classId", "==", classId).get();
  assert.equal(jobs.size, 1);
});

test("duplicate worker execution is idempotent for linked roster counters", async () => {
  const classId = uniqueId("duplicate-worker");
  await db.doc(`classrooms/${classId}`).set({
    ownerId: teacherUid, studentCount: 1, deleting: true, deletionJobId: classId,
  });
  await db.doc(`classrooms/${classId}/students/linked`).set({
    studentId: "S1", userId: "linked-user", status: "allowed",
  });
  await db.doc(`class_deletion_jobs/${classId}`).set({
    classId, ownerUid: teacherUid, status: "running", phase: "roster",
    generation: 0, linkedRosterCount: 1, leaseId: null, leaseUntil: null,
  });
  const service = createClassDeletionService(db);
  const duplicateRuns = await Promise.allSettled([
    service.process(classId, 0), service.process(classId, 0),
  ]);
  assert.ok(duplicateRuns.some((result) => result.status === "fulfilled"));
  for (let attempt = 0; attempt < 10; attempt++) {
    const job = await db.doc(`class_deletion_jobs/${classId}`).get();
    if (job.get("status") === "completed") break;
    await service.process(classId, job.get("generation"));
  }
  assert.equal((await db.doc(`classrooms/${classId}`).get()).exists, false);
  assert.equal((await db.doc(`class_deletion_jobs/${classId}`).get()).get("status"), "completed");
});

test("retry resumes a failed persisted job without creating a second job", async () => {
  const classId = uniqueId("retry-failed-job");
  await db.doc(`classrooms/${classId}`).set({
    ownerId: teacherUid, studentCount: 1, deleting: true, deletionJobId: classId,
  });
  await db.doc(`classrooms/${classId}/students/linked`).set({
    studentId: "S1", userId: "linked-user", status: "allowed",
  });
  await db.doc(`class_deletion_jobs/${classId}`).set({
    classId, ownerUid: teacherUid, status: "failed", phase: "roster",
    generation: 8, linkedRosterCount: 1, leaseId: null, leaseUntil: null,
  });
  const retry = await callable(teacherToken, {classId});
  assert.equal(retry.body.result.status, "pending");
  const job = await waitForJob(classId, ["completed", "needs-attention", "failed"]);
  assert.equal(job.status, "completed");
  const jobs = await db.collection("class_deletion_jobs").where("classId", "==", classId).get();
  assert.equal(jobs.size, 1);
});

test("retries resume from persisted quiz, session, attempts, and finalize phases", async () => {
  for (const phase of ["quizzes", "sessions", "attempts", "finalize"]) {
    const classId = uniqueId(`retry-${phase}`);
    await db.doc(`classrooms/${classId}`).set({
      ownerId: teacherUid, studentCount: 0, deleting: true, deletionJobId: classId,
    });
    await db.doc(`class_deletion_jobs/${classId}`).set({
      classId, ownerUid: teacherUid, status: "failed", phase,
      generation: 17, linkedRosterCount: 0, leaseId: null, leaseUntil: null,
    });
    if (phase === "quizzes") {
      await db.doc(`quizzes/${classId}-quiz`).set({classId, teacherId: teacherUid});
      await db.doc(`attendance_sessions/${classId}-session`).set({classId, teacherId: teacherUid});
    } else if (phase === "sessions") {
      await db.doc(`attendance_sessions/${classId}-session`).set({classId, teacherId: teacherUid});
    } else if (phase === "attempts") {
      await db.doc(`attendance_attempts/${classId}-attempt`).set({classId, status: "rejected"});
    }
    const retry = await callable(teacherToken, {classId});
    assert.equal(retry.body.result.status, "pending");
    const job = await waitForJob(classId, ["completed", "needs-attention", "failed"]);
    assert.equal(job.status, "completed", `retry from ${phase} should complete`);
    assert.equal((await db.doc(`classrooms/${classId}`).get()).exists, false);
  }
});

test("count mismatch pauses safely and can be retried after trusted correction", async () => {
  const classId = uniqueId("mismatch-delete");
  await makeClass(classId, teacherUid, 3);
  await seedRoster(classId, [{id: "linked", data: {studentId: "S1", userId: "u1"}}]);
  await callable(teacherToken, {classId});
  const paused = await waitForJob(classId, ["needs-attention", "failed", "completed"]);
  assert.equal(paused.status, "needs-attention");
  assert.equal((await db.doc(`classrooms/${classId}`).get()).exists, true);
  assert.equal((await db.doc(`classrooms/${classId}/students/linked`).get()).exists, true);
  await db.doc(`classrooms/${classId}`).update({studentCount: 1});
  const retry = await callable(teacherToken, {classId});
  assert.equal(retry.body.result.jobId, classId);
  const completed = await waitForJob(classId, ["completed", "needs-attention", "failed"]);
  assert.equal(completed.status, "completed");
});

test("cleans more than 450 roster records in bounded pages", async () => {
  const classId = uniqueId("large-delete");
  const roster = Array.from({length: 451}, (_, i) => ({
    id: `allowed-${i}`, data: {studentId: `S${i}`, status: "allowed"},
  }));
  roster.push({id: "linked-large", data: {studentId: "SL", userId: "linked-user", status: "allowed"}});
  await makeClass(classId, teacherUid, 1);
  await seedRoster(classId, roster);
  await callable(teacherToken, {classId});
  const job = await waitForJob(classId, ["completed", "needs-attention", "failed"], 120000);
  assert.equal(job.status, "completed");
  assert.equal((await db.collection(`classrooms/${classId}/students`).get()).size, 0);
  assert.equal((await db.doc(`classrooms/${classId}`).get()).exists, false);
});
