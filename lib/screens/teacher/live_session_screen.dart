import 'dart:async';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';
import '../../core/constants/app_constants.dart';
import '../../models/teacher_models.dart';
import '../../services/teacher_repository.dart';
import '../../widgets/app_states.dart';

class LiveSessionScreen extends StatefulWidget {
  const LiveSessionScreen({super.key, required this.sessionId});
  final String sessionId;
  @override
  State<LiveSessionScreen> createState() => _LiveSessionScreenState();
}

class _LiveSessionScreenState extends State<LiveSessionScreen>
    with SingleTickerProviderStateMixin {
  late final AnimationController _countdownPulseController;
  late final Animation<double> _countdownScale;
  late Future<AttendanceSession> _sessionFuture;
  Future<List<ClassStudent>>? _studentsFuture;
  Stream<SessionSubmissionsSnapshot>? _submissionsStream;
  Timer? _timer;
  String? _timerSession;
  bool _closed = false, _closing = false;
  int _seconds = 120;
  int _totalSeconds = 120;

  @override
  void initState() {
    super.initState();
    _countdownPulseController = AnimationController(
      duration: const Duration(milliseconds: 900),
      vsync: this,
    );
    _countdownScale = Tween<double>(begin: 1, end: 1.04).animate(
      CurvedAnimation(
        parent: _countdownPulseController,
        curve: Curves.easeInOut,
      ),
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _sessionFuture =
        context.read<TeacherRepository>().getSession(widget.sessionId);
  }

  @override
  void didUpdateWidget(covariant LiveSessionScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.sessionId != widget.sessionId) {
      _timer?.cancel();
      _countdownPulseController.stop();
      _countdownPulseController.reset();
      _timerSession = null;
      _studentsFuture = null;
      _submissionsStream = null;
      _closed = false;
      _sessionFuture =
          context.read<TeacherRepository>().getSession(widget.sessionId);
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    _countdownPulseController.dispose();
    super.dispose();
  }

  void _startClock(AttendanceSession session) {
    if (_timerSession == session.id) return;
    _timerSession = session.id;
    _closed = session.closed;
    _totalSeconds = session.durationMinutes * 60;
    _seconds = session.expiresAt
        .difference(DateTime.now())
        .inSeconds
        .clamp(0, _totalSeconds)
        .toInt();
    if (_closed || _seconds == 0) {
      _countdownPulseController.stop();
      WidgetsBinding.instance.addPostFrameCallback((_) => _closeSession());
      return;
    }
    _countdownPulseController.repeat(reverse: true);
    _timer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted || _closed) return;
      final left = session.expiresAt.difference(DateTime.now()).inSeconds;
      setState(() => _seconds = left.clamp(0, _totalSeconds).toInt());
      if (left <= 0) _closeSession();
    });
  }

  void _reloadSession() {
    setState(() {
      _sessionFuture =
          context.read<TeacherRepository>().getSession(widget.sessionId);
    });
  }

  void _reloadStudents(String classId) {
    setState(() {
      _studentsFuture = context.read<TeacherRepository>().getStudents(classId);
    });
  }

  Future<void> _closeSession() async {
    if (_closing || _closed) return;
    _closing = true;
    _timer?.cancel();
    _countdownPulseController.stop();
    try {
      await context.read<TeacherRepository>().closeSession(widget.sessionId);
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
            content: Text('Could not close the session on the server.')));
      }
    }
    if (mounted) {
      setState(() {
        _closed = true;
        _closing = false;
        _seconds = 0;
      });
    }
  }

  Future<void> _endEarly() async {
    final confirm = await showDialog<bool>(
        context: context,
        builder: (dialogContext) => AlertDialog(
                title: const Text('End this session?'),
                content:
                    const Text('Students will no longer be able to check in.'),
                actions: [
                  TextButton(
                      onPressed: () => Navigator.pop(dialogContext, false),
                      child: const Text('Keep open')),
                  FilledButton(
                      onPressed: () => Navigator.pop(dialogContext, true),
                      child: const Text('End session'))
                ]));
    if (confirm == true && mounted) await _closeSession();
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<AttendanceSession>(
        future: _sessionFuture,
        builder: (context, sessionSnapshot) {
          if (sessionSnapshot.connectionState == ConnectionState.waiting) {
            return Scaffold(
                appBar: AppBar(),
                body: const LoadingState(label: 'Opening live session…'));
          }
          if (sessionSnapshot.hasError || !sessionSnapshot.hasData) {
            return Scaffold(
                appBar: AppBar(),
                body: ErrorState(
                    message: 'Could not load this session.',
                    onRetry: _reloadSession));
          }
          final session = sessionSnapshot.data!;
          _startClock(session);
          _studentsFuture ??=
              context.read<TeacherRepository>().getStudents(session.classId);
          _submissionsStream ??=
              context.read<TeacherRepository>().watchSubmissions(session.id);
          return Scaffold(
            appBar: AppBar(title: Text(session.className), actions: [
              Padding(
                  padding: const EdgeInsets.only(right: 12),
                  child: Center(child: _ModePill(mode: session.mode)))
            ]),
            body: SafeArea(
                child: _LiveBody(
                    session: session,
                    studentsFuture: _studentsFuture!,
                    submissionsStream: _submissionsStream!,
                    countdownScale: _countdownScale,
                    seconds: _seconds,
                    totalSeconds: _totalSeconds,
                    closed: _closed,
                    onRetry: () => _reloadStudents(session.classId),
                    onClose: _endEarly,
                    onResults: () => context
                        .push('/teacher/session/${session.id}/results'))),
            bottomNavigationBar: _closed
                ? null
                : SafeArea(
                    minimum: const EdgeInsets.fromLTRB(18, 8, 18, 12),
                    child: OutlinedButton.icon(
                        onPressed: _closing ? null : _endEarly,
                        icon: const Icon(Icons.stop_circle_outlined),
                        label: const Text('End session early'))),
          );
        },
      );
}

