import {describe, expect, it, vi} from 'vitest';
import {deleteClass} from '../src/delete-class';

function makeStore({
  role = 'teacher',
  classroom = {ownerId: 'teacher-1', name: 'Class'},
  job = null as Record<string, unknown> | null,
  collections = {} as Record<string, Array<{id: string; data: Record<string, unknown>}>>,
} = {}) {
  const deleted: string[] = [];
  const updated: Array<{path: string; fields: Record<string, unknown>}> = [];
  const getDocument = vi.fn(async (path: string) => {
    if (path === 'users/teacher-1') return {role};
    if (path === 'classrooms/class-1') return classroom;
    if (path === 'class_deletion_jobs/class-1') return job;
    return null;
  });
  const listDocuments = vi.fn(async (path: string) => {
    if (path === 'classrooms/class-1/students') {
      return collections.roster ?? [];
    }
    return collections[path] ?? [];
  });
  const updateDocument = vi.fn(async (path: string, fields: Record<string, unknown>) => {
    updated.push({path, fields});
  });
  const deleteDocument = vi.fn(async (path: string) => {
    deleted.push(path);
  });
  return {getDocument, listDocuments, updateDocument, deleteDocument, deleted, updated};
}

describe('class deletion', () => {
  it('deletes the class, roster, sessions, quizzes and rejected attempts', async () => {
    const store = makeStore({
      collections: {
        roster: [{id: 'S1', data: {studentId: 'S1'}}, {id: 'S2', data: {studentId: 'S2'}}],
        attendance_sessions: [
          {id: 'session-1', data: {classId: 'class-1'}},
          {id: 'session-2', data: {classId: 'class-2'}},
        ],
        quizzes: [{id: 'quiz-1', data: {classId: 'class-1'}}],
        attendance_attempts: [{id: 'attempt-1', data: {classId: 'class-1'}}],
      },
    });

    const result = await deleteClass({classId: 'class-1'}, 'teacher-1', store);

    expect(result).toEqual({
      status: 'completed',
      deleted: {students: 2, sessions: 1, quizzes: 1, attempts: 1},
    });
    expect(store.deleted).toEqual([
      'classrooms/class-1/students/S1',
      'classrooms/class-1/students/S2',
      'attendance_sessions/session-1',
      'quizzes/quiz-1',
      'attendance_attempts/attempt-1',
      'classrooms/class-1',
    ]);
    // The class is fenced before anything is removed, and the job records it.
    expect(store.updated[0]).toMatchObject({
      path: 'classrooms/class-1',
      fields: {deleting: true, deletionJobId: 'class-1'},
    });
    expect(store.updated.at(-1)).toMatchObject({
      path: 'class_deletion_jobs/class-1',
      fields: {status: 'completed', phase: 'complete'},
    });
  });

  it('keeps accepted attendance records', async () => {
    const store = makeStore({collections: {}});
    await deleteClass({classId: 'class-1'}, 'teacher-1', store);
    expect(store.deleted.some((path) => path.startsWith('attendance_records/'))).toBe(false);
  });

  it('refuses a teacher who does not own the class', async () => {
    const store = makeStore({classroom: {ownerId: 'someone-else', name: 'Class'}});
    await expect(deleteClass({classId: 'class-1'}, 'teacher-1', store))
      .rejects.toMatchObject({code: 'permission-denied'});
    expect(store.deleteDocument).not.toHaveBeenCalled();
  });

  it('refuses a student account', async () => {
    const store = makeStore({role: 'student'});
    await expect(deleteClass({classId: 'class-1'}, 'teacher-1', store))
      .rejects.toMatchObject({code: 'permission-denied'});
    expect(store.deleteDocument).not.toHaveBeenCalled();
  });

  it('reports a finished deletion when the class is already gone', async () => {
    const store = makeStore({classroom: null as never, job: {status: 'completed'}});
    await expect(deleteClass({classId: 'class-1'}, 'teacher-1', store))
      .resolves.toMatchObject({status: 'already-completed'});
  });

  it('reports a missing class', async () => {
    const store = makeStore({classroom: null as never});
    await expect(deleteClass({classId: 'class-1'}, 'teacher-1', store))
      .rejects.toMatchObject({code: 'not-found'});
  });

  it('marks the job failed when a step throws', async () => {
    const store = makeStore();
    store.deleteDocument.mockRejectedValueOnce(new Error('permission denied'));
    await expect(deleteClass({classId: 'class-1'}, 'teacher-1', store)).rejects.toThrow();
    expect(store.updated.at(-1)).toMatchObject({
      path: 'class_deletion_jobs/class-1',
      fields: {status: 'failed'},
    });
  });
});
