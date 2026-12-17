import 'package:flutter/material.dart';

import '../core/constants/app_constants.dart';
import '../models/teacher_models.dart';

/// The quiz question view, split out of the attendance screen so it can be
/// rendered on its own and checked at phone size.
/// One question, sized for a phone: the type is named, the question text is
/// the loudest thing on the screen, and every answer is a full-width target.
class QuizQuestionView extends StatelessWidget {
  const QuizQuestionView({
    required this.number,
    required this.total,
    required this.question,
    required this.answer,
    required this.definitionController,
    required this.onAnswer,
  });
  final int number;
  final int total;
  final QuizQuestion question;
  final Object? answer;
  final TextEditingController definitionController;
  final ValueChanged<Object?> onAnswer;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(18, 6, 18, 18),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: QuizTypeBadge(type: question.type),
        ),
        const SizedBox(height: 14),
        Text(
          question.question,
          style: theme.textTheme.headlineSmall
              ?.copyWith(fontWeight: FontWeight.w800, height: 1.25),
        ),
        const SizedBox(height: 20),
        ..._answerFields(context),
      ]),
    );
  }

  List<Widget> _answerFields(BuildContext context) {
    switch (question.type) {
      case QuizQuestionType.multipleChoice:
        return [
          for (var index = 0; index < question.options.length; index++)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: QuizAnswerCard(
                letter: String.fromCharCode(65 + index),
                text: question.options[index],
                selected: answer == index,
                onTap: () => onAnswer(index),
              ),
            ),
        ];
      case QuizQuestionType.trueFalse:
        return [
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: QuizAnswerCard(
              icon: Icons.check_rounded,
              text: 'True',
              selected: answer == true,
              onTap: () => onAnswer(true),
            ),
          ),
          QuizAnswerCard(
            icon: Icons.close_rounded,
            text: 'False',
            selected: answer == false,
            onTap: () => onAnswer(false),
          ),
        ];
      case QuizQuestionType.definition:
        return [
          TextField(
            controller: definitionController,
            minLines: 5,
            maxLines: 10,
            textCapitalization: TextCapitalization.sentences,
            decoration: InputDecoration(
              labelText: 'Your answer',
              alignLabelWithHint: true,
              border: const OutlineInputBorder(),
              helperText: 'Your teacher marks this answer.',
            ),
            onChanged: (value) => onAnswer(value.trim().isEmpty ? null : value),
          ),
        ];
    }
  }
}

class QuizTypeBadge extends StatelessWidget {
  const QuizTypeBadge({required this.type});
  final QuizQuestionType type;

  @override
  Widget build(BuildContext context) {
    final (icon, label) = switch (type) {
      QuizQuestionType.multipleChoice => (
          Icons.checklist_rounded,
          'Multiple choice'
        ),
      QuizQuestionType.trueFalse => (Icons.rule_rounded, 'True or false'),
      QuizQuestionType.definition => (
          Icons.edit_note_rounded,
          'Written answer'
        ),
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: AppConstants.primary.withValues(alpha: .09),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        Icon(icon, size: 15, color: AppConstants.primary),
        const SizedBox(width: 6),
        Text(label,
            style: const TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w700,
                color: AppConstants.primary)),
      ]),
    );
  }
}

class QuizAnswerCard extends StatelessWidget {
  const QuizAnswerCard({
    this.letter,
    this.icon,
    required this.text,
    required this.selected,
    required this.onTap,
  });
  final String? letter;
  final IconData? icon;
  final String text;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Material(
      color: selected
          ? AppConstants.primary.withValues(alpha: .08)
          : theme.colorScheme.surface,
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(16),
        child: Container(
          constraints: const BoxConstraints(minHeight: 60),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(16),
            border: Border.all(
              color: selected ? AppConstants.primary : theme.dividerColor,
              width: selected ? 1.6 : .8,
            ),
          ),
          child: Row(children: [
            Container(
              width: 30,
              height: 30,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: selected
                    ? AppConstants.primary
                    : theme.colorScheme.surfaceContainerHighest,
              ),
              child: letter != null
                  ? Text(letter!,
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w800,
                        color: selected ? Colors.white : theme.hintColor,
                      ))
                  : Icon(icon,
                      size: 17,
                      color: selected ? Colors.white : theme.hintColor),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Text(text,
                  style: theme.textTheme.bodyLarge?.copyWith(
                    fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                  )),
            ),
            const SizedBox(width: 8),
            Icon(
              selected ? Icons.check_circle_rounded : Icons.circle_outlined,
              size: 20,
              color: selected ? AppConstants.primary : theme.dividerColor,
            ),
          ]),
        ),
      ),
    );
  }
}

