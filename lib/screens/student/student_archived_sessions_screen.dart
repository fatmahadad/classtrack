import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../models/student_models.dart';
import '../../providers/auth_provider.dart';
import '../../services/student_repository.dart';
import '../../widgets/app_states.dart';

class StudentArchivedSessionsScreen extends StatefulWidget {
  const StudentArchivedSessionsScreen({super.key});

  @override
  State<StudentArchivedSessionsScreen> createState() =>
      _StudentArchivedSessionsScreenState();
}

class _StudentArchivedSessionsScreenState
    extends State<StudentArchivedSessionsScreen> {
  late Future<List<ActiveStudentSession>> _future;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _future = _load();
  }

  Future<List<ActiveStudentSession>> _load() {
    final user = context.read<AuthProvider>().user;
    if (user == null) throw Exception('Sign in again to view archived sessions.');
    return context.read<StudentRepository>().getArchivedSessions(user);
  }

  void _reload() => setState(() => _future = _load());

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('Archived sessions')),
        body: FutureBuilder<List<ActiveStudentSession>>(
          future: _future,
          builder: (context, snapshot) {
            if (snapshot.connectionState == ConnectionState.waiting) {
              return const LoadingState(label: 'Loading');
            }
            if (snapshot.hasError || !snapshot.hasData) {
              return ErrorState(
                message: (snapshot.error ?? 'Could not load archived sessions.')
                    .toString()
                    .replaceFirst('Exception: ', ''),
                onRetry: _reload,
              );
            }
            final sessions = snapshot.data!;
            if (sessions.isEmpty) {
              return const EmptyState(
                icon: Icons.archive_outlined,
                title: 'No archived sessions',
                message: 'Sessions archived by you or your teacher will appear here.',
              );
            }
            return RefreshIndicator(
              onRefresh: () async { final next = _load(); setState(() => _future = next); await next; },
              child: ListView.separated(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: const EdgeInsets.all(16),
                itemCount: sessions.length,
                separatorBuilder: (_, __) => const SizedBox(height: 8),
                itemBuilder: (context, index) {
                  final item = sessions[index];
                  final session = item.session;
                  final studentArchived = !session.archived;
                  return Card(
                    child: ListTile(
                      leading: Icon(session.mode.name == 'quiz' ? Icons.quiz_outlined : Icons.location_on_outlined),
                      title: Text(session.className, style: const TextStyle(fontWeight: FontWeight.w700)),
                      subtitle: Text('${item.teacherName} · ${session.createdAt.day.toString().padLeft(2, '0')}/${session.createdAt.month.toString().padLeft(2, '0')}/${session.createdAt.year} · ${session.mode.name == 'quiz' ? 'Quiz' : 'Punch-In'}'),
                      trailing: IconButton(
                              tooltip: 'Remove from archive',
                              icon: Icon(studentArchived ? Icons.unarchive_outlined : Icons.visibility_off_outlined),
                              onPressed: () async {
                                try {
                                  await context.read<StudentRepository>().restoreSessionForStudent(session.id);
                                  if (mounted) _reload();
                                } catch (error) {
                                  if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(error.toString().replaceFirst('Exception: ', ''))));
                                }
                              },
                            ),
                    ),
                  );
                },
              ),
            );
          },
        ),
      );
}
