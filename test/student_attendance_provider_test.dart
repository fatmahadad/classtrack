import 'package:classtrack/models/student_models.dart';
import 'package:classtrack/providers/student_attendance_provider.dart';
import 'package:classtrack/services/location_service.dart';
import 'package:classtrack/services/student_repository.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geolocator/geolocator.dart';

class FakeLocationService extends LocationService {
  FakeLocationService(this.failure) : super(firebaseReady: false);
  final Object failure;

  @override
  Future<Position> getCurrentPosition() async => throw failure;
}

class FakeAttendanceRepository extends StudentRepository {
  FakeAttendanceRepository() : super(firebaseReady: false);
  int punchCalls = 0;
  int quizCalls = 0;

  @override
  Future<StudentAttendanceOutcome> submitPunchIn({
    required String sessionId,
    required Position position,
  }) async {
    punchCalls++;
    return const StudentAttendanceOutcome(status: 'present');
  }

  @override
  Future<StudentAttendanceOutcome> submitQuiz({
    bool expired = false,
    required String sessionId,
    required List<Object?> answers,
    required Position position,
  }) async {
    quizCalls++;
    return const StudentAttendanceOutcome(
        status: 'present', score: 5, scoreTotal: 5);
  }
}

void main() {
  test('location failure is exposed as provider error and clears loading',
      () async {
    final provider = StudentAttendanceProvider(
      locationService: FakeLocationService(StateError('permission denied')),
      repository: FakeAttendanceRepository(),
    );
    final states = <bool>[];
    provider.addListener(() => states.add(provider.gettingLocation));

    final position = await provider.refreshLocation();

    expect(position, isNull);
    expect(provider.locationError, contains('permission denied'));
    expect(provider.gettingLocation, isFalse);
    expect(states, [true, false]);
    provider.dispose();
  });

  test('does not submit when no location is available', () async {
    final repository = FakeAttendanceRepository();
    final provider = StudentAttendanceProvider(
      locationService: FakeLocationService(StateError('offline')),
      repository: repository,
    );
    await provider.refreshLocation();

    final result = await provider.submitPunchIn('session-1');
    final quiz = await provider.submitQuiz('session-1', [0, 1, 2, 3, 0]);

    expect(result.status, 'rejected');
    expect(quiz.status, 'rejected');
    expect(repository.punchCalls, 0);
    expect(repository.quizCalls, 0);
    expect(provider.submitting, isFalse);
    provider.dispose();
  });
}
