import '../../models/teacher_models.dart';

bool isValidAssignmentQuiz(List<QuizQuestion> questions) =>
    questions.length == 5 &&
    questions.every((question) =>
        question.type == QuizQuestionType.multipleChoice &&
        question.question.trim().isNotEmpty &&
        question.options.length == 4 &&
        question.options.every((option) => option.trim().isNotEmpty) &&
        question.correctIndex != null &&
        question.correctIndex! >= 0 &&
        question.correctIndex! < question.options.length);

bool areAllAssignmentQuizAnswersSelected(
  List<QuizQuestion> questions,
  List<Object?> answers,
) =>
    isValidAssignmentQuiz(questions) &&
    answers.length == 5 &&
    answers.every((answer) => answer is int && answer >= 0 && answer < 4);
