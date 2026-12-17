import 'dart:async';
import 'dart:math';
import 'dart:convert';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import '../core/utils/assignment_quiz_validator.dart';
import '../models/teacher_models.dart';

class AttendanceSessionsReadDebugInfo {
  const AttendanceSessionsReadDebugInfo({
    required this.classId,
    required this.uid,
    required this.query,
    this.operation,
    this.errorCode,
    this.errorMessage,
  });

  final String classId;
  final String? uid;
  final String query;
  final String? operation;
  final String? errorCode;
  final String? errorMessage;
}

class TeacherRepository {
  TeacherRepository({required this.firebaseReady});
  final bool firebaseReady;
  final _random = Random.secure();

  String? get _uid =>
      firebaseReady ? FirebaseAuth.instance.currentUser?.uid : null;

  String get _requiredUid {
    final uid = _uid;
    if (uid == null) {
      throw Exception('Your Firebase session expired. Sign in again.');
    }
    return uid;
  }

  CollectionReference<Map<String, dynamic>> get _classes =>
      FirebaseFirestore.instance.collection('classrooms');
  CollectionReference<Map<String, dynamic>> get _sessions =>
      FirebaseFirestore.instance.collection('attendance_sessions');

  Future<List<TeacherClass>> getClasses({bool archived = false}) async {
    if (!firebaseReady) return const [];
    final snapshot =
        await _classes.where('ownerId', isEqualTo: _requiredUid).get();
    return snapshot.docs
        .where((doc) => (doc.data()['archived'] == true) == archived)
        .map((doc) => TeacherClass.fromMap(doc.id, doc.data()))
        .toList();
  }

  Future<void> restoreClass(String classId) async {
    final uid = _requiredUid;
    final reference = _classes.doc(classId);
    final document = await reference.get();
    if (!document.exists || document.data()?['ownerId'] != uid) {
      throw Exception('You do not have access to this class.');
    }
    await reference.update({
      'archived': false,
      'archivedAt': FieldValue.delete(),
    });
  }

  Future<TeacherClass> getClass(String classId) async {
    if (!firebaseReady) {
      throw Exception(
          'Firebase is not configured yet. Connect Firebase before opening a class.');
    }
    final uid = _requiredUid;
    final doc = await _classes.doc(classId).get();
    if (!doc.exists || doc.data() == null) {
      throw Exception('Class not found. Refresh and try again.');
    }
    if (doc.data()!['archived'] == true) {
      throw Exception('This class has been archived.');
    }
    if (doc.data()!['ownerId'] != uid) {
      throw Exception('You do not have access to this class.');
    }
    return TeacherClass.fromMap(doc.id, doc.data()!);
  }

  String _newCode() => List.generate(
      6, (_) => 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789'[_random.nextInt(32)]).join();

  Future<TeacherClass> createClass(
      {required String name,
      required String semester,
      String? ownerName}) async {
    var ownerId = '';
    final className = name.trim();
    final classSemester = semester.trim();

    if (!firebaseReady) {
      throw Exception(
          'Firebase is not configured yet. Connect Firebase before creating a class.');
    }
    ownerId = _requiredUid;
    var code = _newCode();
    for (var attempt = 0; attempt < 8; attempt++) {
      final matches =
          await _classes.where('joinCode', isEqualTo: code).limit(1).get();
      if (matches.docs.isEmpty) break;
      code = _newCode();
    }
    final values = {
      'name': className,
      'semester': classSemester,
      'joinCode': code,
      'studentCount': 0,
      'ownerId': ownerId,
      if (ownerName != null && ownerName.trim().isNotEmpty)
        'ownerName': ownerName.trim(),
      'createdAt': FieldValue.serverTimestamp()
    };
    final ref = await _classes.add(values);
    return TeacherClass(
        id: ref.id, name: className, semester: classSemester, joinCode: code);
  }

  Future<TeacherClass> updateClass(
    String classId, {
    required String name,
    required String semester,
  }) async {
    final existing = await getClass(classId);
    var code = _newCode();
    for (var attempt = 0; attempt < 12; attempt++) {
      final matches =
          await _classes.where('joinCode', isEqualTo: code).limit(1).get();
      if (matches.docs.isEmpty || matches.docs.single.id == classId) break;
      code = _newCode();
    }
    await _classes.doc(classId).update({
      'name': name.trim(),
      'semester': semester.trim(),
      'joinCode': code,
    });
    return TeacherClass(
      id: existing.id,
      name: name.trim(),
      semester: semester.trim(),
      joinCode: code,
      studentCount: existing.studentCount,
    );
  }

  Future<void> archiveClass(String classId) async {
    await getClass(classId);
    await _classes.doc(classId).update({
      'archived': true,
      'archivedAt': FieldValue.serverTimestamp(),
    });
  }

  /// Deletes the class through the Worker, which is the deployed backend.
  ///
  /// The class, its roster, sessions and quizzes go; accepted attendance
  /// records stay on the students' history. Returns the job status.
  Future<String> deleteClass(String classId) async {
    if (!firebaseReady) {
      throw Exception(
          'Firebase is not configured. Connect Firebase and try again.');
    }
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) throw Exception('Sign in again to delete this class.');
    final token = await user.getIdToken();
    if (token == null || token.isEmpty) {
      throw Exception('Could not get your authentication token.');
    }
    final response = await http.post(
      Uri.parse(
          'https://classtrack-worker.fatmahadad906.workers.dev/api/deleteClass'),
      headers: {
        'Content-Type': 'application/json',
        'Authorization': 'Bearer $token',
      },
      body: jsonEncode({'classId': classId}),
    );
    final data = jsonDecode(response.body);
    if (response.statusCode == 200) {
      return (data is Map ? data['status'] as String? : null) ?? 'completed';
    }
    final message = data is Map ? data['message'] as String? : null;
    throw Exception(message ?? 'Could not delete the class. Please try again.');
  }

