import 'package:flutter_test/flutter_test.dart';
import 'package:cloud_firestore/cloud_firestore.dart';

import 'package:classtrack/models/teacher_models.dart';

void main() {
  test('TeacherClass.fromMap reads class fields and defaults', () {
    final classroom = TeacherClass.fromMap('class-1', {
      'name': 'Mobile Programming',
      'semester': 'Fall 2026',
      'joinCode': 'ABCD23',
      'studentCount': 12,
      'archived': true,
    });

    expect(classroom.id, 'class-1');
    expect(classroom.name, 'Mobile Programming');
    expect(classroom.semester, 'Fall 2026');
    expect(classroom.joinCode, 'ABCD23');
    expect(classroom.studentCount, 12);
    expect(classroom.archived, isTrue);
  });

  test('classStudentFromMapParsesRosterAndTimestamp', () {
    final addedAt = DateTime(2026, 10, 3, 12);

    final student = ClassStudent.fromMap('student-1', {
      'name': 'Mona Hassan',
      'studentId': 'STU-1',
      'status': 'allowed',
      'userId': 'auth-1',
      'addedAt': Timestamp.fromDate(addedAt),
    });

    expect(student.id, 'student-1');
    expect(student.name, 'Mona Hassan');
    expect(student.studentId, 'STU-1');
    expect(student.status, 'allowed');
    expect(student.userId, 'auth-1');
    expect(student.addedAt, addedAt);
  });

  test('classStudentFromMapUsesDefaultsForMissingFields', () {
    final student = ClassStudent.fromMap('student-2', const {});

    expect(student.name, isEmpty);
    expect(student.studentId, isEmpty);
    expect(student.status, 'enrolled');
    expect(student.userId, isNull);
    expect(student.addedAt, isNull);
  });

  test('classStudentToMapSerializesAddedAt', () {
    final addedAt = DateTime(2026, 11, 4, 8, 15);
    final student = ClassStudent(
      id: 'student-3',
      name: 'Ali Nabil',
      studentId: 'STU-3',
      status: 'allowed',
      userId: 'auth-3',
      addedAt: addedAt,
    );

    final map = student.toMap();

    expect(map['name'], 'Ali Nabil');
    expect(map['studentId'], 'STU-3');
    expect(map['status'], 'allowed');
    expect(map['addedAt'], isA<Timestamp>());
    expect((map['addedAt'] as Timestamp).toDate(), addedAt);
    expect(map.containsKey('userId'), isFalse);
  });

  test('classStudentToMapOmitsAddedAtWhenNull', () {
    const student = ClassStudent(
      id: 'student-4',
      name: 'Sara Adel',
      studentId: 'STU-4',
    );

    expect(student.toMap(), {
      'name': 'Sara Adel',
      'studentId': 'STU-4',
      'status': 'enrolled',
    });
  });

  test('attendanceSessionFromMapParsesQuizSessionAndTimestamps', () {
    final createdAt = DateTime(2026, 9, 1, 10);
    final expiresAt = DateTime(2026, 9, 1, 10, 2);

    final session = AttendanceSession.fromMap('session-1', {
      'classId': 'class-1',
      'className': 'Biology',
      'semester': 'Fall',
      'mode': 'quiz',
      'radiusMeters': 125,
      'latitude': 30.1,
      'longitude': 31.2,
      'createdAt': Timestamp.fromDate(createdAt),
      'expiresAt': Timestamp.fromDate(expiresAt),
      'durationMinutes': 2,
      'studentCount': 18,
      'teacherId': 'teacher-1',
      'quizId': 'quiz-1',
      'archived': true,
    });

    expect(session.id, 'session-1');
    expect(session.classId, 'class-1');
    expect(session.mode, SessionMode.quiz);
    expect(session.radius, 125);
    expect(session.createdAt, createdAt);
    expect(session.expiresAt, expiresAt);
    expect(session.teacherId, 'teacher-1');
    expect(session.quizId, 'quiz-1');
    expect(session.archived, isTrue);
  });

  test('attendanceSessionFromMapParsesPunchInSession', () {
    final createdAt = DateTime(2026, 9, 2, 9);
    final expiresAt = DateTime(2026, 9, 2, 9, 2);

    final session = AttendanceSession.fromMap('session-2', {
      'classId': 'class-2',
      'mode': 'punchIn',
      'createdAt': createdAt,
      'expiresAt': expiresAt,
      'status': 'active',
    });

    expect(session.mode, SessionMode.punchIn);
    expect(session.startTime, createdAt);
    expect(session.expiryTime, expiresAt);
    expect(session.status, 'active');
  });

  test('attendanceSessionFromMapUsesDefaultsAndEpochForMissingDates', () {
    final session = AttendanceSession.fromMap('session-3', {
      'closed': true,
    });

    expect(session.classId, isEmpty);
    expect(session.mode, SessionMode.punchIn);
    expect(session.radiusMeters, 50);
    expect(session.latitude, 0);
    expect(session.longitude, 0);
    expect(session.durationMinutes, 2);
    expect(session.studentCount, 0);
    expect(session.createdAt, DateTime.fromMillisecondsSinceEpoch(0));
    expect(session.expiresAt, DateTime.fromMillisecondsSinceEpoch(0));
    expect(session.closed, isTrue);
    expect(session.status, 'closed');
    expect(session.archived, isFalse);
  });

  test('attendanceSessionToMapSerializesDatesAndClosedStatus', () {
    final createdAt = DateTime(2026, 9, 3, 11);
    final expiresAt = DateTime(2026, 9, 3, 11, 2);
    final session = AttendanceSession(
      id: 'session-4',
      classId: 'class-4',
      className: 'Chemistry',
      semester: 'Fall',
      mode: SessionMode.quiz,
      radiusMeters: 75,
      latitude: 30.0,
      longitude: 31.0,
      createdAt: createdAt,
      expiresAt: expiresAt,
      teacherId: 'teacher-4',
      status: 'active',
      closed: true,
      quizId: 'quiz-4',
      archived: true,
    );

    final map = session.toMap();

    expect(map['mode'], 'quiz');
    expect(map['createdAt'], isA<Timestamp>());
    expect((map['createdAt'] as Timestamp).toDate(), createdAt);
    expect((map['expiresAt'] as Timestamp).toDate(), expiresAt);
    expect(map['closed'], isTrue);
    expect(map['status'], 'closed');
    expect(map['quizId'], 'quiz-4');
    expect(map['archived'], isTrue);
  });

  test('quizQuestionToMapWritesMultipleChoiceFields', () {
    const question = QuizQuestion(
      question: 'Choose the correct answer',
      options: ['A', 'B', 'C'],
      correctIndex: 1,
    );

    expect(question.toMap(), {
      'question': 'Choose the correct answer',
      'type': 'multipleChoice',
      'options': ['A', 'B', 'C'],
      'correctIndex': 1,
    });
  });

  test('quizQuestionToMapOmitsMultipleChoiceFieldsForOtherTypes', () {
    const questions = [
      QuizQuestion(
        question: 'The Earth is round.',
        type: QuizQuestionType.trueFalse,
        correctAnswer: 'True',
      ),
      QuizQuestion(
        question: 'Define gravity.',
        type: QuizQuestionType.definition,
        correctAnswer: 'Attraction between masses',
      ),
    ];

    for (final question in questions) {
      final map = question.toMap();
      expect(map['type'], question.type.name);
      expect(map['correctAnswer'], question.correctAnswer);
      expect(map.containsKey('options'), isFalse);
      expect(map.containsKey('correctIndex'), isFalse);
    }
  });
}
