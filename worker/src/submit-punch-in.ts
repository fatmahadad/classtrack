import { WorkerHttpError } from "./errors";
import {
  buildDocumentPath,
  FirestoreRestClient,
  FirestoreRestError,
} from "./firestore-rest";

export type SubmitPunchInInput = {
  sessionId?: unknown;
  latitude?: unknown;
  longitude?: unknown;
  accuracyMeters?: unknown;
};

export type SubmitPunchInResult = {
  status: "present" | "already-recorded";
  distanceMeters: number;
};

type AttendanceFirestore = Pick<FirestoreRestClient, "getDocument" | "createDocumentIfClassOpen">
  & Partial<Pick<FirestoreRestClient, "createRejectedAttemptIfClassOpen">>;

type ActiveSession = {
  id: string;
  classId: string;
  closed?: unknown;
  expiresAt: unknown;
  latitude: number;
  longitude: number;
  radiusMeters: number;
  className?: unknown;
  mode?: unknown;
};

export async function submitPunchIn(
  input: SubmitPunchInInput,
  uid: string,
  firestore: AttendanceFirestore,
  now = new Date(),
): Promise<SubmitPunchInResult> {
  if (!uid) {
    throw new WorkerHttpError("unauthenticated", "Sign in again to submit attendance.");
  }
  const location = validateInput(input);
  const sessionId = validateSessionId(input.sessionId);
  const sessionDocument = await firestore.getDocument(
    buildDocumentPath("attendance_sessions", sessionId),
  );
  if (sessionDocument === null) {
    throw new WorkerHttpError(
      "not-found",
      "This attendance session could not be found.",
    );
  }
  const session = parseSession(sessionId, sessionDocument);
  if (session.mode === "quiz") {
    throw new WorkerHttpError("failed-precondition", "Use the quiz submission flow for this session.");
  }
  if (session.closed ||
      !(session.expiresAt instanceof Date) ||
      Number.isNaN(session.expiresAt.getTime()) ||
      session.expiresAt.getTime() <= now.getTime()) {
    throw new WorkerHttpError(
      "deadline-exceeded",
      "This attendance session has expired.",
    );
  }

  const profile = await firestore.getDocument(buildDocumentPath("users", uid));
  const profileStudentId = typeof profile?.studentId === "string"
    ? profile.studentId.trim()
    : "";
  let membership: Record<string, unknown> | null = null;

  if (profileStudentId !== "") {
    const studentIdMembership = await firestore.getDocument(
      buildDocumentPath("classrooms", session.classId, "students", profileStudentId),
    );
    if (studentIdMembership?.userId === uid &&
        studentIdMembership.studentId === profileStudentId) {
      membership = studentIdMembership;
    }
  }

  if (membership === null) {
    const legacyMembership = await firestore.getDocument(
      buildDocumentPath("classrooms", session.classId, "students", uid),
    );
    if (legacyMembership?.userId === uid) membership = legacyMembership;
  }
  if (membership === null) {
    throw new WorkerHttpError(
      "permission-denied",
      "You are not enrolled in this class.",
    );
  }
  const memberName = membership.name;
  const profileName = profile?.name;
  const memberStudentId = membership.studentId;
  const distanceMeters = distance(
    location.latitude,
    location.longitude,
    session.latitude,
    session.longitude,
  );
  if (!isWithinRadius(distanceMeters, session.radiusMeters, location.accuracyMeters)) {
    const rejectedPath = buildDocumentPath(
      "attendance_attempts",
      `${session.id}_${uid}`,
    );
    const saveRejectedAttempt = firestore.createRejectedAttemptIfClassOpen;
    if (!saveRejectedAttempt) {
      throw new WorkerHttpError("internal", "Rejected attendance storage is unavailable.");
    }
    try {
      await saveRejectedAttempt.call(
        firestore,
        session.classId,
        rejectedPath,
        {
          sessionId: session.id,
          classId: session.classId,
          userId: uid,
          name: memberName || profileName || "Student",
          studentId: memberStudentId || profileStudentId || "",
          status: "rejected",
          reason: "outside-attendance-area",
          latitude: location.latitude,
          longitude: location.longitude,
          distanceMeters,
          mode: session.mode,
        },
        ["attemptedAt"],
      );
    } catch (error) {
      if (!(error instanceof Error && "isCreateIfAbsentConflict" in error &&
          (error as { isCreateIfAbsentConflict?: unknown }).isCreateIfAbsentConflict === true)) {
        throw error;
      }
    }
    throw new WorkerHttpError(
      "permission-denied",
      "You are outside the attendance area.",
    );
  }

  const recordPath = buildDocumentPath(
    "attendance_records",
    `${session.id}_${uid}`,
  );
  try {
    await firestore.createDocumentIfClassOpen(
      session.classId,
      recordPath,
      {
        sessionId: session.id,
        classId: session.classId,
        userId: uid,
        name: memberName || profileName || "Student",
        studentId: memberStudentId || profileStudentId || "",
        className: session.className || "Class",
        mode: session.mode,
        status: "present",
        distanceMeters,
      },
      ["submittedAt"],
    );
  } catch (error) {
    if (error instanceof FirestoreRestError &&
        error.isCreateIfAbsentConflict) {
      return { status: "already-recorded", distanceMeters };
    }
    throw error;
  }
  return { status: "present", distanceMeters };
}

