import { Env } from "./config";
import { FirestoreRestClient } from "./firestore-rest";
import { submitPunchIn } from "./submit-punch-in";
import { submitQuizAttendance } from "./submit-quiz-attendance";
import { startQuiz } from "./start-quiz";
import { gradeQuiz } from "./grade-quiz";
import { getQuizStatus } from "./quiz-status";
import { deleteAttendanceRecord } from "./delete-attendance-record";
import { notifyStudentsWhenSessionStarts } from "./notify-session-started";
import { deleteClass } from "./delete-class";
import { isWorkerHttpError, WorkerHttpError } from "./errors";

export { Env };

type ApiRoute = "/api/getServerTime" | "/api/submitPunchIn" | "/api/submitQuizAttendance" | "/api/startQuiz" | "/api/gradeQuiz" | "/api/quizStatus" | "/api/deleteAttendanceRecord" | "/api/deleteClass" | "/api/notifySessionStarted";
type FirebaseClaims = {
  userId: string;
  aud: string;
  iss: string;
  exp: number;
  iat: number;
};

const FIREBASE_JWKS_URL =
  "https://www.googleapis.com/service_accounts/v1/jwk/securetoken@system.gserviceaccount.com";
let jwksCache: { expiresAt: number; keys: JsonWebKey[] } | undefined;

const routes = new Set<ApiRoute>([
  "/api/getServerTime",
  "/api/submitPunchIn",
  "/api/submitQuizAttendance",
  "/api/startQuiz",
  "/api/gradeQuiz",
  "/api/quizStatus",
  "/api/deleteAttendanceRecord",
  "/api/deleteClass",
  "/api/notifySessionStarted",
]);

export type WorkerDependencies = {
  verifyFirebaseIdToken?: typeof verifyFirebaseIdToken;
  firestore?: Pick<FirestoreRestClient, "getDocument" | "createDocumentIfClassOpen"> &
    Partial<Pick<FirestoreRestClient, "listDocuments" | "updateDocumentIfClassOpen" |
      "deleteDocumentIfClassOpen" | "updateDocument" | "getDocumentSnapshot" |
      "createDocumentIfAbsent" | "completeDeletionRequestIfRecordAbsent" |
      "updateDocumentIfVersion" | "deleteDocument">>;
};

export default {
  async fetch(request: Request, env: Env): Promise<Response> {
    return fetchWithDependencies(request, env);
  },
} satisfies ExportedHandler<Env>;

