import { WorkerHttpError } from "./errors";
import { buildDocumentPath, FirestoreRestClient } from "./firestore-rest";

type Firestore = Pick<FirestoreRestClient, "getDocument" | "updateDocumentIfClassOpen">;

export async function gradeQuiz(
  input: { sessionId?: unknown; studentUid?: unknown; score?: unknown },
  teacherUid: string,
  firestore: Firestore,
): Promise<{
  status: "graded";
  score: number;
  scoreTotal: number;
  autoScore: number;
  writtenScore: number;
}> {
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
  const writtenTotal = questions.filter((question) =>
    !!question && typeof question === "object" &&
    (question as Record<string, unknown>).type === "definition").length;
  if (writtenTotal === 0) {
    throw new WorkerHttpError("failed-precondition", "This quiz has no written answers to mark.");
  }
  // The mark is for the written part only; the auto-graded part already counts.
  if (input.score === undefined || !Number.isInteger(input.score) ||
      (input.score as number) < 0 || (input.score as number) > writtenTotal) {
    throw new WorkerHttpError("invalid-argument", "Enter a mark between 0 and the number of written questions.");
  }
  const writtenScore = input.score as number;
  const autoScore = typeof record.autoScore === "number" ? record.autoScore : 0;
  const score = autoScore + writtenScore;
  await firestore.updateDocumentIfClassOpen(session.classId, recordPath, {
    score,
    scoreTotal: questions.length,
    writtenScore,
    needsGrading: false,
    graded: true,
    gradedAt: new Date(),
  });
  return { status: "graded", score, scoreTotal: questions.length, autoScore, writtenScore };
}

function requiredText(value: unknown, message: string): string {
  if (typeof value !== "string" || !value.trim()) {
    throw new WorkerHttpError("invalid-argument", message);
  }
  return value;
}
