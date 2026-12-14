/**
 * Runtime bindings supplied by Wrangler.
 *
 * FIREBASE_PROJECT_ID is ordinary configuration.
 * FIREBASE_CLIENT_EMAIL and FIREBASE_PRIVATE_KEY must be Cloudflare Secrets.
 * No secret values belong in this source file.
 */
export interface Env {
  FIREBASE_PROJECT_ID: string;
  FIREBASE_CLIENT_EMAIL: string;
  FIREBASE_PRIVATE_KEY: string;
}

export function requireFirebaseConfig(env: Env): Env {
  if (!env.FIREBASE_PROJECT_ID?.trim()) {
    throw new Error("Firebase project configuration is missing.");
  }
  if (!env.FIREBASE_CLIENT_EMAIL?.trim()) {
    throw new Error("Firebase client email secret is missing.");
  }
  if (!env.FIREBASE_PRIVATE_KEY?.trim()) {
    throw new Error("Firebase private key secret is missing.");
  }
  return env;
}
