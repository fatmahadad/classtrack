import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/constants/app_constants.dart';
import '../../core/utils/assignment_quiz_validator.dart';
import '../../models/teacher_models.dart';
import '../../services/teacher_repository.dart';

class QuizBuilderScreen extends StatefulWidget {
  const QuizBuilderScreen(
      {super.key, required this.classId, this.assignmentFormat = false});
  final String classId;
  final bool assignmentFormat;

  @override
  State<QuizBuilderScreen> createState() => _QuizBuilderScreenState();
}

class _QuizBuilderScreenState extends State<QuizBuilderScreen> {
  final _page = PageController();
  late final List<_QuestionDraft> _drafts;
  int _index = 0;
  bool _attemptedSave = false, _saving = false;

  @override
  void initState() {
    super.initState();
    _drafts = List.generate(
      widget.assignmentFormat ? 5 : 1,
      (_) => _QuestionDraft(),
    );
  }

  @override
  void dispose() {
    _page.dispose();
    for (final draft in _drafts) {
      draft.dispose();
    }
    super.dispose();
  }

  bool get _complete => _drafts.every((draft) {
        if (draft.question.text.trim().isEmpty) return false;
        return switch (draft.type) {
          QuizQuestionType.multipleChoice =>
            draft.options.every((option) => option.text.trim().isNotEmpty) &&
                draft.correctIndex != null,
          QuizQuestionType.trueFalse => draft.correctBoolean != null,
          QuizQuestionType.definition =>
            draft.referenceAnswer.text.trim().isNotEmpty,
        };
      });