  Stream<ClassDeletionJob?> watchClassDeletion(String classId) {
    return FirebaseFirestore.instance
        .collection('class_deletion_jobs')
        .doc(classId)
        .snapshots()
        .map((snapshot) => snapshot.exists && snapshot.data() != null
            ? ClassDeletionJob.fromMap(snapshot.data()!)
            : null);
  }

  Future<List<ClassStudent>> getStudents(String classId) async {
    if (!firebaseReady) return const [];
    final result = await _classes.doc(classId).collection('students').get();
    return result.docs
        .map((doc) => ClassStudent.fromMap(doc.id, doc.data()))
        .toList();
  }

  Future<void> addStudent(String classId,
      {required String name, required String studentId}) async {
    if (!firebaseReady) {
      throw Exception(
          'Firebase is not configured yet. Connect Firebase before adding students.');
    }
    final ref = _classes.doc(classId);
    await ref.collection('students').add({
      'name': name.trim(),
      'studentId': studentId.trim(),
      'status': 'allowed',
      'addedAt': FieldValue.serverTimestamp()
    });
  }

  Future<void> updateStudent(
    String classId,
    ClassStudent student, {
    required String name,
    required String studentId,
  }) async {
    await getClass(classId);
    final normalizedId = studentId.trim();
    if (normalizedId.isEmpty || name.trim().isEmpty) {
      throw Exception('Enter the student name and ID.');
    }
    final students = _classes.doc(classId).collection('students');
    final reference = students.doc(student.id);
    final updated = <String, dynamic>{
      'name': name.trim(),
      'studentId': normalizedId,
    };
    if (normalizedId == student.studentId || student.userId != null) {
      if (student.userId != null && normalizedId != student.studentId) {
        throw Exception(
            'A joined student must update their ID from their own profile.');
      }
      await reference.update(updated);
      return;
    }
    final duplicate = await students
        .where('studentId', isEqualTo: normalizedId)
        .limit(1)
        .get();
    if (duplicate.docs.any((doc) => doc.id != student.id)) {
      throw Exception('Another student already uses this ID.');
    }
    final newReference = students.doc(normalizedId);
    if ((await newReference.get()).exists && newReference.id != student.id) {
      throw Exception('Another student already uses this ID.');
    }
    final batch = FirebaseFirestore.instance.batch();
    batch.set(newReference, {...student.toMap(), ...updated});
    batch.delete(reference);
    await batch.commit();
  }

  Future<void> deleteStudent(String classId, ClassStudent student) async {
    await getClass(classId);
    final batch = FirebaseFirestore.instance.batch();
    final classRef = _classes.doc(classId);
    batch.delete(classRef.collection('students').doc(student.id));
    if (student.userId != null) {
      batch.update(classRef, {
        'studentCount': FieldValue.increment(-1),
        'studentCountMutation': {
          'action': 'remove',
          'rosterId': student.id,
          'userId': student.userId,
        },
      });
    }
    await batch.commit();
  }

