import { WorkerHttpError } from "./errors";
import { buildDocumentPath, FirestoreRestClient } from "./firestore-rest";
import { autoGradeQuiz } from "./quiz-grading";

export type SubmitQuizAttendanceInput = {
  sessionId?: unknown;
  answers?: unknown;
  latitude?: unknown;
  longitude?: unknown;
  accuracyMeters?: unknown;
};

type Location = { latitude: number; longitude: number; accuracyMeters: number };
type AttendanceFirestore = Pick<FirestoreRestClient, "getDocument" | "createDocumentIfClassOpen">
  & Partial<Pick<FirestoreRestClient, "createRejectedAttemptIfClassOpen">>;

/**
 * How long after the deadline a submission is still accepted.
 *
 * The student's countdown reaches zero as the session closes, so the request
 * that carries the answers always races the deadline. A submission that
 * arrives inside this window is accepted only when the quiz was opened before
 * the session expired (see the quiz_attempts check below), so it cannot be
 * used to start a quiz late.
 */
export const LATE_SUBMISSION_GRACE_MS = 60_000;

export async function submitQuizAttendance(
  input: SubmitQuizAttendanceInput,
  uid: string,
  firestore: AttendanceFirestore,
  now = new Date(),
): Promise<{
  status: "present" | "already-recorded";
  distanceMeters: number;
  score: number | null;
  scoreTotal: number;
  autoScore: number;
  autoTotal: number;
  writtenTotal: number;
  writtenScore: number | null;
  needsGrading: boolean;
  answeredCount: number;
  expired: boolean;
}> {
  if (!uid) throw new WorkerHttpError("unauthenticated", "Sign in again to submit your attendance.");
  const sessionId = validateSessionId(input.sessionId);
  const location = validateLocation(input);
  const submittedAnswers = input.answers;
  const sessionPath = buildDocumentPath("attendance_sessions", sessionId);
  const session = await firestore.getDocument(sessionPath);
  if (!session) {
    throw new WorkerHttpError("not-found", "This attendance session could not be found.");
  }
  const expiresAt = session.expiresAt;
  const readableExpiry = expiresAt instanceof Date && !Number.isNaN(expiresAt.getTime());
  const deadlinePassed = session.closed || !readableExpiry || (expiresAt as Date).getTime() <= now.getTime();
  let lateSubmission = false;
  if (deadlinePassed) {
    const withinGrace = !session.closed && readableExpiry &&
      now.getTime() <= (expiresAt as Date).getTime() + LATE_SUBMISSION_GRACE_MS;
    if (!withinGrace) {
      throw new WorkerHttpError("deadline-exceeded", "This attendance session has expired.");
    }
    const attempt = await firestore.getDocument(
      buildDocumentPath("quiz_attempts", `${sessionId}_${uid}`),
    );
    const openedAt = attempt?.openedAt;
    const openedInTime = !!attempt && attempt.userId === uid &&
      attempt.sessionId === sessionId && openedAt instanceof Date &&
      !Number.isNaN(openedAt.getTime()) &&
      openedAt.getTime() < (expiresAt as Date).getTime();
    if (!openedInTime) {
      throw new WorkerHttpError("deadline-exceeded", "This attendance session has expired.");
    }
    lateSubmission = true;
  }
  if (session.mode !== "quiz" || typeof session.quizId !== "string" || !session.quizId) {
    throw new WorkerHttpError("failed-precondition", "This session is not a quiz.");
  }
  if (typeof session.classId !== "string" || !session.classId ||
      typeof session.latitude !== "number" || !Number.isFinite(session.latitude) ||
      typeof session.longitude !== "number" || !Number.isFinite(session.longitude) ||
      typeof session.radiusMeters !== "number" || !Number.isFinite(session.radiusMeters)) {
    throw new WorkerHttpError("internal", "Firestore returned malformed session data.");
  }

  const profile = await firestore.getDocument(buildDocumentPath("users", uid));
  const studentId = typeof profile?.studentId === "string" ? profile.studentId.trim() : "";
  let member: Record<string, unknown> | null = null;
  if (studentId) {
    const byStudentId = await firestore.getDocument(
      buildDocumentPath("classrooms", session.classId, "students", studentId),
    );
    if (byStudentId?.userId === uid && byStudentId.studentId === studentId) member = byStudentId;
  }
  if (!member) {
    const legacy = await firestore.getDocument(
      buildDocumentPath("classrooms", session.classId, "students", uid),
    );
    if (legacy?.userId === uid) member = legacy;
  }
  if (!member) throw new WorkerHttpError("permission-denied", "You are not enrolled in this class.");

  const quiz = await firestore.getDocument(buildDocumentPath("quizzes", session.quizId));
  const questions = quiz?.questions;
  if (!quiz || !Array.isArray(questions) || questions.length === 0) {
    throw new WorkerHttpError("failed-precondition", "The quiz is unavailable.");
  }
  if (typeof quiz.classId === "string" && quiz.classId !== session.classId) {
    throw new WorkerHttpError("failed-precondition", "The quiz is unavailable.");
  }
  if (!isValidQuizQuestions(questions)) {
    throw new WorkerHttpError("failed-precondition", "The quiz questions are unavailable.");
  }
  const answers = validateAnswers(submittedAnswers, questions, lateSubmission);
  const answeredCount = answers.filter((answer) => answer !== null).length;
  // Multiple choice and true/false are graded here and count immediately.
  // A written answer cannot be auto-graded, so it is stored with a null mark
  // and the submission waits for the teacher; it never counts as wrong.
  const autoTotal = questions.filter((question) => questionType(question) !== "definition").length;
  const writtenTotal = questions.length - autoTotal;
  const autoScore = autoScoreOf(questions, answers);
  const needsGrading = writtenTotal > 0;
  const score = autoScore;

  const distanceMeters = distance(location.latitude, location.longitude,
    session.latitude, session.longitude);
  if (distanceMeters > session.radiusMeters + location.accuracyMeters) {
    const rejectedPath = buildDocumentPath(
      "attendance_attempts",
      `${sessionId}_${uid}`,
    );
    const saveRejectedAttempt = firestore.createRejectedAttemptIfClassOpen;
    if (!saveRejectedAttempt) {
      throw new WorkerHttpError("internal", "Rejected attendance storage is unavailable.");
    }
    try {
      await saveRejectedAttempt.call(
        firestore,
        session.classId,
        rejectedPath,
        {
          sessionId,
          classId: session.classId,
          userId: uid,
          name: member.name || profile?.name || "Student",
          studentId: member.studentId || studentId || "",
          status: "rejected",
          reason: "outside-attendance-area",
          latitude: location.latitude,
          longitude: location.longitude,
          distanceMeters,
          mode: "quiz",
        },
        ["attemptedAt"],
      );
    } catch (error) {
      if (!(error instanceof Error && "isCreateIfAbsentConflict" in error &&
          (error as { isCreateIfAbsentConflict?: unknown }).isCreateIfAbsentConflict === true)) {
        throw error;
      }
    }
    throw new WorkerHttpError("permission-denied", "You are outside the attendance area.");
  }

  const recordPath = buildDocumentPath("attendance_records", `${sessionId}_${uid}`);
  try {
    await firestore.createDocumentIfClassOpen(session.classId, recordPath, {
      sessionId,
      classId: session.classId,
      userId: uid,
      name: member.name || profile?.name || "Student",
      studentId: member.studentId || studentId || "",
      className: session.className || "Class",
      mode: session.mode,
      status: "present",
      distanceMeters,
      score,
      scoreTotal: questions.length,
      autoScore,
      autoTotal,
      writtenTotal,
      writtenScore: null,
      needsGrading,
      answers,
      answeredCount,
      expired: lateSubmission,
    }, ["submittedAt"]);
  } catch (error) {
    if (error instanceof Error && "isCreateIfAbsentConflict" in error &&
        (error as { isCreateIfAbsentConflict?: unknown }).isCreateIfAbsentConflict === true) {
      return {
        status: "already-recorded", distanceMeters, score: null,
        scoreTotal: questions.length, autoScore, autoTotal, writtenTotal,
        writtenScore: null, needsGrading, answeredCount, expired: lateSubmission,
      };
    }
    throw error;
  }
  return {
    status: "present", distanceMeters, score,
    scoreTotal: questions.length, autoScore, autoTotal, writtenTotal,
    writtenScore: null, needsGrading, answeredCount, expired: lateSubmission,
  };
}


