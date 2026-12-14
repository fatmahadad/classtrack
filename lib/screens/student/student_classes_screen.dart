import 'dart:async';

import 'package:flutter/material.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:provider/provider.dart';

import '../../core/constants/app_constants.dart';
import '../../core/utils/app_localizations.dart';
import '../../core/utils/user_facing_error.dart';
import '../../core/utils/qr_scan_metrics.dart';
import '../../models/student_models.dart';
import '../../providers/auth_provider.dart';
import '../../services/student_repository.dart';
import '../../widgets/app_states.dart';
import '../../widgets/class_track_widgets.dart';

Future<bool> showJoinClassDialog(BuildContext context) async =>
    await showDialog<bool>(
      context: context,
      builder: (_) => const _JoinClassDialog(),
    ) ??
    false;

class StudentClassesScreen extends StatefulWidget {
  const StudentClassesScreen({super.key});

  @override
  State<StudentClassesScreen> createState() => _StudentClassesScreenState();
}

class _StudentClassesScreenState extends State<StudentClassesScreen> {
  late Future<List<EnrolledClass>> _future;
  bool _initialized = false;
  bool _showArchived = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_initialized) return;
    _initialized = true;
    _future = _load();
  }

  Future<List<EnrolledClass>> _load() {
    final user = context.read<AuthProvider>().user;
    if (user == null) throw Exception('Sign in again to view your classes.');
    return context
        .read<StudentRepository>()
        .getEnrolledClasses(user, archived: _showArchived);
  }

  void _reload() {
    setState(() {
      _future = _load();
    });
  }

  Future<void> _refresh() async {
    final next = _load();
    setState(() => _future = next);
    await next;
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<List<EnrolledClass>>(
        future: _future,
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.waiting) {
            return LoadingState(label: T.of(context, 'loading'));
          }
          if (snapshot.hasError || !snapshot.hasData) {
            return ErrorState(
              message: (snapshot.error ??
                      'Could not load your classes. Check your connection and try again.')
                  .toString()
                  .replaceFirst('Exception: ', ''),
              onRetry: _reload,
            );
          }
          final classes = snapshot.data!;
          return Column(children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 12, 18, 8),
              child: SegmentedButton<bool>(
                segments: const [
                  ButtonSegment(value: false, label: Text('My classes')),
                  ButtonSegment(value: true, label: Text('Archived')),
                ],
                selected: {_showArchived},
                onSelectionChanged: (selection) => setState(() {
                  _showArchived = selection.first;
                  _future = _load();
                }),
              ),
            ),
            Expanded(
              child: classes.isEmpty
                  ? EmptyState(
                      icon: Icons.class_outlined,
                      title: _showArchived
                          ? 'No archived classes'
                          : T.of(context, 'noClasses'),
                      message: _showArchived
                          ? 'Classes you archive will appear here.'
                          : T.of(context, 'joinClassHint'),
                    )
                  : RefreshIndicator(
                      onRefresh: _refresh,
                      child: ListView.separated(
                        physics: const AlwaysScrollableScrollPhysics(),
                        padding: const EdgeInsets.fromLTRB(18, 4, 18, 28),
                        itemCount: classes.length,
                        separatorBuilder: (_, __) => const SizedBox(height: 10),
                        itemBuilder: (context, index) => ClassCard(
                          classroom: classes[index],
                          onTap: () => _manageClass(classes[index]),
                          onLongPress: () => _manageClass(classes[index]),
                        ),
                      ),
                    ),
            ),
          ]);
        },
      );

  Future<void> _manageClass(EnrolledClass classroom) async {
    final action = await showModalBottomSheet<String>(
      context: context,
      builder: (sheetContext) => SafeArea(
        child: Wrap(children: [
          if (_showArchived)
            ListTile(
              leading: const Icon(Icons.unarchive_outlined),
              title: const Text('Restore class'),
              onTap: () => Navigator.pop(sheetContext, 'restore'),
            )
          else
            ListTile(
              leading: const Icon(Icons.archive_outlined),
              title: const Text('Archive class'),
              onTap: () => Navigator.pop(sheetContext, 'archive'),
            ),
          ListTile(
            leading: const Icon(Icons.delete_outline),
            title: const Text('Delete from my classes'),
            onTap: () => Navigator.pop(sheetContext, 'delete'),
          ),
          ListTile(
            leading: const Icon(Icons.close),
            title: const Text('Cancel'),
            onTap: () => Navigator.pop(sheetContext),
          ),
        ]),
      ),
    );
    if (action == null || !mounted) return;
    if (action == 'delete') {
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: const Text('Delete from my classes?'),
          content: const Text(
            'This removes the class from your list only. It does not delete the teacher’s class or other students’ data. You can join it again with its class code.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(dialogContext, true),
              child: const Text('Delete from my classes'),
            ),
          ],
        ),
      );
      if (confirmed != true || !mounted) return;
    }
    try {
      final repository = context.read<StudentRepository>();
      switch (action) {
        case 'archive':
          await repository.archiveEnrolledClass(classroom.id);
        case 'restore':
          await repository.restoreEnrolledClass(classroom.id);
        case 'delete':
          await repository.removeEnrolledClass(classroom.id);
      }
      if (mounted) _reload();
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(error.toString().replaceFirst('Exception: ', '')),
        ));
      }
    }
  }
}

