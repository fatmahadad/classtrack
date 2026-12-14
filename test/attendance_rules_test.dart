import 'package:classtrack/core/utils/attendance_rules.dart';
import 'package:classtrack/models/teacher_models.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('radius check', () {
    test('includes the exact radius boundary and rejects anything beyond it',
        () {
      expect(
        isWithinAttendanceRadius(distanceMeters: 50, radiusMeters: 50),
        isTrue,
      );
      expect(
        isWithinAttendanceRadius(distanceMeters: 50.001, radiusMeters: 50),
        isFalse,
      );
      expect(
        isWithinAttendanceRadius(
          distanceMeters: 70,
          radiusMeters: 50,
          accuracyMeters: 20,
        ),
        isTrue,
      );
    });
  });

  group('session expiry', () {
    final now = DateTime.utc(2026, 10, 4, 0, 0, 0);

    test('accepts a session that expires in the future', () {
      expect(
        isSessionExpired(
          now: now,
          expiresAt: now.add(const Duration(minutes: 5)),
        ),
        isFalse,
      );
    });

    test('expires a session at its expiry instant and after it', () {
      expect(isSessionExpired(now: now, expiresAt: now), isTrue);
      expect(
        isSessionExpired(
          now: now,
          expiresAt: now.subtract(const Duration(minutes: 1)),
        ),
        isTrue,
      );
    });

    test('expires a closed session and a session without an expiry', () {
      expect(
        isSessionExpired(
          now: now,
          expiresAt: now.add(const Duration(minutes: 5)),
          closed: true,
        ),
        isTrue,
      );
      expect(isSessionExpired(now: now), isTrue);
    });
  });

  group('one record per student', () {
    test('keys the record by session and student', () {
      expect(
        attendanceRecordId(sessionId: 'session-1', userId: 'verified-user'),
        'session-1_verified-user',
      );
    });

    test('gives the same student the same key on every attempt', () {
      expect(
        attendanceRecordId(sessionId: 'session-1', userId: 'verified-user'),
        attendanceRecordId(sessionId: 'session-1', userId: 'verified-user'),
      );
    });

    test('keeps different students and different sessions apart', () {
      expect(
        attendanceRecordId(sessionId: 'session-1', userId: 'student-a'),
        isNot(attendanceRecordId(sessionId: 'session-1', userId: 'student-b')),
      );
      expect(
        attendanceRecordId(sessionId: 'session-1', userId: 'student-a'),
        isNot(attendanceRecordId(sessionId: 'session-2', userId: 'student-a')),
      );
    });
  });

  group('quiz score out of five', () {
    final questions = List.generate(
      5,
      (index) => QuizQuestion(
        question: 'Question ${index + 1}',
        options: const ['A', 'B', 'C', 'D'],
        correctIndex: index % 4,
      ),
    );

    test('scores five out of five when every answer is correct', () {
      expect(gradeQuizScore(questions, [0, 1, 2, 3, 0]), 5);
      expect(questions.length, 5);
    });

    test('scores only the correct answers', () {
      expect(gradeQuizScore(questions, [0, 1, 2, 3, 1]), 4);
      expect(gradeQuizScore(questions, [1, 1, 0, 0, 0]), 2);
      expect(gradeQuizScore(questions, [null, null, null, null, null]), 0);
    });
  });
}
