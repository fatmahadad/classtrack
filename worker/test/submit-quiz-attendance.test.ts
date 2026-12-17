import {describe, expect, it, vi} from 'vitest';
import {WorkerHttpError} from '../src/errors';
import {LATE_SUBMISSION_GRACE_MS, submitQuizAttendance} from '../src/submit-quiz-attendance';

const quizQuestions = Array.from({length: 5}, (_, index) => ({
  question: `Question ${index + 1}`,
  options: ['A', 'B', 'C', 'D'],
  correctIndex: index % 4,
}));
const input = {
  sessionId: 'session-1', answers: [0, 1, 2, 3, 0],
  latitude: 30, longitude: 31, accuracyMeters: 0,
};
const sessionExpiresAt = new Date('2026-12-13T00:05:00Z');

function makeStore({
  session = {},
  quiz = {classId: 'class-1', format: 'assignment-five-mcq', questions: quizQuestions},
  attempt = null as Record<string, unknown> | null,
  createRejected = async () => undefined,
}: {
  session?: Record<string, unknown>;
  quiz?: Record<string, unknown> | null;
  attempt?: Record<string, unknown> | null;
  createRejected?: (...args: unknown[]) => Promise<void>;
} = {}) {
  const getDocument = vi.fn(async (path: string) => {
    if (path === 'attendance_sessions/session-1') return {
      classId: 'class-1', latitude: 30, longitude: 31,
      radiusMeters: 100, expiresAt: sessionExpiresAt,
      mode: 'quiz', quizId: 'quiz-1', ...session,
    };
    if (path === 'users/student-1') return {studentId: 'S-1', name: 'Student'};
    if (path === 'classrooms/class-1/students/S-1') {
      return {userId: 'student-1', studentId: 'S-1', name: 'Student'};
    }
    if (path === 'quizzes/quiz-1') return quiz;
    if (path === 'quiz_attempts/session-1_student-1') return attempt;
    return null;
  });
  const createDocumentIfClassOpen = vi.fn(async () => undefined);
  const createRejectedAttemptIfClassOpen = vi.fn(createRejected);
  return {getDocument, createDocumentIfClassOpen, createRejectedAttemptIfClassOpen};
}

function openedAttempt(openedAt = new Date('2026-12-13T00:01:00Z')) {
  return {sessionId: 'session-1', userId: 'student-1', status: 'opened', openedAt};
}