class _LiveBody extends StatelessWidget {
  const _LiveBody(
      {required this.session,
      required this.studentsFuture,
      required this.submissionsStream,
      required this.countdownScale,
      required this.seconds,
      required this.totalSeconds,
      required this.closed,
      required this.onRetry,
      required this.onClose,
      required this.onResults});
  final AttendanceSession session;
  final Future<List<ClassStudent>> studentsFuture;
  final Stream<SessionSubmissionsSnapshot> submissionsStream;
  final Animation<double> countdownScale;
  final int seconds, totalSeconds;
  final bool closed;
  final VoidCallback onRetry, onClose, onResults;
  @override
  Widget build(BuildContext context) =>
      StreamBuilder<SessionSubmissionsSnapshot>(
        stream: submissionsStream,
        builder: (context, snapshot) {
          if (snapshot.hasError) {
            return ErrorState(
                message: 'Live attendance could not be loaded.',
                onRetry: onRetry);
          }
          final records = snapshot.data?.submissions ??
              const <SessionSubmission>[];
          final rejectedUnavailable =
              snapshot.data?.rejectedUnavailable ?? false;
          return FutureBuilder<List<ClassStudent>>(
            future: studentsFuture,
            builder: (context, studentsSnapshot) {
              if (studentsSnapshot.connectionState == ConnectionState.waiting) {
                return const LoadingState(label: 'Loading enrolled students…');
              }
              if (studentsSnapshot.hasError) {
                return ErrorState(
                    message: 'Could not load enrolled students.',
                    onRetry: onRetry);
              }
              final students = studentsSnapshot.data ?? const <ClassStudent>[];
              final byStudentId = {
                for (final record in records)
                  if (record.studentId.isNotEmpty) record.studentId: record
              };
              final present =
                  records.where((r) => r.status == 'present').length;
              final rejected =
                  records.where((r) => r.status == 'rejected').length;
              final notYet = (students.length - present - rejected)
                  .clamp(0, students.length)
                  .toInt();
              return Column(children: [
                if (closed)
                  Container(
                      width: double.infinity,
                      margin: const EdgeInsets.fromLTRB(16, 10, 16, 0),
                      padding: const EdgeInsets.all(13),
                      decoration: BoxDecoration(
                          color: AppConstants.success.withValues(alpha: .1),
                          borderRadius: BorderRadius.circular(14)),
                      child: const Row(children: [
                        Icon(Icons.check_circle, color: AppConstants.success),
                        SizedBox(width: 9),
                        Text('Session closed',
                            style: TextStyle(
                                fontWeight: FontWeight.w800,
                                color: AppConstants.success))
                      ])),
                Padding(
                    padding: const EdgeInsets.fromLTRB(18, 15, 18, 12),
                    child: Column(children: [
                      AnimatedBuilder(
                        animation: countdownScale,
                        child: _Countdown(
                          seconds: seconds,
                          totalSeconds: totalSeconds,
                          closed: closed,
                        ),
                        builder: (context, child) => Transform.scale(
                          scale: closed ? 1 : countdownScale.value,
                          child: child,
                        ),
                      ),
                      const SizedBox(height: 10),
                      Text(
                          '${session.radiusMeters} m radius · ${session.mode == SessionMode.quiz ? 'Quiz session' : 'Punch-In'}',
                          style: Theme.of(context)
                              .textTheme
                              .bodyMedium
                              ?.copyWith(color: Theme.of(context).hintColor)),
                      const SizedBox(height: 3),
                      Text(
                          '${session.latitude.toStringAsFixed(5)}, ${session.longitude.toStringAsFixed(5)}',
                          style: Theme.of(context)
                              .textTheme
                              .labelSmall
                              ?.copyWith(color: Theme.of(context).hintColor)),
                    ])),
                Container(
                    margin: const EdgeInsets.symmetric(horizontal: 16),
                    padding: const EdgeInsets.symmetric(vertical: 13),
                    decoration: BoxDecoration(
                        color: Theme.of(context).colorScheme.surface,
                        borderRadius: BorderRadius.circular(15)),
                    child: Row(children: [
                      _Counter(
                          label: 'Present',
                          value: present,
                          color: AppConstants.success),
                      _Counter(
                          label: 'Rejected',
                          value: rejected,
                          color: AppConstants.error),
                      _Counter(
                          label: 'Not yet',
                          value: notYet,
                          color: Theme.of(context).hintColor)
                    ])),
                if (closed)
                  Padding(
                      padding: const EdgeInsets.fromLTRB(18, 10, 18, 0),
                      child: OutlinedButton.icon(
                          onPressed: onResults,
                          icon: const Icon(Icons.assessment_outlined),
                          label: const Text('View results'))),
                if (rejectedUnavailable)
                  Padding(
                      padding: const EdgeInsets.fromLTRB(18, 10, 18, 0),
                      child: Row(children: [
                        Icon(Icons.info_outline,
                            size: 16, color: Theme.of(context).hintColor),
                        const SizedBox(width: 6),
                        Expanded(
                            child: Text(
                                'Rejected attempts unavailable',
                                style: Theme.of(context)
                                    .textTheme
                                    .labelMedium
                                    ?.copyWith(
                                        color:
                                            Theme.of(context).hintColor))),
                      ])),
                Padding(
                    padding: const EdgeInsets.fromLTRB(18, 16, 18, 7),
                    child: Row(children: [
                      Expanded(
                          child: Text('Student check-ins',
                              style: Theme.of(context)
                                  .textTheme
                                  .titleMedium
                                  ?.copyWith(fontWeight: FontWeight.w800))),
                      Text('${records.length}/${students.length}',
                          style: Theme.of(context)
                              .textTheme
                              .labelMedium
                              ?.copyWith(color: Theme.of(context).hintColor))
                    ])),
                Expanded(
                    child: students.isEmpty
                        ? const EmptyState(
                            icon: Icons.people_outline,
                            title: 'No students enrolled',
                            message:
                                'Add students to this class to monitor check-ins.')
                        : ListView.separated(
                            padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
                            itemCount: students.length,
                            separatorBuilder: (_, __) =>
                                const SizedBox(height: 7),
                            itemBuilder: (context, index) {
                              final student = students[index];
                              final matching =
                                  records.where((r) => r.id == student.id);
                              final record = byStudentId[student.studentId] ??
                                  (matching.isEmpty ? null : matching.first);
                              return _SubmissionTile(
                                  student: student,
                                  record: record,
                                  quiz: session.mode == SessionMode.quiz);
                            })),
              ]);
            },
          );
        },
      );
}

