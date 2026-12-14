const { onCall, HttpsError } = require("firebase-functions/v2/https");
const { initializeApp } = require("firebase-admin/app");
const {getFirestore} = require("firebase-admin/firestore");
const {getFunctions} = require("firebase-admin/functions");
const {onTaskDispatched} = require("firebase-functions/v2/tasks");
const {onDocumentWritten} = require("firebase-functions/v2/firestore");
const crypto = require("node:crypto");
const {createClassDeletionService} = require("./class-deletion");
const {createAttendanceRecord, createRejectedAttendanceAttempt} = require("./attendance-write");

initializeApp();
const db = getFirestore();
const classDeletion = createClassDeletionService(db);

exports.getServerTime = onCall(() => ({
  serverTimeMillis: Date.now(),
}));

exports.requestClassDeletion = onCall(async (request) => {
  const uid = requireAuth(request);
  const keys = Object.keys(request.data || {});
  if (keys.length !== 1 || keys[0] !== "classId") {
    throw new HttpsError("invalid-argument", "Only classId may be provided.");
  }
  try {
    return await classDeletion.request(uid, request.data.classId);
  } catch (error) {
    if (error instanceof HttpsError) throw error;
    const code = ["invalid-argument", "permission-denied", "not-found", "failed-precondition"].includes(error.code)
      ? error.code : "internal";
    throw new HttpsError(code, error.message || "Could not request class deletion.");
  }
});

exports.enqueueClassDeletionPage = onDocumentWritten(
  "class_deletion_jobs/{jobId}", async (event) => {
    const job = event.data?.after?.data();
    if (!job || job.status !== "pending") return;
    const taskId = crypto.createHash("sha256")
      .update(`${event.params.jobId}:${job.generation}`).digest("hex").slice(0, 48);
    try {
      await getFunctions().taskQueue("processClassDeletion").enqueue(
        {jobId: event.params.jobId, generation: job.generation}, {id: taskId},
      );
    } catch (error) {
      const duplicate = String(error.code || error.message);
      if (!/ALREADY_EXISTS|already.exists|task-already-exists/i.test(duplicate)) throw error;
    }
  },
);

exports.processClassDeletion = onTaskDispatched({
  retryConfig: {maxAttempts: 5, minBackoffSeconds: 10, maxBackoffSeconds: 120},
  rateLimits: {maxConcurrentDispatches: 5},
  timeoutSeconds: 300,
}, async (request) => {
  const {jobId, generation} = request.data || {};
  if (typeof jobId !== "string" || !Number.isInteger(generation)) {
    throw new Error("Invalid class deletion task payload.");
  }
  await classDeletion.process(jobId, generation);
});

exports.submitPunchIn = onCall(async (request) => {
  const uid = requireAuth(request);
  const input = requireLocationInput(request.data);
  const session = await loadActiveSession(request.data?.sessionId);
  if (session.mode === "quiz") {
    throw new HttpsError("failed-precondition", "Use the quiz submission flow for this session.");
  }
  const membership = await requireEnrollment(session.classId, uid);

  const distanceMeters = distance(
    input.latitude,
    input.longitude,
    session.latitude,
    session.longitude,
  );
  if (distanceMeters > session.radiusMeters + input.accuracyMeters) {
    await createRejectedAttendanceAttempt(db, session, uid, input, distanceMeters, membership);
    throw new HttpsError("permission-denied", "You are outside the attendance area.");
  }

  const record = await createRecord(session, uid, distanceMeters, null);
  return {status: record.created ? "present" : "already-recorded", distanceMeters};
});

