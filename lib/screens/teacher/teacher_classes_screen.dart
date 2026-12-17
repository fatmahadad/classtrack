import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';
import 'package:share_plus/share_plus.dart';
import '../../core/constants/app_constants.dart';
import '../../core/utils/app_localizations.dart';
import '../../core/utils/user_facing_error.dart';
import '../../models/teacher_models.dart';
import '../../providers/auth_provider.dart';
import '../../services/teacher_repository.dart';
import '../../widgets/join_qr.dart';
import '../../widgets/app_states.dart';

class TeacherClassesScreen extends StatefulWidget {
  const TeacherClassesScreen({super.key});
  @override
  State<TeacherClassesScreen> createState() => _TeacherClassesScreenState();
}

class _TeacherClassesScreenState extends State<TeacherClassesScreen> {
  late Future<List<TeacherClass>> _classes;
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _classes = context.read<TeacherRepository>().getClasses();
  }

  Future<void> _reload() async {
    final next = context.read<TeacherRepository>().getClasses();
    setState(() {
      _classes = next;
    });
    await next;
  }

  String _errorMessage(Object? error) =>
      (error ?? 'We could not load your classes.')
          .toString()
          .replaceFirst('Exception: ', '');

  @override
  Widget build(BuildContext context) => RefreshIndicator(
        onRefresh: () async => _reload(),
        child: FutureBuilder<List<TeacherClass>>(
          future: _classes,
          builder: (context, snapshot) {
            if (snapshot.connectionState == ConnectionState.waiting) {
              return LoadingState(label: T.of(context, 'loading'));
            }
            if (snapshot.hasError) {
              return ErrorState(
                  message: _errorMessage(snapshot.error), onRetry: _reload);
            }

            final classes = snapshot.data ?? const <TeacherClass>[];
            if (classes.isEmpty) {
              return EmptyState(
                  icon: Icons.class_outlined,
                  title: T.of(context, 'noClasses'),
                  message: T.of(context, 'createClassHint'));
            }
            return ListView(
                padding: const EdgeInsets.fromLTRB(18, 10, 18, 100),
                children: [
                  Text(T.of(context, 'yourClasses'),
                      style: Theme.of(context)
                          .textTheme
                          .headlineSmall
                          ?.copyWith(fontWeight: FontWeight.w800)),
                  const SizedBox(height: 5),
                  Text(
                      '${classes.length} ${T.of(context, 'classes')} · ${T.of(context, 'classesManageHint')}',
                      style: Theme.of(context)
                          .textTheme
                          .bodyMedium
                          ?.copyWith(color: Theme.of(context).hintColor)),
                  const SizedBox(height: 18),
                  ...classes.map((item) => Padding(
                      padding: const EdgeInsets.only(bottom: 12),
                      child: _ClassCard(
                          item: item,
                          onTap: () {
                            if (!item.deleting) _openClass(item.id);
                          },
                          onLongPress: () => _manageClass(item),
                          onCopy: () => _copy(item.joinCode),
                          onShowQr: () => _showJoinCode(item),
                          deletionJob: item.deleting
                              ? context
                                  .read<TeacherRepository>()
                                  .watchClassDeletion(item.id)
                              : null,
                          onRetry: () => _manageClass(item),
                          onCompleted: _reload))),
                ]);
          },
        ),
      );

  /// Shows the join code with the QR a student scans, and offers copy/share.
  Future<void> _showJoinCode(TeacherClass item) async {
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(item.name),
        content: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            JoinQrCard(joinCode: item.joinCode),
          ]),
        ),
        actions: [
          TextButton.icon(
              onPressed: () async {
                await Clipboard.setData(ClipboardData(text: item.joinCode));
                if (dialogContext.mounted) Navigator.pop(dialogContext);
              },
              icon: const Icon(Icons.copy),
              label: const Text('Copy')),
          FilledButton.icon(
              onPressed: () => SharePlus.instance.share(ShareParams(
                  text:
                      'Join ${item.name} (${item.semester}) on ClassTrack. Code: ${item.joinCode}')),
              icon: const Icon(Icons.share_outlined),
              label: const Text('Share')),
        ],
      ),
    );
  }

  Future<void> _copy(String code) async {
    await Clipboard.setData(ClipboardData(text: code));
    if (mounted) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('Join code copied.')));
    }
  }

  Future<void> _openClass(String classId) async {
    await context.push('/teacher/class/$classId');
    if (mounted) await _reload();
  }

  Future<void> _manageClass(TeacherClass classroom) async {
    final action = await showModalBottomSheet<String>(
      context: context,
      builder: (sheetContext) => SafeArea(
        child: Wrap(children: [
          if (classroom.deleting)
            ListTile(
                leading: const Icon(Icons.refresh),
                title: const Text('Retry class deletion'),
                onTap: () => Navigator.pop(sheetContext, 'retry'))
          else ...[
            ListTile(
                leading: const Icon(Icons.archive_outlined),
                title: const Text('Archive class'),
                onTap: () => Navigator.pop(sheetContext, 'archive')),
            ListTile(
                leading: const Icon(Icons.delete_outline),
                title: const Text('Delete class'),
                onTap: () => Navigator.pop(sheetContext, 'delete')),
          ],
          ListTile(
              leading: const Icon(Icons.close),
              title: const Text('Cancel'),
              onTap: () => Navigator.pop(sheetContext)),
        ]),
      ),
    );
    if (action == null || !mounted) return;
    final confirm = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(action == 'archive'
            ? 'Archive class?'
            : action == 'retry'
                ? 'Retry class deletion?'
                : 'Delete class?'),
        content: Text(action == 'archive'
            ? 'The class will be hidden. You can restore it from Archived Classes.'
            : action == 'retry'
                ? 'The server will safely resume the existing deletion job.'
                : 'This permanently deletes the class, roster, sessions, and quizzes. Attendance records remain in student history.'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: const Text('Cancel')),
          FilledButton(
              onPressed: () => Navigator.pop(dialogContext, true),
              child: Text(action == 'archive'
                  ? 'Archive'
                  : action == 'retry'
                      ? 'Retry'
                      : 'Delete')),
        ],
      ),
    );
    if (confirm != true || !mounted) return;
    try {
      String? deletionStatus;
      if (action == 'archive') {
        await context.read<TeacherRepository>().archiveClass(classroom.id);
      } else {
        deletionStatus =
            await context.read<TeacherRepository>().deleteClass(classroom.id);
      }
      if (mounted) {
        await _reload();
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content: Text(action == 'archive'
                ? 'Class archived.'
                : deletionStatus == 'completed'
                    ? 'Class deleted.'
                    : 'Class deletion started. You can leave this screen; progress will continue.'),
            backgroundColor:
                action == 'archive' || deletionStatus == 'completed'
                    ? Colors.green.shade700
                    : AppConstants.primary,
          ));
        }
      }
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(userFacingError(
            error,
            fallback: action == 'archive'
                ? 'Could not archive the class. Try again.'
                : 'Could not delete the class. Try again.',
            permissionDenied:
                'You do not have permission to manage this class.',
          )),
          backgroundColor: AppConstants.error,
        ));
      }
    }
  }
}

