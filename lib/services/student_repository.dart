import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:http/http.dart' as http;
import 'package:cloud_functions/cloud_functions.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:geolocator/geolocator.dart';
import 'package:flutter/foundation.dart';

import '../models/student_models.dart';
import '../models/teacher_models.dart';
import '../models/user_profile.dart';
import 'dart:convert';
import 'dart:math' as math;

/// Pure map update used by the profile transaction so a late response cannot
/// remove a newer pending request for the same record.
class PendingAttendanceDeleteRequests {
  static Map<String, dynamic> removeIfMatches(
    Map<String, dynamic> pending, {
    required String uid,
    required String recordId,
    required String requestId,
  }) {
    final updated = Map<String, dynamic>.from(pending);
    final entry = updated[recordId];
    if (entry is Map &&
        entry['userId'] == uid &&
        entry['recordId'] == recordId &&
        entry['requestId'] == requestId) {
      updated.remove(recordId);
    }
    return updated;
  }
}

/// Data boundary for the student experience. Attendance decisions are sent to
/// authenticated server endpoints so attendance validation stays server controlled.
class StudentRepository {
  StudentRepository({required this.firebaseReady});

  static int _readSequence = 0;
  static final math.Random _deleteRequestRandom = math.Random.secure();
  static const String _pendingDeleteRequestsField =
      'pendingAttendanceDeleteRequests';

  final bool firebaseReady;

  String? get _uid =>
      firebaseReady ? FirebaseAuth.instance.currentUser?.uid : null;
  CollectionReference<Map<String, dynamic>> get _classes =>
      FirebaseFirestore.instance.collection('classrooms');
  CollectionReference<Map<String, dynamic>> get _sessions =>
      FirebaseFirestore.instance.collection('attendance_sessions');
  CollectionReference<Map<String, dynamic>> get _records =>
      FirebaseFirestore.instance.collection('attendance_records');

  Future<T> _traceRead<T>({
    required String operation,
    required String collection,
    required String description,
    required Future<T> Function() read,
  }) async {
    final readId = ++_readSequence;
    debugPrint('READ $readId');
    debugPrint('collection: $collection');
    debugPrint('operation: $operation');
    debugPrint('query: $description');
    debugPrint('started');
    try {
      final result = await read();
      debugPrint('READ $readId');
      debugPrint('succeeded');
      return result;
    } catch (error) {
      final firebaseError = error is FirebaseException ? error : null;
      debugPrint('READ $readId');
      debugPrint('FAILED');
      debugPrint('error code: ${firebaseError?.code ?? 'unknown'}');
      debugPrint('error message: ${firebaseError?.message ?? error}');
      rethrow;
    }
  }

  Future<List<EnrolledClass>> getEnrolledClasses(
    UserProfile user, {
    bool archived = false,
  }) async {
    if (!firebaseReady) return const [];
    final uid = _uid;
    if (uid == null) throw Exception('Sign in again to view your classes.');

    final profile =
        await FirebaseFirestore.instance.collection('users').doc(uid).get();
    final profileData = profile.data() ?? const <String, dynamic>{};
    final archivedClassIds = List<String>.from(
      profileData['archivedClassIds'] as List? ?? const [],
    );
    final removedClassIds = List<String>.from(
      profileData['removedClassIds'] as List? ?? const [],
    );

    final firebaseApp = Firebase.app();
    final firestore = FirebaseFirestore.instance;
    debugPrint('=== ENROLLED CLASSES QUERY ===');
    debugPrint('Firebase projectId: ${firebaseApp.options.projectId}');
    debugPrint('Firebase app name: ${firebaseApp.name}');
    debugPrint('Firestore app projectId: ${firestore.app.options.projectId}');
    debugPrint('uid: $uid');
    debugPrint('query started');
    late final QuerySnapshot<Map<String, dynamic>> memberships;
    try {
      memberships = await _traceRead(
        operation: 'getEnrolledClasses memberships',
        collection: 'students (collection group)',
        description: "where('userId', isEqualTo: uid)",
        read: () => firestore
            .collectionGroup('students')
            .where('userId', isEqualTo: uid)
            .get(),
      );
      debugPrint('query succeeded');
      debugPrint('documents count: ${memberships.docs.length}');
    } catch (error, stackTrace) {
      debugPrint('query failed');
      debugPrint('error: $error');
      debugPrint('stack trace: $stackTrace');
      debugPrint('================================');
      rethrow;
    }
    debugPrint('================================');
    final result = <EnrolledClass>[];
    for (final membership in memberships.docs) {
      final classRef = membership.reference.parent.parent;
      if (classRef == null) continue;
      final classSnapshot = await _traceRead(
        operation: 'getEnrolledClasses classroom',
        collection: 'classrooms',
        description: 'document ${classRef.id}.get()',
        read: () => classRef.get(),
      );
      final data = classSnapshot.data();
      if (data == null) continue;
      if (data['archived'] == true) continue;
      if (removedClassIds.contains(classSnapshot.id) ||
          archivedClassIds.contains(classSnapshot.id) != archived) {
        continue;
      }
      result.add(EnrolledClass(
        id: classSnapshot.id,
        name: data['name'] as String? ?? 'Class',
        semester: data['semester'] as String? ?? '',
        joinCode: data['joinCode'] as String? ?? '',
        teacherName: data['ownerName'] as String? ??
            data['teacherName'] as String? ??
            'Teacher',
      ));
    }
    result.sort((a, b) => a.name.compareTo(b.name));
    return result;
  }

