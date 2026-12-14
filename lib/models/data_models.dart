import 'package:cloud_firestore/cloud_firestore.dart';

class UserModel {
  const UserModel({
    required this.name,
    required this.email,
    required this.role,
    this.studentId,
  });

  final String name;
  final String email;
  final String role;
  final String? studentId;

  factory UserModel.fromMap(Map<String, dynamic> map) => UserModel(
        name: map['name'] as String? ?? '',
        email: map['email'] as String? ?? '',
        role: map['role'] as String? ?? 'student',
        studentId: map['studentId'] as String? ?? map['studentID'] as String?,
      );

  Map<String, dynamic> toMap() => {
        'name': name,
        'email': email,
        'role': role,
        'studentId': studentId,
      };
}

class ClassModel {
  const ClassModel({
    required this.classId,
    required this.name,
    required this.teacherId,
    required this.semester,
    required this.joinCode,
  });

  final String classId;
  final String name;
  final String teacherId;
  final String semester;
  final String joinCode;

  factory ClassModel.fromMap(
    String classId,
    Map<String, dynamic> map,
  ) =>
      ClassModel(
        classId: classId,
        name: map['name'] as String? ?? '',
        teacherId: map['teacherId'] as String? ??
            map['ownerId'] as String? ??
            '',
        semester: map['semester'] as String? ?? '',
        joinCode: map['joinCode'] as String? ?? '',
      );

  Map<String, dynamic> toMap() => {
        'name': name,
        'ownerId': teacherId,
        'semester': semester,
        'joinCode': joinCode,
      };
}

class Enrollment {
  const Enrollment({required this.classId, required this.studentId});

  final String classId;
  final String studentId;

  factory Enrollment.fromMap(
    String classId,
    Map<String, dynamic> map,
  ) =>
      Enrollment(
        classId: map['classId'] as String? ?? classId,
        studentId: map['studentId'] as String? ?? '',
      );

  Map<String, dynamic> toMap() => {
        'classId': classId,
        'studentId': studentId,
      };
}

class AttendanceRecord {
  const AttendanceRecord({
    required this.sessionId,
    required this.studentId,
    required this.timestamp,
    required this.status,
    this.latitude,
    this.longitude,
    this.distance,
    this.quizScore,
    this.userId,
    this.className,
    this.mode,
  });

  final String sessionId;
  final String studentId;
  final DateTime timestamp;
  final double? latitude;
  final double? longitude;
  final double? distance;
  final String status;
  final int? quizScore;
  final String? userId;
  final String? className;
  final String? mode;

  factory AttendanceRecord.fromMap(Map<String, dynamic> map) {
    final rawTimestamp = map['submittedAt'] ?? map['timestamp'];
    final timestamp = switch (rawTimestamp) {
      Timestamp value => value.toDate(),
      DateTime value => value,
      _ => DateTime.fromMillisecondsSinceEpoch(0),
    };
    return AttendanceRecord(
      sessionId: map['sessionId'] as String? ?? '',
      studentId: map['studentId'] as String? ?? '',
      userId: map['userId'] as String?,
      timestamp: timestamp,
      latitude: (map['latitude'] as num?)?.toDouble(),
      longitude: (map['longitude'] as num?)?.toDouble(),
      distance: (map['distanceMeters'] as num?)?.toDouble() ??
          (map['distance'] as num?)?.toDouble(),
      status: map['status'] as String? ?? 'pending',
      quizScore: (map['score'] as num?)?.toInt() ??
          (map['quizScore'] as num?)?.toInt(),
      className: map['className'] as String?,
      mode: map['mode'] as String?,
    );
  }

  Map<String, dynamic> toMap() => {
        'sessionId': sessionId,
        'studentId': studentId,
        if (userId != null) 'userId': userId,
        'submittedAt': Timestamp.fromDate(timestamp),
        'latitude': latitude,
        'longitude': longitude,
        'distanceMeters': distance,
        'status': status,
        'score': quizScore,
        if (className != null) 'className': className,
        if (mode != null) 'mode': mode,
      };
}
