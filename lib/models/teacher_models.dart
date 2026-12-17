import 'package:cloud_firestore/cloud_firestore.dart';

enum SessionMode { punchIn, quiz }

class TeacherClass {
  const TeacherClass(
      {required this.id,
      required this.name,
      required this.semester,
      required this.joinCode,
      this.studentCount = 0,
      this.archived = false,
      this.deleting = false});
  final String id, name, semester, joinCode;
  final int studentCount;
  final bool archived;
  final bool deleting;
  factory TeacherClass.fromMap(String id, Map<String, dynamic> map) =>
      TeacherClass(
          id: id,
          name: map['name'] as String? ?? '',
          semester: map['semester'] as String? ?? '',
          joinCode: map['joinCode'] as String? ?? '',
          studentCount: (map['studentCount'] as num?)?.toInt() ?? 0,
          archived: map['archived'] as bool? ?? false,
          deleting: map['deleting'] as bool? ?? false);
}

class ClassDeletionJob {
  const ClassDeletionJob(
      {required this.status, required this.phase, this.lastError});
  final String status;
  final String phase;
  final String? lastError;

  factory ClassDeletionJob.fromMap(Map<String, dynamic> map) =>
      ClassDeletionJob(
        status: map['status'] as String? ?? 'pending',
        phase: map['phase'] as String? ?? 'starting',
        lastError: map['lastError'] as String?,
      );
}

class ClassStudent {
  const ClassStudent(
      {required this.id,
      required this.name,
      required this.studentId,
      this.status = 'enrolled',
      this.userId,
      this.addedAt});
  final String id, name, studentId;
  final String status;
  final String? userId;
  final DateTime? addedAt;

  factory ClassStudent.fromMap(String id, Map<String, dynamic> map) =>
      ClassStudent(
          id: id,
          name: map['name'] as String? ?? '',
          studentId: map['studentId'] as String? ?? '',
          status: map['status'] as String? ?? 'enrolled',
          userId: map['userId'] as String?,
          addedAt: _timestampToDate(map['addedAt']));

  Map<String, dynamic> toMap() => {
        'name': name,
        'studentId': studentId,
        'status': status,
        if (addedAt != null) 'addedAt': Timestamp.fromDate(addedAt!),
      };
}

DateTime? _timestampToDate(Object? value) => switch (value) {
      Timestamp timestamp => timestamp.toDate(),
      DateTime date => date,
      _ => null,
    };

class AttendanceSession {
  const AttendanceSession(
      {required this.id,
      required this.classId,
      required this.className,
      required this.semester,
      required this.mode,
      required this.radiusMeters,
      required this.latitude,
      required this.longitude,
      required this.createdAt,
      required this.expiresAt,
      this.durationMinutes = 2,
      this.studentCount = 0,
      this.closed = false,
      this.teacherId = '',
      this.status = 'active',
      this.quizId,
      this.assignmentQuiz = false,
      this.archived = false});
  final String id, classId, className, semester;
  final SessionMode mode;
  final int radiusMeters;
  final double latitude, longitude;
  final DateTime createdAt, expiresAt;
  final int durationMinutes;
  final int studentCount;
  final bool closed;
  final String teacherId;
  final String status;
  final String? quizId;
  final bool assignmentQuiz;
  final bool archived;

  int get radius => radiusMeters;
  DateTime get startTime => createdAt;
  DateTime get expiryTime => expiresAt;

  factory AttendanceSession.fromMap(String id, Map<String, dynamic> map) {
    DateTime date(Object? value) => switch (value) {
          DateTime date => date,
          Timestamp timestamp => timestamp.toDate(),
          _ => DateTime.fromMillisecondsSinceEpoch(0),
        };
    final closed = map['closed'] as bool? ?? false;
    return AttendanceSession(
        id: id,
        classId: map['classId'] as String? ?? '',
        className: map['className'] as String? ?? '',
        semester: map['semester'] as String? ?? '',
        mode: map['mode'] == 'quiz' ? SessionMode.quiz : SessionMode.punchIn,
        radiusMeters: (map['radiusMeters'] as num?)?.toInt() ?? 50,
        latitude: (map['latitude'] as num?)?.toDouble() ?? 0,
        longitude: (map['longitude'] as num?)?.toDouble() ?? 0,
        createdAt: date(map['createdAt']),
        expiresAt: date(map['expiresAt']),
        durationMinutes: (map['durationMinutes'] as num?)?.toInt() ?? 2,
        studentCount: (map['studentCount'] as num?)?.toInt() ?? 0,
        closed: closed,
        teacherId: map['teacherId'] as String? ?? '',
        status: map['status'] as String? ?? (closed ? 'closed' : 'active'),
        quizId: map['quizId'] as String?,
        assignmentQuiz: map['assignmentQuiz'] as bool? ?? false,
        archived: map['archived'] as bool? ?? false);
  }

