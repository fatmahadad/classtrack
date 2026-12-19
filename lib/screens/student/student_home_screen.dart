import 'package:firebase_auth/firebase_auth.dart' show FirebaseAuth, User;
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';

import '../../models/student_models.dart';
import '../../core/utils/app_localizations.dart';
import '../../providers/auth_provider.dart';
import '../../services/student_repository.dart';
import '../../widgets/app_states.dart';
import '../../widgets/class_track_widgets.dart';

class _StudentHomeData {
  const _StudentHomeData(this.sessions, this.history, this.serverOffset);
  final List<ActiveStudentSession> sessions;
  final List<StudentAttendanceRecord> history;
  final Duration serverOffset;
}

class StudentHomeScreen extends StatefulWidget {
  const StudentHomeScreen({super.key});

  @override
  State<StudentHomeScreen> createState() => _StudentHomeScreenState();
}

class _StudentHomeScreenState extends State<StudentHomeScreen> {
  late Future<_StudentHomeData> _future;
  bool _initialized = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_initialized) return;
    _initialized = true;
    _future = _load();
  }

  Future<_StudentHomeData> _load() async {
    final user = context.read<AuthProvider>().user;
    if (user == null) throw Exception('Sign in again to view your dashboard.');
    final repository = context.read<StudentRepository>();
    if (repository.firebaseReady) {
      // The profile can be ready before Firebase Auth has emitted this session.
      final auth = FirebaseAuth.instance;
      final signedInUser = await auth
          .authStateChanges()
          .where((account) => account?.uid == user.id)
          .cast<User>()
          .timeout(const Duration(seconds: 10))
          .first;
      await signedInUser.getIdToken();
    }
    final serverOffset = await repository.getServerTimeOffset();
    final result = await Future.wait([
      repository.getActiveSessions(user, serverOffset: serverOffset),
      repository.getAttendanceHistory(user, limit: 5),
    ]);
    return _StudentHomeData(
      result[0] as List<ActiveStudentSession>,
      result[1] as List<StudentAttendanceRecord>,
      serverOffset,
    );
  }

  Future<void> _refresh() async {
    final next = _load();
    setState(() {
      _future = next;
    });
    await next;
  }

  void _reload() {
    setState(() {
      _future = _load();
    });
  }

  Future<void> _archiveSession(String sessionId) async {
    try {
      await context.read<StudentRepository>().archiveSessionForStudent(sessionId);
      if (mounted) _reload();
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(error.toString().replaceFirst('Exception: ', '')),
        ));
      }
    }
  }

  Future<void> _recordActions(String recordId) async {
    final action = await showModalBottomSheet<String>(
      context: context,
      builder: (sheetContext) => SafeArea(
        child: Wrap(children: [
          ListTile(leading: const Icon(Icons.archive_outlined), title: const Text('Archive from history'), onTap: () => Navigator.pop(sheetContext, 'archive')),
          ListTile(leading: const Icon(Icons.delete_outline), title: const Text('Delete record'), onTap: () => Navigator.pop(sheetContext, 'delete')),
        ]),
      ),
    );
    if (!mounted || action == null) return;
    try {
      if (action == 'archive') {
        await context.read<StudentRepository>().archiveAttendanceRecord(recordId);
      } else {
        final confirmed = await showDialog<bool>(
          context: context,
          builder: (dialogContext) => AlertDialog(
            title: const Text('Delete attendance record?'),
            content: const Text('This permanently removes the record from your history.'),
            actions: [
              TextButton(onPressed: () => Navigator.pop(dialogContext, false), child: const Text('Cancel')),
              FilledButton(onPressed: () => Navigator.pop(dialogContext, true), child: const Text('Delete')),
            ],
          ),
        );
        if (confirmed != true || !mounted) return;
        await context.read<StudentRepository>().deleteAttendanceRecord(recordId);
      }
      if (mounted) _reload();
    } catch (error) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(error.toString().replaceFirst('Exception: ', ''))));
    }
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<_StudentHomeData>(
        future: _future,
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.waiting) {
            return LoadingState(label: T.of(context, 'loading'));
          }
          if (snapshot.hasError || !snapshot.hasData) {
            return Column(
              children: [
                Expanded(
                  child: ErrorState(
                    message: (snapshot.error ??
                            'Could not load your dashboard. Check your connection and try again.')
                        .toString()
                        .replaceFirst('Exception: ', ''),
                    onRetry: _reload,
                  ),
                ),
              ],
            );
          }
          final data = snapshot.data!;
          final name =
              context.watch<AuthProvider>().user?.name.split(' ').first ??
                  'Student';
          return RefreshIndicator(
            onRefresh: _refresh,
            child: ListView(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.fromLTRB(18, 10, 18, 28),
              children: [
                Text(T.of(context, 'helloName').replaceAll('{name}', name),
                    style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                          fontWeight: FontWeight.w800,
                        )),
                const SizedBox(height: 5),
                Text(T.of(context, 'studentOverview'),
                    style: Theme.of(context)
                        .textTheme
                        .bodyMedium
                        ?.copyWith(color: Theme.of(context).hintColor)),
                const SizedBox(height: 23),
                _SectionHeading(
                  title: T.of(context, 'activeSessions'),
                  trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                    Text('${data.sessions.length}',
                        style: Theme.of(context).textTheme.labelLarge?.copyWith(color: Theme.of(context).hintColor)),
                    TextButton.icon(
                      onPressed: () => context.push('/student/archived-sessions'),
                      icon: const Icon(Icons.archive_outlined, size: 18),
                      label: const Text('Archived'),
                    ),
                  ]),
                ),
                const SizedBox(height: 10),
                if (data.sessions.isEmpty)
                  Card(
                    child: Padding(
                      padding: EdgeInsets.symmetric(vertical: 20),
                      child: EmptyState(
                        icon: Icons.event_available_outlined,
                        title: T.of(context, 'noActiveSessions'),
                        message: T.of(context, 'openSessionsHint'),
                      ),
                    ),
                  )
                else
                  ...data.sessions.map(
                    (item) => Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: GestureDetector(
                        onLongPress: () => _archiveSession(item.session.id),
                        child: SessionCard(
                        item: item,
                        serverOffset: data.serverOffset,
                        onOpen: () => context.push(
                          '/student/session/${item.session.id}',
                        ),
                        onArchive: () => _archiveSession(item.session.id),
                      )),
                    ),
                  ),
                const SizedBox(height: 14),
                _SectionHeading(
                  title: T.of(context, 'recentAttendance'),
                  trailing: TextButton(
                    onPressed: () => context.push('/student/history'),
                    child: Text(T.of(context, 'viewHistory')),
                  ),
                ),
                const SizedBox(height: 4),
                if (data.history.isEmpty)
                  EmptyState(
                    icon: Icons.history,
                    title: T.of(context, 'noAttendance'),
                    message: T.of(context, 'attendanceHint'),
                  )
                else
                  ...data.history
                      .map((record) => StudentAttendanceTile(
                            record: record,
                            onLongPress: () => _recordActions(record.id),
                          )),
              ],
            ),
          );
        },
      );
}

class _SectionHeading extends StatelessWidget {
  const _SectionHeading({required this.title, this.trailing});
  final String title;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) => Row(
        children: [
          Expanded(
            child: Text(title,
                style: Theme.of(context)
                    .textTheme
                    .titleLarge
                    ?.copyWith(fontWeight: FontWeight.w800)),
          ),
          if (trailing != null) trailing!,
        ],
      );
}