  Future<List<ClassStudent>> getAllowedStudents(String classId) async {
    if (!firebaseReady) return const [];
    final result = await _classes.doc(classId).collection('students').get();
    return result.docs
        .map((doc) => ClassStudent.fromMap(doc.id, doc.data()))
        .where((student) => student.status == 'allowed')
        .toList();
  }

  Future<void> addAllowedStudent(String classId,
      {required String name, required String studentId}) async {
    if (!firebaseReady) {
      throw Exception(
          'Firebase is not configured yet. Connect Firebase before adding allowed students.');
    }
    final normalizedStudentId = studentId.trim();
    if (normalizedStudentId.isEmpty) {
      throw Exception('Student ID is required.');
    }

    final students = _classes.doc(classId).collection('students');
    final matchingRecords = await students
        .where('studentId', isEqualTo: normalizedStudentId)
        .limit(1)
        .get();
    if (matchingRecords.docs.isNotEmpty) {
      throw Exception(
          'An existing student record uses this Student ID. Review it before adding the allowed student.');
    }

    final studentRef = students.doc(normalizedStudentId);
    final existing = await studentRef.get();
    if (existing.exists) {
      throw Exception(
          'An existing student record uses this Student ID. Review it before adding the allowed student.');
    }

    await studentRef.set({
      'studentId': normalizedStudentId,
      'name': name.trim(),
      'status': 'allowed',
      'addedAt': FieldValue.serverTimestamp(),
    });
  }

  Future<List<AttendanceSession>> getSessions(String classId,
      {Future<void> Function(AttendanceSessionsReadDebugInfo info)?
          onDebug}) async {
    if (!firebaseReady) return const [];
    final uid = _requiredUid;
    const query = "attendance_sessions.where('classId', isEqualTo: classId)";
    await onDebug?.call(AttendanceSessionsReadDebugInfo(
      classId: classId,
      uid: uid,
      query: query,
      operation: 'read classroom owner',
    ));
    try {
      final classroom = await _classes.doc(classId).get();
      if (!classroom.exists || classroom.data()?['ownerId'] != uid) {
        throw Exception('You do not have access to this class.');
      }
    } catch (error) {
      await onDebug?.call(AttendanceSessionsReadDebugInfo(
        classId: classId,
        uid: uid,
        query: query,
        operation: 'read classroom owner',
        errorCode: _firebaseErrorCode(error),
        errorMessage: error.toString(),
      ));
      rethrow;
    }
    await onDebug?.call(AttendanceSessionsReadDebugInfo(
      classId: classId,
      uid: uid,
      query: query,
      operation: 'query attendance_sessions',
    ));
    try {
      final snapshot =
          await _sessions.where('classId', isEqualTo: classId).get();
      final items = snapshot.docs
          .where((doc) => doc.data()['archived'] != true)
          .map((doc) => AttendanceSession.fromMap(doc.id, doc.data()))
          .toList()
        ..sort((a, b) => b.createdAt.compareTo(a.createdAt));
      await onDebug?.call(AttendanceSessionsReadDebugInfo(
        classId: classId,
        uid: uid,
        query: query,
        operation: 'query attendance_sessions succeeded',
      ));
      return items;
    } catch (error) {
      await onDebug?.call(AttendanceSessionsReadDebugInfo(
        classId: classId,
        uid: uid,
        query: query,
        operation: 'query attendance_sessions',
        errorCode: _firebaseErrorCode(error),
        errorMessage: error.toString(),
      ));
      rethrow;
    }
  }

  Future<AttendanceSession?> getActiveSession(String classId) async {
    final sessions = await getSessions(classId);
    final now = DateTime.now();
    for (final session in sessions) {
      if (!session.archived &&
          !session.closed &&
          session.expiresAt.isAfter(now)) {
        return session;
      }
    }
    return null;
  }

  Future<List<AttendanceSession>> getAllSessions(
      {bool archived = false}) async {
    if (!firebaseReady) return const [];
    final snapshot =
        await _sessions.where('teacherId', isEqualTo: _requiredUid).get();
    return snapshot.docs
        .where((doc) => (doc.data()['archived'] == true) == archived)
        .map((doc) => AttendanceSession.fromMap(doc.id, doc.data()))
        .toList()
      ..sort((a, b) => b.createdAt.compareTo(a.createdAt));
  }