export async function fetchWithDependencies(
  request: Request,
  env: Env,
  dependencies: WorkerDependencies = {},
): Promise<Response> {
    const url = new URL(request.url);
    const route = url.pathname as ApiRoute;

    if (request.method === "OPTIONS") {
      return new Response(null, { status: 204, headers: corsHeaders() });
    }

    if (!routes.has(route)) {
      return json({ error: "not-found", message: "Route not found." }, 404);
    }

    if (route === "/api/getServerTime" && request.method === "GET") {
      const now = new Date();
      return json({
        serverTimeMillis: now.getTime(),
        serverTimeIso: now.toISOString(),
      }, 200);
    }

    if (request.method !== "POST") {
      return json({ error: "method-not-allowed", message: "Use POST." }, 405);
    }

    let claims: FirebaseClaims;
    try {
      claims = await (dependencies.verifyFirebaseIdToken ?? verifyFirebaseIdToken)(
        request,
        env,
      );
    } catch (error) {
      return json(
        {
          error: "unauthenticated",
          message: error instanceof Error ? error.message : "Authentication failed.",
        },
        401,
      );
    }

    if (route === "/api/submitPunchIn") {
      try {
        const input = await parseRequestBody(request);
        const result = await submitPunchIn(
          input,
          claims.userId,
          dependencies.firestore ?? new FirestoreRestClient(env),
        );
        return json(result, result.status === "already-recorded" ? 409 : 200);
      } catch (error) {
        return workerErrorResponse(error);
      }
    }

    if (route === "/api/notifySessionStarted") {
      try {
        const input = await parseRequestBody(request);
        const firestore = dependencies.firestore ?? new FirestoreRestClient(env);
        if (!firestore.listDocuments) {
          throw new WorkerHttpError("internal", "Session notifications are unavailable.");
        }
        const result = await notifyStudentsWhenSessionStarts(
          input,
          claims.userId,
          firestore as Pick<FirestoreRestClient, "getDocument" | "listDocuments">,
          env,
        );
        return json(result, 200);
      } catch (error) {
        return workerErrorResponse(error);
      }
    }

    if (route === "/api/submitQuizAttendance") {
      try {
        const input = await parseRequestBody(request);
        const result = await submitQuizAttendance(
          input,
          claims.userId,
          dependencies.firestore ?? new FirestoreRestClient(env),
        );
        return json(result, result.status === "already-recorded" ? 409 : 200);
      } catch (error) {
        return workerErrorResponse(error);
      }
    }

    if (route === "/api/startQuiz") {
      try {
        const input = await parseRequestBody(request);
        const result = await startQuiz(
          input,
          claims.userId,
          dependencies.firestore ?? new FirestoreRestClient(env),
        );
        return json(result, result.status === "opened" ? 200 : 409);
      } catch (error) {
        return workerErrorResponse(error);
      }
    }

    if (route === "/api/quizStatus") {
      try {
        const input = await parseRequestBody(request);
        const result = await getQuizStatus(
          input,
          claims.userId,
          dependencies.firestore ?? new FirestoreRestClient(env),
        );
        return json(result, 200);
      } catch (error) {
        return workerErrorResponse(error);
      }
    }

    if (route === "/api/deleteAttendanceRecord") {
      try {
        const input = await parseRequestBody(request);
        const firestore = dependencies.firestore ?? new FirestoreRestClient(env);
        if (!firestore.getDocumentSnapshot || !firestore.createDocumentIfAbsent ||
            !firestore.deleteDocumentIfClassOpen ||
            !firestore.completeDeletionRequestIfRecordAbsent ||
            !firestore.updateDocumentIfVersion) {
          throw new WorkerHttpError("internal", "History deletion is unavailable.");
        }
        const result = await deleteAttendanceRecord(
          input,
          claims.userId,
          firestore as Pick<FirestoreRestClient,
            "getDocument" | "getDocumentSnapshot" | "createDocumentIfAbsent" |
            "deleteDocumentIfClassOpen" | "completeDeletionRequestIfRecordAbsent" |
            "updateDocumentIfVersion">,
        );
        return json(result, result.status === "superseded" ? 409 : 200);
      } catch (error) {
        return workerErrorResponse(error);
      }
    }

    if (route === "/api/deleteClass") {
      try {
        const input = await parseRequestBody(request);
        const firestore = dependencies.firestore ?? new FirestoreRestClient(env);
        if (!firestore.updateDocument || !firestore.deleteDocument) {
          throw new WorkerHttpError("internal", "Class deletion storage is unavailable.");
        }
        const result = await deleteClass(
          input,
          claims.userId,
          firestore as Pick<FirestoreRestClient,
            "getDocument" | "updateDocument" | "deleteDocument" | "listDocuments">,
        );
        return json(result, 200);
      } catch (error) {
        return workerErrorResponse(error);
      }
    }

    if (route === "/api/gradeQuiz") {
      try {
        const input = await parseRequestBody(request);
        const firestore = dependencies.firestore ?? new FirestoreRestClient(env);
        if (!firestore.updateDocumentIfClassOpen) {
          throw new WorkerHttpError("internal", "Quiz grading storage is unavailable.");
        }
        const result = await gradeQuiz(
          input,
          claims.userId,
          firestore as Pick<FirestoreRestClient,
            "getDocument" | "updateDocumentIfClassOpen">,
        );
        return json(result, 200);
      } catch (error) {
        return workerErrorResponse(error);
      }
    }

    return json(
      {
        error: "not-implemented",
        message: "This Worker route is scaffolded but not implemented yet.",
        route,
      },
      501,
    );
}

async function parseRequestBody(request: Request): Promise<Record<string, unknown>> {
  try {
    const body: unknown = await request.json();
    if (body === null || typeof body !== "object" || Array.isArray(body)) {
      throw new Error("Request body must be a JSON object.");
    }
    return body as Record<string, unknown>;
  } catch {
    throw new WorkerHttpError("invalid-argument", "Request body must be valid JSON.");
  }
}

function workerErrorResponse(error: unknown): Response {
  if (isWorkerHttpError(error)) {
    return json({ error: error.code, message: error.message }, error.status);
  }
  return json({ error: "internal", message: "An internal error occurred." }, 500);
}

