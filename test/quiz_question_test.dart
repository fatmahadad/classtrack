import 'package:flutter_test/flutter_test.dart';

import 'package:classtrack/models/teacher_models.dart';

void main() {
  test('parsesValidMultipleChoiceQuestion', () {
    final question = QuizQuestion.fromMap({
      'question': 'Which planet is known as the Red Planet?',
      'type': 'multipleChoice',
      'options': ['Earth', 'Mars', 'Venus'],
      'correctIndex': 1,
    });

    expect(question.question, 'Which planet is known as the Red Planet?');
    expect(question.type, QuizQuestionType.multipleChoice);
    expect(question.options, ['Earth', 'Mars', 'Venus']);
    expect(question.correctIndex, 1);
  });

  test('rejectsMultipleChoiceQuestionWithInvalidCorrectIndex', () {
    expect(
      () => QuizQuestion.fromMap({
        'question': 'Pick an answer',
        'type': 'multipleChoice',
        'options': ['One', 'Two'],
        'correctIndex': 2,
      }),
      throwsA(isA<FormatException>()),
    );
  });
}