  Future<AttendanceSession> getSession(String sessionId) async {
    if (!firebaseReady) {
      throw Exception(
          'Firebase is not configured yet. Connect Firebase before opening a session.');
    }
    final doc = await _sessions.doc(sessionId).get();
    if (!doc.exists || doc.data() == null) {
      throw Exception('Session not found.');
    }
    return AttendanceSession.fromMap(doc.id, doc.data()!);
  }

  Future<String> saveQuiz(
      {required String classId,
      required List<QuizQuestion> questions,
      bool assignmentFormat = false}) async {
    if (!firebaseReady) {
      throw Exception(
          'Firebase is not configured yet. Connect Firebase before saving a quiz.');
    }
    final firestore = FirebaseFirestore.instance;
    if (!isValidQuiz(questions)) {
      throw Exception('Complete every question before saving the quiz.');
    }
    final classRef = _classes.doc(classId);
    final ref = firestore.collection('quizzes').doc();
    await firestore.runTransaction((transaction) async {
      final classSnapshot = await transaction.get(classRef);
      if (!classSnapshot.exists ||
          classSnapshot.data()?['ownerId'] != _requiredUid ||
          classSnapshot.data()?['deleting'] == true) {
        throw Exception('This class is being deleted or is unavailable.');
      }
      transaction.set(ref, {
        'classId': classId,
        'teacherId': _requiredUid,
        'questions': questions.map((q) => q.toMap()).toList(),
        'format': assignmentFormat ? 'assignment-five-mcq' : 'flexible',
        'createdAt': FieldValue.serverTimestamp()
      });
    });
    return ref.id;
  }

  Future<AttendanceSession> startSession(
      {required TeacherClass classroom,
      required SessionMode mode,
      required int radiusMeters,
      required int durationMinutes,
      required double latitude,
      required double longitude,
      String? quizId,
      bool assignmentQuiz = false}) async {
    if (!firebaseReady) {
      throw Exception(
          'Firebase is not configured yet. Connect Firebase before starting a session.');
    }
    final uid = _requiredUid;
    if (mode == SessionMode.quiz && assignmentQuiz && quizId == null) {
      throw Exception(
          'Save the five-question assignment quiz before starting.');
    }
    final created = await _serverNow();
    final expires = created.add(Duration(minutes: durationMinutes));
    final values = {
      'classId': classroom.id,
      'className': classroom.name,
      'semester': classroom.semester,
      'studentCount': classroom.studentCount,
      'teacherId': uid,
      'mode': mode == SessionMode.quiz ? 'quiz' : 'punchIn',
      'radiusMeters': radiusMeters,
      'durationMinutes': durationMinutes,
      'latitude': latitude,
      'longitude': longitude,
      'createdAt': Timestamp.fromDate(created),
      'expiresAt': Timestamp.fromDate(expires),
      'closed': false,
      'quizId': quizId,
      'assignmentQuiz': assignmentQuiz,
    };
    final classRef = _classes.doc(classroom.id);
    final ref = _sessions.doc();
    await FirebaseFirestore.instance.runTransaction((transaction) async {
      final quizRef = mode == SessionMode.quiz && quizId != null
          ? FirebaseFirestore.instance.collection('quizzes').doc(quizId)
          : null;
      final classSnapshot = await transaction.get(classRef);
      final quizSnapshot =
          quizRef == null ? null : await transaction.get(quizRef);
      if (!classSnapshot.exists ||
          classSnapshot.data()?['ownerId'] != uid ||
          classSnapshot.data()?['deleting'] == true) {
        throw Exception('This class is being deleted or is unavailable.');
      }
      if (mode == SessionMode.quiz && assignmentQuiz) {
        final quizData = quizSnapshot?.data();
        final rawQuestions = quizData?['questions'];
        final questions = rawQuestions is List
            ? rawQuestions
                .map((item) => QuizQuestion.fromMap(
                    Map<String, dynamic>.from(item as Map)))
                .toList()
            : <QuizQuestion>[];
        if (quizData?['format'] != 'assignment-five-mcq' ||
            quizData?['classId'] != classroom.id ||
            !isValidQuiz(questions)) {
          throw Exception('Save a complete assignment quiz before starting.');
        }
      }
      transaction.set(ref, values);
    });
    try {
      final token = await FirebaseAuth.instance.currentUser?.getIdToken();
      if (token != null && token.isNotEmpty) {
        final response = await http.post(
          Uri.parse(
              'https://classtrack-worker.fatmahadad906.workers.dev/api/notifySessionStarted'),
          headers: {
            'Content-Type': 'application/json',
            'Authorization': 'Bearer $token',
          },
          body: jsonEncode({'sessionId': ref.id}),
        );
        if (response.statusCode != 200) {
          debugPrint('Session notification failed (${response.statusCode}).');
        }
      }
    } catch (error) {
      debugPrint('Session notification could not be sent: $error');
    }
    return AttendanceSession(
        id: ref.id,
        classId: classroom.id,
        className: classroom.name,
        semester: classroom.semester,
        mode: mode,
        radiusMeters: radiusMeters,
        latitude: latitude,
        longitude: longitude,
        createdAt: created,
        expiresAt: expires,
        durationMinutes: durationMinutes,
        studentCount: classroom.studentCount,
        quizId: quizId,
        assignmentQuiz: assignmentQuiz);
  }