function validateSessionId(value: unknown): string {
  if (typeof value !== "string" || !value.trim()) {
    throw new WorkerHttpError("invalid-argument", "A session is required.");
  }
  return value;
}

function validateLocation(input: SubmitQuizAttendanceInput): Location {
  const latitude = Number(input.latitude);
  const longitude = Number(input.longitude);
  const accuracyMeters = Number(input.accuracyMeters);
  if (!Number.isFinite(latitude) || latitude < -90 || latitude > 90 ||
      !Number.isFinite(longitude) || longitude < -180 || longitude > 180 ||
      !Number.isFinite(accuracyMeters) || accuracyMeters < 0) {
    throw new WorkerHttpError("invalid-argument", "A valid location is required.");
  }
  return { latitude, longitude, accuracyMeters };
}

/**
 * Validates the submitted answers against the quiz.
 *
 * A submission that arrives before the deadline must answer every question.
 * A late submission (the countdown ran out) may leave questions unanswered -
 * those are stored as null and score nothing - but it must carry at least one
 * answer, otherwise there is nothing to record.
 */
function validateAnswers(
  value: unknown,
  questions: unknown[],
  allowPartial: boolean,
): (number | boolean | string | null)[] {
  if (!Array.isArray(value) || value.length !== questions.length) {
    throw new WorkerHttpError("invalid-argument", "Answer every quiz question before submitting.");
  }
  const answers = value.map((answer, index) => {
    if (answer === null || answer === undefined) {
      if (!allowPartial) {
        throw new WorkerHttpError("invalid-argument", "Answer every quiz question before submitting.");
      }
      return null;
    }
    const type = questionType(questions[index]);
    if (type === "multipleChoice") {
      const options = (questions[index] as Record<string, unknown>).options;
      if (!Number.isInteger(answer) || (answer as number) < 0 ||
          !Array.isArray(options) || (answer as number) >= options.length) {
        throw new WorkerHttpError("invalid-argument", "Choose a valid option for each question.");
      }
      return answer as number;
    }
    if (type === "trueFalse") {
      if (typeof answer !== "boolean") {
        throw new WorkerHttpError("invalid-argument", "Answer each true-or-false question.");
      }
      return answer;
    }
    if (typeof answer !== "string" || !answer.trim()) {
      throw new WorkerHttpError("invalid-argument", "Enter an answer for each definition question.");
    }
    return answer.trim();
  });
  if (allowPartial && answers.every((answer) => answer === null)) {
    throw new WorkerHttpError("invalid-argument", "No answers were submitted before the time ran out.");
  }
  return answers;
}

