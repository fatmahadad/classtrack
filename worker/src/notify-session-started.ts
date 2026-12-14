import { Env } from "./config";
import { WorkerHttpError } from "./errors";
import { buildCollectionPath, buildDocumentPath, FirestoreRestClient } from "./firestore-rest";
import { getGoogleAccessToken } from "./google-auth";

const MESSAGING_SCOPE = "https://www.googleapis.com/auth/firebase.messaging";
type Firestore = Pick<FirestoreRestClient, "getDocument" | "listDocuments">;

export async function notifyStudentsWhenSessionStarts(
  input: { sessionId?: unknown },
  teacherUid: string,
  firestore: Firestore,
  env: Env,
  fetchImpl: typeof fetch = fetch,
): Promise<{ status: "sent"; recipients: number; sent: number; failed: number }> {
  if (!teacherUid) throw new WorkerHttpError("unauthenticated", "Sign in again to start this session.");
  if (typeof input.sessionId !== "string" || !input.sessionId.trim()) {
    throw new WorkerHttpError("invalid-argument", "A session is required.");
  }
  const sessionId = input.sessionId.trim();
  const sessionPath = buildDocumentPath("attendance_sessions", sessionId);
  const session = await firestore.getDocument(sessionPath);
  if (!session) throw new WorkerHttpError("not-found", "This session could not be found.");
  if (session.teacherId !== teacherUid || typeof session.classId !== "string" ||
      (session.mode !== "quiz" && session.mode !== "punchIn")) {
    throw new WorkerHttpError("permission-denied", "You cannot notify students about this session.");
  }

  const members = await firestore.listDocuments(
    buildCollectionPath("classrooms", session.classId, "students"),
  );
  const studentUids = [...new Set(members
    .map(({ data }) => data.userId)
    .filter((uid): uid is string => typeof uid === "string" && uid.length > 0 && uid !== teacherUid))];
  const profiles = await Promise.all(studentUids.map((uid) =>
    firestore.getDocument(buildDocumentPath("users", uid))));
  const tokens = [...new Set(profiles.flatMap((profile) =>
    profile?.notificationsEnabled === false
      ? []
      : Array.isArray(profile?.fcmTokens)
      ? profile.fcmTokens.filter((token): token is string => typeof token === "string" && token.length > 0)
      : []))];
  if (tokens.length === 0) return { status: "sent", recipients: studentUids.length, sent: 0, failed: 0 };

  const accessToken = await getGoogleAccessToken(env, fetchImpl, undefined, MESSAGING_SCOPE);
  const modeLabel = session.mode === "quiz" ? "Quiz" : "Attendance";
  const className = typeof session.className === "string" && session.className.trim()
    ? session.className.trim()
    : "your class";
  const title = `${modeLabel} session started`;
  const body = `Your teacher started a ${modeLabel.toLowerCase()} session in ${className}.`;
  let sent = 0;
  let failed = 0;
  for (let offset = 0; offset < tokens.length; offset += 50) {
    const chunk = tokens.slice(offset, offset + 50);
    const results = await Promise.all(chunk.map(async (token) => {
      try {
        const response = await fetchImpl(
          `https://fcm.googleapis.com/v1/projects/${encodeURIComponent(env.FIREBASE_PROJECT_ID)}/messages:send`,
          {
            method: "POST",
            headers: {
              authorization: `Bearer ${accessToken}`,
              "content-type": "application/json",
            },
            body: JSON.stringify({
              message: {
                token,
                notification: { title, body },
                data: {
                  sessionId,
                  classId: session.classId as string,
                  mode: session.mode as string,
                  className,
                },
                android: { priority: "HIGH" },
              },
            }),
          },
        );
        return response.ok;
      } catch {
        return false;
      }
    }));
    sent += results.filter(Boolean).length;
    failed += results.filter((ok) => !ok).length;
  }
  return { status: "sent", recipients: studentUids.length, sent, failed };
}