  String? _firebaseErrorCode(Object error) =>
      error is FirebaseException ? error.code : null;

  /// The backend clock, so a session's expiry does not depend on the phone's
  /// clock. Read from the Worker, which is the deployed backend; the device
  /// clock is only a fallback when the Worker cannot be reached.
  Future<DateTime> _serverNow() async {
    if (!firebaseReady) return DateTime.now();
    try {
      final response = await http.post(
        Uri.parse(
            'https://classtrack-worker.fatmahadad906.workers.dev/api/getServerTime'),
        headers: const {'Content-Type': 'application/json'},
        body: jsonEncode(const <String, Object>{}),
      );
      final data = jsonDecode(response.body);
      if (response.statusCode == 200 && data is Map &&
          data['serverTimeMillis'] is num) {
        return DateTime.fromMillisecondsSinceEpoch(
          (data['serverTimeMillis'] as num).round(),
          isUtc: true,
        ).toLocal();
      }
    } catch (_) {
      // Preserve session creation when the clock helper is temporarily down.
    }
    return DateTime.now();
  }

  Future<void> closeSession(String sessionId) async {
    if (!firebaseReady) {
      throw Exception(
          'Firebase is not configured yet. Connect Firebase before closing a session.');
    }
    await _mutateOwnedSession(sessionId, {
      'closed': true,
      'closedAt': FieldValue.serverTimestamp(),
    });
  }

  Future<void> archiveSession(String sessionId) async {
    await _mutateOwnedSession(sessionId, {
      'archived': true,
      'archivedAt': FieldValue.serverTimestamp(),
    });
  }

  Future<void> restoreSession(String sessionId) async {
    await _mutateOwnedSession(sessionId, {
      'archived': false,
      'archivedAt': FieldValue.delete(),
    });
  }

  Future<void> deleteSession(String sessionId) async {
    // Keep attendance_records intact so student history and grades remain available.
    await _mutateOwnedSession(sessionId, const {}, delete: true);
  }

  Future<void> _mutateOwnedSession(
    String sessionId,
    Map<String, Object?> fields, {
    bool delete = false,
  }) async {
    final uid = _requiredUid;
    final firestore = FirebaseFirestore.instance;
    final sessionRef = _sessions.doc(sessionId);
    await firestore.runTransaction((transaction) async {
      final sessionSnapshot = await transaction.get(sessionRef);
      if (!sessionSnapshot.exists || sessionSnapshot.data() == null) {
        throw Exception('Session not found.');
      }
      final sessionData = sessionSnapshot.data()!;
      final classId = sessionData['classId'] as String?;
      if (sessionData['teacherId'] != uid ||
          classId == null ||
          classId.isEmpty) {
        throw Exception('You do not have access to this session.');
      }
      final classSnapshot = await transaction.get(_classes.doc(classId));
      if (!classSnapshot.exists ||
          classSnapshot.data()?['ownerId'] != uid ||
          classSnapshot.data()?['deleting'] == true) {
        throw Exception('This class is being deleted or is unavailable.');
      }
      if (delete) {
        transaction.delete(sessionRef);
      } else {
        transaction.update(sessionRef, fields);
      }
    });
  }

