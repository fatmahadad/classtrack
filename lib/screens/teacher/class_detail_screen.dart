import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';
import 'package:share_plus/share_plus.dart';
import 'package:file_picker/file_picker.dart';
import '../../core/constants/app_constants.dart';
import '../../core/utils/app_localizations.dart';
import '../../core/utils/user_facing_error.dart';
import '../../models/teacher_models.dart';
import '../../services/excel_roster_import_service.dart';
import '../../services/teacher_repository.dart';
import '../../widgets/app_states.dart';

class ClassDetailScreen extends StatefulWidget {
  const ClassDetailScreen({super.key, required this.classId});
  final String classId;
  @override
  State<ClassDetailScreen> createState() => _ClassDetailScreenState();
}

class _ClassDetailScreenState extends State<ClassDetailScreen>
    with SingleTickerProviderStateMixin {
  late Future<TeacherClass> _classFuture;
  late Future<List<ClassStudent>> _studentsFuture;
  late Future<List<AttendanceSession>> _sessionsFuture;
  late Future<AttendanceSession?> _activeSessionFuture;
  late final TabController _tabs;
  Timer? _activeSessionTimer;
  AttendanceSessionsReadDebugInfo? _sessionsDebug;
  bool _importingStudents = false;
  @override
  void initState() {
    super.initState();
    _tabs = TabController(length: 2, vsync: this);
    _activeSessionTimer = Timer.periodic(const Duration(seconds: 30), (_) {
      if (mounted) _refresh();
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _load();
  }

  @override
  void dispose() {
    _activeSessionTimer?.cancel();
    _tabs.dispose();
    super.dispose();
  }

  void _load() {
    final repo = context.read<TeacherRepository>();
    _classFuture = repo.getClass(widget.classId);
    _studentsFuture = repo.getStudents(widget.classId);
    _sessionsFuture = repo.getSessions(widget.classId, onDebug: (info) async {
      if (!mounted) return;
      setState(() => _sessionsDebug = info);
    });
    _activeSessionFuture = repo.getActiveSession(widget.classId);
  }

  void _refresh() => setState(_load);

  Future<void> _openStart() async {
    await context.push('/teacher/class/${widget.classId}/start');
    if (mounted) _refresh();
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<TeacherClass>(
        future: _classFuture,
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.waiting) {
            return Scaffold(appBar: AppBar(), body: const LoadingState());
          }
          if (snapshot.hasError || !snapshot.hasData) {
            return Scaffold(
                appBar: AppBar(),
                body: ErrorState(
                    message:
                        (snapshot.error ?? T.of(context, 'startSessionError'))
                            .toString()
                            .replaceFirst('Exception: ', ''),
                    onRetry: _refresh));
          }
          final classroom = snapshot.data!;
          return Scaffold(
            appBar: AppBar(title: Text(classroom.name), actions: [
              PopupMenuButton<String>(
                onSelected: (action) => _manageClass(action, classroom),
                itemBuilder: (_) => const [
                  PopupMenuItem(
                      value: 'edit', child: Text('Edit class and renew code')),
                  PopupMenuItem(value: 'archive', child: Text('Archive class')),
                ],
              ),
              IconButton(
                  onPressed: _openStart,
                  tooltip: T.of(context, 'startSession'),
                  icon: const Icon(Icons.play_circle_outline))
            ]),
            body: Column(children: [
              Padding(
                  padding: const EdgeInsets.fromLTRB(18, 4, 18, 14),
                  child: _header(classroom)),
              TabBar(controller: _tabs, onTap: (_) => _refresh(), tabs: [
                Tab(text: T.of(context, 'studentsTab')),
                Tab(text: T.of(context, 'sessionsTab'))
              ]),
              Expanded(
                  child: TabBarView(
                      controller: _tabs,
                      children: [_studentsTab(), _sessionsTab()])),
            ]),
            bottomNavigationBar: SafeArea(
                minimum: const EdgeInsets.fromLTRB(18, 8, 18, 12),
                child: FutureBuilder<AttendanceSession?>(
                    future: _activeSessionFuture,
                    builder: (context, snapshot) {
                      final active = snapshot.data;
                      return ElevatedButton.icon(
                          onPressed: active == null
                              ? _openStart
                              : () =>
                                  context.push('/teacher/session/${active.id}'),
                          icon: Icon(active == null
                              ? Icons.location_searching
                              : Icons.play_circle_outline),
                          label: Text(active == null
                              ? T.of(context, 'startAttendance')
                              : 'Open Active Session'));
                    })),
          );
        },
      );

  Widget _header(TeacherClass classroom) => Card(
      child: Padding(
          padding: const EdgeInsets.all(16),
          child:
              Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(classroom.semester,
                style: Theme.of(context)
                    .textTheme
                    .bodyMedium
                    ?.copyWith(color: Theme.of(context).hintColor)),
            const SizedBox(height: 14),
            Row(children: [
              const Icon(Icons.people_outline,
                  size: 19, color: AppConstants.primary),
              const SizedBox(width: 7),
              Text(
                  '${classroom.studentCount} ${T.of(context, 'enrolledStudents')}'),
              const Spacer(),
              Text(T.of(context, 'joinCode'),
                  style: TextStyle(
                      fontSize: 10,
                      letterSpacing: 1,
                      fontWeight: FontWeight.bold))
            ]),
            const SizedBox(height: 8),
            Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 13, vertical: 5),
                decoration: BoxDecoration(
                    color: Theme.of(context)
                        .colorScheme
                        .surfaceContainerHighest
                        .withValues(alpha: .5),
                    borderRadius: BorderRadius.circular(12)),
                child: Row(children: [
                  Text(classroom.joinCode,
                      style: const TextStyle(
                          fontSize: 18,
                          letterSpacing: 3,
                          fontWeight: FontWeight.w800)),
                  const Spacer(),
                  IconButton(
                      tooltip: T.of(context, 'copyJoinCode'),
                      onPressed: () async {
                        await Clipboard.setData(
                            ClipboardData(text: classroom.joinCode));
                        if (mounted) {
                          ScaffoldMessenger.of(context).showSnackBar(SnackBar(
                              content: Text(T.of(context, 'joinCodeCopied'))));
                        }
                      },
                      icon: const Icon(Icons.copy_outlined)),
                  IconButton(
                      tooltip: T.of(context, 'shareJoinCode'),
                      onPressed: () => SharePlus.instance.share(ShareParams(
                          text:
                              'Join ${classroom.name} (${classroom.semester}) on ClassTrack. Code: ${classroom.joinCode}')),
                      icon: const Icon(Icons.share_outlined))
                ])),
            FutureBuilder<AttendanceSession?>(
                future: _activeSessionFuture,
                builder: (context, snapshot) {
                  final session = snapshot.data;
                  if (session == null) return const SizedBox.shrink();
                  return Padding(
                      padding: const EdgeInsets.only(top: 14),
                      child: Container(
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                              color: AppConstants.success.withValues(alpha: .1),
                              borderRadius: BorderRadius.circular(12)),
                          child: Row(children: [
                            const Icon(Icons.play_circle,
                                color: AppConstants.success),
                            const SizedBox(width: 8),
                            Expanded(
                                child: Text('Active session · ${session.id}',
                                    style: const TextStyle(
                                        fontWeight: FontWeight.w700))),
                            TextButton(
                                onPressed: () => context
                                    .push('/teacher/session/${session.id}'),
                                child: const Text('Open'))
                          ])));
                }),
          ])));

  Widget _studentsTab() => FutureBuilder<List<ClassStudent>>(
        future: _studentsFuture,
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.waiting) {
            return const LoadingState();
          }
          if (snapshot.hasError) {
            return ErrorState(
                message: 'Could not load students.', onRetry: _refresh);
          }
          final students = snapshot.data ?? const <ClassStudent>[];
          if (students.isEmpty) {
            return EmptyState(
                icon: Icons.people_outline,
                title: 'No students enrolled',
                message: T.of(context, 'addStudentHint'),
                action: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    FilledButton.icon(
                        onPressed: _importingStudents
                            ? null
                            : _importStudentsFromExcel,
                        icon: const Icon(Icons.upload_file_outlined),
                        label: const Text('Import Students from Excel')),
                    TextButton.icon(
                        onPressed: _importingStudents ? null : _addStudent,
                        icon: const Icon(Icons.person_add_alt_1),
                        label: Text(T.of(context, 'addStudent'))),
                  ],
                ));
          }
          return Column(children: [
            Padding(
                padding: const EdgeInsets.fromLTRB(18, 12, 18, 4),
                child: Row(children: [
                  Text('${students.length} ${T.of(context, 'students')}',
                      style: Theme.of(context)
                          .textTheme
                          .titleSmall
                          ?.copyWith(fontWeight: FontWeight.bold)),
                  const Spacer(),
                  TextButton.icon(
                      onPressed:
                          _importingStudents ? null : _importStudentsFromExcel,
                      icon: _importingStudents
                          ? const SizedBox(
                              width: 16,
                              height: 16,
                              child: CircularProgressIndicator(strokeWidth: 2))
                          : const Icon(Icons.upload_file_outlined),
                      label: const Text('Import Excel')),
                  TextButton.icon(
                      onPressed: _importingStudents ? null : _addStudent,
                      icon: const Icon(Icons.person_add_alt_1),
                      label: Text(T.of(context, 'addStudent')))
                ])),
            Expanded(
                child: ListView.separated(
                    padding: const EdgeInsets.fromLTRB(18, 6, 18, 16),
                    itemCount: students.length,
                    separatorBuilder: (_, __) => const SizedBox(height: 8),
                    itemBuilder: (context, index) {
                      final student = students[index];
                      return Card(
                          child: ListTile(
                              leading: CircleAvatar(
                                  backgroundColor: Theme.of(context)
                                      .colorScheme
                                      .primaryContainer,
                                  child: Text(
                                      student.name.isEmpty
                                          ? '?'
                                          : student.name[0].toUpperCase(),
                                      style: const TextStyle(
                                          color: AppConstants.primary,
                                          fontWeight: FontWeight.bold))),
                              title: Text(student.name,
                                  style: const TextStyle(
                                      fontWeight: FontWeight.w600)),
                              subtitle: Text('ID: ${student.studentId}'),
                              trailing: PopupMenuButton<String>(
                                onSelected: (action) => action == 'edit'
                                    ? _editStudent(student)
                                    : _deleteStudent(student),
                                itemBuilder: (_) => const [
                                  PopupMenuItem(
                                      value: 'edit',
                                      child: Text('Edit student')),
                                  PopupMenuItem(
                                      value: 'delete',
                                      child: Text('Remove student')),
                                ],
                              )));
                    })),
          ]);
        },
      );

  Widget _sessionsTab() => FutureBuilder<List<AttendanceSession>>(
        future: _sessionsFuture,
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.waiting) {
            return const LoadingState();
          }
          if (snapshot.hasError) {
            return Column(children: [
              if (_sessionsDebug != null) _sessionsDebugPanel(_sessionsDebug!),
              Expanded(
                  child: ErrorState(
                      message: 'Could not load sessions.', onRetry: _refresh))
            ]);
          }
          final sessions = snapshot.data ?? const <AttendanceSession>[];
          if (sessions.isEmpty) {
            return const EmptyState(
                icon: Icons.event_note_outlined,
                title: 'No sessions yet',
                message: 'Start an attendance or quiz session for this class.');
          }
          return ListView.separated(
              padding: const EdgeInsets.all(16),
              itemCount: sessions.length,
              separatorBuilder: (_, __) => const SizedBox(height: 9),
              itemBuilder: (context, index) {
                final session = sessions[index];
                return Card(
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
                        title: Text(_date(session.createdAt),
                            style:
                                const TextStyle(fontWeight: FontWeight.w600)),
                        subtitle: FutureBuilder<int>(
                            future: context
                                .read<TeacherRepository>()
                                .getPresentCount(session.id),
                            builder: (_, count) => Text(
                                '${count.data ?? 0} present · ${session.studentCount} enrolled')),
                        trailing:
                            Row(mainAxisSize: MainAxisSize.min, children: [
                          _ModeBadge(
                              mode: session.mode, closed: session.closed),
                          IconButton(
                            tooltip: 'Archive session',
                            onPressed: () => _archiveSession(session.id),
                            icon: const Icon(Icons.archive_outlined),
                          ),
                        ])));
              });
        },
      );

  Widget _sessionsDebugPanel(AttendanceSessionsReadDebugInfo info) => Card(
        margin: const EdgeInsets.fromLTRB(16, 12, 16, 0),
        color: Theme.of(context).colorScheme.surfaceContainerHighest,
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text('Sessions read debug',
                  style: TextStyle(fontWeight: FontWeight.w800)),
              const SizedBox(height: 6),
              SelectableText('classId: ${info.classId}'),
              SelectableText('teacher UID: ${info.uid ?? 'unknown'}'),
              SelectableText('query: ${info.query}'),
              SelectableText('operation: ${info.operation ?? 'unknown'}'),
              if (info.errorCode != null)
                SelectableText('error code: ${info.errorCode}'),
              if (info.errorMessage != null)
                SelectableText('error message: ${info.errorMessage}'),
            ],
          ),
        ),
      );

  Future<void> _addStudent() async {
    final repository = context.read<TeacherRepository>();
    final classId = widget.classId;
    final result = await showDialog<Map<String, String>>(
        context: context, builder: (_) => const _AddStudentDialog());
    if (result != null) {
      try {
        await repository.addAllowedStudent(classId,
            name: result['name']!, studentId: result['studentId']!);
        if (mounted) {
          _refresh();
          ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content: const Text('Student added to the class roster.'),
            backgroundColor: Colors.green.shade700,
          ));
        }
      } catch (error) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content: Text(userFacingError(
              error,
              fallback: 'Could not add the student. Please try again.',
              permissionDenied: 'You do not have permission to manage this class roster.',
            )),
            backgroundColor: AppConstants.error,
          ));
        }
      }
    }
  }

  Future<void> _manageClass(String action, TeacherClass classroom) async {
    final repository = context.read<TeacherRepository>();
    if (action == 'edit') {
      final values = await showDialog<Map<String, String>>(
        context: context,
        builder: (_) => _EditClassDialog(classroom: classroom),
      );
      if (values == null) return;
      try {
        final updated = await repository.updateClass(
          widget.classId,
          name: values['name']!,
          semester: values['semester']!,
        );
        if (mounted) {
          _refresh();
          ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content: Text('Class updated. New join code: ${updated.joinCode}'),
          ));
        }
      } catch (error) {
        _showImportMessage(error.toString().replaceFirst('Exception: ', ''));
      }
      return;
    }
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Archive this class?'),
        content: const Text(
            'Students will no longer see the class or its active sessions. Existing history will be kept.'),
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
      await repository.archiveClass(widget.classId);
      if (mounted) context.pop();
    } catch (error) {
      _showImportMessage(error.toString().replaceFirst('Exception: ', ''));
    }
  }

  Future<void> _editStudent(ClassStudent student) async {
    final values = await showDialog<Map<String, String>>(
      context: context,
      builder: (_) => _AddStudentDialog(student: student),
    );
    if (values == null) return;
    try {
      await context.read<TeacherRepository>().updateStudent(
            widget.classId,
            student,
            name: values['name']!,
            studentId: values['studentId']!,
          );
      if (mounted) _refresh();
    } catch (error) {
      _showImportMessage(error.toString().replaceFirst('Exception: ', ''));
    }
  }

  Future<void> _deleteStudent(ClassStudent student) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Remove student?'),
        content: Text(
            'Remove ${student.name} from this class? Their past attendance records will remain.'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: const Text('Cancel')),
          FilledButton(
              onPressed: () => Navigator.pop(dialogContext, true),
              child: const Text('Remove')),
        ],
      ),
    );
    if (confirmed != true) return;
    try {
      await context
          .read<TeacherRepository>()
          .deleteStudent(widget.classId, student);
      if (mounted) _refresh();
    } catch (error) {
      _showImportMessage(error.toString().replaceFirst('Exception: ', ''));
    }
  }

  Future<void> _archiveSession(String sessionId) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Archive this session?'),
        content: const Text(
            'It will be hidden from history. Attendance records will be kept.'),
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
      if (mounted) _refresh();
    } catch (error) {
      _showImportMessage(error.toString().replaceFirst('Exception: ', ''));
    }
  }

  Future<void> _sessionActions(String sessionId) async {
    final action = await showModalBottomSheet<String>(
      context: context,
      builder: (sheetContext) => SafeArea(
        child: Wrap(children: [
          ListTile(leading: const Icon(Icons.archive_outlined), title: const Text('Archive session'), onTap: () => Navigator.pop(sheetContext, 'archive')),
          ListTile(leading: const Icon(Icons.delete_outline), title: const Text('Delete session'), onTap: () => Navigator.pop(sheetContext, 'delete')),
        ]),
      ),
    );
    if (!mounted || action == null) return;
    if (action == 'archive') {
      await _archiveSession(sessionId);
      return;
    }
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Delete this session?'),
        content: const Text('Student attendance records and grades will be kept.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialogContext, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(dialogContext, true), child: const Text('Delete')),
        ],
      ),
    );
    if (confirmed != true) return;
    try {
      await context.read<TeacherRepository>().deleteSession(sessionId);
      if (mounted) _refresh();
    } catch (error) {
      _showImportMessage(error.toString().replaceFirst('Exception: ', ''));
    }
  }

  Future<void> _importStudentsFromExcel() async {
    if (_importingStudents) return;
    final result = await FilePicker.pickFiles(
      type: FileType.custom,
      allowedExtensions: ['xlsx', 'xls'],
      withData: true,
    );
    if (result == null || result.files.isEmpty) return;

    final file = result.files.single;
    final bytes = file.bytes;
    if (bytes == null || bytes.isEmpty) {
      _showImportMessage('Could not read the selected Excel file.');
      return;
    }

    setState(() => _importingStudents = true);
    try {
      final parsed = const ExcelRosterImportService().parse(bytes);
      if (parsed.rows.isEmpty) {
        throw FormatException(
          parsed.invalidRows.isEmpty
              ? 'No valid students were found in the Excel file.'
              : parsed.invalidRows.join('\n'),
        );
      }

      final repository = context.read<TeacherRepository>();
      var imported = 0;
      final skipped = <String>[...parsed.invalidRows];
      for (final row in parsed.rows) {
        try {
          await repository.addAllowedStudent(
            widget.classId,
            name: row.name,
            studentId: row.studentId,
          );
          imported++;
        } catch (error) {
          skipped.add('Row ${row.rowNumber}: ${error.toString()}');
        }
      }

      if (!mounted) return;
      _refresh();
      final details = skipped.isEmpty ? '' : '\nSkipped: ${skipped.join('\n')}';
      _showImportMessage('Imported $imported student(s).$details');
    } on FormatException catch (error) {
      _showImportMessage(error.message);
    } catch (error) {
      _showImportMessage('Import failed: $error');
    } finally {
      if (mounted) setState(() => _importingStudents = false);
    }
  }

  void _showImportMessage(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        duration: const Duration(seconds: 6),
      ),
    );
  }

  String _date(DateTime date) =>
      '${date.day.toString().padLeft(2, '0')}/${date.month.toString().padLeft(2, '0')}/${date.year} · ${date.hour.toString().padLeft(2, '0')}:${date.minute.toString().padLeft(2, '0')}';
}

