import {describe, expect, it, vi} from 'vitest';
import {startQuiz} from '../src/start-quiz';

const fiveMcq = Array.from({length: 5}, (_, index) => ({
  question: `Question ${index + 1}`,
  options: ['A', 'B', 'C', 'D'],
  correctIndex: 0,
}));
const now = new Date('2026-12-13T00:00:00Z');

function store(quiz: Record<string, unknown>) {
  return {
    getDocument: vi.fn(async (path: string) => {
      if (path === 'attendance_sessions/session') return {
        classId: 'class', mode: 'quiz', quizId: 'quiz', assignmentQuiz: true,
        latitude: 30, longitude: 31, radiusMeters: 100,
        expiresAt: new Date('2026-12-13T00:05:00Z'),
      };
      if (path === 'users/student') return {studentId: 'S1'};
      if (path === 'classrooms/class/students/S1') return {userId: 'student', studentId: 'S1'};
      if (path === 'quizzes/quiz') return quiz;
      return null;
    }),
    createDocumentIfClassOpen: vi.fn(async () => undefined),
  };
}

describe('startQuiz assignment validation', () => {
  const request = {sessionId: 'session', latitude: 30, longitude: 31, accuracyMeters: 0};

  it('opens an assignment quiz only when it is five MCQ', async () => {
    const firestore = store({classId: 'class', format: 'assignment-five-mcq', questions: fiveMcq});
    await expect(startQuiz(request, 'student', firestore, now)).resolves.toEqual({status: 'opened'});
  });

  it('rejects an invalid assignment quiz before creating an attempt', async () => {
    const firestore = store({classId: 'class', format: 'assignment-five-mcq', questions: fiveMcq.slice(1)});
    await expect(startQuiz(request, 'student', firestore, now))
      .rejects.toMatchObject({code: 'failed-precondition'});
    expect(firestore.createDocumentIfClassOpen).not.toHaveBeenCalled();
  });
});
