import { describe, expect, it, vi } from "vitest";
import {
  getGoogleAccessToken,
  googleAuthInternals,
} from "../src/google-auth";

const env = {
  FIREBASE_PROJECT_ID: "demo-classtrack",
  FIREBASE_CLIENT_EMAIL: "worker@example.iam.gserviceaccount.com",
  FIREBASE_PRIVATE_KEY: "",
};

async function testPrivateKey(): Promise<string> {
  const pair = await crypto.subtle.generateKey(
    {
      name: "RSASSA-PKCS1-v1_5",
      modulusLength: 2048,
      publicExponent: new Uint8Array([1, 0, 1]),
      hash: "SHA-256",
    },
    true,
    ["sign", "verify"],
  ) as CryptoKeyPair;
  const der = await crypto.subtle.exportKey("pkcs8", pair.privateKey) as ArrayBuffer;
  const bytes = new Uint8Array(der);
  let binary = "";
  for (const byte of bytes) binary += String.fromCharCode(byte);
  const base64 = btoa(binary);
  return `-----BEGIN PRIVATE KEY-----\n${base64}\n-----END PRIVATE KEY-----`;
}

function decodeJson(value: string): Record<string, unknown> {
  const normalized = value.replace(/-/g, "+").replace(/_/g, "/")
    .padEnd(Math.ceil(value.length / 4) * 4, "=");
  return JSON.parse(
    new TextDecoder().decode(
      Uint8Array.from(atob(normalized), (character) => character.charCodeAt(0)),
    ),
  ) as Record<string, unknown>;
}

describe("Google OAuth helper", () => {
  it("generates a RS256 JWT header and expected claims", async () => {
    const configured = { ...env, FIREBASE_PRIVATE_KEY: await testPrivateKey() };
    const now = 1_800_000_000;
    const assertion = await googleAuthInternals.createJwtAssertion(configured, now);
    const [header, payload, signature] = assertion.split(".");

    expect(decodeJson(header)).toEqual({ alg: "RS256", typ: "JWT" });
    expect(decodeJson(payload)).toEqual({
      iss: configured.FIREBASE_CLIENT_EMAIL,
      scope: "https://www.googleapis.com/auth/datastore",
      aud: "https://oauth2.googleapis.com/token",
      iat: now,
      exp: now + 3600,
    });
    expect(signature.length).toBeGreaterThan(0);
    expect(assertion).not.toContain(configured.FIREBASE_PRIVATE_KEY);
  });

  it("encodes base64url without padding", () => {
    expect(googleAuthInternals.encodeBase64Url("hello?")).toBe("aGVsbG8_");
  });

  it("rejects an invalid private key", async () => {
    await expect(googleAuthInternals.createJwtAssertion(
      { ...env, FIREBASE_PRIVATE_KEY: "not-a-private-key" },
    )).rejects.toThrow("Firebase private key is invalid.");
  });

  it("returns and caches a successful OAuth response", async () => {
    const configured = { ...env, FIREBASE_PRIVATE_KEY: await testPrivateKey() };
    googleAuthInternals.resetTokenCache();
    let requestInit: RequestInit | undefined;
    const fetchMock = vi.fn(async (_input: RequestInfo | URL, init?: RequestInit) => {
      requestInit = init;
      return new Response(JSON.stringify({
      access_token: "mock-access-token",
      expires_in: 3600,
      }), { status: 200 });
    });

    await expect(getGoogleAccessToken(configured, fetchMock, 1000))
      .resolves.toBe("mock-access-token");
    await expect(getGoogleAccessToken(configured, fetchMock, 1001))
      .resolves.toBe("mock-access-token");
    expect(fetchMock).toHaveBeenCalledTimes(1);
    expect(requestInit).toBeDefined();
    expect(String(requestInit?.body)).toContain("assertion=");
    expect(String(requestInit?.body)).not.toContain("mock-access-token");
  });

  it("maps OAuth failure without exposing credentials", async () => {
    const configured = { ...env, FIREBASE_PRIVATE_KEY: await testPrivateKey() };
    googleAuthInternals.resetTokenCache();
    const fetchMock = vi.fn(async () => new Response(
      JSON.stringify({ error: "invalid_grant", error_description: "invalid" }),
      { status: 400 },
    ));

    const result = getGoogleAccessToken(configured, fetchMock, 2000);
    await expect(result).rejects.toMatchObject({
      code: "upstream-unavailable",
      status: 503,
    });
    await expect(result).rejects.toThrow(
      "Google OAuth rejected the service account assertion.",
    );
    expect(JSON.stringify(fetchMock.mock.calls)).not.toContain(
      "mock-access-token",
    );
  });
});