class _ClassCard extends StatelessWidget {
  const _ClassCard(
      {required this.item,
      required this.onTap,
      required this.onLongPress,
      required this.onCopy,
      required this.onShowQr,
      this.deletionJob,
      this.onRetry,
      required this.onCompleted});
  final TeacherClass item;
  final VoidCallback onTap, onCopy, onShowQr;
  final VoidCallback onLongPress;
  final Stream<ClassDeletionJob?>? deletionJob;
  final VoidCallback? onRetry;
  final Future<void> Function() onCompleted;
  @override
  Widget build(BuildContext context) => Card(
        child: InkWell(
          onTap: onTap,
          onLongPress: onLongPress,
          borderRadius: BorderRadius.circular(20),
          child: Padding(
            padding: const EdgeInsets.all(17),
            child:
                Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                Container(
                    width: 46,
                    height: 46,
                    decoration: BoxDecoration(
                        color: AppConstants.primary.withValues(alpha: .09),
                        borderRadius: BorderRadius.circular(14)),
                    child: const Icon(Icons.menu_book_outlined,
                        color: AppConstants.primary)),
                const SizedBox(width: 12),
                Expanded(
                    child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                      Text(item.name,
                          style: Theme.of(context)
                              .textTheme
                              .titleMedium
                              ?.copyWith(fontWeight: FontWeight.w700)),
                      const SizedBox(height: 3),
                      Text(item.semester,
                          style: Theme.of(context)
                              .textTheme
                              .bodySmall
                              ?.copyWith(color: Theme.of(context).hintColor))
                    ])),
                if (!item.deleting) const Icon(Icons.chevron_right),
              ]),
              const SizedBox(height: 16),
              if (item.deleting && deletionJob != null)
                StreamBuilder<ClassDeletionJob?>(
                  stream: deletionJob,
                  builder: (context, snapshot) {
                    final job = snapshot.data;
                    final status = job?.status ?? 'pending';
                    final phase = job?.phase ?? 'starting';
                    final needsHelp =
                        status == 'needs-attention' || status == 'failed';
                    if (status == 'completed') {
                      WidgetsBinding.instance.addPostFrameCallback((_) {
                        if (context.mounted) onCompleted();
                      });
                    }
                    return Container(
                      margin: const EdgeInsets.only(bottom: 14),
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: (needsHelp
                                ? AppConstants.error
                                : AppConstants.primary)
                            .withValues(alpha: .08),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Row(children: [
                        Icon(needsHelp ? Icons.error_outline : Icons.sync,
                            color: needsHelp
                                ? AppConstants.error
                                : AppConstants.primary),
                        const SizedBox(width: 9),
                        Expanded(
                            child: Text(needsHelp
                                ? status == 'needs-attention'
                                    ? 'Deletion paused: ${job?.lastError ?? 'Review the class data, then retry.'}'
                                    : 'Deletion stopped after an error. Retry to resume safely.'
                                : status == 'completed'
                                    ? 'Deletion completed.'
                                    : 'Deletion ${status == 'running' ? 'running' : 'pending'} · $phase')),
                        if (needsHelp)
                          TextButton(
                              onPressed: onRetry, child: const Text('Retry')),
                      ]),
                    );
                  },
                ),
              Row(children: [
                const Icon(Icons.people_outline, size: 18),
                const SizedBox(width: 7),
                Text('${item.studentCount} students'),
                const Spacer(),
                const Text('JOIN CODE',
                    style: TextStyle(
                        fontSize: 10,
                        letterSpacing: 1,
                        fontWeight: FontWeight.w700,
                        color: AppConstants.primary))
              ]),
              const SizedBox(height: 8),
              Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 13, vertical: 8),
                  decoration: BoxDecoration(
                      color: Theme.of(context)
                          .colorScheme
                          .surfaceContainerHighest
                          .withValues(alpha: .5),
                      borderRadius: BorderRadius.circular(12)),
                  child: Row(children: [
                    Text(item.joinCode,
                        style: const TextStyle(
                            fontWeight: FontWeight.w800, letterSpacing: 2)),
                    const Spacer(),
                    IconButton(
                        visualDensity: VisualDensity.compact,
                        tooltip: 'Show join QR',
                        onPressed: onShowQr,
                        icon: const Icon(Icons.qr_code_2, size: 21)),
                    IconButton(
                        visualDensity: VisualDensity.compact,
                        tooltip: 'Copy join code',
                        onPressed: onCopy,
                        icon: const Icon(Icons.copy_outlined, size: 19))
                  ])),
            ]),
          ),
        ),
      );
}