class _AddStudentDialog extends StatefulWidget {
  const _AddStudentDialog({this.student});
  final ClassStudent? student;

  @override
  State<_AddStudentDialog> createState() => _AddStudentDialogState();
}

class _AddStudentDialogState extends State<_AddStudentDialog> {
  final _formKey = GlobalKey<FormState>();
  late final _nameController =
      TextEditingController(text: widget.student?.name);
  late final _studentIdController =
      TextEditingController(text: widget.student?.studentId);

  @override
  void dispose() {
    _nameController.dispose();
    _studentIdController.dispose();
    super.dispose();
  }

  void _submit() {
    if (!_formKey.currentState!.validate()) return;
    Navigator.of(context).pop({
      'name': _nameController.text.trim(),
      'studentId': _studentIdController.text.trim(),
    });
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: Text(widget.student == null ? 'Add student' : 'Edit student'),
        content: Form(
          key: _formKey,
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            TextFormField(
              controller: _nameController,
              textCapitalization: TextCapitalization.words,
              decoration: const InputDecoration(labelText: 'Full name'),
              validator: (value) => value == null || value.trim().isEmpty
                  ? 'Enter a name.'
                  : null,
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: _studentIdController,
              enabled: widget.student?.userId == null,
              decoration: const InputDecoration(labelText: 'Student ID'),
              validator: (value) => value == null || value.trim().isEmpty
                  ? 'Enter a student ID.'
                  : null,
            ),
          ]),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: _submit,
            child: Text(widget.student == null ? 'Add' : 'Save changes'),
          ),
        ],
      );
}

