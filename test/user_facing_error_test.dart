import 'package:classtrack/core/utils/user_facing_error.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('attendance outcome messages', () {
    test('an out-of-area rejection is not the generic message', () {
      expect(
        attendanceRejectionMessage(
          code: 'permission-denied',
          serverMessage: 'You are outside the attendance area.',
        ),
        attendanceOutsideAreaMessage,
      );
      expect(attendanceOutsideAreaMessage, isNot(attendanceNotRecordedMessage));
    });

    test('an expired session has its own message', () {
      expect(
        attendanceRejectionMessage(
          code: 'deadline-exceeded',
          serverMessage: 'This attendance session has expired.',
        ),
        attendanceExpiredMessage,
      );
      expect(attendanceExpiredMessage, isNot(attendanceOutsideAreaMessage));
    });

    test('an already recorded attempt has its own message', () {
      expect(
        attendanceRejectionMessage(code: 'already-recorded'),
        attendanceAlreadyRecordedMessage,
      );
      expect(attendanceAlreadyRecordedMessage, isNot(attendanceExpiredMessage));
    });

    test('not being enrolled is told apart from being out of area', () {
      expect(
        attendanceRejectionMessage(
          code: 'permission-denied',
          serverMessage: 'You are not enrolled in this class.',
        ),
        attendanceNotEnrolledMessage,
      );
    });

    test('the four required outcomes never share the same text', () {
      final texts = {
        attendanceAcceptedMessage,
        attendanceOutsideAreaMessage,
        attendanceExpiredMessage,
        attendanceAlreadyRecordedMessage,
      };
      expect(texts, hasLength(4));
      for (final text in texts) {
        expect(text.trim(), isNotEmpty);
      }
    });

    test('the accepted subtitle does not repeat the result title', () {
      expect(attendanceAcceptedMessage.toLowerCase(),
          isNot(contains('attendance recorded')));
    });

    test('an unknown or missing code falls back to the connection message', () {
      expect(attendanceRejectionMessage(), attendanceNotRecordedMessage);
      expect(attendanceRejectionMessage(code: 'internal'),
          attendanceNotRecordedMessage);
      expect(
        attendanceRejectionMessage(
          code: 'permission-denied',
          serverMessage: 'Something else went wrong.',
        ),
        attendanceNotRecordedMessage,
      );
    });

    test('sign-in and location failures have their own text', () {
      expect(attendanceRejectionMessage(code: 'unauthenticated'),
          attendanceSignInMessage);
      expect(attendanceRejectionMessage(code: 'invalid-argument'),
          attendanceLocationMessage);
    });
  });
}
