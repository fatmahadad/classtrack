import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/utils/app_localizations.dart';
import '../../models/student_models.dart';
import '../../providers/auth_provider.dart';
import '../../services/student_repository.dart';
import '../../widgets/app_states.dart';
import '../../widgets/class_track_widgets.dart';

class StudentHistoryScreen extends StatefulWidget {
  const StudentHistoryScreen({super.key});

  @override
  State<StudentHistoryScreen> createState() => _StudentHistoryScreenState();
}

class _StudentHistoryScreenState extends State<StudentHistoryScreen> {
  late Future<List<StudentAttendanceRecord>> _future;
  bool _initialized = false;
  bool _showArchived = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_initialized) return;
    _initialized = true;
    _future = _load();
  }

  Future<List<StudentAttendanceRecord>> _load() {
    final user = context.read<AuthProvider>().user;
    if (user == null) throw Exception('Sign in again to view your history.');
    return context.read<StudentRepository>().getAttendanceHistory(
          user,
          archived: _showArchived,
        );
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(
          title: Text(T.of(context, 'attendanceHistoryTitle')),
          actions: [
            TextButton.icon(
              onPressed: _switchView,
              icon:
                  Icon(_showArchived ? Icons.history : Icons.archive_outlined),
              label: Text(_showArchived ? 'History' : 'Archived'),
            ),
          ],
        ),
        body: FutureBuilder<List<StudentAttendanceRecord>>(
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
                              'Could not load your attendance history.')
                          .toString()
                          .replaceFirst('Exception: ', ''),
                      onRetry: _reload,
                    ),
                  ),
                ],
              );
            }
            final records = snapshot.data!;
            if (records.isEmpty) {
              return EmptyState(
                icon: Icons.history,
                title: _showArchived
                    ? 'No archived history'
                    : T.of(context, 'noAttendance'),
                message: _showArchived
                    ? 'Attendance records you archive will appear here.'
                    : T.of(context, 'noAttendanceHistory'),
              );
            }
            return RefreshIndicator(
              onRefresh: () async {
                final next = _load();
                setState(() {
                  _future = next;
                });
                await next;
              },
              child: ListView.separated(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 28),
                itemCount: records.length,
                separatorBuilder: (_, __) => const SizedBox(height: 8),
                itemBuilder: (context, index) => StudentAttendanceTile(
                  record: records[index],
                  onArchive:
                      _showArchived ? null : () => _archive(records[index].id),
                  onRestore:
                      _showArchived ? () => _restore(records[index].id) : null,
                  onDelete: () => _delete(records[index].id),
                  onLongPress: () => _recordActions(records[index].id),
                ),
              ),
            );
          },
        ),
      );

  Future<void> _archive(String recordId) async {
    try {
      await context.read<StudentRepository>().archiveAttendanceRecord(recordId);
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
          if (_showArchived)
            ListTile(leading: const Icon(Icons.unarchive_outlined), title: const Text('Restore to history'), onTap: () => Navigator.pop(sheetContext, 'restore'))
          else
            ListTile(leading: const Icon(Icons.archive_outlined), title: const Text('Archive from history'), onTap: () => Navigator.pop(sheetContext, 'archive')),
          ListTile(leading: const Icon(Icons.delete_outline), title: const Text('Delete record'), onTap: () => Navigator.pop(sheetContext, 'delete')),
        ]),
      ),
    );
    if (!mounted || action == null) return;
    switch (action) {
      case 'archive': await _archive(recordId); break;
      case 'restore': await _restore(recordId); break;
      case 'delete': await _delete(recordId); break;
    }
  }

  void _reload() {
    setState(() {
      _future = _load();
    });
  }

  void _switchView() {
    setState(() {
      _showArchived = !_showArchived;
      _future = _load();
    });
  }

  Future<void> _restore(String recordId) async {
    try {
      await context.read<StudentRepository>().restoreAttendanceRecord(recordId);
      if (mounted) _reload();
    } catch (error) {
      _showError(error);
    }
  }

  Future<void> _delete(String recordId) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Delete attendance record?'),
        content: const Text(
            'This permanently removes the record from attendance history.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    try {
      await context.read<StudentRepository>().deleteAttendanceRecord(recordId);
      if (mounted) _reload();
    } catch (error) {
      _showError(error);
    }
  }

  void _showError(Object error) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text(error.toString().replaceFirst('Exception: ', '')),
    ));
  }
}
