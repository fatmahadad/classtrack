import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../core/constants/app_constants.dart';
import '../../core/utils/app_localizations.dart';
import '../../models/teacher_models.dart';
import '../../services/teacher_repository.dart';
import '../../services/csv_file_exporter.dart';
import '../../widgets/app_states.dart';

class _ResultsBundle {
  const _ResultsBundle(this.session, this.students, this.records,
      this.questions, this.rejectedUnavailable);
  final AttendanceSession session;
  final List<ClassStudent> students;
  final List<SessionSubmission> records;
  final List<QuizQuestion> questions;
  final bool rejectedUnavailable;
}

class SessionResultsScreen extends StatefulWidget {
  const SessionResultsScreen({super.key, required this.sessionId});
  final String sessionId;
  @override
  State<SessionResultsScreen> createState() => _SessionResultsScreenState();
}

class _SessionResultsScreenState extends State<SessionResultsScreen> {
  late Future<_ResultsBundle> _future;
  String _filter = 'All';
  bool _exporting = false;
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _load();
  }

  Future<void> _load() async {
    final repo = context.read<TeacherRepository>();
    _future = Future.wait([
      repo.getSession(widget.sessionId),
      repo.getSubmissions(widget.sessionId)
    ]).then((values) async {
      final session = values[0] as AttendanceSession;
      final students = await repo.getStudents(session.classId);
      final questions =
          session.mode == SessionMode.quiz && session.quizId != null
              ? await repo.getQuizQuestions(session.quizId!)
              : const <QuizQuestion>[];
      final submissions = values[1] as SessionSubmissionsSnapshot;
      return _ResultsBundle(session, students, submissions.submissions,
          questions, submissions.rejectedUnavailable);
    });
  }

  void _retry() => setState(_load);

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: Text(T.of(context, 'sessionResults')), actions: [
          IconButton(
              tooltip: T.of(context, 'exportCsv'),
              onPressed: _exporting ? null : _exportCsv,
              icon: _exporting
                  ? const SizedBox(
                      width: 20,
                      height: 20,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.file_download_outlined))
        ]),
        body: FutureBuilder<_ResultsBundle>(
            future: _future,
            builder: (context, snapshot) {
              if (snapshot.connectionState == ConnectionState.waiting) {
                return LoadingState(label: T.of(context, 'loadingResults'));
              }
              if (snapshot.hasError || !snapshot.hasData) {
                return ErrorState(
                    message: 'Could not load session results.',
                    onRetry: _retry);
              }
              final data = snapshot.data!;
              final recordsById = {
                for (final record in data.records)
                  if (record.studentId.isNotEmpty) record.studentId: record
              };
              final rows = data.students.map((student) {
                final matching = data.records.where((r) => r.id == student.id);
                return (
                  student: student,
                  record: recordsById[student.studentId] ??
                      (matching.isEmpty ? null : matching.first)
                );
              }).toList();
              final present =
                  rows.where((row) => row.record?.status == 'present').length;
              final rejected =
                  rows.where((row) => row.record?.status == 'rejected').length;
              final percent =
                  rows.isEmpty ? 0 : (present * 100 / rows.length).round();
              final shown =
                  rows.where((row) => _matchesFilter(row.record)).toList();
              return Column(children: [
                Padding(
                    padding: const EdgeInsets.fromLTRB(18, 8, 18, 12),
                    child: Column(children: [
                      Card(
                          child: Padding(
                              padding: const EdgeInsets.all(16),
                              child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(data.session.className,
                                        style: Theme.of(context)
                                            .textTheme
                                            .titleLarge
                                            ?.copyWith(
                                                fontWeight: FontWeight.w800)),
                                    const SizedBox(height: 3),
                                    Text(
                                        '${_date(data.session.createdAt)} · ${data.session.mode == SessionMode.quiz ? T.of(context, 'quiz') : T.of(context, 'punchIn')}',
                                        style: Theme.of(context)
                                            .textTheme
                                            .bodySmall
                                            ?.copyWith(
                                                color: Theme.of(context)
                                                    .hintColor)),
                                    const SizedBox(height: 15),
                                    Row(children: [
                                      Container(
                                          width: 64,
                                          height: 64,
                                          alignment: Alignment.center,
                                          decoration: BoxDecoration(
                                              shape: BoxShape.circle,
                                              border: Border.all(
                                                  color: AppConstants.success,
                                                  width: 5)),
                                          child: Text('$percent%',
                                              style: const TextStyle(
                                                  fontWeight: FontWeight.w800,
                                                  fontSize: 18))),
                                      const SizedBox(width: 15),
                                      Expanded(
                                          child: Column(
                                              crossAxisAlignment:
                                                  CrossAxisAlignment.start,
                                              children: [
                                            Text(
                                                T.of(context, 'attendanceRate'),
                                                style: Theme.of(context)
                                                    .textTheme
                                                    .labelLarge
                                                    ?.copyWith(
                                                        color: Theme.of(context)
                                                            .hintColor)),
                                            Text(
                                                '$present present · $rejected rejected · ${rows.length} enrolled',
                                                style: Theme.of(context)
                                                    .textTheme
                                                    .titleSmall
                                                    ?.copyWith(
                                                        fontWeight:
                                                            FontWeight.w700))
                                          ])),
                                    ]),
                                  ]))),
                      const SizedBox(height: 12),
                      if (data.rejectedUnavailable)
                        Padding(
                            padding: const EdgeInsets.only(bottom: 10),
                            child: Row(children: [
                              Icon(Icons.info_outline,
                                  size: 16,
                                  color: Theme.of(context).hintColor),
                              const SizedBox(width: 6),
                              Expanded(
                                  child: Text(
                                      'Rejected attempts unavailable',
                                      style: Theme.of(context)
                                          .textTheme
                                          .labelMedium
                                          ?.copyWith(
                                              color: Theme.of(context)
                                                  .hintColor))),
                            ])),
                      SingleChildScrollView(
                        scrollDirection: Axis.horizontal,
                        child: Row(children: [
                          for (final filter in const [
                            'All',
                            'Present',
                            'Rejected',
                            'Absent'
                          ])
                            Padding(
                                padding:
                                    const EdgeInsetsDirectional.only(end: 8),
                                child: ChoiceChip(
                                    label: Text(switch (filter) {
                                      'All' => T.of(context, 'all'),
                                      'Present' => T.of(context, 'present'),
                                      'Rejected' => T.of(context, 'rejected'),
                                      _ => T.of(context, 'absent'),
                                    }),
                                    selected: _filter == filter,
                                    onSelected: (_) =>
                                        setState(() => _filter = filter))),
                        ]),
                      ),
                    ])),
                Expanded(
                    child: shown.isEmpty
                        ? EmptyState(
                            icon: Icons.filter_list_off,
                            title: T.of(context, 'noMatchingStudents'),
                            message: T.of(context, 'tryAnotherFilter'))
                        : ListView.separated(
                            padding: const EdgeInsets.fromLTRB(16, 0, 16, 20),
                            itemCount: shown.length,
                            separatorBuilder: (_, __) =>
                                const SizedBox(height: 7),
                            itemBuilder: (context, index) => _ResultTile(
                                student: shown[index].student,
                                record: shown[index].record,
                                quiz: data.session.mode == SessionMode.quiz,
                                onGrade:
                                    shown[index].record?.needsGrading == true
                                        ? () => _gradeSubmission(
                                              data.session,
                                              shown[index].record!,
                                            )
                                        : null))),
              ]);
            }),
      );

  bool _matchesFilter(SessionSubmission? record) => switch (_filter) {
        'Present' => record?.status == 'present',
        'Rejected' => record?.status == 'rejected',
        'Absent' => record == null ||
            record.status == 'pending' ||
            record.status == 'absent',
        _ => true,
      };

  Future<void> _exportCsv() async {
    setState(() => _exporting = true);
    try {
      final data = await _future;
      final recordsById = {
        for (final record in data.records)
          if (record.studentId.isNotEmpty) record.studentId: record
      };
      final rows = <List<String>>[
        [
          'Name',
          'Student ID',
          'Status',
          'Distance (m)',
          'Quiz score',
          'Submitted at',
        ],
      ];
      for (final student in data.students) {
        final matching = data.records.where((r) => r.id == student.id);
        final record = recordsById[student.studentId] ??
            (matching.isEmpty ? null : matching.first);
        final status = record?.status ?? 'absent';
        final fields = [
          student.name,
          student.studentId,
          status,
          record?.distanceMeters?.toStringAsFixed(1) ?? '',
          record?.score?.toString() ?? '',
          record?.submittedAt?.toIso8601String() ?? ''
        ];
        rows.add(fields);
      }
      final csv =
          '\uFEFF${rows.map((row) => row.map(_csvField).join(',')).join('\r\n')}\r\n';
      await downloadCsvFile(
        filename: _csvFilename(data.session),
        contents: csv,
      );
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('CSV file downloaded.')));
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
            content: Text('Could not export results.'),
            backgroundColor: AppConstants.error));
      }
    } finally {
      if (mounted) setState(() => _exporting = false);
    }
  }

  Future<void> _gradeSubmission(
    AttendanceSession session,
    SessionSubmission record,
  ) async {
    try {
      await context.read<TeacherRepository>().gradeQuiz(
            sessionId: session.id,
            studentUid: record.id,
          );
      if (mounted) _retry();
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(error.toString().replaceFirst('Exception: ', '')),
          backgroundColor: AppConstants.error,
        ));
      }
    }
  }

  String _csvField(String value) => '"${value.replaceAll('"', '""')}"';

  String _csvFilename(AttendanceSession session) {
    final className = session.className
        .toLowerCase()
        .replaceAll(RegExp(r'[^a-z0-9]+'), '-')
        .replaceAll(RegExp(r'^-|-$'), '');
    final date = session.createdAt;
    final stamp = '${date.year}${date.month.toString().padLeft(2, '0')}'
        '${date.day.toString().padLeft(2, '0')}-'
        '${date.hour.toString().padLeft(2, '0')}${date.minute.toString().padLeft(2, '0')}';
    return 'classtrack-${className.isEmpty ? 'session' : className}-$stamp.csv';
  }

  String _date(DateTime value) =>
      '${value.day.toString().padLeft(2, '0')}/${value.month.toString().padLeft(2, '0')}/${value.year} · ${value.hour.toString().padLeft(2, '0')}:${value.minute.toString().padLeft(2, '0')}';
}

