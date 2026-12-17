const {FieldValue} = require("firebase-admin/firestore");

async function createAttendanceRecord(
  db,
  session,
  uid,
  distanceMeters,
  score,
) {
  if (typeof session?.classId !== "string" || !session.classId.trim() ||
      session.classId !== session.classId.trim() || session.classId.includes("/") ||
      session.classId === "." || session.classId === "..") {
    const error = new Error("The attendance session has no valid class.");
    error.code = "failed-precondition";
    throw error;
  }
  const classRef = db.collection("classrooms").doc(session.classId);
  const recordRef = db.collection("attendance_records").doc(`${session.id}_${uid}`);
  const profileRef = db.collection("users").doc(uid);
  const memberRef = classRef.collection("students").doc(uid);

  return db.runTransaction(async (transaction) => {
    const classSnapshot = await transaction.get(classRef);
    if (!classSnapshot.exists || classSnapshot.get("deleting") === true) {
      const error = new Error("Class deletion is in progress.");
      error.code = "failed-precondition";
      throw error;
    }
    const [existing, profile, member] = await Promise.all([
      transaction.get(recordRef),
      transaction.get(profileRef),
      transaction.get(memberRef),
    ]);
    if (existing.exists) return {created: false};

    const profileData = profile.data() || {};
    const memberData = member.data() || {};
    const scoreFields = score === null || score === undefined
      ? {}
      : typeof score === "object" ? score : {score};
    transaction.create(recordRef, {
      sessionId: session.id,
      classId: session.classId,
      userId: uid,
      name: memberData.name || profileData.name || "Student",
      studentId: memberData.studentId || profileData.studentId || "",
      className: session.className || "Class",
      mode: session.mode,
      status: "present",
      distanceMeters,
      ...scoreFields,
      submittedAt: FieldValue.serverTimestamp(),
    });
    return {created: true};
  });
}

async function createRejectedAttendanceAttempt(db, session, uid, input, distanceMeters, member = {}) {
  if (typeof session?.classId !== "string" || !session.classId.trim() ||
      session.classId !== session.classId.trim() || session.classId.includes("/") ||
      session.classId === "." || session.classId === "..") {
    const error = new Error("The attendance session has no valid class.");
    error.code = "failed-precondition";
    throw error;
  }
  const classRef = db.collection("classrooms").doc(session.classId);
  const attemptRef = db.collection("attendance_attempts").doc(`${session.id}_${uid}`);
  return db.runTransaction(async (transaction) => {
    const classSnapshot = await transaction.get(classRef);
    if (!classSnapshot.exists || classSnapshot.get("deleting") === true) {
      const error = new Error("Class deletion is in progress.");
      error.code = "failed-precondition";
      throw error;
    }
    const existing = await transaction.get(attemptRef);
    if (existing.exists) return {created: false};
    transaction.create(attemptRef, {
      sessionId: session.id,
      classId: session.classId,
      userId: uid,
      name: member.name || "Student",
      studentId: member.studentId || "",
      status: "rejected",
      reason: "outside-attendance-area",
      latitude: input.latitude,
      longitude: input.longitude,
      distanceMeters,
      mode: session.mode,
      attemptedAt: FieldValue.serverTimestamp(),
    });
    return {created: true};
  });
}

module.exports = {createAttendanceRecord, createRejectedAttendanceAttempt};
