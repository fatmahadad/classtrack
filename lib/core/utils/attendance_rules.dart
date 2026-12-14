import '../../models/teacher_models.dart';

/// Pure attendance rules.
///
/// Each function mirrors the matching rule in the ClassTrack Worker
/// (`worker/src/submit-punch-in.ts` and `worker/src/submit-quiz-attendance.ts`)
/// so the app and the server agree on what an accepted attempt is, and so the
/// rules can be tested without Firebase, geolocation or a network.

/// Whether an attempt is inside the attendance area.
///
/// Mirrors the Worker's `isWithinRadius`: the exact boundary
/// (`distanceMeters == radiusMeters`) is inside, and the GPS accuracy reported
/// with the position widens the radius.
bool isWithinAttendanceRadius({
  required double distanceMeters,
  required double radiusMeters,
  double accuracyMeters = 0,
}) =>
    distanceMeters <= radiusMeters + accuracyMeters;

/// Whether a session can no longer accept an attempt.
///
/// Mirrors the Worker's expiry check: a session is expired when it is closed,
/// when it has no readable `expiresAt`, or when `expiresAt` is not after [now].
bool isSessionExpired({
  required DateTime now,
  DateTime? expiresAt,
  bool closed = false,
}) =>
    closed || expiresAt == null || !expiresAt.isAfter(now);

/// The id of the one attendance record a student can have in a session.
///
/// Mirrors the Worker, which writes `attendance_records/{sessionId}_{uid}` with
/// an atomic create: a second attempt by the same student resolves to the same
/// document, so it is reported as `already-recorded` instead of adding a record.
String attendanceRecordId({
  required String sessionId,
  required String userId,
}) =>
    '${sessionId}_$userId';

/// Score of a quiz submission, out of `questions.length`.
///
/// Mirrors the Worker's `autoGradeQuiz` for multiple-choice questions, which is
/// the only type an assignment quiz can contain (see `isValidAssignmentQuiz`).
/// Written-answer questions are graded by the Worker and are not scored here.
int gradeQuizScore(List<QuizQuestion> questions, List<Object?> answers) {
  var score = 0;
  for (var index = 0; index < questions.length; index++) {
    final question = questions[index];
    if (question.type != QuizQuestionType.multipleChoice) continue;
    final answer = index < answers.length ? answers[index] : null;
    if (answer is int && answer == question.correctIndex) score++;
  }
  return score;
}
