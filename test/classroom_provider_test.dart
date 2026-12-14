import 'package:classtrack/models/classroom.dart';
import 'package:classtrack/providers/classroom_provider.dart';
import 'package:classtrack/services/classroom_repository.dart';
import 'package:flutter_test/flutter_test.dart';

class FakeClassroomRepository extends ClassroomRepository {
  FakeClassroomRepository({this.classes = const [], this.error})
      : super(firebaseReady: false);

  final List<Classroom> classes;
  final Object? error;
  int calls = 0;

  @override
  Future<List<Classroom>> getClasses() async {
    calls++;
    if (error != null) throw error!;
    return classes;
  }
}

void main() {
  test('ClassroomProvider loads classes from its injected fake repository',
      () async {
    final classroom = Classroom(
      id: 'class-1',
      name: 'Mobile Programming',
      code: 'ABC123',
      teacher: 'Dr. Amany',
      time: '09:00',
      color: 0xFF1E4FD8,
    );
    final repository = FakeClassroomRepository(classes: [classroom]);
    final provider = ClassroomProvider(repository);
    final notifications = <bool>[];
    provider.addListener(() => notifications.add(provider.loading));

    await provider.load();

    expect(repository.calls, 1);
    expect(provider.classes, [classroom]);
    expect(provider.loading, isFalse);
    expect(provider.error, isNull);
    expect(notifications, [true, false]);
    provider.dispose();
  });

  test('ClassroomProvider exposes a friendly error and clears loading',
      () async {
    final provider = ClassroomProvider(
      FakeClassroomRepository(error: StateError('offline')),
    );

    await provider.load();

    expect(provider.loading, isFalse);
    expect(provider.classes, isEmpty);
    expect(provider.error, contains('Check your connection'));
    provider.dispose();
  });
}