  Future<void> archiveEnrolledClass(String classId) async {
    final uid = _uid;
    if (uid == null) throw Exception('Sign in again to manage your classes.');
    await FirebaseFirestore.instance.collection('users').doc(uid).update({
      'archivedClassIds': FieldValue.arrayUnion([classId]),
      'removedClassIds': FieldValue.arrayRemove([classId]),
    });
  }

  Future<void> restoreEnrolledClass(String classId) async {
    final uid = _uid;
    if (uid == null) throw Exception('Sign in again to manage your classes.');
    await FirebaseFirestore.instance.collection('users').doc(uid).update({
      'archivedClassIds': FieldValue.arrayRemove([classId]),
    });
  }

  Future<void> removeEnrolledClass(String classId) async {
    final uid = _uid;
    if (uid == null) throw Exception('Sign in again to manage your classes.');
    await FirebaseFirestore.instance.collection('users').doc(uid).update({
      'archivedClassIds': FieldValue.arrayRemove([classId]),
      'removedClassIds': FieldValue.arrayUnion([classId]),
    });
  }

  Future<void> joinClass({
    required String code,
    required UserProfile user,
  }) async {
    final normalizedCode = code.trim().toUpperCase();
    if (normalizedCode.length != 6) {
      throw Exception('Enter the 6-character class code.');
    }
    if (!firebaseReady) {
      throw Exception(
          'Firebase is not configured yet. Connect Firebase before joining a class.');
    }
    final uid = _uid;
    if (uid == null) throw Exception('Sign in again and try joining.');
    if ((user.studentId ?? '').trim().isEmpty) {
      throw Exception('Add your Student ID to your profile before joining.');
    }

    final matches = await _classes
        .where('joinCode', isEqualTo: normalizedCode)
        .limit(1)
        .get();
    if (matches.docs.isEmpty) {
      throw Exception('No class was found with that join code.');
    }
    final classRef = matches.docs.first.reference;
    final members = classRef.collection('students');
    final existing =
        await members.where('userId', isEqualTo: uid).limit(1).get();
    if (existing.docs.isNotEmpty) {
      final profileRef =
          FirebaseFirestore.instance.collection('users').doc(uid);
      final restored = await FirebaseFirestore.instance
          .runTransaction<bool>((transaction) async {
        final profile = await transaction.get(profileRef);
        final removedClassIds = List<String>.from(
          profile.data()?['removedClassIds'] as List? ?? const [],
        );
        if (!removedClassIds.contains(classRef.id)) return false;
        transaction.update(profileRef, {
          'removedClassIds': FieldValue.arrayRemove([classRef.id]),
          'archivedClassIds': FieldValue.arrayRemove([classRef.id]),
        });
        return true;
      });
      if (restored) return;
      throw Exception('You have already joined this class.');
    }

    final studentId = user.studentId!.trim();
    final rosterRef = members.doc(studentId);
    final profileRef = FirebaseFirestore.instance.collection('users').doc(uid);
    final result = await FirebaseFirestore.instance
        .runTransaction<String>((transaction) async {
      // All reads are completed before the transaction schedules any writes.
      final profileSnapshot = await transaction.get(profileRef);
      final classroomSnapshot = await transaction.get(classRef);
      final rosterSnapshot = await transaction.get(rosterRef);

      final removedClassIds = List<String>.from(
        profileSnapshot.data()?['removedClassIds'] as List? ?? const [],
      );
      final roster = rosterSnapshot.data();
      if (roster != null && roster['userId'] == uid) {
        if (removedClassIds.contains(classRef.id)) {
          transaction.update(profileRef, {
            'removedClassIds': FieldValue.arrayRemove([classRef.id]),
            'archivedClassIds': FieldValue.arrayRemove([classRef.id]),
          });
          return 'restored';
        }
        return 'alreadyJoined';
      }
      if (!classroomSnapshot.exists) {
        throw Exception('No class was found with that join code.');
      }
      if (roster == null ||
          roster['studentId'] != studentId ||
          roster['status'] != 'allowed') {
        throw Exception('You are not registered for this class.');
      }
      if (roster['userId'] != null) {
        throw Exception('This student record is linked to another account.');
      }

      transaction.update(rosterRef, {
        'userId': uid,
        'name': user.name,
      });
      transaction.update(classRef, {
        'studentCount': FieldValue.increment(1),
        'studentCountMutation': {
          'action': 'join',
          'rosterId': studentId,
          'userId': uid,
        },
      });
      return 'joined';
    });

    if (result == 'alreadyJoined') {
      throw Exception('You have already joined this class.');
    }
  }