class _ResultTile extends StatelessWidget {
  const _ResultTile(
      {required this.student,
      required this.record,
      required this.quiz,
      this.onGrade});
  final ClassStudent student;
  final SessionSubmission? record;
  final bool quiz;
  final VoidCallback? onGrade;
  @override
  Widget build(BuildContext context) {
    final status = record?.status ?? 'absent';
    final color = status == 'present'
        ? AppConstants.success
        : status == 'rejected'
            ? AppConstants.error
            : Theme.of(context).hintColor;
    final label = status == 'present'
        ? 'Present'
        : status == 'rejected'
            ? 'Rejected'
            : 'Absent';
    final detail = <String>[student.studentId];
    if (status == 'rejected' && record?.distanceMeters != null) {
      detail.add('${record!.distanceMeters!.round()} m away');
    }
    if (quiz && record?.score != null) {
      detail.add('Score ${record!.score}/${record!.scoreTotal ?? 5}');
    }
    if (record?.needsGrading == true) {
      detail.add('Written answers awaiting grade');
    }
    if (record?.submittedAt != null) {
      detail.add(
          '${record!.submittedAt!.hour.toString().padLeft(2, '0')}:${record!.submittedAt!.minute.toString().padLeft(2, '0')}');
    }
    return Card(
        child: ListTile(
            leading: CircleAvatar(
                backgroundColor: color.withValues(alpha: .1),
                child: Text(
                    student.name.isEmpty ? '?' : student.name[0].toUpperCase(),
                    style:
                        TextStyle(color: color, fontWeight: FontWeight.bold))),
            title: Text(student.name,
                style: const TextStyle(fontWeight: FontWeight.w700)),
            subtitle: Text(detail.join(' · ')),
            trailing: onGrade != null
                ? IconButton(
                    tooltip: 'Automatically grade written answers',
                    onPressed: onGrade,
                    icon: const Icon(Icons.rate_review_outlined),
                  )
                : Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
                    decoration: BoxDecoration(
                        color: color.withValues(alpha: .1),
                        borderRadius: BorderRadius.circular(20)),
                    child: Text(label,
                        style: TextStyle(
                            color: color,
                            fontSize: 11,
                            fontWeight: FontWeight.w700)))));
  }
}