  /// Accepted attendance for a session, plus the rejected attempts when they
  /// can be read.
  ///
  /// The attendance_records read must succeed. The attendance_attempts read is
  /// optional: its rule only allows reads it can prove for a document's own
  /// classId, which a query cannot, so a refusal there marks the rejected
  /// attempts unavailable instead of failing the whole result.
  Future<SessionSubmissionsSnapshot> getSubmissions(String sessionId) async {
    if (!firebaseReady) {
      return const SessionSubmissionsSnapshot(submissions: []);
    }
    final session = await _sessions.doc(sessionId).get();
    final classId = session.data()?['classId'] as String?;
    if (classId == null || classId.isEmpty) {
      throw Exception('The session class could not be verified.');
    }
    final firestore = FirebaseFirestore.instance;
    final accepted = await firestore
        .collection('attendance_records')
        .where('sessionId', isEqualTo: sessionId)
        .get();
    final acceptedRecords = accepted.docs
        .map((doc) => _submissionFromData(doc.id, doc.data()))
        .toList();
    var rejectedUnavailable = false;
    var rejectedRecords = const <SessionSubmission>[];
    try {
      final rejected = await firestore
          .collection('attendance_attempts')
          .where('sessionId', isEqualTo: sessionId)
          .where('classId', isEqualTo: classId)
          .get();
      rejectedRecords = rejected.docs
          .map((doc) => _submissionFromData(doc.id, doc.data()))
          .toList();
    } catch (_) {
      // Any failure to read the optional rejected attempts degrades: the
      // accepted attendance is already in hand and must still be shown.
      rejectedUnavailable = true;
    }
    return SessionSubmissionsSnapshot(
      submissions: mergeSessionSubmissions(acceptedRecords, rejectedRecords),
      rejectedUnavailable: rejectedUnavailable,
    );
  }

  /// Live accepted attendance for a session, with the rejected attempts
  /// attached when they can be read.
  ///
  /// The attendance_records query is the stream that drives the screen. The
  /// attendance_attempts query is started separately, and a refusal or failure
  /// there only marks the rejected attempts unavailable instead of failing the
  /// whole list.
  Stream<SessionSubmissionsSnapshot> watchSubmissions(String sessionId) {
    if (!firebaseReady) {
      return Stream.value(const SessionSubmissionsSnapshot(submissions: []));
    }
    final firestore = FirebaseFirestore.instance;
    final accepted = firestore
        .collection('attendance_records')
        .where('sessionId', isEqualTo: sessionId)
        .snapshots()
        .map((snapshot) => snapshot.docs
            .map((doc) => _submissionFromData(doc.id, doc.data()))
            .toList());
    final rejected = Stream.fromFuture(_sessions.doc(sessionId).get())
        .asyncExpand((session) {
      final classId = session.data()?['classId'] as String?;
      if (classId == null || classId.isEmpty) {
        return Stream<List<SessionSubmission>>.error(
            Exception('The session class could not be verified.'));
      }
      return firestore
          .collection('attendance_attempts')
          .where('sessionId', isEqualTo: sessionId)
          .where('classId', isEqualTo: classId)
          .snapshots()
          .map((snapshot) => snapshot.docs
              .map((doc) => _submissionFromData(doc.id, doc.data()))
              .toList());
    });
    return combineSessionSubmissions(accepted: accepted, rejected: rejected);
  }

  SessionSubmission _submissionFromData(
    String documentId,
    Map<String, dynamic> data,
  ) {
    final time = data['submittedAt'] ?? data['attemptedAt'];
    return SessionSubmission(
      id: data['userId'] as String? ?? documentId,
      name: data['name'] as String? ?? 'Student',
      studentId: data['studentId'] as String? ?? '',
      status: data['status'] as String? ?? 'pending',
      recordId: documentId,
      distanceMeters: (data['distanceMeters'] as num?)?.toDouble(),
      score: (data['score'] as num?)?.toInt(),
      scoreTotal: (data['scoreTotal'] as num?)?.toInt(),
      autoScore: (data['autoScore'] as num?)?.toInt(),
      autoTotal: (data['autoTotal'] as num?)?.toInt(),
      writtenTotal: (data['writtenTotal'] as num?)?.toInt() ?? 0,
      writtenScore: (data['writtenScore'] as num?)?.toInt(),
      answers: List<Object?>.from(data['answers'] as List? ?? const []),
      needsGrading: data['needsGrading'] as bool? ?? false,
      answeredCount: (data['answeredCount'] as num?)?.toInt(),
      expired: data['expired'] as bool? ?? false,
      submittedAt: time is Timestamp ? time.toDate() : null,
    );
  }

