import 'package:cloud_firestore/cloud_firestore.dart';

import 'teacher_models.dart';

class EnrolledClass {
  const EnrolledClass({
    required this.id,
    required this.name,
    required this.semester,
    required this.joinCode,
    required this.teacherName,
  });

  final String id;
  final String name;
  final String semester;
  final String joinCode;
  final String teacherName;
}

class ActiveStudentSession {
  const ActiveStudentSession({
    required this.session,
    required this.teacherName,
  });

  final AttendanceSession session;
  final String teacherName;
}

class StudentAttendanceRecord {
  const StudentAttendanceRecord({
    required this.id,
    required this.sessionId,
    required this.className,
    required this.mode,
    required this.status,
    required this.submittedAt,
    this.distanceMeters,
    this.score,
    this.scoreTotal,
    this.needsGrading = false,
  });

  final String id;
  final String sessionId;
  final String className;
  final SessionMode mode;
  final String status;
  final DateTime submittedAt;
  final double? distanceMeters;
  final int? score;
  final int? scoreTotal;
  final bool needsGrading;

  factory StudentAttendanceRecord.fromMap(
    String id,
    Map<String, dynamic> map,
  ) {
    final timestamp = map['submittedAt'];
    final submittedAt = timestamp is Timestamp
        ? timestamp.toDate()
        : timestamp is DateTime
            ? timestamp
            : DateTime.now();
    return StudentAttendanceRecord(
      id: id,
      sessionId: map['sessionId'] as String? ?? '',
      className: map['className'] as String? ?? 'Class',
      mode: map['mode'] == 'quiz' ? SessionMode.quiz : SessionMode.punchIn,
      status: map['status'] as String? ?? 'pending',
      submittedAt: submittedAt,
      distanceMeters: (map['distanceMeters'] as num?)?.toDouble(),
      score: (map['score'] as num?)?.toInt(),
      scoreTotal: (map['scoreTotal'] as num?)?.toInt(),
      needsGrading: map['needsGrading'] as bool? ?? false,
    );
  }
}

class StudentAttendanceOutcome {
  const StudentAttendanceOutcome({
    required this.status,
    this.distanceMeters,
    this.score,
    this.scoreTotal,
    this.autoScore,
    this.autoTotal,
    this.writtenTotal = 0,
    this.writtenScore,
    this.needsGrading = false,
    this.answeredCount,
    this.expired = false,
    this.message,
  });

  final String status;
  final double? distanceMeters;

  /// Points that count now: the auto-graded part, plus the written part once
  /// the teacher has marked it.
  final int? score;
  final int? scoreTotal;
  final int? autoScore;
  final int? autoTotal;
  final int writtenTotal;
  final int? writtenScore;
  final bool needsGrading;
  final int? answeredCount;

  /// True when the countdown ran out and only the answered questions counted.
  final bool expired;
  final String? message;

  bool get isPresent => status == 'present';
}