  Future<List<ActiveStudentSession>> getActiveSessions(
    UserProfile user, {
    Duration serverOffset = Duration.zero,
  }) async {
    if (!firebaseReady) return const [];
    final classes = await getEnrolledClasses(user);
    if (classes.isEmpty) return const [];

    final classById = {
      for (final classroom in classes) classroom.id: classroom
    };
    final found = <ActiveStudentSession>[];
    final classIds = classes.map((classroom) => classroom.id).toList();
    for (var start = 0; start < classIds.length; start += 10) {
      final chunk = classIds.skip(start).take(10).toList();
      final snapshot = await _traceRead(
        operation: 'getActiveSessions',
        collection: 'attendance_sessions',
        description: "where('classId', whereIn: $chunk)",
        read: () => _sessions.where('classId', whereIn: chunk).get(),
      );
      for (final doc in snapshot.docs) {
        final session = AttendanceSession.fromMap(doc.id, doc.data());
        final isActive = !session.closed &&
            !session.archived &&
            session.expiresAt.isAfter(DateTime.now().add(serverOffset));
        final classroom = classById[session.classId];
        if (isActive && classroom != null) {
          found.add(ActiveStudentSession(
            session: session,
            teacherName: classroom.teacherName,
          ));
        }
      }
    }
    found.sort((a, b) => a.session.expiresAt.compareTo(b.session.expiresAt));
    // Deliberately do not filter active sessions by the student's location.
    return found;
  }

