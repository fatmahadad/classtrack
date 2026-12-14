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

export async function submitQuizAttendance(
  input: SubmitQuizAttendanceInput,
  uid: string,
  firestore: AttendanceFirestore,
  now = new Date(),
): Promise<{ status: "present" | "already-recorded"; distanceMeters: number; score: number | null; scoreTotal: number; needsGrading: boolean }> {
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
  if (session.closed || !(expiresAt instanceof Date) || Number.isNaN(expiresAt.getTime()) ||
      expiresAt.getTime() <= now.getTime()) {
    throw new WorkerHttpError("deadline-exceeded", "This attendance session has expired.");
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
  if (!quiz || !Array.isArray(questions) || questions.length === 0 ||
      (typeof quiz.classId === "string" && quiz.classId !== session.classId)) {
    throw new WorkerHttpError("failed-precondition", "The quiz is unavailable.");
  }
  const assignmentQuiz = session.assignmentQuiz === true;
  if (assignmentQuiz && (quiz.format !== "assignment-five-mcq" ||
      !isFiveMultipleChoiceQuestions(questions))) {
    throw new WorkerHttpError(
      "failed-precondition",
      "This assignment quiz must contain exactly five multiple-choice questions.",
    );
  }
  const answers = validateAnswers(submittedAnswers, questions);
  if (assignmentQuiz && (answers.length !== 5 ||
      answers.some((answer) => typeof answer !== "number" ||
        !Number.isInteger(answer) || answer < 0 || answer > 3))) {
    throw new WorkerHttpError("invalid-argument", "Answer all five quiz questions before submitting.");
  }
  const score = autoGradeQuiz(questions, answers);
  const needsGrading = false;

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
      score: needsGrading ? null : score,
      scoreTotal: questions.length,
      needsGrading,
      answers,
    }, ["submittedAt"]);
  } catch (error) {
    if (error instanceof Error && "isCreateIfAbsentConflict" in error &&
        (error as { isCreateIfAbsentConflict?: unknown }).isCreateIfAbsentConflict === true) {
      return { status: "already-recorded", distanceMeters, score: null, scoreTotal: questions.length, needsGrading };
    }
    throw error;
  }
  return { status: "present", distanceMeters, score: needsGrading ? null : score, scoreTotal: questions.length, needsGrading };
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

function validateAnswers(value: unknown, questions: unknown[]): unknown[] {
  if (!Array.isArray(value) || value.length !== questions.length) {
    throw new WorkerHttpError("invalid-argument", "Answer every quiz question before submitting.");
  }
  return value.map((answer, index) => {
    const type = questionType(questions[index]);
    if (type === "multipleChoice") {
      const options = (questions[index] as Record<string, unknown>).options;
      if (!Number.isInteger(answer) || (answer as number) < 0 ||
          !Array.isArray(options) || (answer as number) >= options.length) {
        throw new WorkerHttpError("invalid-argument", "Choose a valid option for each question.");
      }
      return answer;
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
}

function isFiveMultipleChoiceQuestions(questions: unknown[]): boolean {
  return questions.length === 5 && questions.every((question) => {
    if (!question || typeof question !== "object") return false;
    const value = question as Record<string, unknown>;
    const options = value.options;
    return (value.type === undefined || value.type === "multipleChoice") &&
      typeof value.question === "string" && value.question.trim() !== "" &&
      Array.isArray(options) && options.length === 4 &&
      options.every((option) => typeof option === "string" && option.trim() !== "") &&
      Number.isInteger(value.correctIndex) &&
      (value.correctIndex as number) >= 0 && (value.correctIndex as number) < 4;
  });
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