describe('quiz submission', () => {
  const now = new Date('2026-12-13T00:00:00Z');

  it('accepts five MCQ answers, grades out of five, and persists the final record', async () => {
    const store = makeStore({session: {assignmentQuiz: true}});
    await expect(submitQuizAttendance(input, 'student-1', store, now))
      .resolves.toMatchObject({
        status: 'present', score: 5, scoreTotal: 5, needsGrading: false, expired: false,
      });
    expect(store.createDocumentIfClassOpen).toHaveBeenCalledWith(
      'class-1', 'attendance_records/session-1_student-1',
      expect.objectContaining({score: 5, scoreTotal: 5, status: 'present', answeredCount: 5}),
      ['submittedAt'],
    );
  });

  it('accepts a longer mixed quiz and keeps the score out of the question count', async () => {
    const questions = [
      {question: 'MCQ 1', options: ['A', 'B', 'C', 'D'], correctIndex: 0},
      {question: 'MCQ 2', options: ['A', 'B', 'C', 'D'], correctIndex: 1},
      {question: 'True?', type: 'trueFalse', correctAnswer: 'true'},
      {question: 'False?', type: 'trueFalse', correctAnswer: 'false'},
      {question: 'Write it', type: 'definition', correctAnswer: 'mitochondria'},
      {question: 'MCQ 3', options: ['A', 'B', 'C'], correctIndex: 2},
      {question: 'MCQ 4', options: ['A', 'B'], correctIndex: 1},
    ];
    const store = makeStore({
      session: {assignmentQuiz: true},
      quiz: {classId: 'class-1', format: 'assignment-five-mcq', questions},
    });
    const answers = [0, 1, true, false, 'the mitochondria', 2, 1];
    const result = await submitQuizAttendance({...input, answers}, 'student-1', store, now);
    // The six objective questions count immediately; the written one waits.
    expect(result).toMatchObject({
      status: 'present', score: 6, scoreTotal: 7, autoScore: 6, autoTotal: 6,
      writtenTotal: 1, writtenScore: null, needsGrading: true, answeredCount: 7,
    });
    expect(store.createDocumentIfClassOpen).toHaveBeenCalledWith(
      'class-1', 'attendance_records/session-1_student-1',
      expect.objectContaining({
        score: 6, scoreTotal: 7, autoScore: 6, writtenTotal: 1, writtenScore: null,
        needsGrading: true, answers,
      }),
      ['submittedAt'],
    );
  });

  it('rejects missing or out-of-range answers before the deadline', async () => {
    const store = makeStore({session: {assignmentQuiz: true}});
    await expect(submitQuizAttendance({...input, answers: [0, 1, 2, 3]}, 'student-1', store, now))
      .rejects.toMatchObject({code: 'invalid-argument'});
    await expect(submitQuizAttendance({...input, answers: [0, 1, 2, 3, 4]}, 'student-1', store, now))
      .rejects.toMatchObject({code: 'invalid-argument'});
    await expect(submitQuizAttendance({
      ...input, answers: [0, 1, 2, 3, null],
    }, 'student-1', store, now)).rejects.toMatchObject({code: 'invalid-argument'});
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
    }, 'student-1', store, now)).resolves.toMatchObject({scoreTotal: 2, needsGrading: false});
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

describe('quiz submission after the countdown runs out', () => {
  const deadline = sessionExpiresAt.getTime();
  const justAfterDeadline = new Date(deadline + 2_000);

  it('records a partial score for the answers that were given', async () => {
    const store = makeStore({attempt: openedAttempt()});
    const result = await submitQuizAttendance({
      ...input, answers: [0, 1, null, null, null],
    }, 'student-1', store, justAfterDeadline);
    expect(result).toMatchObject({
      status: 'present', score: 2, scoreTotal: 5, answeredCount: 2, expired: true,
    });
    expect(store.createDocumentIfClassOpen).toHaveBeenCalledWith(
      'class-1', 'attendance_records/session-1_student-1',
      expect.objectContaining({
        score: 2, scoreTotal: 5, answeredCount: 2, expired: true, status: 'present',
      }),
      ['submittedAt'],
    );
  });

  it('refuses a late submission when the quiz was never opened', async () => {
    const store = makeStore({attempt: null});
    await expect(submitQuizAttendance({
      ...input, answers: [0, null, null, null, null],
    }, 'student-1', store, justAfterDeadline)).rejects.toMatchObject({code: 'deadline-exceeded'});
    expect(store.createDocumentIfClassOpen).not.toHaveBeenCalled();
  });

  it('refuses a late submission when the quiz was opened after the deadline', async () => {
    const store = makeStore({attempt: openedAttempt(new Date(deadline + 500))});
    await expect(submitQuizAttendance({
      ...input, answers: [0, null, null, null, null],
    }, 'student-1', store, justAfterDeadline)).rejects.toMatchObject({code: 'deadline-exceeded'});
  });

  it('refuses a late submission once the grace window has passed', async () => {
    const store = makeStore({attempt: openedAttempt()});
    const tooLate = new Date(deadline + LATE_SUBMISSION_GRACE_MS + 1_000);
    await expect(submitQuizAttendance({
      ...input, answers: [0, null, null, null, null],
    }, 'student-1', store, tooLate)).rejects.toMatchObject({code: 'deadline-exceeded'});
  });

  it('refuses a late submission that carries no answers at all', async () => {
    const store = makeStore({attempt: openedAttempt()});
    await expect(submitQuizAttendance({
      ...input, answers: [null, null, null, null, null],
    }, 'student-1', store, justAfterDeadline)).rejects.toMatchObject({code: 'invalid-argument'});
    expect(store.createDocumentIfClassOpen).not.toHaveBeenCalled();
  });
});
