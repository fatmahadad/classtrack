import 'package:flutter/material.dart';
import '../../core/constants/app_constants.dart';
import '../../core/utils/app_localizations.dart';

class QuizPage extends StatefulWidget {
  const QuizPage({super.key, required this.teacher});
  final bool teacher;
  @override
  State<QuizPage> createState() => _QuizPageState();
}

class _QuizPageState extends State<QuizPage> {
  final _quizzes =
      <({String title, String course, String detail, String status})>[];
  @override
  Widget build(BuildContext context) => Scaffold(
          body: SafeArea(
              child: ListView(padding: const EdgeInsets.all(20), children: [
        Row(children: [
          Expanded(
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                Text(T.of(context, 'quizzes'),
                    style: Theme.of(context)
                        .textTheme
                        .headlineSmall
                        ?.copyWith(fontWeight: FontWeight.w800)),
                const SizedBox(height: 5),
                Text(
                    widget.teacher
                        ? 'Create and manage class assessments'
                        : 'Keep track of your upcoming assessments',
                    style: Theme.of(context)
                        .textTheme
                        .bodyMedium
                        ?.copyWith(color: Theme.of(context).hintColor))
              ])),
          if (widget.teacher)
            IconButton.filled(
                onPressed: _createQuiz, icon: const Icon(Icons.add))
        ]),
        const SizedBox(height: 20),
        ..._quizzes.map((q) => Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: Card(
                child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(children: [
                            Container(
                                width: 42,
                                height: 42,
                                decoration: BoxDecoration(
                                    color: AppConstants.primary
                                        .withValues(alpha: .09),
                                    borderRadius: BorderRadius.circular(13)),
                                child: const Icon(Icons.quiz_outlined,
                                    color: AppConstants.primary)),
                            const SizedBox(width: 12),
                            Expanded(
                                child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                  Text(q.title,
                                      style: Theme.of(context)
                                          .textTheme
                                          .titleMedium
                                          ?.copyWith(
                                              fontWeight: FontWeight.w700)),
                                  Text(q.course,
                                      style: Theme.of(context)
                                          .textTheme
                                          .bodySmall
                                          ?.copyWith(
                                              color:
                                                  Theme.of(context).hintColor))
                                ])),
                            _status(context, q.status)
                          ]),
                          const SizedBox(height: 14),
                          Text(q.detail,
                              style: Theme.of(context).textTheme.bodySmall),
                          const SizedBox(height: 13),
                          if (widget.teacher)
                            Row(children: [
                              TextButton.icon(
                                  onPressed: () => ScaffoldMessenger.of(context)
                                      .showSnackBar(const SnackBar(
                                          content: Text(
                                              'Quiz results are ready to connect to your backend.'))),
                                  icon: const Icon(Icons.bar_chart, size: 18),
                                  label: const Text('View results')),
                              const Spacer(),
                              Text('0 students',
                                  style: Theme.of(context).textTheme.labelSmall)
                            ])
                          else
                            SizedBox(
                                width: double.infinity,
                                child: OutlinedButton(
                                    onPressed: q.status == 'Available'
                                        ? () => _startQuiz(q.title)
                                        : null,
                                    child: Text(q.status == 'Available'
                                        ? T.of(context, 'startQuiz')
                                        : q.status)))
                        ]))))),
      ])));
  Widget _status(BuildContext context, String status) {
    final color = status == 'Available'
        ? AppConstants.success
        : status == 'Upcoming'
            ? AppConstants.warning
            : Theme.of(context).hintColor;
    return Container(
        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
        decoration: BoxDecoration(
            color: color.withValues(alpha: .1),
            borderRadius: BorderRadius.circular(20)),
        child: Text(status,
            style: TextStyle(
                fontSize: 11, fontWeight: FontWeight.w700, color: color)));
  }

  void _startQuiz(String title) => showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
              title: Text(title),
              content: const Text(
                  'You are about to begin this quiz. Your timer starts as soon as you continue.'),
              actions: [
                TextButton(
                    onPressed: () => Navigator.pop(context),
                    child: Text(T.of(context, 'cancel'))),
                FilledButton(
                    onPressed: () {
                      Navigator.pop(context);
                      ScaffoldMessenger.of(this.context).showSnackBar(
                          const SnackBar(
                              content: Text(
                                  'Quiz session is ready to connect to your school.')));
                    },
                    child: const Text('Continue'))
              ]));
  Future<void> _createQuiz() async {
    final title = TextEditingController();
    final result = await showDialog<String>(
        context: context,
        builder: (context) => AlertDialog(
                title: const Text('New quiz'),
                content: TextField(
                    controller: title,
                    decoration: const InputDecoration(
                        labelText: 'Quiz title',
                        hintText: 'e.g. Week 4 review')),
                actions: [
                  TextButton(
                      onPressed: () => Navigator.pop(context),
                      child: Text(T.of(context, 'cancel'))),
                  FilledButton(
                      onPressed: () =>
                          Navigator.pop(context, title.text.trim()),
                      child: Text(T.of(context, 'submit')))
                ]));
    title.dispose();
    if (result != null && result.isNotEmpty && mounted) {
      setState(() => _quizzes.insert(0, (
            title: result,
            course: 'Unassigned',
            detail: 'Set duration and questions in quiz editor',
            status: 'Draft'
          )));
    }
  }
}
