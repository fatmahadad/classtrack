import {describe, expect, it, vi} from 'vitest';
import {WorkerHttpError} from '../src/errors';
import {submitQuizAttendance} from '../src/submit-quiz-attendance';

const quizQuestions = Array.from({length: 5}, (_, index) => ({
  question: `Question ${index + 1}`,
  options: ['A', 'B', 'C', 'D'],
  correctIndex: index % 4,
}));
const input = {
  sessionId: 'session-1', answers: [0, 1, 2, 3, 0],
  latitude: 30, longitude: 31, accuracyMeters: 0,
};

function makeStore({
  session = {},
  quiz = {classId: 'class-1', format: 'assignment-five-mcq', questions: quizQuestions},
  createRejected = async () => undefined,
}: {
  session?: Record<string, unknown>;
  quiz?: Record<string, unknown> | null;
  createRejected?: (...args: unknown[]) => Promise<void>;
} = {}) {
  const getDocument = vi.fn(async (path: string) => {
    if (path === 'attendance_sessions/session-1') return {
      classId: 'class-1', latitude: 30, longitude: 31,
      radiusMeters: 100, expiresAt: new Date('2026-12-13T00:05:00Z'),
      mode: 'quiz', quizId: 'quiz-1', ...session,
    };
    if (path === 'users/student-1') return {studentId: 'S-1', name: 'Student'};
    if (path === 'classrooms/class-1/students/S-1') {
      return {userId: 'student-1', studentId: 'S-1', name: 'Student'};
    }
    if (path === 'quizzes/quiz-1') return quiz;
    return null;
  });
  const createDocumentIfClassOpen = vi.fn(async () => undefined);
  const createRejectedAttemptIfClassOpen = vi.fn(createRejected);
  return {getDocument, createDocumentIfClassOpen, createRejectedAttemptIfClassOpen};
}

describe('assignment five-MCQ quiz submission', () => {
  const now = new Date('2026-12-13T00:00:00Z');

  it('accepts exactly five MCQ answers, grades out of five, and persists the final record', async () => {
    const store = makeStore({session: {assignmentQuiz: true}});
    await expect(submitQuizAttendance(input, 'student-1', store, now))
      .resolves.toMatchObject({status: 'present', score: 5, scoreTotal: 5});
    expect(store.createDocumentIfClassOpen).toHaveBeenCalledWith(
      'class-1', 'attendance_records/session-1_student-1',
      expect.objectContaining({score: 5, scoreTotal: 5, status: 'present'}),
      ['submittedAt'],
    );
  });

  it('rejects wrong question count on the backend for assignment format', async () => {
    const store = makeStore({
      session: {assignmentQuiz: true},
      quiz: {classId: 'class-1', format: 'assignment-five-mcq', questions: quizQuestions.slice(1)},
    });
    await expect(submitQuizAttendance(input, 'student-1', store, now))
      .rejects.toMatchObject({code: 'failed-precondition'});
    expect(store.createDocumentIfClassOpen).not.toHaveBeenCalled();
  });

  it('rejects missing or out-of-range answers on the backend', async () => {
    const store = makeStore({session: {assignmentQuiz: true}});
    await expect(submitQuizAttendance({...input, answers: [0, 1, 2, 3]}, 'student-1', store, now))
      .rejects.toMatchObject({code: 'invalid-argument'});
    await expect(submitQuizAttendance({...input, answers: [0, 1, 2, 3, 4]}, 'student-1', store, now))
      .rejects.toMatchObject({code: 'invalid-argument'});
  });

  it('keeps flexible quiz question types/counts supported', async () => {
    const questions = [
      {question: 'MCQ', options: ['A', 'B'], correctIndex: 1},
      {question: 'True?', type: 'trueFalse', correctAnswer: 'true'},
    ];
    const store = makeStore({
      session: {assignmentQuiz: false},
      quiz: {classId: 'class-1', format: 'flexible', questions},
    });
    await expect(submitQuizAttendance({
      ...input, answers: [1, true],
    }, 'student-1', store, now)).resolves.toMatchObject({scoreTotal: 2});
  });

  it('persists an outside-radius rejection separately from the final attendance record', async () => {
    const store = makeStore({
      session: {assignmentQuiz: true},
    });
    await expect(submitQuizAttendance({
      ...input, latitude: 30.01,
    }, 'student-1', store, now)).rejects.toBeInstanceOf(WorkerHttpError);
    expect(store.createRejectedAttemptIfClassOpen).toHaveBeenCalledWith(
      'class-1', 'attendance_attempts/session-1_student-1',
      expect.objectContaining({status: 'rejected', reason: 'outside-attendance-area'}),
      ['attemptedAt'],
    );
    expect(store.createDocumentIfClassOpen).not.toHaveBeenCalled();
  });
});