  Future<List<ActiveStudentSession>> getArchivedSessions(
    UserProfile user,
  ) async {
    if (!firebaseReady) return const [];
    final uid = _uid;
    if (uid == null) {
      throw Exception('Sign in again to view archived sessions.');
    }
    final profile =
        await FirebaseFirestore.instance.collection('users').doc(uid).get();
    final personalArchiveIds = List<String>.from(
      profile.data()?['archivedSessionIds'] as List? ?? const [],
    );
    final restoredIds = List<String>.from(
      profile.data()?['restoredSessionIds'] as List? ?? const [],
    );
    final memberships = await _traceRead(
      operation: 'getArchivedSessions memberships',
      collection: 'students (collection group)',
      description: "where('userId', isEqualTo: uid)",
      read: () => FirebaseFirestore.instance
          .collectionGroup('students')
          .where('userId', isEqualTo: uid)
          .get(),
    );
    final classById = <String, EnrolledClass>{};
    for (final membership in memberships.docs) {
      final classRef = membership.reference.parent.parent;
      if (classRef == null) continue;
      final classSnapshot = await classRef.get();
      final data = classSnapshot.data();
      if (data == null) continue;
      classById[classSnapshot.id] = EnrolledClass(
        id: classSnapshot.id,
        name: data['name'] as String? ?? 'Class',
        semester: data['semester'] as String? ?? '',
        joinCode: data['joinCode'] as String? ?? '',
        teacherName: data['ownerName'] as String? ??
            data['teacherName'] as String? ??
            'Teacher',
      );
    }
    final foundById = <String, ActiveStudentSession>{};
    final personalDocs = await Future.wait(
      personalArchiveIds.map((id) => _sessions.doc(id).get()),
    );
    for (final doc in personalDocs) {
      final data = doc.data();
      if (!doc.exists || data == null) continue;
      final session = AttendanceSession.fromMap(doc.id, data);
      foundById[doc.id] = ActiveStudentSession(
        session: session,
        teacherName: classById[session.classId]?.teacherName ?? 'Teacher',
      );
    }
    final classIds = classById.keys.toList();
    for (var start = 0; start < classIds.length; start += 10) {
      final chunk = classIds.skip(start).take(10).toList();
      final snapshot = await _traceRead(
        operation: 'getArchivedSessions',
        collection: 'attendance_sessions',
        description: "where('classId', whereIn: $chunk)",
        read: () => _sessions.where('classId', whereIn: chunk).get(),
      );
      for (final doc in snapshot.docs) {
        final session = AttendanceSession.fromMap(doc.id, doc.data());
        if ((!session.archived && !personalArchiveIds.contains(session.id)) ||
            restoredIds.contains(session.id)) {
          continue;
        }
        final classroom = classById[session.classId];
        if (classroom == null) continue;
        foundById[doc.id] = ActiveStudentSession(
          session: session,
          teacherName: classroom.teacherName,
        );
      }
    }
    final result = foundById.values.toList()
      ..sort((a, b) => b.session.createdAt.compareTo(a.session.createdAt));
    return result;
  }

  Future<void> archiveSessionForStudent(String sessionId) async {
    final uid = _uid;
    if (uid == null) throw Exception('Sign in again to update your sessions.');
    await FirebaseFirestore.instance.collection('users').doc(uid).update({
      'archivedSessionIds': FieldValue.arrayUnion([sessionId]),
    });
  }

  Future<void> restoreSessionForStudent(String sessionId) async {
    final uid = _uid;
    if (uid == null) throw Exception('Sign in again to update your sessions.');
    final userRef = FirebaseFirestore.instance.collection('users').doc(uid);
    final userSnapshot = await userRef.get();
    final data = userSnapshot.data() ?? const <String, dynamic>{};
    final personallyArchived = List<String>.from(
      data['archivedSessionIds'] as List? ?? const [],
    ).contains(sessionId);
    if (personallyArchived) {
      await userRef.update({
        'archivedSessionIds': FieldValue.arrayRemove([sessionId]),
      });
    } else {
      await userRef.update({
        'restoredSessionIds': FieldValue.arrayUnion([sessionId]),
      });
    }
  }

  Future<AttendanceSession> getSession(String sessionId) async {
    if (!firebaseReady) {
      throw Exception(
          'Firebase is not configured yet. Connect Firebase before opening a session.');
    }
    final doc = await _sessions.doc(sessionId).get();
    if (!doc.exists || doc.data() == null) {
      throw Exception('This attendance session could not be found.');
    }
    return AttendanceSession.fromMap(doc.id, doc.data()!);
  }

  Future<Duration> getServerTimeOffset() async {
    if (!firebaseReady) return Duration.zero;
    final requestStartedAt = DateTime.now().toUtc();
    try {
      final response = await FirebaseFunctions.instance
          .httpsCallable('getServerTime')
          .call();
      final responseReceivedAt = DateTime.now().toUtc();
      final data = response.data;
      if (data is! Map || data['serverTimeMillis'] is! num) {
        throw Exception('The server time response was invalid.');
      }
      final midpointMillis = requestStartedAt.millisecondsSinceEpoch +
          responseReceivedAt.difference(requestStartedAt).inMilliseconds ~/ 2;
      return Duration(
        milliseconds:
            (data['serverTimeMillis'] as num).round() - midpointMillis,
      );
    } on FirebaseFunctionsException {
      // The server still validates expiry when attendance is submitted.
      return Duration.zero;
    } catch (_) {
      return Duration.zero;
    }
  }