  Map<String, dynamic> toMap() => {
        'classId': classId,
        'className': className,
        'semester': semester,
        'teacherId': teacherId,
        'mode': mode == SessionMode.quiz ? 'quiz' : 'punchIn',
        'radiusMeters': radiusMeters,
        'durationMinutes': durationMinutes,
        'latitude': latitude,
        'longitude': longitude,
        'createdAt': Timestamp.fromDate(createdAt),
        'expiresAt': Timestamp.fromDate(expiresAt),
        'studentCount': studentCount,
        'closed': closed,
        'status': closed ? 'closed' : status,
        'quizId': quizId,
        'assignmentQuiz': assignmentQuiz,
        'archived': archived,
      };
}

class SessionSubmission {
  const SessionSubmission(
      {required this.id,
      required this.name,
      required this.studentId,
      required this.status,
      this.recordId = '',
      this.distanceMeters,
      this.score,
      this.scoreTotal,
      this.autoScore,
      this.autoTotal,
      this.writtenTotal = 0,
      this.writtenScore,
      this.answers = const [],
      this.needsGrading = false,
      this.answeredCount,
      this.expired = false,
      this.submittedAt});
  final String id, name, studentId, status;
  final String recordId;
  final double? distanceMeters;
  final int? score;
  final int? scoreTotal;
  final int? autoScore;
  final int? autoTotal;
  final int writtenTotal;
  final int? writtenScore;
  final List<Object?> answers;
  final bool needsGrading;
  final int? answeredCount;

  /// True when the countdown ran out and only the answered questions counted.
  final bool expired;
  final DateTime? submittedAt;
}

/// Live submissions for one session, plus whether the rejected-attempts
/// query could be read at all.
///
/// The attendance_attempts rule only allows reads that can be proven for the
/// document's own classId, which a query cannot do, so that query can be
/// refused while accepted attendance is perfectly readable. This flag lets the
/// screen show accepted attendance and say the rejected attempts are missing.
class SessionSubmissionsSnapshot {
  const SessionSubmissionsSnapshot({
    required this.submissions,
    this.rejectedUnavailable = false,
  });

  final List<SessionSubmission> submissions;
  final bool rejectedUnavailable;
}

enum QuizQuestionType { multipleChoice, trueFalse, definition }

class QuizQuestion {
  const QuizQuestion({
    required this.question,
    this.type = QuizQuestionType.multipleChoice,
    this.options = const [],
    this.correctIndex,
    this.correctAnswer,
  });
  final String question;
  String get text => question;
  final List<String> options;
  final int? correctIndex;
  final String? correctAnswer;
  final QuizQuestionType type;

  Map<String, dynamic> toMap() => {
        'question': question,
        'type': type.name,
        if (type == QuizQuestionType.multipleChoice) ...{
          'options': options,
          'correctIndex': correctIndex,
        },
        if (correctAnswer != null) 'correctAnswer': correctAnswer,
      };

  factory QuizQuestion.fromMap(Map<String, dynamic> map) {
    final rawType = map['type'] as String?;
    final type = QuizQuestionType.values.firstWhere(
      (value) => value.name == rawType,
      orElse: () => QuizQuestionType.multipleChoice,
    );
    final options = List<String>.from(map['options'] as List? ?? const []);
    if (type == QuizQuestionType.multipleChoice && options.length < 2) {
      throw const FormatException('A multiple-choice question needs options.');
    }
    final correctIndex = (map['correctIndex'] as num?)?.toInt();
    if (type == QuizQuestionType.multipleChoice &&
        (correctIndex == null ||
            correctIndex < 0 ||
            correctIndex >= options.length)) {
      throw const FormatException('The correct answer is invalid.');
    }
    return QuizQuestion(
      question: map['question'] as String? ?? map['text'] as String? ?? '',
      options: options,
      type: type,
      correctIndex: correctIndex,
      correctAnswer: map['correctAnswer']?.toString(),
    );
  }
}
