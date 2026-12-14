import 'package:classtrack/models/teacher_models.dart';
import 'package:classtrack/screens/teacher/session_results_screen.dart';
import 'package:classtrack/services/teacher_repository.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

final _session = AttendanceSession(
  id: 'session-1',
  classId: 'class-1',
  className: 'Chemistry',
  semester: 'Fall 2026',
  mode: SessionMode.punchIn,
  radiusMeters: 50,
  latitude: 30,
  longitude: 31,
  createdAt: DateTime(2026, 12, 15, 9),
  expiresAt: DateTime(2026, 12, 15, 9, 2),
);

const _students = [
  ClassStudent(id: 'u1', name: 'Mona Adel', studentId: 'S-1'),
  ClassStudent(id: 'u2', name: 'Youssef Samir', studentId: 'S-2'),
];

class _StubRepository extends TeacherRepository {
  _StubRepository({required this.rejectedUnavailable})
      : super(firebaseReady: false);

  final bool rejectedUnavailable;

  @override
  Future<AttendanceSession> getSession(String sessionId) async => _session;

  @override
  Future<List<ClassStudent>> getStudents(String classId) async => _students;

  @override
  Future<List<QuizQuestion>> getQuizQuestions(String quizId) async => const [];

  @override
  Future<SessionSubmissionsSnapshot> getSubmissions(String sessionId) async =>
      SessionSubmissionsSnapshot(
        submissions: const [
          SessionSubmission(
              id: 'u1', name: 'Mona Adel', studentId: 'S-1', status: 'present'),
        ],
        rejectedUnavailable: rejectedUnavailable,
      );
}

void main() {
  testWidgets('results render when the rejected attempts cannot be read',
      (tester) async {
    await tester.pumpWidget(Provider<TeacherRepository>(
      create: (_) => _StubRepository(rejectedUnavailable: true),
      child: const MaterialApp(home: SessionResultsScreen(sessionId: 's-1')),
    ));
    await tester.pumpAndSettle();

    expect(find.text('Mona Adel'), findsOneWidget);
    expect(find.text('Youssef Samir'), findsOneWidget);
    expect(find.text('Rejected attempts unavailable'), findsOneWidget);
  });

  testWidgets('results show no note when the rejected attempts are readable',
      (tester) async {
    await tester.pumpWidget(Provider<TeacherRepository>(
      create: (_) => _StubRepository(rejectedUnavailable: false),
      child: const MaterialApp(home: SessionResultsScreen(sessionId: 's-1')),
    ));
    await tester.pumpAndSettle();

    expect(find.text('Mona Adel'), findsOneWidget);
    expect(find.text('Rejected attempts unavailable'), findsNothing);
  });
}
