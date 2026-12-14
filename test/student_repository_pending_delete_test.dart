import 'package:flutter_test/flutter_test.dart';
import 'package:classtrack/services/student_repository.dart';

void main() {
  const uid = 'student-a';
  const recordId = 'session-a_student-a';

  test('confirmed superseded response clears the matching pending request', () {
    final result = PendingAttendanceDeleteRequests.removeIfMatches(
      {
        recordId: {
          'userId': uid,
          'recordId': recordId,
          'requestId': 'old-request-id-123456',
        },
      },
      uid: uid,
      recordId: recordId,
      requestId: 'old-request-id-123456',
    );

    expect(result, isEmpty);
  });

  test('late old response cannot clear a newer request for the same record',
      () {
    final newerRequest = {
      'userId': uid,
      'recordId': recordId,
      'requestId': 'new-request-id-123456',
    };
    final result = PendingAttendanceDeleteRequests.removeIfMatches(
      {recordId: newerRequest},
      uid: uid,
      recordId: recordId,
      requestId: 'old-request-id-123456',
    );

    expect(result[recordId], equals(newerRequest));
  });

  test('request identity must match both user and attendance record', () {
    final pending = {
      recordId: {
        'userId': uid,
        'recordId': recordId,
        'requestId': 'request-id-1234567890',
      },
    };

    expect(
      PendingAttendanceDeleteRequests.removeIfMatches(
        pending,
        uid: 'another-user',
        recordId: recordId,
        requestId: 'request-id-1234567890',
      ),
      equals(pending),
    );
    expect(
      PendingAttendanceDeleteRequests.removeIfMatches(
        pending,
        uid: uid,
        recordId: 'another-record_student-a',
        requestId: 'request-id-1234567890',
      ),
      equals(pending),
    );
  });
}
