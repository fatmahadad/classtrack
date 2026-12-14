import { describe, expect, it } from "vitest";
import { Env } from "../src/config";
import { notifyStudentsWhenSessionStarts } from "../src/notify-session-started";

const env = {
  FIREBASE_PROJECT_ID: "demo-classtrack",
  FIREBASE_CLIENT_EMAIL: "worker@example.test",
  FIREBASE_PRIVATE_KEY: "unused-without-tokens",
} satisfies Env;

describe("notifyStudentsWhenSessionStarts", () => {
  it("sends an FCM notification to each linked student's registered tokens", async () => {
    const keyPair = await crypto.subtle.generateKey(
      { name: "RSASSA-PKCS1-v1_5", modulusLength: 2048, publicExponent: new Uint8Array([1, 0, 1]), hash: "SHA-256" },
      true,
      ["sign", "verify"],
    ) as CryptoKeyPair;
    const exportedKey = await crypto.subtle.exportKey("pkcs8", keyPair.privateKey) as ArrayBuffer;
    const privateKey = new Uint8Array(exportedKey);
    let binary = "";
    for (const byte of privateKey) binary += String.fromCharCode(byte);
    const testEnv = {
      ...env,
      FIREBASE_PRIVATE_KEY: `-----BEGIN PRIVATE KEY-----\n${btoa(binary)}\n-----END PRIVATE KEY-----`,
    };
    const firestore = {
      getDocument: async (path: string) => {
        if (path === "attendance_sessions/session-1") {
          return { teacherId: "teacher-1", classId: "class-1", className: "Math", mode: "quiz" };
        }
        if (path === "users/student-1") return { fcmTokens: ["token-a", "token-b"] };
        return null;
      },
      listDocuments: async () => [{ id: "student-1", data: { userId: "student-1" } }],
    };
    const sentRequests: Array<Record<string, unknown>> = [];
    const fetchImpl: typeof fetch = async (input, init) => {
      if (String(input).startsWith("https://oauth2.googleapis.com/token")) {
        return Response.json({ access_token: "access-token", expires_in: 3600 });
      }
      sentRequests.push(JSON.parse(String(init?.body)) as Record<string, unknown>);
      return new Response(null, { status: 200 });
    };

    await expect(notifyStudentsWhenSessionStarts(
      { sessionId: "session-1" }, "teacher-1", firestore, testEnv, fetchImpl,
    )).resolves.toEqual({ status: "sent", recipients: 1, sent: 2, failed: 0 });
    expect(sentRequests).toHaveLength(2);
    expect((sentRequests[0].message as Record<string, unknown>).notification)
      .toEqual({ title: "Quiz session started", body: "Your teacher started a quiz session in Math." });
  });

  it("finds enrolled student accounts and returns successfully when they have no tokens", async () => {
    const firestore = {
      getDocument: async (path: string) => {
        if (path === "attendance_sessions/session-1") {
          return { teacherId: "teacher-1", classId: "class-1", mode: "punchIn" };
        }
        if (path === "users/student-1") return { fcmTokens: [] };
        return null;
      },
      listDocuments: async () => [
        { id: "student-record", data: { userId: "student-1" } },
        { id: "unlinked-record", data: { studentId: "not-signed-up" } },
      ],
    };

    await expect(notifyStudentsWhenSessionStarts(
      { sessionId: "session-1" }, "teacher-1", firestore, env,
    )).resolves.toEqual({ status: "sent", recipients: 1, sent: 0, failed: 0 });
  });

  it("does not send notifications to accounts that muted them", async () => {
    const firestore = {
      getDocument: async (path: string) => path === "attendance_sessions/session-1"
        ? { teacherId: "teacher-1", classId: "class-1", mode: "quiz" }
        : { notificationsEnabled: false, fcmTokens: ["muted-token"] },
      listDocuments: async () => [{ id: "student-1", data: { userId: "student-1" } }],
    };

    await expect(notifyStudentsWhenSessionStarts(
      { sessionId: "session-1" }, "teacher-1", firestore, env,
    )).resolves.toEqual({ status: "sent", recipients: 1, sent: 0, failed: 0 });
  });

  it("rejects a session not owned by the authenticated teacher", async () => {
    const firestore = {
      getDocument: async () => ({ teacherId: "someone-else", classId: "class-1", mode: "quiz" }),
      listDocuments: async () => [],
    };

    await expect(notifyStudentsWhenSessionStarts(
      { sessionId: "session-1" }, "teacher-1", firestore, env,
    )).rejects.toMatchObject({ code: "permission-denied" });
  });
});
