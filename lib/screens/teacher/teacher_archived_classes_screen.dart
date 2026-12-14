import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../models/teacher_models.dart';
import '../../services/teacher_repository.dart';
import '../../widgets/app_states.dart';

class TeacherArchivedClassesScreen extends StatefulWidget {
  const TeacherArchivedClassesScreen({super.key});

  @override
  State<TeacherArchivedClassesScreen> createState() =>
      _TeacherArchivedClassesScreenState();
}

class _TeacherArchivedClassesScreenState
    extends State<TeacherArchivedClassesScreen> {
  late Future<List<TeacherClass>> _future;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _future = context.read<TeacherRepository>().getClasses(archived: true);
  }

  Future<void> _reload() async {
    final next = context.read<TeacherRepository>().getClasses(archived: true);
    setState(() {
      _future = next;
    });
    await next;
  }

  Future<void> _restore(TeacherClass classroom) async {
    try {
      await context.read<TeacherRepository>().restoreClass(classroom.id);
      if (mounted) await _reload();
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(error.toString().replaceFirst('Exception: ', '')),
        ));
      }
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('Archived classes')),
        body: FutureBuilder<List<TeacherClass>>(
          future: _future,
          builder: (context, snapshot) {
            if (snapshot.connectionState == ConnectionState.waiting) {
              return const LoadingState();
            }
            if (snapshot.hasError) {
              return ErrorState(
                message:
                    snapshot.error.toString().replaceFirst('Exception: ', ''),
                onRetry: _reload,
              );
            }
            final classes = snapshot.data ?? const <TeacherClass>[];
            if (classes.isEmpty) {
              return const EmptyState(
                icon: Icons.archive_outlined,
                title: 'No archived classes',
                message: 'Classes you archive will appear here.',
              );
            }
            return RefreshIndicator(
              onRefresh: _reload,
              child: ListView.separated(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: const EdgeInsets.all(16),
                itemCount: classes.length,
                separatorBuilder: (_, __) => const SizedBox(height: 8),
                itemBuilder: (context, index) {
                  final item = classes[index];
                  return Card(
                    child: ListTile(
                      leading: const Icon(Icons.archive_outlined),
                      title: Text(item.name),
                      subtitle: Text('${item.semester} · ${item.joinCode}'),
                      trailing: IconButton(
                        tooltip: 'Restore class',
                        onPressed: () => _restore(item),
                        icon: const Icon(Icons.unarchive_outlined),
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
