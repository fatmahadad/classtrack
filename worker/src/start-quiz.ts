import { WorkerHttpError } from "./errors";
import { buildDocumentPath, FirestoreRestClient, FirestoreRestError } from "./firestore-rest";

type StartQuizInput = {
  sessionId?: unknown;
  latitude?: unknown;
  longitude?: unknown;
  accuracyMeters?: unknown;
};

type Firestore = Pick<FirestoreRestClient, "getDocument" | "createDocumentIfClassOpen">;

export async function startQuiz(
  input: StartQuizInput,
  uid: string,
  firestore: Firestore,
  now = new Date(),
): Promise<{ status: "opened" | "already-opened" | "already-recorded" }> {
  if (!uid) throw new WorkerHttpError("unauthenticated", "Sign in again to open this quiz.");
  const sessionId = text(input.sessionId, "A session is required.");
  const latitude = Number(input.latitude);
  const longitude = Number(input.longitude);
  const accuracyMeters = Number(input.accuracyMeters);
  if (!Number.isFinite(latitude) || latitude < -90 || latitude > 90 ||
      !Number.isFinite(longitude) || longitude < -180 || longitude > 180 ||
      !Number.isFinite(accuracyMeters) || accuracyMeters < 0) {
    throw new WorkerHttpError("invalid-argument", "A valid location is required.");
  }

  const session = await firestore.getDocument(buildDocumentPath("attendance_sessions", sessionId));
  if (!session) throw new WorkerHttpError("not-found", "This attendance session could not be found.");
  if (session.closed || !(session.expiresAt instanceof Date) ||
      Number.isNaN(session.expiresAt.getTime()) || session.expiresAt.getTime() <= now.getTime()) {
    throw new WorkerHttpError("deadline-exceeded", "This attendance session has expired.");
  }
  if (session.mode !== "quiz" || typeof session.quizId !== "string" ||
      !session.quizId || typeof session.classId !== "string" || !session.classId ||
      typeof session.latitude !== "number" || !Number.isFinite(session.latitude) ||
      typeof session.longitude !== "number" || !Number.isFinite(session.longitude) ||
      typeof session.radiusMeters !== "number" || !Number.isFinite(session.radiusMeters)) {
    throw new WorkerHttpError("failed-precondition", "This quiz session is unavailable.");
  }

  const profile = await firestore.getDocument(buildDocumentPath("users", uid));
  const studentId = typeof profile?.studentId === "string" ? profile.studentId.trim() : "";
  let member: Record<string, unknown> | null = null;
  if (studentId) {
    const membership = await firestore.getDocument(
      buildDocumentPath("classrooms", session.classId, "students", studentId),
    );
    if (membership?.userId === uid && membership.studentId === studentId) member = membership;
  }
  if (!member) {
    const legacy = await firestore.getDocument(
      buildDocumentPath("classrooms", session.classId, "students", uid),
    );
    if (legacy?.userId === uid) member = legacy;
  }
  if (!member) throw new WorkerHttpError("permission-denied", "You are not enrolled in this class.");

  const quiz = await firestore.getDocument(buildDocumentPath("quizzes", session.quizId));
  if (!quiz || !Array.isArray(quiz.questions) || quiz.questions.length === 0 ||
      (typeof quiz.classId === "string" && quiz.classId !== session.classId)) {
    throw new WorkerHttpError("failed-precondition", "The quiz is unavailable.");
  }
  if (!isValidQuizQuestions(quiz.questions)) {
    throw new WorkerHttpError("failed-precondition", "The quiz questions are unavailable.");
  }
  const distance = distanceMeters(latitude, longitude, session.latitude, session.longitude);
  if (distance > session.radiusMeters + accuracyMeters) {
    throw new WorkerHttpError("permission-denied", "You are outside the attendance area.");
  }

  const recordPath = buildDocumentPath("attendance_records", `${sessionId}_${uid}`);
  if (await firestore.getDocument(recordPath)) return { status: "already-recorded" };
  const attemptPath = buildDocumentPath("quiz_attempts", `${sessionId}_${uid}`);
  try {
    await firestore.createDocumentIfClassOpen(session.classId, attemptPath, {
      sessionId,
      userId: uid,
      quizId: session.quizId,
      classId: session.classId,
      status: "opened",
    }, ["openedAt"]);
  } catch (error) {
    if (error instanceof FirestoreRestError && error.isCreateIfAbsentConflict) {
      return { status: "already-opened" };
    }
    throw error;
  }
  return { status: "opened" };
}

/**
 * A quiz is valid when it has at least one question and every question is
 * complete for its own type. The teacher chooses how many questions a quiz
 * has and which types they are; the assignment format only defaults to five
 * multiple-choice questions.
 */
function isValidQuizQuestions(questions: unknown[]): boolean {
  if (questions.length === 0) return false;
  return questions.every((question) => {
    if (!question || typeof question !== "object") return false;
    const value = question as Record<string, unknown>;
    const type = value.type === undefined ? "multipleChoice" : value.type;
    if (type === "multipleChoice") {
      const options = value.options;
      return Array.isArray(options) && options.length >= 2 &&
        options.every((option) => typeof option === "string" && option.trim() !== "") &&
        Number.isInteger(value.correctIndex) &&
        (value.correctIndex as number) >= 0 &&
        (value.correctIndex as number) < options.length;
    }
    if (type === "trueFalse") {
      return value.correctAnswer === true || value.correctAnswer === false ||
        value.correctAnswer === "true" || value.correctAnswer === "false";
    }
    if (type === "definition") {
      return typeof value.correctAnswer === "string" && value.correctAnswer.trim() !== "";
    }
    return false;
  });
}

function text(value: unknown, message: string): string {
  if (typeof value !== "string" || !value.trim()) {
    throw new WorkerHttpError("invalid-argument", message);
  }
  return value;
}

function distanceMeters(latitude1: number, longitude1: number, latitude2: number, longitude2: number): number {
  const toRadians = (value: number) => value * Math.PI / 180;
  const dLatitude = toRadians(latitude2 - latitude1);
  const dLongitude = toRadians(longitude2 - longitude1);
  const a = Math.sin(dLatitude / 2) ** 2 +
    Math.cos(toRadians(latitude1)) * Math.cos(toRadians(latitude2)) * Math.sin(dLongitude / 2) ** 2;
  return 6371000 * 2 * Math.atan2(Math.sqrt(a), Math.sqrt(1 - a));
}