class _EditClassDialog extends StatefulWidget {
  const _EditClassDialog({required this.classroom});
  final TeacherClass classroom;

  @override
  State<_EditClassDialog> createState() => _EditClassDialogState();
}

class _EditClassDialogState extends State<_EditClassDialog> {
  late final _name = TextEditingController(text: widget.classroom.name);
  late final _semester = TextEditingController(text: widget.classroom.semester);

  @override
  void dispose() {
    _name.dispose();
    _semester.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: const Text('Edit class'),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          TextField(
              controller: _name,
              decoration:
                  const InputDecoration(labelText: 'Class / subject name')),
          TextField(
              controller: _semester,
              decoration: const InputDecoration(labelText: 'Semester')),
          const SizedBox(height: 8),
          const Text(
              'Saving changes creates a new join code. The current student list stays in place; remove old students from the class if needed.'),
        ]),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Cancel')),
          FilledButton(
            onPressed: () {
              if (_name.text.trim().isEmpty || _semester.text.trim().isEmpty)
                return;
              Navigator.pop(
                  context, {'name': _name.text, 'semester': _semester.text});
            },
            child: const Text('Save and renew code'),
          ),
        ],
      );
}

class _ModeBadge extends StatelessWidget {
  const _ModeBadge({required this.mode, this.closed = false});
  final SessionMode mode;
  final bool closed;
  @override
  Widget build(BuildContext context) {
    final quiz = mode == SessionMode.quiz;
    final color = closed
        ? Theme.of(context).hintColor
        : quiz
            ? AppConstants.warning
            : AppConstants.primary;
    return Container(
        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
        decoration: BoxDecoration(
            color: color.withValues(alpha: .1),
            borderRadius: BorderRadius.circular(20)),
        child: Text(
            closed
                ? 'Closed'
                : quiz
                    ? 'Quiz'
                    : 'Punch-In',
            style: TextStyle(
                color: color, fontSize: 11, fontWeight: FontWeight.w700)));
  }
}