/**
 * A quiz is valid when it has at least one question and every question is
 * complete for its own type. Question count and mix are the teacher's choice;
 * the assignment format only defaults to five multiple-choice questions.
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

/** Points from the questions that can be graded without a teacher. */
function autoScoreOf(questions: unknown[], answers: (number | boolean | string | null)[]): number {
  return questions.reduce<number>((score, question, index) => {
    if (questionType(question) === "definition") return score;
    return score + autoGradeQuiz([question], [answers[index]]);
  }, 0);
}

function questionType(value: unknown): "multipleChoice" | "trueFalse" | "definition" {
  if (value === null || typeof value !== "object") {
    throw new WorkerHttpError("failed-precondition", "A quiz question is invalid.");
  }
  const type = (value as Record<string, unknown>).type;
  if (type === undefined || type === "multipleChoice") return "multipleChoice";
  if (type === "trueFalse" || type === "definition") return type;
  throw new WorkerHttpError("failed-precondition", "A quiz question type is invalid.");
}

function distance(latitude1: number, longitude1: number, latitude2: number, longitude2: number): number {
  const earthRadius = 6371000;
  const toRadians = (value: number) => value * Math.PI / 180;
  const dLatitude = toRadians(latitude2 - latitude1);
  const dLongitude = toRadians(longitude2 - longitude1);
  const a = Math.sin(dLatitude / 2) ** 2 +
    Math.cos(toRadians(latitude1)) * Math.cos(toRadians(latitude2)) *
    Math.sin(dLongitude / 2) ** 2;
  return earthRadius * 2 * Math.atan2(Math.sqrt(a), Math.sqrt(1 - a));
}
