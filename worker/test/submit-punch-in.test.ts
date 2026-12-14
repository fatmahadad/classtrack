import { describe, expect, it, vi } from "vitest";
import { WorkerHttpError } from "../src/errors";
import {
  isWithinRadius,
  submitPunchIn,
  SubmitPunchInInput,
} from "../src/submit-punch-in";
import { FirestoreRestError } from "../src/firestore-rest";

const now = new Date("2026-10-04T00:00:00.000Z");
const uid = "verified-user";

function session(overrides: Record<string, unknown> = {}) {
  return {
    classId: "class-1",
    closed: false,
    expiresAt: new Date("2026-10-04T00:05:00.000Z"),
    latitude: 30,
    longitude: 31,
    radiusMeters: 100,
    className: "Math",
    mode: "punchIn",
    ...overrides,
  };
}

function fakeStore(options: {
  session?: Record<string, unknown> | null;
  membership?: Record<string, unknown> | null;
  studentIdMembership?: Record<string, unknown> | null;
  profile?: Record<string, unknown> | null;
  create?: () => Promise<void>;
} = {}) {
  const store = {
    session: options.session === undefined ? session() : options.session,
    membership: options.membership === undefined
      ? { userId: uid, name: "Member Name", studentId: "S-1" }
      : options.membership,
    studentIdMembership: options.studentIdMembership ?? null,
    profile: options.profile === undefined
      ? { name: "Profile Name", studentId: "P-1" }
      : options.profile,
    create: options.create ?? (async () => {}),
  };
  const getDocument = vi.fn(async (path: string) => {
    if (path.startsWith("attendance_sessions/")) return store.session;
    if (path === "classrooms/class-1") return { deleting: false };
    if (path.startsWith("classrooms/")) {
      const documentId = path.split("/").at(-1);
      if (documentId === store.profile?.studentId) {
        return store.studentIdMembership;
      }
      if (documentId === uid) return store.membership;
      return null;
    }
    if (path.startsWith("users/")) return store.profile;
    throw new Error(`Unexpected path: ${path}`);
  });
  const createDocumentIfClassOpen = vi.fn(
    async (
      _classId: string,
      _path: string,
      _fields: Record<string, unknown>,
      _serverTimestampFields?: string[],
    ) => store.create(),
  );
  const createRejectedAttemptIfClassOpen = vi.fn(async () => undefined);
  return { store, getDocument, createDocumentIfClassOpen, createRejectedAttemptIfClassOpen };
}

const validInput: SubmitPunchInInput = {
  sessionId: "session-1",
  latitude: 30,
  longitude: 31,
  accuracyMeters: 0,
};

