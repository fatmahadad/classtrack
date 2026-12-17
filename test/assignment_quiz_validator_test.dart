import 'package:classtrack/core/utils/assignment_quiz_validator.dart';
import 'package:classtrack/models/teacher_models.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final fiveMcq = List.generate(
    5,
    (index) => QuizQuestion(
      question: 'Question ${index + 1}',
      options: const ['A', 'B', 'C', 'D'],
      correctIndex: index % 4,
    ),
  );
  final mixed = [
    ...fiveMcq,
    const QuizQuestion(
      question: 'The sky is blue.',
      type: QuizQuestionType.trueFalse,
      correctAnswer: 'true',
    ),
    const QuizQuestion(
      question: 'Explain osmosis.',
      type: QuizQuestionType.definition,
      correctAnswer: 'water moving across a membrane',
    ),
  ];

  test('accepts the default five multiple-choice questions', () {
    expect(isValidQuiz(fiveMcq), isTrue);
  });

  test('accepts more questions and mixed types', () {
    expect(isValidQuiz(mixed), isTrue);
    expect(isValidQuiz(fiveMcq.take(2).toList()), isTrue);
  });

  test('rejects an incomplete question', () {
    expect(
      isValidQuiz([
        ...fiveMcq.take(2),
        const QuizQuestion(question: 'Written', type: QuizQuestionType.definition),
      ]),
      isFalse,
    );
    expect(isValidQuiz(const []), isFalse);
    expect(
      isValidQuiz([
        const QuizQuestion(question: 'No correct option', options: ['A', 'B']),
      ]),
      isFalse,
    );
  });

  test('requires every question to be answered for an in-time submission', () {
    expect(hasEveryAnswer(fiveMcq, [0, 1, 2, 3, 0]), isTrue);
    expect(hasEveryAnswer(fiveMcq, [0, 1, 2, 3, null]), isFalse);
    expect(hasEveryAnswer(fiveMcq, [0, 1, 2, 3, 4]), isFalse);
    expect(
      hasEveryAnswer(mixed, [0, 1, 2, 3, 0, true, 'water across a membrane']),
      isTrue,
    );
    expect(hasEveryAnswer(mixed, [0, 1, 2, 3, 0, true, '   ']), isFalse);
  });

  test('counts answered questions for the expiry path', () {
    expect(answeredCount(fiveMcq, [0, null, null, 3, null]), 2);
    expect(hasWrittenQuestions(mixed), isTrue);
    expect(hasWrittenQuestions(fiveMcq), isFalse);
  });
}
