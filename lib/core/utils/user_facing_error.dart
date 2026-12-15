import 'package:firebase_core/firebase_core.dart';

/// Converts repository and Firebase failures into messages suitable for users.
/// Firebase exception messages are intentionally never passed through.
String userFacingError(
  Object error, {
  required String fallback,
  String? permissionDenied,
}) {
  if (error is FirebaseException) {
    switch (error.code) {
      case 'permission-denied':
        return permissionDenied ?? 'You do not have permission to do that.';
      case 'unauthenticated':
        return 'Your session has ended. Sign in again and try once more.';
      case 'unavailable':
      case 'network-request-failed':
        return 'Connection problem. Check your internet and try again.';
      case 'already-exists':
        return 'This entry already exists.';
      default:
        return fallback;
    }
  }

  final message = error.toString().replaceFirst('Exception: ', '').trim();
  switch (message) {
    case 'Enter the 6-character class code.':
      return 'Enter the 6-character class code.';
    case 'Sign in again and try joining.':
    case 'Sign in again to view your classes.':
    case 'Your Firebase session expired. Sign in again.':
      return 'Your session has ended. Sign in again and try once more.';
    case 'No class was found with that code. Check it and try again.':
      return 'We could not find a class with that code. Check it and try again.';
    case 'You have already joined this class.':
      return 'You have already joined this class.';
    case 'Your student ID is not registered for this class yet. Ask your teacher to add it.':
      return 'Your student ID is not on this class roster yet. Ask your teacher to add it.';
    case 'An existing student record uses this Student ID. Review it before adding the allowed student.':
      return 'That student ID is already on the class roster.';
    case 'Student ID is required.':
      return 'Enter the student ID and try again.';
    default:
      return fallback;
  }
}

/// The four attendance outcomes the brief requires to read differently, plus
/// the two other rejections the attendance Worker can return.
const attendanceAcceptedMessage = 'You are marked present for this session.';
const attendanceOutsideAreaMessage =
    'You are outside the attendance area. Move closer to your teacher and try again.';
const attendanceExpiredMessage =
    'This session has expired. Ask your teacher to start a new one.';
const attendanceAlreadyRecordedMessage =
    'Your attendance has already been recorded for this session.';
const attendanceNotEnrolledMessage =
    'You are not enrolled in this class. Ask your teacher to add you.';
const attendanceSignInMessage =
    'Your session has ended. Sign in again and punch in once more.';
const attendanceLocationMessage =
    'Your location could not be verified. Turn on location and try again.';
const attendanceNotRecordedMessage =
    'Attendance was not recorded. Check your connection and try again.';

/// User-facing text for a rejected attendance call.
///
/// [code] is the typed error code the Worker returns in the `error` field of
/// its JSON body (see worker/src/errors.ts), and [serverMessage] is the
/// `message` field it returns with it. The Worker uses `permission-denied` for
/// both an out-of-area attempt and a student who is not enrolled, so those two
/// are told apart by the message the Worker sends with the code.
String attendanceRejectionMessage({String? code, String? serverMessage}) {
  final message = (serverMessage ?? '').toLowerCase();
  switch (code) {
    case 'already-recorded':
    case 'already-exists':
      return attendanceAlreadyRecordedMessage;
    case 'deadline-exceeded':
      return attendanceExpiredMessage;
    case 'permission-denied':
      if (message.contains('outside')) return attendanceOutsideAreaMessage;
      if (message.contains('not enrolled')) return attendanceNotEnrolledMessage;
      return attendanceNotRecordedMessage;
    case 'unauthenticated':
      return attendanceSignInMessage;
    case 'invalid-argument':
      return attendanceLocationMessage;
    default:
      return attendanceNotRecordedMessage;
  }
}
