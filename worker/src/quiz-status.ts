import { WorkerHttpError } from "./errors";
import { buildDocumentPath, FirestoreRestClient } from "./firestore-rest";

type Firestore = Pick<FirestoreRestClient, "getDocument">;

export async function getQuizStatus(
  input: { sessionId?: unknown },
  uid: string,
  firestore: Firestore,
): Promise<{
  status: "ready" | "already-opened" | "already-recorded";
  score?: number | null;
  scoreTotal?: number;
  needsGrading?: boolean;
}> {
  if (!uid) throw new WorkerHttpError("unauthenticated", "Sign in again to open this quiz.");
  if (typeof input.sessionId !== "string" || !input.sessionId.trim()) {
    throw new WorkerHttpError("invalid-argument", "A session is required.");
  }
  const sessionId = input.sessionId.trim();
  const record = await firestore.getDocument(
    buildDocumentPath("attendance_records", `${sessionId}_${uid}`),
  );
  if (record) {
    if (record.userId !== uid || record.sessionId !== sessionId) {
      throw new WorkerHttpError("permission-denied", "This quiz record does not belong to your account.");
    }
    return {
      status: "already-recorded",
      score: typeof record.score === "number" ? record.score : null,
      scoreTotal: typeof record.scoreTotal === "number" ? record.scoreTotal : undefined,
      needsGrading: record.needsGrading === true,
    };
  }
  const attempt = await firestore.getDocument(
    buildDocumentPath("quiz_attempts", `${sessionId}_${uid}`),
  );
  if (attempt && (attempt.userId !== uid || attempt.sessionId !== sessionId)) {
    throw new WorkerHttpError("permission-denied", "This quiz attempt does not belong to your account.");
  }
  return attempt ? { status: "already-opened" } : { status: "ready" };
}
