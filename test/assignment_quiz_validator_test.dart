import 'package:classtrack/core/utils/assignment_quiz_validator.dart';
import 'package:classtrack/models/teacher_models.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final validQuestions = List.generate(
    5,
    (index) => QuizQuestion(
      question: 'Question ${index + 1}',
      options: const ['A', 'B', 'C', 'D'],
      correctIndex: index % 4,
    ),
  );

  test('accepts exactly five complete multiple-choice questions', () {
    expect(isValidAssignmentQuiz(validQuestions), isTrue);
  });

  test('rejects the wrong count and non-MCQ question types', () {
    expect(isValidAssignmentQuiz(validQuestions.take(4).toList()), isFalse);
    expect(
      isValidAssignmentQuiz([
        ...validQuestions.take(4),
        const QuizQuestion(
          question: 'Written',
          type: QuizQuestionType.definition,
          correctAnswer: 'answer',
        ),
      ]),
      isFalse,
    );
  });

  test('requires all five valid answers before assignment submission', () {
    expect(
      areAllAssignmentQuizAnswersSelected(validQuestions, [0, 1, 2, 3, 0]),
      isTrue,
    );
    expect(
      areAllAssignmentQuizAnswersSelected(validQuestions, [0, 1, 2, 3, null]),
      isFalse,
    );
    expect(
      areAllAssignmentQuizAnswersSelected(validQuestions, [0, 1, 2, 3, 4]),
      isFalse,
    );
  });
}
