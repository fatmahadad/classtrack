import { WorkerHttpError } from "./errors";
import { buildDocumentPath, FirestoreRestClient } from "./firestore-rest";

type DeletionFirestore = Pick<
  FirestoreRestClient,
  "getDocument" | "updateDocument" | "deleteDocument" | "listDocuments"
>;

export type DeleteClassResult = {
  status: "completed" | "already-completed";
  deleted: {
    students: number;
    sessions: number;
    quizzes: number;
    attempts: number;
  };
};

/**
 * Deletes a class for its owner.
 *
 * The class document, its roster, its sessions, its quizzes and the rejected
 * attendance attempts that belong to it are removed. Accepted attendance
 * records are kept on purpose: they are the student's own history, which is
 * what the app tells the teacher before the deletion runs.
 *
 * The class is fenced first (`deleting: true`), so no student can join or
 * write while the cascade runs, and a `class_deletion_jobs/{classId}` document
 * is kept as the progress record the app already watches.
 */
export async function deleteClass(
  input: { classId?: unknown },
  uid: string,
  firestore: DeletionFirestore,
): Promise<DeleteClassResult> {
  if (!uid) throw new WorkerHttpError("unauthenticated", "Sign in again to delete this class.");
  const classId = validClassId(input.classId);

  const profile = await firestore.getDocument(buildDocumentPath("users", uid));
  if (profile?.role !== "teacher") {
    throw new WorkerHttpError("permission-denied", "Only a teacher account can delete a class.");
  }

  const classPath = buildDocumentPath("classrooms", classId);
  const jobPath = buildDocumentPath("class_deletion_jobs", classId);
  const classroom = await firestore.getDocument(classPath);
  if (!classroom) {
    const job = await firestore.getDocument(jobPath);
    if (job?.status === "completed") {
      return { status: "already-completed", deleted: emptyCounts() };
    }
    throw new WorkerHttpError("not-found", "This class could not be found.");
  }
  if (classroom.ownerId !== uid) {
    throw new WorkerHttpError("permission-denied", "You do not own this class.");
  }

  // Fence first: while the class is marked deleting, the Firestore rules stop
  // students from joining it and stop any further writes to it.
  await firestore.updateDocument(classPath, { deleting: true, deletionJobId: classId });
  await firestore.updateDocument(jobPath, {
    classId,
    ownerUid: uid,
    status: "running",
    phase: "deleting",
    generation: 1,
    lastError: null,
    updatedAt: new Date(),
  });

  const deleted = emptyCounts();
  try {
    const roster = await firestore.listDocuments(`${classPath}/students`);
    for (const document of roster) {
      await firestore.deleteDocument(`${classPath}/students/${document.id}`);
      deleted.students++;
    }

    for (const [collection, counter] of [
      ["attendance_sessions", "sessions"],
      ["quizzes", "quizzes"],
      ["attendance_attempts", "attempts"],
    ] as const) {
      const documents = await firestore.listDocuments(collection);
      for (const document of documents) {
        if (document.data.classId !== classId) continue;
        await firestore.deleteDocument(buildDocumentPath(collection, document.id));
        deleted[counter]++;
      }
    }

    await firestore.deleteDocument(classPath);
  } catch (error) {
    await firestore
      .updateDocument(jobPath, {
        status: "failed",
        lastError: error instanceof Error ? error.message : "Deletion failed.",
        updatedAt: new Date(),
      })
      .catch(() => undefined);
    throw error;
  }

  await firestore.updateDocument(jobPath, {
    status: "completed",
    phase: "complete",
    updatedAt: new Date(),
    deletedStudents: deleted.students,
    deletedSessions: deleted.sessions,
    deletedQuizzes: deleted.quizzes,
    deletedAttempts: deleted.attempts,
  });
  return { status: "completed", deleted };
}

function emptyCounts() {
  return { students: 0, sessions: 0, quizzes: 0, attempts: 0 };
}

function validClassId(value: unknown): string {
  if (typeof value !== "string" || !value.trim()) {
    throw new WorkerHttpError("invalid-argument", "A class is required.");
  }
  const classId = value.trim();
  if (classId.includes("/") || classId === "." || classId === "..") {
    throw new WorkerHttpError("invalid-argument", "A valid class is required.");
  }
  return classId;
}