export function isWithinRadius(
  distanceMeters: number,
  radiusMeters: number,
  accuracyMeters = 0,
): boolean {
  return distanceMeters <= radiusMeters + accuracyMeters;
}

function validateSessionId(value: unknown): string {
  if (typeof value !== "string" || value.trim() === "") {
    throw new WorkerHttpError("invalid-argument", "A session is required.");
  }
  return value;
}

function validateInput(input: SubmitPunchInInput): {
  latitude: number;
  longitude: number;
  accuracyMeters: number;
} {
  const latitude = Number(input.latitude);
  const longitude = Number(input.longitude);
  const accuracyMeters = Number(input.accuracyMeters);
  if (!Number.isFinite(latitude) || latitude < -90 || latitude > 90 ||
      !Number.isFinite(longitude) || longitude < -180 || longitude > 180 ||
      !Number.isFinite(accuracyMeters) || accuracyMeters < 0) {
    throw new WorkerHttpError("invalid-argument", "A valid location is required.");
  }
  return { latitude, longitude, accuracyMeters };
}

function parseSession(id: string, data: Record<string, unknown>): ActiveSession {
  const session = {
    id,
    classId: data.classId,
    closed: data.closed,
    expiresAt: data.expiresAt,
    latitude: data.latitude,
    longitude: data.longitude,
    radiusMeters: data.radiusMeters,
    className: data.className,
    mode: data.mode,
  };
  if (typeof session.classId !== "string" || session.classId.trim() === "" ||
      typeof session.latitude !== "number" || !Number.isFinite(session.latitude) ||
      typeof session.longitude !== "number" || !Number.isFinite(session.longitude) ||
      typeof session.radiusMeters !== "number" ||
      !Number.isFinite(session.radiusMeters)) {
    throw new WorkerHttpError("internal", "Firestore returned malformed session data.");
  }
  return session as ActiveSession;
}

function distance(
  latitude1: number,
  longitude1: number,
  latitude2: number,
  longitude2: number,
): number {
  const earthRadius = 6371000;
  const toRadians = (value: number) => value * Math.PI / 180;
  const dLatitude = toRadians(latitude2 - latitude1);
  const dLongitude = toRadians(longitude2 - longitude1);
  const a = Math.sin(dLatitude / 2) ** 2 +
    Math.cos(toRadians(latitude1)) * Math.cos(toRadians(latitude2)) *
    Math.sin(dLongitude / 2) ** 2;
  return earthRadius * 2 * Math.atan2(Math.sqrt(a), Math.sqrt(1 - a));
}