class CreateClassScreen extends StatefulWidget {
  const CreateClassScreen({super.key});
  @override
  State<CreateClassScreen> createState() => _CreateClassScreenState();
}

class _CreateClassScreenState extends State<CreateClassScreen> {
  final _form = GlobalKey<FormState>();
  final _name = TextEditingController();
  final _semester = TextEditingController();
  bool _saving = false;
  @override
  void dispose() {
    _name.dispose();
    _semester.dispose();
    super.dispose();
  }

  Future<void> _create() async {
    if (!_form.currentState!.validate()) return;
    setState(() => _saving = true);
    try {
      final item = await context.read<TeacherRepository>().createClass(
          name: _name.text,
          semester: _semester.text,
          ownerName: context.read<AuthProvider>().user?.name);
      if (!mounted) return;
      await showDialog<void>(
          context: context,
          builder: (dialogContext) => AlertDialog(
                icon: const Icon(Icons.celebration_outlined,
                    color: AppConstants.primary, size: 34),
                title: const Text('Class created'),
                content: SingleChildScrollView(
                  child: Column(mainAxisSize: MainAxisSize.min, children: [
                    Text('Share this code or show the QR so students can join '
                        '${item.name}.'),
                    const SizedBox(height: 16),
                    JoinQrCard(joinCode: item.joinCode),
                  ]),
                ),
                actions: [
                  TextButton.icon(
                      onPressed: () async {
                        await Clipboard.setData(
                            ClipboardData(text: item.joinCode));
                        if (dialogContext.mounted) Navigator.pop(dialogContext);
                      },
                      icon: const Icon(Icons.copy),
                      label: const Text('Copy')),
                  FilledButton.icon(
                      onPressed: () => SharePlus.instance.share(ShareParams(
                          text:
                              'Join ${item.name} (${item.semester}) on ClassTrack. Code: ${item.joinCode}')),
                      icon: const Icon(Icons.share_outlined),
                      label: const Text('Share'))
                ],
              ));
      if (mounted) context.pop(true);
    } catch (error) {
      if (mounted) {
        final message = error.toString().replaceFirst('Exception: ', '');
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content: Text(message), backgroundColor: AppConstants.error));
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('Create Class')),
        body: SafeArea(
          child: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(22),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 480),
                child: Form(
                  key: _form,
                  child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('Set up your classroom',
                            style: Theme.of(context)
                                .textTheme
                                .headlineSmall
                                ?.copyWith(fontWeight: FontWeight.w800)),
                        const SizedBox(height: 8),
                        Text('Students will use a join code to enroll.',
                            style: Theme.of(context)
                                .textTheme
                                .bodyMedium
                                ?.copyWith(color: Theme.of(context).hintColor)),
                        const SizedBox(height: 28),
                        const Text('Class name'),
                        const SizedBox(height: 8),
                        TextFormField(
                            controller: _name,
                            textCapitalization: TextCapitalization.words,
                            decoration: const InputDecoration(
                                prefixIcon: Icon(Icons.class_outlined),
                                hintText: 'e.g. Mobile Programming II'),
                            validator: (v) => v == null || v.trim().length < 2
                                ? 'Enter a class name.'
                                : null),
                        const SizedBox(height: 18),
                        const Text('Semester'),
                        const SizedBox(height: 8),
                        TextFormField(
                            controller: _semester,
                            textCapitalization: TextCapitalization.words,
                            decoration: const InputDecoration(
                                prefixIcon: Icon(Icons.calendar_month_outlined),
                                hintText: 'e.g. Fall 2026'),
                            validator: (v) => v == null || v.trim().isEmpty
                                ? 'Enter the semester.'
                                : null),
                        const SizedBox(height: 28),
                        ElevatedButton(
                            onPressed: _saving ? null : _create,
                            child: _saving
                                ? const SizedBox(
                                    width: 22,
                                    height: 22,
                                    child: CircularProgressIndicator(
                                        strokeWidth: 2, color: Colors.white))
                                : const Text('Create Class')),
                      ]),
                ),
              ),
            ),
          ),
        ),
      );
}