class _JoinClassDialog extends StatefulWidget {
  const _JoinClassDialog();

  @override
  State<_JoinClassDialog> createState() => _JoinClassDialogState();
}

class _JoinClassDialogState extends State<_JoinClassDialog> {
  final _formKey = GlobalKey<FormState>();
  final _codeController = TextEditingController();
  bool _submitting = false;
  bool _scanning = false;
  String? _error;

  @override
  void dispose() {
    _codeController.dispose();
    super.dispose();
  }

  Future<void> _join() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() {
      _submitting = true;
      _error = null;
    });
    try {
      final user = context.read<AuthProvider>().user;
      if (user == null) throw Exception('Sign in again and try joining.');
      await context.read<StudentRepository>().joinClass(
            code: _codeController.text,
            user: user,
          );
      if (mounted) Navigator.of(context).pop(true);
    } catch (error) {
      if (mounted) {
        setState(() {
          _error = userFacingError(
            error,
            fallback:
                'Could not join the class. Check your code and try again.',
            permissionDenied:
                'Your student ID could not be verified on this class roster. Ask your teacher to check it.',
          );
          _submitting = false;
        });
      }
    }
  }

  Future<void> _scanQrCode() async {
    setState(() {
      _scanning = true;
      _error = null;
    });
    try {
      final scannedValue = await Navigator.of(context).push<String>(
        MaterialPageRoute(builder: (_) => const _ClassQrScannerScreen()),
      );
      if (!mounted) return;
      if (scannedValue == null) {
        QrScanMetrics.noteCancelled();
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
              content:
                  Text('QR scan cancelled. You can enter the code manually.')),
        );
        return;
      }
      final code = extractClassJoinCode(scannedValue);
      if (code == null) {
        setState(() => _error =
            'This QR code is not a valid ClassTrack classroom join code.');
        return;
      }
      setState(() {
        _codeController.text = code;
        _error = null;
      });
    } finally {
      if (mounted) setState(() => _scanning = false);
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: const Text('Join a class'),
        content: Form(
          key: _formKey,
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            const Text('Enter the 6-character join code from your teacher.'),
            const SizedBox(height: 14),
            SizedBox(
              width: double.infinity,
              child: OutlinedButton.icon(
                onPressed: _submitting || _scanning ? null : _scanQrCode,
                icon: const Icon(Icons.qr_code_scanner),
                label: Text(_scanning ? 'Opening scanner…' : 'Scan QR Code'),
              ),
            ),
            const SizedBox(height: 10),
            TextFormField(
              controller: _codeController,
              autofocus: true,
              maxLength: 6,
              textCapitalization: TextCapitalization.characters,
              inputFormatters: const [],
              decoration: const InputDecoration(
                labelText: 'Join code',
                hintText: 'ABC123',
                counterText: '',
                prefixIcon: Icon(Icons.key_outlined),
              ),
              validator: (value) => value == null || value.trim().length != 6
                  ? 'Enter all 6 characters.'
                  : null,
              onChanged: (_) {
                if (_error != null) setState(() => _error = null);
              },
            ),
            if (_error != null) ...[
              const SizedBox(height: 8),
              Text(_error!, style: const TextStyle(color: AppConstants.error)),
            ],
          ]),
        ),
        actions: [
          TextButton(
            onPressed:
                _submitting ? null : () => Navigator.of(context).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: _submitting ? null : _join,
            child: _submitting
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Text('Join'),
          ),
        ],
      );
}