describe("submitPunchIn", () => {
  it("includes the exact radius boundary and rejects any amount beyond it", () => {
    expect(isWithinRadius(50, 50)).toBe(true);
    expect(isWithinRadius(50.001, 50)).toBe(false);
    expect(isWithinRadius(70, 50, 20)).toBe(true);
  });

  it("accepts an authenticated request inside the radius", async () => {
    const firestore = fakeStore();
    await expect(submitPunchIn(validInput, uid, firestore, now))
      .resolves.toMatchObject({ status: "present", distanceMeters: 0 });
  });

  it("rejects missing authentication context", async () => {
    await expect(submitPunchIn(validInput, "", fakeStore(), now))
      .rejects.toMatchObject({ code: "unauthenticated", status: 401 });
  });

  it.each([
    [{ ...validInput, sessionId: "" }, "A session is required."],
    [{ ...validInput, latitude: NaN }, "A valid location is required."],
    [{ ...validInput, latitude: 91 }, "A valid location is required."],
    [{ ...validInput, longitude: -181 }, "A valid location is required."],
    [{ ...validInput, longitude: Infinity }, "A valid location is required."],
    [{ ...validInput, accuracyMeters: -1 }, "A valid location is required."],
    [{ ...validInput, accuracyMeters: NaN }, "A valid location is required."],
  ] as const)("rejects invalid input", async (input, message) => {
    await expect(submitPunchIn(input, uid, fakeStore(), now))
      .rejects.toMatchObject({ code: "invalid-argument", message });
  });

  it("returns not-found for a missing session", async () => {
    await expect(submitPunchIn(validInput, uid, fakeStore({ session: null }), now))
      .rejects.toMatchObject({ code: "not-found", status: 404 });
  });

  it("rejects a closed session", async () => {
    await expect(submitPunchIn(validInput, uid, fakeStore({
      session: session({ closed: true }),
    }), now)).rejects.toMatchObject({ code: "deadline-exceeded", status: 410 });
  });

  it("rejects an expired session", async () => {
    await expect(submitPunchIn(validInput, uid, fakeStore({
      session: session({ expiresAt: new Date("2026-10-03T23:59:00.000Z") }),
    }), now)).rejects.toMatchObject({ code: "deadline-exceeded" });
  });

  it("rejects an invalid expiration timestamp", async () => {
    await expect(submitPunchIn(validInput, uid, fakeStore({
      session: session({ expiresAt: "not-a-timestamp" }),
    }), now)).rejects.toMatchObject({ code: "deadline-exceeded" });
  });

  it("rejects a missing membership", async () => {
    await expect(submitPunchIn(validInput, uid, fakeStore({
      membership: null,
    }), now)).rejects.toMatchObject({
      code: "permission-denied",
      status: 403,
    });
  });

  it("uses membership values before profile fallback values", async () => {
    const firestore = fakeStore({
      membership: { userId: uid },
      profile: { name: "Profile Name", studentId: "P-1" },
    });
    await submitPunchIn(validInput, uid, firestore, now);
    const fields = firestore.createDocumentIfClassOpen.mock.calls[0][2] as Record<string, unknown>;
    expect(fields.name).toBe("Profile Name");
    expect(fields.studentId).toBe("P-1");
  });

  it("uses the Firebase function fallback defaults when both profiles are missing", async () => {
    const firestore = fakeStore({ membership: { userId: uid }, profile: null });
    await submitPunchIn(validInput, uid, firestore, now);
    const fields = firestore.createDocumentIfClassOpen.mock.calls[0][2] as Record<string, unknown>;
    expect(fields.name).toBe("Student");
    expect(fields.studentId).toBe("");
  });

  it("rejects a student outside the radius", async () => {
    const firestore = fakeStore();
    await expect(submitPunchIn({
      ...validInput,
      latitude: 31,
    }, uid, firestore, now)).rejects.toMatchObject({
      code: "permission-denied",
      message: "You are outside the attendance area.",
    });
    expect(firestore.createRejectedAttemptIfClassOpen).toHaveBeenCalledWith(
      "class-1", "attendance_attempts/session-1_verified-user",
      expect.objectContaining({status: "rejected", reason: "outside-attendance-area"}),
      ["attemptedAt"],
    );
  });

  it("preserves the current accuracy-adjusted radius behavior", async () => {
    await expect(submitPunchIn({
      ...validInput,
      latitude: 30.0009,
      accuracyMeters: 20,
    }, uid, fakeStore({ session: session({ radiusMeters: 90 }) }), now))
      .resolves.toMatchObject({ status: "present" });
  });

  it("writes the existing attendance structure with a server timestamp field", async () => {
    const firestore = fakeStore();
    await submitPunchIn(validInput, uid, firestore, now);
    expect(firestore.createDocumentIfClassOpen).toHaveBeenCalledWith(
      "class-1",
      "attendance_records/session-1_verified-user",
      {
        sessionId: "session-1",
        classId: "class-1",
        userId: "verified-user",
        name: "Member Name",
        studentId: "S-1",
        className: "Math",
        mode: "punchIn",
        status: "present",
        distanceMeters: 0,
      },
      ["submittedAt"],
    );
  });

  it("uses the verified UID and never a body uid", async () => {
    const firestore = fakeStore();
    await submitPunchIn({ ...validInput, uid: "body-user" } as SubmitPunchInInput, uid, firestore, now);
    const fields = firestore.createDocumentIfClassOpen.mock.calls[0][2] as Record<string, unknown>;
    expect(fields.userId).toBe(uid);
    expect(firestore.getDocument).toHaveBeenCalledWith(
      "classrooms/class-1/students/verified-user",
    );
  });

  it("accepts a joined membership keyed by studentId and bound to the verified UID", async () => {
    const firestore = fakeStore({
      membership: null,
      studentIdMembership: {
        userId: uid,
        studentId: "S-1",
        name: "Member Name",
      },
      profile: { name: "Profile Name", studentId: "S-1" },
    });
    await expect(submitPunchIn(validInput, uid, firestore, now))
      .resolves.toMatchObject({ status: "present" });
    expect(firestore.getDocument).toHaveBeenCalledWith(
      "classrooms/class-1/students/S-1",
    );
    expect(firestore.createDocumentIfClassOpen).toHaveBeenCalled();
  });

  it("returns already-recorded for an atomic create precondition conflict", async () => {
    const conflict = new FirestoreRestError(
      "FAILED_PRECONDITION",
      "exists",
      409,
      true,
    );
    const firestore = fakeStore({
      create: async () => { throw conflict; },
    });
    await expect(submitPunchIn(validInput, uid, firestore, now))
      .resolves.toMatchObject({ status: "already-recorded" });
  });

  it("does not convert Firestore unavailable into a business error", async () => {
    const firestore = fakeStore();
    firestore.getDocument.mockRejectedValueOnce(new WorkerHttpError(
      "upstream-unavailable",
      "Firestore unavailable.",
    ));
    await expect(submitPunchIn(validInput, uid, firestore, now))
      .rejects.toMatchObject({ code: "upstream-unavailable", status: 503 });
  });

  it("does not convert Firestore permission errors into membership errors", async () => {
    const firestore = fakeStore();
    firestore.getDocument.mockRejectedValueOnce(new WorkerHttpError(
      "permission-denied",
      "Firestore denied the request.",
    ));
    await expect(submitPunchIn(validInput, uid, firestore, now))
      .rejects.toMatchObject({
        code: "permission-denied",
        message: "Firestore denied the request.",
      });
  });

  it("rejects malformed session data", async () => {
    await expect(submitPunchIn(validInput, uid, fakeStore({
      session: session({ latitude: "30" }),
    }), now)).rejects.toMatchObject({ code: "internal", status: 500 });
  });

  it("propagates the atomic deletion-fence rejection from the commit", async () => {
    const firestore = fakeStore({
      create: async () => {
        throw new WorkerHttpError("failed-precondition", "Class deletion is in progress.");
      },
    });
    await expect(submitPunchIn(validInput, uid, firestore, now)).rejects.toMatchObject({
      code: "failed-precondition",
      status: 412,
    });
  });
});