  void _addQuestion() {
    final nextIndex = _drafts.length;
    setState(() => _drafts.add(_QuestionDraft()));
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        _page.animateToPage(nextIndex,
            duration: const Duration(milliseconds: 220), curve: Curves.easeOut);
      }
    });
  }

  void _removeCurrent() {
    if (_drafts.length == 1) return;
    _drafts.removeAt(_index).dispose();
    setState(() => _index = (_index - 1).clamp(0, _drafts.length - 1));
    _page.jumpToPage(_index);
  }

  Future<void> _save() async {
    setState(() => _attemptedSave = true);
    if (!_complete) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content: Text(
              'Complete each question and enter a reference answer for written questions.')));
      return;
    }
    setState(() => _saving = true);
    try {
      final questions = _drafts
          .map((draft) => QuizQuestion(
                question: draft.question.text.trim(),
                type: draft.type,
                options: draft.type == QuizQuestionType.multipleChoice
                    ? draft.options.map((option) => option.text.trim()).toList()
                    : const [],
                correctIndex: draft.type == QuizQuestionType.multipleChoice
                    ? draft.correctIndex
                    : null,
                correctAnswer: switch (draft.type) {
                  QuizQuestionType.multipleChoice => null,
                  QuizQuestionType.trueFalse =>
                    draft.correctBoolean!.toString(),
                  QuizQuestionType.definition =>
                    draft.referenceAnswer.text.trim(),
                },
              ))
          .toList();
      if (!isValidQuiz(questions)) {
        throw Exception('Complete every question before saving the quiz.');
      }
      final id = await context.read<TeacherRepository>().saveQuiz(
            classId: widget.classId,
            questions: questions,
            assignmentFormat: widget.assignmentFormat,
          );
      if (mounted) Navigator.of(context).pop(id);
    } catch (error) {
      if (mounted) {
        final message = error.toString().replaceFirst('Exception: ', '');
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content:
                Text(message.isEmpty ? 'Could not save the quiz.' : message),
            backgroundColor: AppConstants.error));
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final count = _drafts.length;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Quiz Builder'),
        actions: [
          Center(child: Text('${_index + 1}/$count')),
          IconButton(
            tooltip: 'Remove question',
            onPressed: count == 1 || _saving ? null : _removeCurrent,
            icon: const Icon(Icons.delete_outline),
          ),
          const SizedBox(width: 8),
        ],
      ),
      body: SafeArea(
        child: Column(children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 0),
            child: Row(
                children: List.generate(
                    count,
                    (i) => Expanded(
                          child: Container(
                            height: 5,
                            margin: EdgeInsetsDirectional.only(
                                end: i == count - 1 ? 0 : 6),
                            decoration: BoxDecoration(
                              color: i <= _index
                                  ? AppConstants.primary
                                  : Theme.of(context)
                                      .colorScheme
                                      .surfaceContainerHighest,
                              borderRadius: BorderRadius.circular(5),
                            ),
                          ),
                        ))),
          ),
          Expanded(
            child: PageView.builder(
              controller: _page,
              physics: const NeverScrollableScrollPhysics(),
              itemCount: count,
              onPageChanged: (index) => setState(() => _index = index),
              itemBuilder: (_, page) => _questionForm(page),
            ),
          ),
        ]),
      ),
      bottomNavigationBar: SafeArea(
        minimum: const EdgeInsets.fromLTRB(18, 8, 18, 12),
        child: Row(children: [
          if (_index > 0)
            OutlinedButton(
              onPressed: _saving
                  ? null
                  : () => _page.previousPage(
                      duration: const Duration(milliseconds: 220),
                      curve: Curves.easeOut),
              child: const Text('Previous'),
            ),
          if (_index > 0) const SizedBox(width: 10),
          Expanded(
              child: OutlinedButton.icon(
            onPressed: _saving ? null : _addQuestion,
            icon: const Icon(Icons.add),
            label: const Text('Add question'),
          )),
          const SizedBox(width: 10),
          Expanded(
              child: _index < count - 1
                  ? FilledButton(
                      onPressed: () => _page.nextPage(
                          duration: const Duration(milliseconds: 220),
                          curve: Curves.easeOut),
                      child: const Text('Next'),
                    )
                  : ElevatedButton(
                      onPressed: _saving ? null : _save,
                      child: _saving
                          ? const SizedBox(
                              width: 20,
                              height: 20,
                              child: CircularProgressIndicator(
                                  strokeWidth: 2, color: Colors.white))
                          : const Text('Save quiz'),
                    )),
        ]),
      ),
    );
  }

  Widget _questionForm(int page) {
    final draft = _drafts[page];
    return ListView(
        padding: const EdgeInsets.fromLTRB(20, 18, 20, 26),
        children: [
          Text('Question ${page + 1}',
              style: Theme.of(context).textTheme.titleLarge),
          if (widget.assignmentFormat)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(
                'Assignment format starts with five multiple-choice questions. '
                'Add more questions or change any question type.',
                style: Theme.of(context)
                    .textTheme
                    .bodySmall
                    ?.copyWith(color: Theme.of(context).hintColor),
              ),
            ),
          const SizedBox(height: 14),
          TextFormField(
            controller: draft.question,
            minLines: 2,
            maxLines: 4,
            textCapitalization: TextCapitalization.sentences,
            decoration: InputDecoration(
              labelText: 'Question',
              border: const OutlineInputBorder(),
              errorText: _attemptedSave && draft.question.text.trim().isEmpty
                  ? 'Required'
                  : null,
            ),
            onChanged: (_) => setState(() {}),
          ),
          const SizedBox(height: 16),
          DropdownButtonFormField<QuizQuestionType>(
              initialValue: draft.type,
              decoration: const InputDecoration(labelText: 'Question type'),
              items: const [
                DropdownMenuItem(
                    value: QuizQuestionType.multipleChoice,
                    child: Text('Multiple choice')),
                DropdownMenuItem(
                    value: QuizQuestionType.trueFalse,
                    child: Text('True or false')),
                DropdownMenuItem(
                    value: QuizQuestionType.definition,
                    child: Text('Definition (teacher graded)')),
              ],
            onChanged: (value) =>
                setState(() => draft.type = value ?? draft.type),
          ),
          const SizedBox(height: 18),
          if (draft.type == QuizQuestionType.multipleChoice)
            _multipleChoiceForm(draft),
          if (draft.type == QuizQuestionType.trueFalse) _trueFalseForm(draft),
          if (draft.type == QuizQuestionType.definition) _definitionForm(draft),
        ]);
  }

  Widget _multipleChoiceForm(_QuestionDraft draft) => Column(children: [
        const Align(
            alignment: AlignmentDirectional.centerStart,
            child: Text('Answer options · select the correct one')),
        const SizedBox(height: 8),
        RadioGroup<int>(
          groupValue: draft.correctIndex,
          onChanged: (value) => setState(() => draft.correctIndex = value),
          child: Column(
              children: List.generate(
                  4,
                  (option) => Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: Row(children: [
                          Radio<int>(value: option),
                          Expanded(
                              child: TextFormField(
                            controller: draft.options[option],
                            decoration: InputDecoration(
                              prefixText:
                                  '${String.fromCharCode(65 + option)}. ',
                              errorText: _attemptedSave &&
                                      draft.options[option].text.trim().isEmpty
                                  ? 'Required'
                                  : null,
                            ),
                            onChanged: (_) => setState(() {}),
                          )),
                        ]),
                      ))),
        ),
        if (_attemptedSave && draft.correctIndex == null)
          const Align(
              alignment: AlignmentDirectional.centerStart,
              child: Text('Select the correct answer.',
                  style: TextStyle(color: AppConstants.error))),
      ]);

  Widget _trueFalseForm(_QuestionDraft draft) => RadioGroup<bool>(
        groupValue: draft.correctBoolean,
        onChanged: (value) => setState(() => draft.correctBoolean = value),
        child: const Column(children: [
          ListTile(title: Text('True'), leading: Radio<bool>(value: true)),
          ListTile(title: Text('False'), leading: Radio<bool>(value: false)),
          Align(
              alignment: AlignmentDirectional.centerStart,
              child: Text('Select the correct answer.')),
        ]),
      );

  Widget _definitionForm(_QuestionDraft draft) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
              'Written answers are marked by you on the session results screen. '
              'The reference below is kept for your marking; add accepted '
              'alternatives separated by |.'),
          const SizedBox(height: 12),
          TextFormField(
            controller: draft.referenceAnswer,
            minLines: 2,
            maxLines: 5,
            decoration: const InputDecoration(
              labelText: 'Reference answer and accepted alternatives',
              helperText:
                  'Use | between equivalent answers you would accept.',
              border: OutlineInputBorder(),
            ),
          ),
        ],
      );
}

class _QuestionDraft {
  final question = TextEditingController();
  final referenceAnswer = TextEditingController();
  final options = List.generate(4, (_) => TextEditingController());
  QuizQuestionType type = QuizQuestionType.multipleChoice;
  int? correctIndex;
  bool? correctBoolean;

  void dispose() {
    question.dispose();
    referenceAnswer.dispose();
    for (final option in options) {
      option.dispose();
    }
  }
}
