const {FieldPath, Timestamp} = require("firebase-admin/firestore");

const PAGE_SIZE = 100;
const LEASE_MS = 5 * 60 * 1000;

function createClassDeletionService(db) {
  const classes = db.collection("classrooms");
  const jobs = db.collection("class_deletion_jobs");

  async function request(uid, classId) {
    if (typeof classId !== "string" || !classId.trim() || classId.includes("/")) {
      const error = new Error("A valid classId is required.");
      error.code = "invalid-argument";
      throw error;
    }
    const classRef = classes.doc(classId);
    const jobRef = jobs.doc(classId);
    return db.runTransaction(async (tx) => {
      const [profileSnap, classSnap, jobSnap] = await Promise.all([
        tx.get(db.collection("users").doc(uid)), tx.get(classRef), tx.get(jobRef),
      ]);
      if (!profileSnap.exists || profileSnap.get("role") !== "teacher") {
        const error = new Error("Only teacher accounts can delete classes.");
        error.code = "permission-denied";
        throw error;
      }
      if (jobSnap.exists && jobSnap.get("ownerUid") !== uid) {
        const error = new Error("You do not own this deletion job.");
        error.code = "permission-denied";
        throw error;
      }
      if (!classSnap.exists) {
        if (jobSnap.exists && jobSnap.get("status") === "completed") {
          return {jobId: classId, status: "completed"};
        }
        const error = new Error("Class not found.");
        error.code = "not-found";
        throw error;
      }
      if (classSnap.get("ownerId") !== uid) {
        const error = new Error("You do not own this class.");
        error.code = "permission-denied";
        throw error;
      }

      if (!jobSnap.exists) {
        tx.update(classRef, {deleting: true, deletionJobId: classId});
        tx.create(jobRef, {
          classId, ownerUid: uid, status: "pending", phase: "verify-roster",
          generation: 0, cursor: null, linkedRosterCount: 0,
          leaseId: null, leaseUntil: null, createdAt: Timestamp.now(),
          updatedAt: Timestamp.now(), attempts: 0,
        });
        return {jobId: classId, status: "pending"};
      }

      const job = jobSnap.data();
      if (job.status === "completed") {
        const error = new Error("Deletion job is complete but its class still exists.");
        error.code = "failed-precondition";
        throw error;
      }
      if (classSnap.get("deleting") !== true || classSnap.get("deletionJobId") !== classId) {
        const error = new Error("Class deletion lock does not match its job.");
        error.code = "failed-precondition";
        throw error;
      }
      if (job.status === "running" && job.leaseUntil?.toMillis?.() > Date.now()) {
        return {jobId: classId, status: "running"};
      }
      if (job.status === "needs-attention" || job.status === "failed" ||
          (job.status === "running" && job.leaseUntil?.toMillis?.() <= Date.now())) {
        tx.update(jobRef, {
          status: "pending", leaseId: null, leaseUntil: null,
          generation: (job.generation || 0) + 1,
          ...(job.status === "needs-attention" ? {
            phase: "verify-roster", cursor: null, linkedRosterCount: 0,
          } : {}),
          lastError: null, updatedAt: Timestamp.now(),
        });
        return {jobId: classId, status: "pending"};
      }
      return {jobId: classId, status: job.status};
    });
  }

  async function process(jobId, generation) {
    const jobRef = jobs.doc(jobId);
    const classRef = classes.doc(jobId);
    const leaseId = `${Date.now()}-${Math.random()}`;
    const claimed = await db.runTransaction(async (tx) => {
      const [jobSnap, classSnap] = await Promise.all([tx.get(jobRef), tx.get(classRef)]);
      if (!jobSnap.exists) return null;
      const job = jobSnap.data();
      if (job.status === "completed" || job.status === "needs-attention" || job.status === "failed") return null;
      if (job.generation !== generation) return null;
      if (!classSnap.exists) {
        if (job.phase === "finalize") {
          tx.update(jobRef, {status: "completed", phase: "complete", leaseId: null,
            leaseUntil: null, updatedAt: Timestamp.now()});
          return null;
        }
        throw new Error("Class disappeared before deletion completed.");
      }
      if (classSnap.get("ownerId") !== job.ownerUid || classSnap.get("deletionJobId") !== jobId ||
          classSnap.get("deleting") !== true) throw new Error("Deletion ownership or lock changed.");
      if (job.leaseUntil?.toMillis?.() > Date.now()) throw new Error("Deletion page is already being processed.");
      tx.update(jobRef, {status: "running", leaseId,
        leaseUntil: Timestamp.fromMillis(Date.now() + LEASE_MS),
        attempts: (job.attempts || 0) + 1, updatedAt: Timestamp.now()});
      return {job, classData: classSnap.data()};
    });
    if (!claimed) return;

    try {
      const {job} = claimed;
      if (job.phase === "verify-roster") {
        const roster = classRef.collection("students");
        let query = roster.orderBy(FieldPath.documentId()).limit(PAGE_SIZE);
        if (job.cursor) query = query.startAfter(job.cursor);
        const page = await query.get();
        let added = 0;
        for (const doc of page.docs) {
          const userId = doc.get("userId");
          if (userId != null) {
            if (typeof userId !== "string" || !userId) throw new Error("Roster has an invalid linked userId.");
            added++;
          }
        }
        if (page.size === PAGE_SIZE) {
          await advance(jobRef, generation, leaseId, {
            cursor: page.docs[page.size - 1].id,
            linkedRosterCount: (job.linkedRosterCount || 0) + added,
          });
          return;
        }
        const linkedCount = (job.linkedRosterCount || 0) + added;
        if ((claimed.classData.studentCount || 0) !== linkedCount) {
          await finishAttention(jobRef, leaseId, `Stored studentCount (${claimed.classData.studentCount || 0}) does not match linked roster count (${linkedCount}).`);
          return;
        }
        await advance(jobRef, generation, leaseId, {
          phase: "roster", cursor: null, linkedRosterCount: linkedCount,
        });
        return;
      }

      if (job.phase === "roster") {
        const page = await classRef.collection("students").limit(PAGE_SIZE).get();
        if (page.empty) {
          await advance(jobRef, generation, leaseId, {phase: "quizzes", cursor: null});
          return;
        }
        for (const rosterDoc of page.docs) {
          const userId = rosterDoc.get("userId");
          if (userId == null) {
            await assertJobLock(classRef, jobRef, job.ownerUid, jobId);
            await rosterDoc.ref.delete();
          } else {
            await db.runTransaction(async (tx) => {
              const [currentClass, currentRoster, currentJob] = await Promise.all([
                tx.get(classRef), tx.get(rosterDoc.ref), tx.get(jobRef),
              ]);
              if (!currentRoster.exists) return;
              validateLockedOwnedClass(currentClass, currentJob, job.ownerUid, jobId);
              const linkedUid = currentRoster.get("userId");
              if (typeof linkedUid !== "string" || !linkedUid) throw new Error("Roster has an invalid linked userId.");
              const currentCount = currentClass.get("studentCount");
              if (!Number.isInteger(currentCount) || currentCount <= 0) {
                throw new Error("Linked roster count is inconsistent; manual review is required.");
              }
              tx.delete(rosterDoc.ref);
              tx.update(classRef, {studentCount: currentCount - 1});
            });
          }
        }
        await advance(jobRef, generation, leaseId, {});
        return;
      }

      if (job.phase === "quizzes" || job.phase === "sessions" || job.phase === "attempts") {
        const collectionName = job.phase === "quizzes" ? "quizzes" :
          job.phase === "sessions" ? "attendance_sessions" : "attendance_attempts";
        const page = await db.collection(collectionName).where("classId", "==", jobId).limit(PAGE_SIZE).get();
        if (page.empty) {
          const nextPhase = job.phase === "quizzes" ? "sessions" :
            job.phase === "sessions" ? "attempts" : "finalize";
          await advance(jobRef, generation, leaseId, {phase: nextPhase, cursor: null});
          return;
        }
        await assertJobLock(classRef, jobRef, job.ownerUid, jobId);
        const batch = db.batch();
        for (const item of page.docs) batch.delete(item.ref);
        await batch.commit();
        await advance(jobRef, generation, leaseId, {});
        return;
      }

      if (job.phase === "finalize") {
        const [roster, quizzes, sessions, attempts] = await Promise.all([
          classRef.collection("students").limit(1).get(),
          db.collection("quizzes").where("classId", "==", jobId).limit(1).get(),
          db.collection("attendance_sessions").where("classId", "==", jobId).limit(1).get(),
          db.collection("attendance_attempts").where("classId", "==", jobId).limit(1).get(),
        ]);
        if (!roster.empty || !quizzes.empty || !sessions.empty || !attempts.empty) throw new Error("Class still has child records.");
        await db.runTransaction(async (tx) => {
          const [currentClass, currentJob] = await Promise.all([tx.get(classRef), tx.get(jobRef)]);
          if (!currentJob.exists || currentJob.get("ownerUid") !== job.ownerUid || currentJob.get("leaseId") !== leaseId) return;
          if (!currentClass.exists || currentClass.get("ownerId") !== job.ownerUid || currentClass.get("deletionJobId") !== jobId || currentClass.get("studentCount") !== 0) {
            throw new Error("Class state changed before final deletion.");
          }
          tx.delete(classRef);
          tx.update(jobRef, {status: "completed", phase: "complete", leaseId: null,
            leaseUntil: null, updatedAt: Timestamp.now()});
        });
        return;
      }
      throw new Error(`Unknown deletion phase: ${job.phase}`);
    } catch (error) {
      await db.runTransaction(async (tx) => {
        const snap = await tx.get(jobRef);
        if (snap.exists && snap.get("leaseId") === leaseId) {
          tx.update(jobRef, {status: "failed", leaseId: null, leaseUntil: null,
            lastError: String(error.message || error).slice(0, 300), updatedAt: Timestamp.now()});
        }
      });
    }
  }

  async function advance(jobRef, generation, leaseId, fields) {
    await db.runTransaction(async (tx) => {
      const snap = await tx.get(jobRef);
      if (!snap.exists || snap.get("generation") !== generation || snap.get("leaseId") !== leaseId) return;
      tx.update(jobRef, {...fields, status: "pending", leaseId: null, leaseUntil: null,
        generation: generation + 1, updatedAt: Timestamp.now()});
    });
  }

  async function finishAttention(jobRef, leaseId, message) {
    await db.runTransaction(async (tx) => {
      const snap = await tx.get(jobRef);
      if (snap.exists && snap.get("leaseId") === leaseId) tx.update(jobRef, {
        status: "needs-attention", leaseId: null, leaseUntil: null,
        lastError: message, updatedAt: Timestamp.now(),
      });
    });
  }

  async function assertJobLock(classRef, jobRef, ownerUid, jobId) {
    const [classSnap, jobSnap] = await Promise.all([classRef.get(), jobRef.get()]);
    validateLockedOwnedClass(classSnap, jobSnap, ownerUid, jobId);
  }

  return {request, process};
}

function validateLockedOwnedClass(classSnap, jobSnap, ownerUid, jobId) {
  if (!classSnap.exists || !jobSnap.exists || classSnap.get("ownerId") !== ownerUid ||
      classSnap.get("deleting") !== true || classSnap.get("deletionJobId") !== jobId ||
      jobSnap.get("ownerUid") !== ownerUid) throw new Error("Deletion ownership or lock changed.");
}

module.exports = {createClassDeletionService};