/// Always-visible countdown in the app bar.
class QuizCountdownPill extends StatelessWidget {
  const QuizCountdownPill({required this.seconds, required this.urgent});
  final int seconds;
  final bool urgent;

  @override
  Widget build(BuildContext context) {
    final color = urgent ? AppConstants.error : AppConstants.primary;
    final time = '${(seconds ~/ 60).toString().padLeft(2, '0')}:'
        '${(seconds % 60).toString().padLeft(2, '0')}';
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
      decoration: BoxDecoration(
        color: color.withValues(alpha: .1),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        Icon(Icons.timer_outlined, size: 16, color: color),
        const SizedBox(width: 6),
        Text(time,
            style: TextStyle(
                color: color, fontWeight: FontWeight.w800, fontSize: 15)),
      ]),
    );
  }
}

/// Progress through the quiz: one segment per question plus a count.
class QuizProgressBar extends StatelessWidget {
  const QuizProgressBar({
    required this.total,
    required this.current,
    required this.answered,
    required this.answers,
    required this.onSelect,
  });
  final int total;
  final int current;
  final int answered;
  final List<Object?> answers;
  final ValueChanged<int> onSelect;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(18, 4, 18, 12),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Expanded(
            child: Text('Question ${current + 1} of $total',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.labelMedium?.copyWith(
                    color: theme.hintColor, fontWeight: FontWeight.w700)),
          ),
          const SizedBox(width: 8),
          Text('$answered answered',
              style: theme.textTheme.labelMedium?.copyWith(
                  color: theme.hintColor, fontWeight: FontWeight.w700)),
        ]),
        const SizedBox(height: 8),
        Row(
          children: List.generate(total, (index) {
            final isCurrent = index == current;
            final done = answers[index] != null;
            return Expanded(
              child: GestureDetector(
                onTap: () => onSelect(index),
                child: Container(
                  height: 6,
                  margin: EdgeInsetsDirectional.only(
                      end: index == total - 1 ? 0 : 4),
                  decoration: BoxDecoration(
                    color: isCurrent
                        ? AppConstants.primary
                        : done
                            ? AppConstants.success
                            : theme.colorScheme.surfaceContainerHighest,
                    borderRadius: BorderRadius.circular(4),
                  ),
                ),
              ),
            );
          }),
        ),
      ]),
    );
  }
}

class QuizFooterBar extends StatelessWidget {
  const QuizFooterBar({
    required this.last,
    required this.submitting,
    required this.answered,
    required this.total,
    required this.onPrevious,
    required this.onNext,
    required this.onSubmit,
  });
  final bool last;
  final bool submitting;
  final int answered;
  final int total;
  final VoidCallback? onPrevious;
  final VoidCallback? onNext;
  final VoidCallback? onSubmit;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(18, 6, 18, 14),
      child: Column(children: [
        if (last && answered < total)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Text('Answer all $total questions to submit',
                style: theme.textTheme.labelMedium
                    ?.copyWith(color: theme.hintColor)),
          ),
        Row(children: [
          OutlinedButton.icon(
            onPressed: onPrevious,
            icon: const Icon(Icons.arrow_back, size: 18),
            label: const Text('Previous'),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: last
                ? FilledButton.icon(
                    onPressed: onSubmit,
                    icon: submitting
                        ? const SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(
                                strokeWidth: 2, color: Colors.white),
                          )
                        : const Icon(Icons.send_rounded, size: 18),
                    label: const Text('Submit'),
                  )
                : FilledButton.icon(
                    onPressed: onNext,
                    iconAlignment: IconAlignment.end,
                    icon: const Icon(Icons.arrow_forward, size: 18),
                    label: const Text('Next'),
                  ),
          ),
        ]),
      ]),
    );
  }
}
