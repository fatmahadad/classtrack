import 'dart:async';

import 'package:classtrack/models/teacher_models.dart';
import 'package:classtrack/services/teacher_repository.dart';
import 'package:flutter_test/flutter_test.dart';

SessionSubmission _submission(String id, String status) => SessionSubmission(
      id: id,
      name: 'Student $id',
      studentId: 'S-$id',
      status: status,
    );

void main() {
  test('emits accepted attendance before the attempts query answers', () async {
    final accepted = StreamController<List<SessionSubmission>>();
    final rejected = StreamController<List<SessionSubmission>>();
    final seen = <SessionSubmissionsSnapshot>[];
    final subscription = combineSessionSubmissions(
      accepted: accepted.stream,
      rejected: rejected.stream,
    ).listen(seen.add);
    addTearDown(() async {
      await subscription.cancel();
      await accepted.close();
      await rejected.close();
    });

    accepted.add([_submission('student-1', 'present')]);
    await Future<void>.delayed(Duration.zero);

    expect(seen, hasLength(1));
    expect(seen.single.submissions.single.status, 'present');
    expect(seen.single.rejectedUnavailable, isFalse);
  });

  test('a refused attempts query degrades instead of blanking the list',
      () async {
    final accepted = StreamController<List<SessionSubmission>>();
    final rejected = StreamController<List<SessionSubmission>>();
    final seen = <SessionSubmissionsSnapshot>[];
    final subscription = combineSessionSubmissions(
      accepted: accepted.stream,
      rejected: rejected.stream,
    ).listen(seen.add);
    addTearDown(() async {
      await subscription.cancel();
      await accepted.close();
      await rejected.close();
    });

    rejected.addError(Exception('Missing or insufficient permissions.'));
    accepted.add([_submission('student-1', 'present')]);
    await Future<void>.delayed(Duration.zero);

    expect(seen.last.submissions.single.status, 'present');
    expect(seen.last.rejectedUnavailable, isTrue);
  });

  test('a refused attempts query that answers last keeps the accepted list',
      () async {
    final accepted = StreamController<List<SessionSubmission>>();
    final rejected = StreamController<List<SessionSubmission>>();
    final seen = <SessionSubmissionsSnapshot>[];
    final subscription = combineSessionSubmissions(
      accepted: accepted.stream,
      rejected: rejected.stream,
    ).listen(seen.add);
    addTearDown(() async {
      await subscription.cancel();
      await accepted.close();
      await rejected.close();
    });

    accepted.add([
      _submission('student-1', 'present'),
      _submission('student-2', 'present'),
    ]);
    await Future<void>.delayed(Duration.zero);
    rejected.addError(Exception('Missing or insufficient permissions.'));
    await Future<void>.delayed(Duration.zero);

    expect(seen, hasLength(2));
    expect(seen.last.submissions, hasLength(2));
    expect(seen.last.rejectedUnavailable, isTrue);
  });

  test('an accepted record wins over a rejected attempt for the same student',
      () async {
    final accepted = StreamController<List<SessionSubmission>>();
    final rejected = StreamController<List<SessionSubmission>>();
    final seen = <SessionSubmissionsSnapshot>[];
    final subscription = combineSessionSubmissions(
      accepted: accepted.stream,
      rejected: rejected.stream,
    ).listen(seen.add);
    addTearDown(() async {
      await subscription.cancel();
      await accepted.close();
      await rejected.close();
    });

    accepted.add([_submission('student-1', 'present')]);
    rejected.add([
      _submission('student-1', 'rejected'),
      _submission('student-2', 'rejected'),
    ]);
    await Future<void>.delayed(Duration.zero);

    final merged = seen.last.submissions;
    expect(merged, hasLength(2));
    expect(merged.firstWhere((s) => s.id == 'student-1').status, 'present');
    expect(merged.firstWhere((s) => s.id == 'student-2').status, 'rejected');
    expect(seen.last.rejectedUnavailable, isFalse);
  });

  test('an error on the accepted stream still fails the list', () async {
    await expectLater(
      combineSessionSubmissions(
        accepted: Stream<List<SessionSubmission>>.error(Exception('refused')),
        rejected: const Stream<List<SessionSubmission>>.empty(),
      ),
      emitsError(isA<Exception>()),
    );
  });
}