exports.submitQuizAttendance = onCall(async (request) => {
  const uid = requireAuth(request);
  const input = requireLocationInput(request.data);
  const answers = request.data?.answers;
  if (!Array.isArray(answers) || answers.length !== 5 ||
      answers.some((answer) => !Number.isInteger(answer) || answer < 0 || answer > 3)) {
    throw new HttpsError("invalid-argument", "Five valid quiz answers are required.");
  }

  const session = await loadActiveSession(request.data?.sessionId);
  if (session.mode !== "quiz" || !session.quizId) {
    throw new HttpsError("failed-precondition", "This session is not a quiz.");
  }
  const membership = await requireEnrollment(session.classId, uid);
  const quizSnapshot = await db.collection("quizzes").doc(session.quizId).get();
  const questions = quizSnapshot.data()?.questions;
  const quizData = quizSnapshot.data();
  if (!quizSnapshot.exists || !Array.isArray(questions) || questions.length !== 5) {
    throw new HttpsError("failed-precondition", "The quiz is unavailable.");
  }
  if (session.assignmentQuiz === true &&
      (quizData.format !== "assignment-five-mcq" || questions.some((question) =>
        !question || typeof question.question !== "string" || !question.question.trim() ||
        (question.type !== undefined && question.type !== "multipleChoice") ||
        !Array.isArray(question.options) || question.options.length !== 4 ||
        question.options.some((option) => typeof option !== "string" || !option.trim()) ||
        !Number.isInteger(question.correctIndex) || question.correctIndex < 0 || question.correctIndex > 3))) {
    throw new HttpsError("failed-precondition", "This assignment quiz must contain exactly five multiple-choice questions.");
  }

  const score = questions.reduce((total, question, index) =>
    total + (question.correctIndex === answers[index] ? 1 : 0), 0);
  const distanceMeters = distance(
    input.latitude,
    input.longitude,
    session.latitude,
    session.longitude,
  );
  if (distanceMeters > session.radiusMeters + input.accuracyMeters) {
    await createRejectedAttendanceAttempt(db, session, uid, input, distanceMeters, membership);
    throw new HttpsError("permission-denied", "You are outside the attendance area.");
  }

  const record = await createRecord(session, uid, distanceMeters, score);
  return {
    status: record.created ? "present" : "already-recorded",
    distanceMeters,
    score,
  };
});

function requireAuth(request) {
  if (!request.auth) {
    throw new HttpsError("unauthenticated", "Sign in again to submit attendance.");
  }
  return request.auth.uid;
}

function requireLocationInput(data) {
  const latitude = Number(data?.latitude);
  const longitude = Number(data?.longitude);
  const accuracyMeters = Number(data?.accuracyMeters);
  if (!Number.isFinite(latitude) || latitude < -90 || latitude > 90 ||
      !Number.isFinite(longitude) || longitude < -180 || longitude > 180 ||
      !Number.isFinite(accuracyMeters) || accuracyMeters < 0) {
    throw new HttpsError("invalid-argument", "A valid location is required.");
  }
  return {latitude, longitude, accuracyMeters};
}

async function loadActiveSession(sessionId) {
  if (typeof sessionId !== "string" || sessionId.trim() === "") {
    throw new HttpsError("invalid-argument", "A session is required.");
  }
  const snapshot = await db.collection("attendance_sessions").doc(sessionId).get();
  if (!snapshot.exists) {
    throw new HttpsError("not-found", "This attendance session could not be found.");
  }
  const session = snapshot.data();
  const expiresAt = session.expiresAt?.toDate?.();
  if (session.closed || !(expiresAt instanceof Date) || expiresAt.getTime() <= Date.now()) {
    throw new HttpsError("deadline-exceeded", "This attendance session has expired.");
  }
  return {...session, id: snapshot.id};
}

async function requireEnrollment(classId, uid) {
  const member = await db.collection("classrooms").doc(classId)
    .collection("students").doc(uid).get();
  if (!member.exists) {
    throw new HttpsError("permission-denied", "You are not enrolled in this class.");
  }
  return member.data() || {};
}

async function createRecord(session, uid, distanceMeters, score) {
  try {
    return await createAttendanceRecord(db, session, uid, distanceMeters, score);
  } catch (error) {
    if (error.code === "failed-precondition") {
      throw new HttpsError("failed-precondition", "Class deletion is in progress.");
    }
    throw error;
  }
}

function distance(latitude1, longitude1, latitude2, longitude2) {
  const earthRadius = 6371000;
  const toRadians = (value) => value * Math.PI / 180;
  const dLatitude = toRadians(latitude2 - latitude1);
  const dLongitude = toRadians(longitude2 - longitude1);
  const a = Math.sin(dLatitude / 2) ** 2 +
    Math.cos(toRadians(latitude1)) * Math.cos(toRadians(latitude2)) *
    Math.sin(dLongitude / 2) ** 2;
  return earthRadius * 2 * Math.atan2(Math.sqrt(a), Math.sqrt(1 - a));
}