class _Countdown extends StatelessWidget {
  const _Countdown(
      {required this.seconds,
      required this.totalSeconds,
      required this.closed});
  final int seconds, totalSeconds;
  final bool closed;
  @override
  Widget build(BuildContext context) {
    final minutes = (seconds ~/ 60).toString().padLeft(2, '0');
    final secs = (seconds % 60).toString().padLeft(2, '0');
    return SizedBox(
      width: 150,
      height: 150,
      child: Stack(
        alignment: Alignment.center,
        children: [
          SizedBox.expand(
              child: CircularProgressIndicator(
                  value: closed ? 0 : seconds / totalSeconds,
                  strokeWidth: 9,
                  backgroundColor:
                      Theme.of(context).colorScheme.surfaceContainerHighest,
                  color: closed
                      ? Theme.of(context).hintColor
                      : seconds <= 20
                          ? AppConstants.error
                          : AppConstants.primary,
                  strokeCap: StrokeCap.round)),
          Column(mainAxisSize: MainAxisSize.min, children: [
            Text(closed ? '00:00' : '$minutes:$secs',
                style: Theme.of(context)
                    .textTheme
                    .headlineMedium
                    ?.copyWith(fontWeight: FontWeight.w800)),
            Text(closed ? 'CLOSED' : 'REMAINING',
                style: Theme.of(context).textTheme.labelSmall?.copyWith(
                    color: Theme.of(context).hintColor, letterSpacing: 1)),
          ]),
        ],
      ),
    );
  }
}