  Future<List<QuizQuestion>> getQuizQuestions(String quizId) async {
    if (!firebaseReady) {
      throw Exception(
          'Firebase is not configured yet. Connect Firebase before opening a quiz.');
    }
    final doc = await FirebaseFirestore.instance
        .collection('quizzes')
        .doc(quizId)
        .get();
    final rawQuestions = doc.data()?['questions'];
    if (rawQuestions is! List || rawQuestions.isEmpty) {
      throw Exception(
          'The quiz questions are unavailable. Ask the teacher to check this quiz.');
    }
    try {
      return rawQuestions
          .map((item) => QuizQuestion.fromMap(
              Map<String, dynamic>.from(item as Map<dynamic, dynamic>)))
          .toList();
    } on FormatException {
      throw Exception(
          'The quiz questions are invalid. Ask the teacher to recreate this quiz.');
    }
  }

  Future<StudentAttendanceOutcome?> getQuizSubmission(String sessionId) async {
    if (!firebaseReady) {
      throw Exception(
          'Firebase is not configured yet. Connect Firebase before opening a quiz.');
    }
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) throw Exception('Sign in again to open this quiz.');
    final token = await user.getIdToken();
    if (token == null || token.isEmpty) {
      throw Exception('Could not get your Firebase authentication token.');
    }
    final response = await http.post(
      Uri.parse(
          'https://classtrack-worker.fatmahadad906.workers.dev/api/quizStatus'),
      headers: {
        'Content-Type': 'application/json',
        'Authorization': 'Bearer $token',
      },
      body: jsonEncode({'sessionId': sessionId}),
    );
    final data = jsonDecode(response.body);
    if (response.statusCode != 200) {
      final message = data is Map ? data['message'] as String? : null;
      throw Exception(
          message ?? 'Could not check this quiz. Please try again.');
    }
    if (data is! Map) {
      throw Exception('The server returned an invalid quiz status.');
    }
    final status = data['status']?.toString();
    if (status == 'ready') return null;
    if (status == 'already-opened') {
      return const StudentAttendanceOutcome(
        status: 'abandoned',
        message: 'This quiz attempt has ended and cannot be reopened.',
      );
    }
    if (status == 'already-recorded') {
      return _outcome({
        ...Map<String, dynamic>.from(data),
        'message': data['needsGrading'] == true
            ? 'You have already completed this quiz. The teacher will grade your written answers.'
            : 'You have already completed this quiz.',
      });
    }
    throw Exception('The server returned an unknown quiz status.');
  }

  Future<StudentAttendanceOutcome> beginQuiz({
    required String sessionId,
    required Position position,
  }) async {
    if (!firebaseReady) {
      throw Exception(
          'Firebase is not configured yet. Connect Firebase before opening a quiz.');
    }
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) throw Exception('Sign in again to open this quiz.');
    final token = await user.getIdToken();
    if (token == null || token.isEmpty) {
      throw Exception('Could not get your Firebase authentication token.');
    }
    final response = await http.post(
      Uri.parse(
          'https://classtrack-worker.fatmahadad906.workers.dev/api/startQuiz'),
      headers: {
        'Content-Type': 'application/json',
        'Authorization': 'Bearer $token',
      },
      body: jsonEncode({
        'sessionId': sessionId,
        'latitude': position.latitude,
        'longitude': position.longitude,
        'accuracyMeters': position.accuracy,
      }),
    );
    final data = jsonDecode(response.body);
    if (response.statusCode == 200 || response.statusCode == 409) {
      final outcome = _outcome(data);
      if (outcome.status == 'opened') return outcome;
      return StudentAttendanceOutcome(
        status: 'already-recorded',
        message: outcome.status == 'already-recorded'
            ? 'You have already completed this quiz.'
            : 'This quiz was already opened and cannot be reopened.',
        score: outcome.score,
        scoreTotal: outcome.scoreTotal,
        needsGrading: outcome.needsGrading,
      );
    }
    final message = data is Map ? data['message'] as String? : null;
    throw Exception(message ?? 'Could not open this quiz. Please try again.');
  }

  Future<List<StudentAttendanceRecord>> getAttendanceHistory(
    UserProfile user, {
    int? limit,
    bool archived = false,
  }) async {
    if (!firebaseReady) return const [];
    final currentUser = FirebaseAuth.instance.currentUser;
    final uid = currentUser?.uid;
    if (uid == null) throw Exception('Sign in again to view your attendance.');
    final profile =
        await FirebaseFirestore.instance.collection('users').doc(uid).get();
    final archivedIds = List<String>.from(
      profile.data()?['archivedAttendanceRecordIds'] as List? ?? const [],
    );
    if (archived) {
      final documents = await Future.wait(
        archivedIds.map((id) => _records.doc(id).get()),
      );
      return documents
          .where((doc) => doc.exists && doc.data()?['userId'] == uid)
          .map((doc) => StudentAttendanceRecord.fromMap(doc.id, doc.data()!))
          .toList()
        ..sort((a, b) => b.submittedAt.compareTo(a.submittedAt));
    }
    var query = _records
        .where('userId', isEqualTo: uid)
        .orderBy('submittedAt', descending: true);
    if (limit != null) query = query.limit(limit);
    try {
      final snapshot = await _traceRead(
        operation: 'getAttendanceHistory',
        collection: 'attendance_records',
        description:
            "where('userId', isEqualTo: uid).orderBy('submittedAt', descending: true)"
            '${limit == null ? '' : '.limit($limit)'}',
        read: () => query.get(),
      );
      return snapshot.docs
          .where((doc) => !archivedIds.contains(doc.id))
          .map((doc) => StudentAttendanceRecord.fromMap(doc.id, doc.data()))
          .toList();
    } catch (error) {
      rethrow;
    }
  }

  Future<void> archiveAttendanceRecord(String recordId) async {
    final uid = _uid;
    if (uid == null) throw Exception('Sign in again to update your history.');
    await FirebaseFirestore.instance.collection('users').doc(uid).update({
      'archivedAttendanceRecordIds': FieldValue.arrayUnion([recordId]),
    });
  }

  Future<void> restoreAttendanceRecord(String recordId) async {
    final uid = _uid;
    if (uid == null) throw Exception('Sign in again to update your history.');
    await FirebaseFirestore.instance.collection('users').doc(uid).update({
      'archivedAttendanceRecordIds': FieldValue.arrayRemove([recordId]),
    });
  }

  Future<void> deleteAttendanceRecord(String recordId) async {
    if (!firebaseReady) {
      throw Exception(
          'Firebase is not configured yet. Connect Firebase before deleting history.');
    }
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) throw Exception('Sign in again to delete this history.');
    final uid = user.uid;
    final token = await user.getIdToken();
    if (token == null || token.isEmpty) {
      throw Exception('Could not get your Firebase authentication token.');
    }
    final profileRef = FirebaseFirestore.instance.collection('users').doc(uid);
    final requestId =
        await _getOrCreateDeleteRequestId(profileRef, uid, recordId);
    final response = await http.post(
      Uri.parse(
          'https://classtrack-worker.fatmahadad906.workers.dev/api/deleteAttendanceRecord'),
      headers: {
        'Content-Type': 'application/json',
        'Authorization': 'Bearer $token',
      },
      body: jsonEncode({'recordId': recordId, 'requestId': requestId}),
    );
    final data = jsonDecode(response.body);
    if (response.statusCode == 409 &&
        data is Map &&
        data['status'] == 'superseded' &&
        data['outcome'] == 'record-changed' &&
        data['userId'] == uid &&
        data['recordId'] == recordId &&
        data['requestId'] == requestId) {
      if (FirebaseAuth.instance.currentUser?.uid == uid) {
        await _completeDeleteRequest(profileRef, uid, recordId, requestId);
      }
      throw Exception(
        'The attendance record changed. Please try deleting it again.',
      );
    }
    if (response.statusCode != 200) {
      final message = data is Map ? data['message'] as String? : null;
      throw Exception(message ?? 'Could not delete this attendance record.');
    }
    if (data is! Map ||
        data['status'] != 'deleted' ||
        data['userId'] != uid ||
        data['recordId'] != recordId ||
        data['requestId'] != requestId ||
        (data['outcome'] != 'deleted' && data['outcome'] != 'already-absent')) {
      throw Exception('The server returned an unverified deletion result.');
    }
    // Do not consume a request while another account is signed in. The entry
    // remains scoped to this UID and will be reused if that account returns.
    if (FirebaseAuth.instance.currentUser?.uid != uid) return;
    await _completeDeleteRequest(profileRef, uid, recordId, requestId);
    await profileRef.update({
      'archivedAttendanceRecordIds': FieldValue.arrayRemove([recordId]),
    });
  }

  Future<String> _getOrCreateDeleteRequestId(
    DocumentReference<Map<String, dynamic>> profileRef,
    String uid,
    String recordId,
  ) {
    return FirebaseFirestore.instance
        .runTransaction<String>((transaction) async {
      final snapshot = await transaction.get(profileRef);
      if (!snapshot.exists) {
        throw Exception('Your profile could not be found. Sign in again.');
      }
      final pending = _readPendingDeleteRequests(snapshot.data());
      final existing = pending[recordId];
      if (existing is Map &&
          existing['userId'] == uid &&
          existing['recordId'] == recordId &&
          existing['requestId'] is String &&
          _isValidDeleteRequestId(existing['requestId'] as String)) {
        return existing['requestId'] as String;
      }
      final requestId = _newDeleteRequestId();
      pending[recordId] = {
        'userId': uid,
        'recordId': recordId,
        'requestId': requestId,
      };
      transaction.update(profileRef, {_pendingDeleteRequestsField: pending});
      return requestId;
    });
  }

  Future<void> _completeDeleteRequest(
    DocumentReference<Map<String, dynamic>> profileRef,
    String uid,
    String recordId,
    String requestId,
  ) async {
    await FirebaseFirestore.instance.runTransaction<void>((transaction) async {
      final snapshot = await transaction.get(profileRef);
      final pending = _readPendingDeleteRequests(snapshot.data());
      final updated = PendingAttendanceDeleteRequests.removeIfMatches(
        pending,
        uid: uid,
        recordId: recordId,
        requestId: requestId,
      );
      if (updated.length == pending.length) return;
      transaction.update(profileRef, {_pendingDeleteRequestsField: updated});
    });
  }

  Map<String, dynamic> _readPendingDeleteRequests(Map<String, dynamic>? data) {
    final value = data?[_pendingDeleteRequestsField];
    if (value is! Map) return <String, dynamic>{};
    return value.map((key, value) => MapEntry(key.toString(), value));
  }

  String _newDeleteRequestId() => List.generate(
        24,
        (_) =>
            _deleteRequestRandom.nextInt(256).toRadixString(16).padLeft(2, '0'),
      ).join();

  bool _isValidDeleteRequestId(String value) =>
      RegExp(r'^[A-Za-z0-9_-]{16,128}$').hasMatch(value);

  Future<StudentAttendanceOutcome> submitPunchIn({
    required String sessionId,
    required Position position,
  }) async {
    if (!firebaseReady) {
      throw Exception(
          'Firebase is not configured yet. Connect Firebase before recording attendance.');
    }

    final user = FirebaseAuth.instance.currentUser;
    if (user == null) {
      throw Exception('Sign in again to record attendance.');
    }

    final token = await user.getIdToken();
    if (token == null || token.isEmpty) {
      throw Exception('Could not get your Firebase authentication token.');
    }

    final response = await http.post(
      Uri.parse(
        'https://classtrack-worker.fatmahadad906.workers.dev/api/submitPunchIn',
      ),
      headers: {
        'Content-Type': 'application/json',
        'Authorization': 'Bearer $token',
      },
      body: jsonEncode({
        'sessionId': sessionId,
        'latitude': position.latitude,
        'longitude': position.longitude,
        'accuracyMeters': position.accuracy,
      }),
    );

    if (response.statusCode == 200) {
      return _outcome(jsonDecode(response.body));
    }

    final data = jsonDecode(response.body);
    if (_isDuplicateAttendanceError(data)) return _alreadyRecordedOutcome();
    if (response.statusCode == 409) return _outcome(data);
    throw _rejected(data, 'Attendance could not be submitted.');
  }

  Future<StudentAttendanceOutcome> submitQuiz({
    required String sessionId,
    required List<Object?> answers,
    required Position position,
    bool expired = false,
  }) async {
    if (!firebaseReady) {
      throw Exception(
          'Firebase is not configured yet. Connect Firebase before submitting a quiz.');
    }
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) {
      throw Exception('Sign in again to submit your attendance.');
    }
    final token = await user.getIdToken();
    if (token == null || token.isEmpty) {
      throw Exception('Could not get your Firebase authentication token.');
    }
    final response = await http.post(
      Uri.parse(
        'https://classtrack-worker.fatmahadad906.workers.dev/api/submitQuizAttendance',
      ),
      headers: {
        'Content-Type': 'application/json',
        'Authorization': 'Bearer $token',
      },
      body: jsonEncode({
        'sessionId': sessionId,
        'answers': answers,
        'latitude': position.latitude,
        'longitude': position.longitude,
        'accuracyMeters': position.accuracy,
        if (expired) 'expired': true,
      }),
    );
    final data = jsonDecode(response.body);
    if (_isDuplicateAttendanceError(data)) return _alreadyRecordedOutcome();
    if (response.statusCode == 200 || response.statusCode == 409) {
      return _outcome(data);
    }
    throw _rejected(data, 'Could not submit your quiz. Please try again.');
  }

  StudentAttendanceOutcome _outcome(Object? data) {
    if (data is! Map) {
      throw Exception('The server returned an invalid attendance result.');
    }
    final result = Map<String, dynamic>.from(data);
    final status = result['status'] as String? ?? 'rejected';
    final message = result['message'] as String?;
    return StudentAttendanceOutcome(
      status: status,
      distanceMeters: (result['distanceMeters'] as num?)?.toDouble(),
      score: (result['score'] as num?)?.toInt(),
      scoreTotal: (result['scoreTotal'] as num?)?.toInt(),
      autoScore: (result['autoScore'] as num?)?.toInt(),
      autoTotal: (result['autoTotal'] as num?)?.toInt(),
      writtenTotal: (result['writtenTotal'] as num?)?.toInt() ?? 0,
      writtenScore: (result['writtenScore'] as num?)?.toInt(),
      needsGrading: result['needsGrading'] as bool? ?? false,
      answeredCount: (result['answeredCount'] as num?)?.toInt(),
      expired: result['expired'] as bool? ?? false,
      message: status == 'already-recorded'
          ? (result['needsGrading'] == true
              ? 'You have already completed this quiz. The teacher will grade your written answers.'
              : 'Your attendance has already been recorded for this session.')
          : message,
    );
  }

  AttendanceSubmissionException _rejected(Object? data, String fallback) {
    final body = data is Map ? data : const <String, dynamic>{};
    return AttendanceSubmissionException(
      code: body['error']?.toString(),
      message: body['message']?.toString() ?? fallback,
    );
  }

  bool _isDuplicateAttendanceError(Object? data) {
    if (data is! Map) return false;
    final error = data['error']?.toString().toLowerCase();
    final message = data['message']?.toString().toLowerCase() ?? '';
    return error == 'already-recorded' ||
        (message.contains('already exists') &&
            message.contains('attendance_records'));
  }

  StudentAttendanceOutcome _alreadyRecordedOutcome() =>
      const StudentAttendanceOutcome(
        status: 'already-recorded',
        message: 'Your attendance has already been recorded for this session.',
      );
}

/// A rejected attendance call, carrying the Worker's typed error code so the
/// screen can show the message that belongs to that outcome.
///
/// The attendance Worker is called over HTTP, not through a callable function,
/// so its `{"error": ..., "message": ...}` body is the only place the code
/// survives. Throwing this instead of a bare Exception keeps it.
class AttendanceSubmissionException implements Exception {
  const AttendanceSubmissionException({this.code, required this.message});

  final String? code;
  final String message;

  @override
  String toString() => message;
}