  Future<List<QuizQuestion>> getQuizQuestions(String quizId) async {
    if (!firebaseReady) return const [];
    final snapshot = await FirebaseFirestore.instance
        .collection('quizzes')
        .doc(quizId)
        .get();
    final questions = snapshot.data()?['questions'];
    if (questions is! List) return const [];
    return questions
        .map((item) => QuizQuestion.fromMap(
            Map<String, dynamic>.from(item as Map<dynamic, dynamic>)))
        .toList();
  }

  /// Saves the teacher's mark for the written questions of one submission.
  /// [score] is the mark for the written part only; the auto-graded part
  /// already counts on the record.
  Future<void> gradeQuiz({
    required String sessionId,
    required String studentUid,
    int? score,
  }) async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) throw Exception('Sign in again to grade this quiz.');
    final token = await user.getIdToken();
    if (token == null || token.isEmpty) {
      throw Exception('Could not get your authentication token.');
    }
    final response = await http.post(
      Uri.parse(
          'https://classtrack-worker.fatmahadad906.workers.dev/api/gradeQuiz'),
      headers: {
        'Content-Type': 'application/json',
        'Authorization': 'Bearer $token',
      },
      body: jsonEncode({
        'sessionId': sessionId,
        'studentUid': studentUid,
        if (score != null) 'score': score,
      }),
    );
    if (response.statusCode == 200) return;
    final body = jsonDecode(response.body);
    final message = body is Map ? body['message'] as String? : null;
    throw Exception(message ?? 'Could not save the quiz grade.');
  }

  Future<int> getPresentCount(String sessionId) async {
    if (!firebaseReady) return 0;
    final snapshot = await FirebaseFirestore.instance
        .collection('attendance_records')
        .where('sessionId', isEqualTo: sessionId)
        .get();
    return snapshot.docs
        .where((doc) => doc.data()['status'] == 'present')
        .length;
  }
}

/// Combines the accepted-attendance stream with the rejected-attempts stream.
///
/// The accepted stream is what the teacher's list needs, so it is emitted as
/// soon as it produces anything. The rejected stream is optional: if it errors,
/// because the attendance_attempts rule refuses the query, the snapshot is
/// still emitted with [SessionSubmissionsSnapshot.rejectedUnavailable] set, and
/// an error on the accepted stream still surfaces to the caller.
Stream<SessionSubmissionsSnapshot> combineSessionSubmissions({
  required Stream<List<SessionSubmission>> accepted,
  required Stream<List<SessionSubmission>> rejected,
}) {
  final controller = StreamController<SessionSubmissionsSnapshot>();
  StreamSubscription<List<SessionSubmission>>? acceptedSub;
  StreamSubscription<List<SessionSubmission>>? rejectedSub;
  var acceptedRecords = const <SessionSubmission>[];
  var rejectedRecords = const <SessionSubmission>[];
  var rejectedUnavailable = false;
  var acceptedReady = false;

  void emit() {
    if (!acceptedReady || controller.isClosed) return;
    controller.add(SessionSubmissionsSnapshot(
      submissions: mergeSessionSubmissions(acceptedRecords, rejectedRecords),
      rejectedUnavailable: rejectedUnavailable,
    ));
  }

  controller.onListen = () {
    acceptedSub = accepted.listen((records) {
      acceptedRecords = records;
      acceptedReady = true;
      emit();
    }, onError: controller.addError);
    rejectedSub = rejected.listen((records) {
      rejectedRecords = records;
      emit();
    }, onError: (Object _) {
      rejectedUnavailable = true;
      emit();
    });
  };
  controller.onCancel = () async {
    await acceptedSub?.cancel();
    await rejectedSub?.cancel();
  };
  return controller.stream;
}

/// Merges accepted and rejected submissions, one entry per student.
///
/// An accepted record always wins over a rejected attempt for the same student.
List<SessionSubmission> mergeSessionSubmissions(
  List<SessionSubmission> accepted,
  List<SessionSubmission> rejected,
) {
  final byUser = <String, SessionSubmission>{
    for (final submission in accepted) submission.id: submission,
  };
  for (final submission in rejected) {
    final existing = byUser[submission.id];
    if (existing?.status != 'present') byUser[submission.id] = submission;
  }
  return byUser.values.toList();
}