class _Counter extends StatelessWidget {
  const _Counter(
      {required this.label, required this.value, required this.color});
  final String label;
  final int value;
  final Color color;
  @override
  Widget build(BuildContext context) => Expanded(
          child: Column(children: [
        Text('$value',
            style: Theme.of(context)
                .textTheme
                .titleLarge
                ?.copyWith(color: color, fontWeight: FontWeight.w800)),
        Text(label,
            style: Theme.of(context)
                .textTheme
                .labelSmall
                ?.copyWith(color: Theme.of(context).hintColor))
      ]));
}

class _SubmissionTile extends StatelessWidget {
  const _SubmissionTile(
      {required this.student, required this.record, required this.quiz});
  final ClassStudent student;
  final SessionSubmission? record;
  final bool quiz;
  @override
  Widget build(BuildContext context) {
    final status = record?.status ?? 'pending';
    final color = status == 'present'
        ? AppConstants.success
        : status == 'rejected'
            ? AppConstants.error
            : Theme.of(context).hintColor;
    final label = status == 'present'
        ? 'Present'
        : status == 'rejected'
            ? 'Rejected'
            : 'Pending';
    final extra = <String>[];
    if (status == 'rejected' && record?.distanceMeters != null) {
      extra.add('${record!.distanceMeters!.round()} m away');
    }
    final submission = record;
    if (quiz && submission?.score != null) {
      extra.add(
        '${submission!.score}/${submission.scoreTotal ?? submission.answers.length}',
      );
    } else if (quiz && submission?.needsGrading == true) {
      extra.add('Pending review');
    }
    if (quiz && record?.submittedAt != null) {
      extra.add(_time(record!.submittedAt!));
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
                style: const TextStyle(fontWeight: FontWeight.w600)),
            subtitle: Text([student.studentId, ...extra]
                .where((s) => s.isNotEmpty)
                .join(' · ')),
            trailing: Container(
                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
                decoration: BoxDecoration(
                    color: color.withValues(alpha: .1),
                    borderRadius: BorderRadius.circular(20)),
                child: Text(label,
                    style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                        color: color)))));
  }

  String _time(DateTime date) =>
      '${date.hour.toString().padLeft(2, '0')}:${date.minute.toString().padLeft(2, '0')}';
}

class _ModePill extends StatelessWidget {
  const _ModePill({required this.mode});
  final SessionMode mode;
  @override
  Widget build(BuildContext context) {
    final quiz = mode == SessionMode.quiz;
    final color = quiz ? AppConstants.warning : AppConstants.primary;
    return Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        decoration: BoxDecoration(
            color: color.withValues(alpha: .1),
            borderRadius: BorderRadius.circular(20)),
        child: Text(quiz ? 'Quiz' : 'Punch-In',
            style: TextStyle(
                color: color, fontWeight: FontWeight.w700, fontSize: 12)));
  }
}
