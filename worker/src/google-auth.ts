import { Env, requireFirebaseConfig } from "./config";
import { WorkerHttpError } from "./errors";

const TOKEN_ENDPOINT = "https://oauth2.googleapis.com/token";
const DATASTORE_SCOPE = "https://www.googleapis.com/auth/datastore";
const TOKEN_SAFETY_WINDOW_SECONDS = 60;

type OAuthResponse = {
  access_token?: unknown;
  expires_in?: unknown;
};

type CachedToken = {
  accessToken: string;
  expiresAt: number;
  scope: string;
};

let cachedToken: CachedToken | undefined;

export type GoogleAuthInternals = {
  createJwtAssertion: (
    env: Env,
    nowSeconds?: number,
    scope?: string,
  ) => Promise<string>;
  encodeBase64Url: (value: ArrayBuffer | string) => string;
  resetTokenCache: () => void;
};

export async function getGoogleAccessToken(
  env: Env,
  fetchImpl: typeof fetch = fetch,
  nowSeconds = Math.floor(Date.now() / 1000),
  scope = DATASTORE_SCOPE,
): Promise<string> {
  requireFirebaseConfig(env);
  if (cachedToken && cachedToken.scope === scope &&
      cachedToken.expiresAt > nowSeconds + TOKEN_SAFETY_WINDOW_SECONDS) {
    return cachedToken.accessToken;
  }

  const assertion = await createJwtAssertion(env, nowSeconds, scope);
  let response: Response;
  try {
    response = await fetchImpl(TOKEN_ENDPOINT, {
      method: "POST",
      headers: { "content-type": "application/x-www-form-urlencoded" },
      body: new URLSearchParams({
        grant_type: "urn:ietf:params:oauth:grant-type:jwt-bearer",
        assertion,
      }).toString(),
    });
  } catch {
    throw new WorkerHttpError(
      "upstream-unavailable",
      "Google OAuth is unavailable.",
    );
  }

  let body: OAuthResponse = {};
  try {
    body = await response.json() as OAuthResponse;
  } catch {
    // Keep the public error generic and do not expose upstream response data.
  }
  if (!response.ok ||
      typeof body.access_token !== "string" ||
      typeof body.expires_in !== "number" ||
      body.expires_in <= 0) {
    throw new WorkerHttpError(
      "upstream-unavailable",
      "Google OAuth rejected the service account assertion.",
    );
  }

  cachedToken = {
    accessToken: body.access_token,
    expiresAt: nowSeconds + body.expires_in,
    scope,
  };
  return body.access_token;
}

async function createJwtAssertion(
  env: Env,
  nowSeconds = Math.floor(Date.now() / 1000),
  scope = DATASTORE_SCOPE,
): Promise<string> {
  requireFirebaseConfig(env);
  const header = encodeBase64Url(JSON.stringify({ alg: "RS256", typ: "JWT" }));
  const payload = encodeBase64Url(JSON.stringify({
    iss: env.FIREBASE_CLIENT_EMAIL,
    scope,
    aud: TOKEN_ENDPOINT,
    iat: nowSeconds,
    exp: nowSeconds + 3600,
  }));
  const signingInput = `${header}.${payload}`;
  const key = await importPkcs8PrivateKey(env.FIREBASE_PRIVATE_KEY);
  const signature = await crypto.subtle.sign(
    "RSASSA-PKCS1-v1_5",
    key,
    new TextEncoder().encode(signingInput),
  );
  return `${signingInput}.${encodeBase64Url(signature)}`;
}

async function importPkcs8PrivateKey(pem: string): Promise<CryptoKey> {
  const body = pem
    .replace("-----BEGIN PRIVATE KEY-----", "")
    .replace("-----END PRIVATE KEY-----", "")
    .replace(/\s/g, "");
  if (!body) throw new Error("Firebase private key is invalid.");

  let binary: string;
  try {
    binary = atob(body);
  } catch {
    throw new Error("Firebase private key is invalid.");
  }
  const der = Uint8Array.from(binary, (character) => character.charCodeAt(0));
  try {
    return await crypto.subtle.importKey(
      "pkcs8",
      der.buffer,
      { name: "RSASSA-PKCS1-v1_5", hash: "SHA-256" },
      false,
      ["sign"],
    );
  } catch {
    throw new Error("Firebase private key is invalid.");
  }
}

function encodeBase64Url(value: ArrayBuffer | string): string {
  const bytes = typeof value === "string"
    ? new TextEncoder().encode(value)
    : new Uint8Array(value);
  let binary = "";
  for (const byte of bytes) binary += String.fromCharCode(byte);
  return btoa(binary)
    .replace(/\+/g, "-")
    .replace(/\//g, "_")
    .replace(/=+$/, "");
}

export const googleAuthInternals: GoogleAuthInternals = {
  createJwtAssertion,
  encodeBase64Url,
  resetTokenCache: () => {
    cachedToken = undefined;
  },
};
