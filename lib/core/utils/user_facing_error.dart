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
