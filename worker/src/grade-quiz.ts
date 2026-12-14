import { WorkerHttpError } from "./errors";
import { buildDocumentPath, FirestoreRestClient } from "./firestore-rest";
import { autoGradeQuiz } from "./quiz-grading";

type Firestore = Pick<FirestoreRestClient, "getDocument" | "updateDocumentIfClassOpen">;

export async function gradeQuiz(
  input: { sessionId?: unknown; studentUid?: unknown; score?: unknown },
  teacherUid: string,
  firestore: Firestore,
): Promise<{ status: "graded"; score: number; scoreTotal: number }> {
  if (!teacherUid) throw new WorkerHttpError("unauthenticated", "Sign in again to grade this quiz.");
  const sessionId = requiredText(input.sessionId, "A session is required.");
  const studentUid = requiredText(input.studentUid, "A student is required.");
  const teacher = await firestore.getDocument(buildDocumentPath("users", teacherUid));
  if (teacher?.role !== "teacher") throw new WorkerHttpError("permission-denied", "Only the class teacher can grade this quiz.");
  const session = await firestore.getDocument(buildDocumentPath("attendance_sessions", sessionId));
  if (!session || session.mode !== "quiz" || session.teacherId !== teacherUid ||
      typeof session.quizId !== "string" || typeof session.classId !== "string" ||
      !session.classId) {
    throw new WorkerHttpError("permission-denied", "You cannot grade this quiz session.");
  }
  const quiz = await firestore.getDocument(buildDocumentPath("quizzes", session.quizId));
  const questions = quiz?.questions;
  if (!Array.isArray(questions) || questions.length === 0) {
    throw new WorkerHttpError("failed-precondition", "The quiz questions are unavailable.");
  }
  const recordPath = buildDocumentPath("attendance_records", `${sessionId}_${studentUid}`);
  const record = await firestore.getDocument(recordPath);
  if (!record || record.sessionId !== sessionId || record.userId !== studentUid ||
      record.needsGrading !== true) {
    throw new WorkerHttpError("failed-precondition", "This quiz submission is not awaiting a grade.");
  }
  if (input.score !== undefined && (!Number.isInteger(input.score) ||
      (input.score as number) < 0 || (input.score as number) > questions.length)) {
    throw new WorkerHttpError("invalid-argument", "Enter a score between 0 and the number of questions.");
  }
  let score: number;
  if (input.score === undefined) {
    if (!Array.isArray(record.answers) || record.answers.length !== questions.length) {
      throw new WorkerHttpError("failed-precondition", "The saved quiz answers are unavailable.");
    }
    score = autoGradeQuiz(questions, record.answers);
  } else {
    score = input.score as number;
  }
  await firestore.updateDocumentIfClassOpen(session.classId, recordPath, {
    score,
    scoreTotal: questions.length,
    needsGrading: false,
    graded: true,
    gradedAt: new Date(),
  });
  return { status: "graded", score, scoreTotal: questions.length };
}

function requiredText(value: unknown, message: string): string {
  if (typeof value !== "string" || !value.trim()) {
    throw new WorkerHttpError("invalid-argument", message);
  }
  return value;
}
