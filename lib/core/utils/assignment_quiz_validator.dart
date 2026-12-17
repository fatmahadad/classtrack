import '../../models/teacher_models.dart';

/// A quiz is valid when it has at least one question and every question is
/// complete for its own type.
///
/// The teacher chooses how many questions a quiz has and which types they are.
/// The assignment format only starts the builder with five multiple-choice
/// questions; it does not cap the quiz at five or force a single type.
bool isValidQuiz(List<QuizQuestion> questions) {
  if (questions.isEmpty) return false;
  return questions.every((question) {
    if (question.question.trim().isEmpty) return false;
    switch (question.type) {
      case QuizQuestionType.multipleChoice:
        final correct = question.correctIndex;
        return question.options.length >= 2 &&
            question.options.every((option) => option.trim().isNotEmpty) &&
            correct != null &&
            correct >= 0 &&
            correct < question.options.length;
      case QuizQuestionType.trueFalse:
        return question.correctAnswer == 'true' ||
            question.correctAnswer == 'false';
      case QuizQuestionType.definition:
        return (question.correctAnswer ?? '').trim().isNotEmpty;
    }
  });
}

/// Whether every question has a usable answer, which an in-time submission
/// requires. Questions left unanswered only survive on the expiry path.
bool hasEveryAnswer(List<QuizQuestion> questions, List<Object?> answers) {
  if (answers.length != questions.length) return false;
  for (var index = 0; index < questions.length; index++) {
    if (!_isValidAnswer(questions[index], answers[index])) return false;
  }
  return true;
}

/// How many questions carry a usable answer.
int answeredCount(List<QuizQuestion> questions, List<Object?> answers) {
  var count = 0;
  for (var index = 0; index < questions.length; index++) {
    if (_isValidAnswer(questions[index], answers[index])) count++;
  }
  return count;
}

/// Whether a quiz has any question a teacher has to mark by hand.
bool hasWrittenQuestions(List<QuizQuestion> questions) =>
    questions.any((question) => question.type == QuizQuestionType.definition);

bool _isValidAnswer(QuizQuestion question, Object? answer) =>
    switch (question.type) {
      QuizQuestionType.multipleChoice => answer is int &&
          answer >= 0 &&
          answer < question.options.length,
      QuizQuestionType.trueFalse => answer is bool,
      QuizQuestionType.definition => answer is String && answer.trim().isNotEmpty,
    };
