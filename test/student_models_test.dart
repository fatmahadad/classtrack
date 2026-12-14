import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:classtrack/models/student_models.dart';
import 'package:classtrack/models/teacher_models.dart';

void main() {
  test('studentAttendanceRecordFromMapConvertsFirestoreTimestamp', () {
    final submittedAt = DateTime(2026, 12, 12, 9, 30);

    final record = StudentAttendanceRecord.fromMap('record-1', {
      'sessionId': 'session-1',
      'className': 'Physics',
      'mode': 'quiz',
      'status': 'present',
      'submittedAt': Timestamp.fromDate(submittedAt),
      'distanceMeters': 8.4,
      'score': 4,
      'scoreTotal': 5,
      'needsGrading': false,
    });

    expect(record.id, 'record-1');
    expect(record.submittedAt, submittedAt);
    expect(record.mode, SessionMode.quiz);
    expect(record.distanceMeters, 8.4);
    expect(record.score, 4);
    expect(record.scoreTotal, 5);
  });

  test('studentAttendanceRecordFromMapAcceptsDateTimeAndNumericFields', () {
    final submittedAt = DateTime(2026, 12, 11, 14, 5);

    final record = StudentAttendanceRecord.fromMap('record-2', {
      'submittedAt': submittedAt,
      'distanceMeters': 12,
      'score': 3.0,
      'scoreTotal': 5.0,
    });

    expect(record.submittedAt, submittedAt);
    expect(record.distanceMeters, 12.0);
    expect(record.score, 3);
    expect(record.scoreTotal, 5);
  });

  test('studentAttendanceRecordFromMapUsesDefaultsForMissingFields', () {
    final record = StudentAttendanceRecord.fromMap('record-3', {
      'submittedAt': DateTime(2026, 1, 1),
    });

    expect(record.sessionId, isEmpty);
    expect(record.className, 'Class');
    expect(record.mode, SessionMode.punchIn);
    expect(record.status, 'pending');
    expect(record.distanceMeters, isNull);
    expect(record.score, isNull);
    expect(record.scoreTotal, isNull);
    expect(record.needsGrading, isFalse);
  });

  test('studentAttendanceRecordFromMapUsesCurrentTimeWhenSubmittedAtMissing',
      () {
    final beforeParse = DateTime.now();

    final record = StudentAttendanceRecord.fromMap('record-4', const {});

    final afterParse = DateTime.now();
    expect(
      record.submittedAt.isBefore(beforeParse),
      isFalse,
    );
    expect(
      record.submittedAt.isAfter(afterParse),
      isFalse,
    );
  });

  test('studentAttendanceOutcomeIsPresentOnlyForPresentStatus', () {
    const present = StudentAttendanceOutcome(status: 'present');
    const rejected = StudentAttendanceOutcome(status: 'rejected');
    const pending = StudentAttendanceOutcome(status: 'pending');

    expect(present.isPresent, isTrue);
    expect(rejected.isPresent, isFalse);
    expect(pending.isPresent, isFalse);
  });
}
