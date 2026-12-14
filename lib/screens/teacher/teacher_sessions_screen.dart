import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';
import '../../core/constants/app_constants.dart';
import '../../core/utils/app_localizations.dart';
import '../../models/teacher_models.dart';
import '../../services/teacher_repository.dart';
import '../../widgets/app_states.dart';

class TeacherSessionsScreen extends StatefulWidget {
  const TeacherSessionsScreen({super.key});
  @override
  State<TeacherSessionsScreen> createState() => _TeacherSessionsScreenState();
}

class _TeacherSessionsScreenState extends State<TeacherSessionsScreen> {
  late Future<List<AttendanceSession>> _future;
  bool _showArchived = false;
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _future = _load();
  }

  Future<List<AttendanceSession>> _load() => context
      .read<TeacherRepository>()
      .getAllSessions(archived: _showArchived);

  void _reload() {
    setState(() {
      _future = _load();
    });
  }

  @override
  Widget build(BuildContext context) => RefreshIndicator(
      onRefresh: () async => _reload(),
      child: FutureBuilder<List<AttendanceSession>>(
        future: _future,
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.waiting) {
            return LoadingState(label: T.of(context, 'loading'));
          }
          if (snapshot.hasError) {
            return ErrorState(
                message: 'Could not load session history.', onRetry: _reload);
          }
          final sessions = snapshot.data ?? const <AttendanceSession>[];
          if (sessions.isEmpty) {
              return ListView(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: const EdgeInsets.fromLTRB(18, 14, 18, 30),
                children: [
                  _header(),
                  const SizedBox(height: 16),
                  EmptyState(
                    icon: _showArchived ? Icons.archive_outlined : Icons.event_note_outlined,
                    title: _showArchived ? 'No archived sessions' : T.of(context, 'noSessions'),
                    message: _showArchived ? 'Sessions you archive will appear here.' : T.of(context, 'noSessionsHint'),
                  ),
                ],
              );
          }
          return ListView(
              padding: const EdgeInsets.fromLTRB(18, 14, 18, 30),
              children: [
                _header(),
                const SizedBox(height: 16),
                ...sessions.map((session) => Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: Card(
                        child: ListTile(
                      onTap: () => context
                          .push('/teacher/session/${session.id}/results'),
                      onLongPress: () => _sessionActions(session.id),
                      leading: CircleAvatar(
                          backgroundColor:
                              AppConstants.primary.withValues(alpha: .08),
                          child: Icon(
                              session.mode == SessionMode.quiz
                                  ? Icons.quiz_outlined
                                  : Icons.location_on_outlined,
                              color: AppConstants.primary)),
                      title: Text(session.className,
                          style: const TextStyle(fontWeight: FontWeight.w700)),
                      subtitle: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                                '${_date(session.createdAt)} · ${session.semester}'),
                            const SizedBox(height: 4),
                            FutureBuilder<int>(
                                future: context
                                    .read<TeacherRepository>()
                                    .getPresentCount(session.id),
                                builder: (_, count) => Text(
                                    '${count.data ?? 0} present / ${session.studentCount} students'))
                          ]),
                      isThreeLine: true,
                      trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                        _HistoryMode(
                            mode: session.mode, closed: session.closed),
                        PopupMenuButton<String>(
                          tooltip: 'Session actions',
                          onSelected: (action) => switch (action) {
                            'archive' => _archive(session.id),
                            'restore' => _restore(session.id),
                            'delete' => _delete(session.id),
                            _ => null,
                          },
                          itemBuilder: (_) => [
                            if (_showArchived)
                              const PopupMenuItem(value: 'restore', child: Text('Restore'))
                            else
                              const PopupMenuItem(value: 'archive', child: Text('Archive')),
                            const PopupMenuItem(value: 'delete', child: Text('Delete')),
                          ],
                        ),
                      ]),
                    )))),
              ]);
        },
      ));

  Future<void> _archive(String sessionId) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Archive this session?'),
        content: const Text(
            'The session will be hidden from history. Attendance records will be kept.'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: const Text('Cancel')),
          FilledButton(
              onPressed: () => Navigator.pop(dialogContext, true),
              child: const Text('Archive')),
        ],
      ),
    );
    if (confirmed != true) return;
    try {
      await context.read<TeacherRepository>().archiveSession(sessionId);
      if (mounted) _reload();
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(error.toString().replaceFirst('Exception: ', '')),
        ));
      }
    }
  }

  Future<void> _restore(String sessionId) async => _perform(
        () => context.read<TeacherRepository>().restoreSession(sessionId),
      );

  Future<void> _sessionActions(String sessionId) async {
    final action = await showModalBottomSheet<String>(
      context: context,
      builder: (sheetContext) => SafeArea(
        child: Wrap(children: [
          if (_showArchived)
            ListTile(leading: const Icon(Icons.unarchive_outlined), title: const Text('Restore session'), onTap: () => Navigator.pop(sheetContext, 'restore'))
          else
            ListTile(leading: const Icon(Icons.archive_outlined), title: const Text('Archive session'), onTap: () => Navigator.pop(sheetContext, 'archive')),
          ListTile(leading: const Icon(Icons.delete_outline), title: const Text('Delete session'), onTap: () => Navigator.pop(sheetContext, 'delete')),
        ]),
      ),
    );
    if (!mounted || action == null) return;
    switch (action) {
      case 'archive':
        await _archive(sessionId);
        break;
      case 'restore':
        await _restore(sessionId);
        break;
      case 'delete':
        await _delete(sessionId);
        break;
    }
  }

  Future<void> _delete(String sessionId) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Delete this session?'),
        content: const Text('The session will be removed. Student attendance records and grades will be kept.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialogContext, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(dialogContext, true), child: const Text('Delete')),
        ],
      ),
    );
    if (confirmed != true) return;
    await _perform(() => context.read<TeacherRepository>().deleteSession(sessionId));
  }

  Future<void> _perform(Future<void> Function() action) async {
    try {
      await action();
      if (mounted) _reload();
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(error.toString().replaceFirst('Exception: ', '')),
        ));
      }
    }
  }

  Widget _header() => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(children: [
            Expanded(child: Text(T.of(context, 'sessionHistory'), style: Theme.of(context).textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w800))),
            TextButton.icon(
              onPressed: () => setState(() { _showArchived = !_showArchived; _future = _load(); }),
              icon: Icon(_showArchived ? Icons.history : Icons.archive_outlined),
              label: Text(_showArchived ? 'History' : 'Archived'),
            ),
          ]),
          const SizedBox(height: 5),
          Text(_showArchived ? 'Archived sessions' : T.of(context, 'sessionHistoryHint'), style: Theme.of(context).textTheme.bodyMedium?.copyWith(color: Theme.of(context).hintColor)),
        ],
      );

  String _date(DateTime date) =>
      '${date.day.toString().padLeft(2, '0')}/${date.month.toString().padLeft(2, '0')}/${date.year} · ${date.hour.toString().padLeft(2, '0')}:${date.minute.toString().padLeft(2, '0')}';
}

class _HistoryMode extends StatelessWidget {
  const _HistoryMode({required this.mode, required this.closed});
  final SessionMode mode;
  final bool closed;
  @override
  Widget build(BuildContext context) {
    final c = closed
        ? Theme.of(context).hintColor
        : mode == SessionMode.quiz
            ? AppConstants.warning
            : AppConstants.primary;
    return Container(
        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 6),
        decoration: BoxDecoration(
            color: c.withValues(alpha: .1),
            borderRadius: BorderRadius.circular(20)),
        child: Text(
            closed
                ? T.of(context, 'closed')
                : mode == SessionMode.quiz
                    ? T.of(context, 'quiz')
                    : T.of(context, 'punchIn'),
            style: TextStyle(
                color: c, fontWeight: FontWeight.w700, fontSize: 10)));
  }
}