async function verifyFirebaseIdToken(
  request: Request,
  env: Env,
): Promise<FirebaseClaims> {
  const authorization = request.headers.get("authorization");
  if (!authorization?.startsWith("Bearer ")) {
    throw new Error("A Firebase ID token is required.");
  }
  const token = authorization.slice("Bearer ".length).trim();
  const parts = token.split(".");
  if (parts.length !== 3) throw new Error("The Firebase ID token is malformed.");

  const header = parseJson<{ alg?: string; kid?: string }>(parts[0]);
  const claims = parseJson<{
    aud?: unknown;
    iss?: unknown;
    sub?: unknown;
    exp?: unknown;
    iat?: unknown;
  }>(parts[1]);
  const projectId = env.FIREBASE_PROJECT_ID?.trim();
  if (!projectId) throw new Error("Firebase project configuration is missing.");
  if (header.alg !== "RS256" || !header.kid) {
    throw new Error("The Firebase ID token uses an unsupported signing algorithm.");
  }
  if (claims.aud !== projectId ||
      claims.iss !== `https://securetoken.google.com/${projectId}` ||
      typeof claims.sub !== "string" ||
      claims.sub.length === 0 ||
      typeof claims.exp !== "number" ||
      typeof claims.iat !== "number") {
    throw new Error("The Firebase ID token claims are invalid.");
  }

  const now = Math.floor(Date.now() / 1000);
  if (claims.exp <= now || claims.iat > now + 60) {
    throw new Error("The Firebase ID token is expired or not yet valid.");
  }

  const keys = await getFirebaseJwks();
  const jwk = keys.find((key) =>
    (key as JsonWebKey & { kid?: string }).kid === header.kid);
  if (!jwk) throw new Error("The Firebase ID token signing key is unavailable.");
  const cryptoKey = await crypto.subtle.importKey(
    "jwk",
    jwk,
    { name: "RSASSA-PKCS1-v1_5", hash: "SHA-256" },
    false,
    ["verify"],
  );
  const valid = await crypto.subtle.verify(
    "RSASSA-PKCS1-v1_5",
    cryptoKey,
    decodeBase64Url(parts[2]),
    new TextEncoder().encode(`${parts[0]}.${parts[1]}`),
  );
  if (!valid) throw new Error("The Firebase ID token signature is invalid.");

  return {
    userId: claims.sub,
    aud: projectId,
    iss: `https://securetoken.google.com/${projectId}`,
    exp: claims.exp,
    iat: claims.iat,
  };
}

async function getFirebaseJwks(): Promise<JsonWebKey[]> {
  if (jwksCache && jwksCache.expiresAt > Date.now()) return jwksCache.keys;
  const response = await fetch(FIREBASE_JWKS_URL);
  if (!response.ok) throw new Error("Unable to load Firebase signing keys.");
  const body = await response.json() as {
    keys?: Array<JsonWebKey & { kid?: string }>;
  };
  if (!body.keys?.length) throw new Error("Firebase signing keys are invalid.");
  jwksCache = { keys: body.keys, expiresAt: Date.now() + 60 * 60 * 1000 };
  return body.keys;
}

function parseJson<T>(value: string): T {
  try {
    return JSON.parse(new TextDecoder().decode(decodeBase64Url(value))) as T;
  } catch {
    throw new Error("The Firebase ID token is malformed.");
  }
}

function decodeBase64Url(value: string): ArrayBuffer {
  const normalized = value.replace(/-/g, "+").replace(/_/g, "/")
    .padEnd(Math.ceil(value.length / 4) * 4, "=");
  const binary = atob(normalized);
  return Uint8Array.from(binary, (character) => character.charCodeAt(0)).buffer;
}

export function resetFirebaseJwksCacheForTests(): void {
  jwksCache = undefined;
}

function json(body: Record<string, unknown>, status: number): Response {
  return new Response(JSON.stringify(body), {
    status,
    headers: {
      ...corsHeaders(),
      "content-type": "application/json; charset=utf-8",
    },
  });
}

function corsHeaders(): Record<string, string> {
  return {
    "access-control-allow-headers": "Authorization, Content-Type",
    "access-control-allow-methods": "POST, OPTIONS",
    "access-control-allow-origin": "*",
  };
}
