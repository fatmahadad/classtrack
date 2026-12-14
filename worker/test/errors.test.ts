import { describe, expect, it } from "vitest";
import { WorkerHttpError, isWorkerHttpError } from "../src/errors";

describe("WorkerHttpError", () => {
  it("maps supported error codes to HTTP status codes", () => {
    expect(new WorkerHttpError("unauthenticated", "Sign in.").status).toBe(401);
    expect(new WorkerHttpError("already-recorded", "Already recorded.").status)
      .toBe(409);
    expect(new WorkerHttpError("upstream-unavailable", "Unavailable.").status)
      .toBe(503);
  });

  it("identifies only WorkerHttpError instances", () => {
    expect(isWorkerHttpError(new WorkerHttpError("internal", "Failed."))).toBe(true);
    expect(isWorkerHttpError(new Error("Failed."))).toBe(false);
  });
});