class _ClassQrScannerScreen extends StatefulWidget {
  const _ClassQrScannerScreen();

  @override
  State<_ClassQrScannerScreen> createState() => _ClassQrScannerScreenState();
}

class _ClassQrScannerScreenState extends State<_ClassQrScannerScreen> {
  late final MobileScannerController _controller;
  bool _handledScan = false;
  DateTime? _previewReadyAt;

  @override
  void initState() {
    super.initState();
    _controller = MobileScannerController(
      detectionSpeed: DetectionSpeed.noDuplicates,
      formats: const [BarcodeFormat.qrCode],
    );
    _controller.addListener(_onScannerStateChanged);
  }

  void _onScannerStateChanged() {
    final camera = _controller.value;
    if (camera.isRunning &&
        camera.size.width > 0 &&
        camera.size.height > 0 &&
        _previewReadyAt == null) {
      _previewReadyAt = DateTime.now();
    }
  }

  @override
  void dispose() {
    _controller.removeListener(_onScannerStateChanged);
    unawaited(_controller.dispose());
    super.dispose();
  }

  void _onDetect(BarcodeCapture capture) {
    if (_handledScan) return;
    for (final barcode in capture.barcodes) {
      final value = barcode.rawValue;
      if (value == null || value.trim().isEmpty) continue;
      final code = extractClassJoinCode(value);
      if (code != null && _previewReadyAt != null) {
        QrScanMetrics.recordSuccessfulScan(
          DateTime.now().difference(_previewReadyAt!),
        );
      }
      _handledScan = true;
      Navigator.of(context).pop(value);
      return;
    }
  }

  String _errorMessage(MobileScannerException error) => error.errorCode ==
          MobileScannerErrorCode.permissionDenied
      ? 'Camera permission was denied. Allow camera access in your phone settings, then try again.'
      : 'The camera could not start. Check camera access and try again.';

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(
          title: const Text('Scan classroom QR code'),
          leading: IconButton(
            tooltip: 'Cancel scan',
            icon: const Icon(Icons.close),
            onPressed: () => Navigator.of(context).pop(),
          ),
        ),
        body: MobileScanner(
          controller: _controller,
          onDetect: _onDetect,
          errorBuilder: (context, error) => Center(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(Icons.no_photography_outlined, size: 48),
                  const SizedBox(height: 12),
                  Text(_errorMessage(error), textAlign: TextAlign.center),
                  const SizedBox(height: 12),
                  OutlinedButton(
                    onPressed: () => Navigator.of(context).pop(),
                    child: const Text('Enter code manually'),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
}

String? extractClassJoinCode(String value) {
  final trimmed = value.trim();
  var candidate = trimmed;
  final uri = Uri.tryParse(trimmed);
  if (uri != null && (uri.scheme == 'classtrack' || uri.scheme == 'https')) {
    candidate =
        uri.queryParameters['code'] ?? uri.queryParameters['joinCode'] ?? '';
  }
  final normalized = candidate.trim().toUpperCase();
  return RegExp(r'^[A-HJ-NP-Z2-9]{6}$').hasMatch(normalized)
      ? normalized
      : null;
}
