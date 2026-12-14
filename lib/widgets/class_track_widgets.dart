import 'dart:async';

import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart';

import '../core/constants/app_constants.dart';
import '../core/utils/attendance_rules.dart';
import '../models/student_models.dart';
import '../models/teacher_models.dart';

typedef CountdownBuilder = Widget Function(BuildContext context, int seconds);

class CountdownTimer extends StatefulWidget {
  const CountdownTimer({
    super.key,
    required this.expiryTime,
    this.serverOffset = Duration.zero,
    this.style,
    this.color,
    this.builder,
    this.onExpired,
  });

  final DateTime expiryTime;
  final Duration serverOffset;
  final TextStyle? style;
  final Color? color;
  final CountdownBuilder? builder;
  final VoidCallback? onExpired;

  @override
  State<CountdownTimer> createState() => _CountdownTimerState();
}

class _CountdownTimerState extends State<CountdownTimer> {
  Timer? _timer;
  int _seconds = 0;
  bool _expirationNotified = false;

  @override
  void initState() {
    super.initState();
    _seconds = _remaining();
    if (_seconds == 0) {
      _notifyExpiredAfterBuild();
    } else {
      _timer = Timer.periodic(const Duration(seconds: 1), (_) => _tick());
    }
  }

  @override
  void didUpdateWidget(covariant CountdownTimer oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.expiryTime != widget.expiryTime ||
        oldWidget.serverOffset != widget.serverOffset) {
      _expirationNotified = false;
      _timer?.cancel();
      _seconds = _remaining();
      if (_seconds == 0) {
        _notifyExpiredAfterBuild();
      } else {
        _timer = Timer.periodic(const Duration(seconds: 1), (_) => _tick());
      }
    }
  }

  int _remaining() => widget.expiryTime
      .difference(DateTime.now().add(widget.serverOffset))
      .inSeconds
      .clamp(0, 86400)
      .toInt();

  void _tick() {
    if (!mounted) return;
    final next = _remaining();
    if (next != _seconds) setState(() => _seconds = next);
    if (next == 0) {
      _timer?.cancel();
      _notifyExpired();
    }
  }

  void _notifyExpiredAfterBuild() {
    WidgetsBinding.instance.addPostFrameCallback((_) => _notifyExpired());
  }

  void _notifyExpired() {
    if (_expirationNotified || !mounted) return;
    _expirationNotified = true;
    widget.onExpired?.call();
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (widget.builder != null) return widget.builder!(context, _seconds);
    final color = widget.color ??
        (_seconds <= 30 ? AppConstants.error : AppConstants.primary);
    return Text(_format(_seconds),
        style: widget.style?.copyWith(color: color) ??
            TextStyle(color: color, fontWeight: FontWeight.w800));
  }

  String _format(int seconds) =>
      '${(seconds ~/ 60).toString().padLeft(2, '0')}:'
      '${(seconds % 60).toString().padLeft(2, '0')}';
}

class StatusChip extends StatelessWidget {
  const StatusChip({super.key, required this.status});
  final String status;

  @override
  Widget build(BuildContext context) {
    final normalized = status.toLowerCase();
    final (label, color) = switch (normalized) {
      'present' => ('Present', AppConstants.success),
      'rejected' => ('Rejected', AppConstants.error),
      'closed' => ('Closed', Theme.of(context).hintColor),
      'absent' => ('Absent', Theme.of(context).hintColor),
      _ => ('Pending', Theme.of(context).hintColor),
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
      decoration: BoxDecoration(
        color: color.withValues(alpha: .1),
        borderRadius: BorderRadius.circular(18),
      ),
      child: Text(label,
          style: TextStyle(
              color: color, fontSize: 11, fontWeight: FontWeight.w700)),
    );
  }
}

class ModeBadge extends StatelessWidget {
  const ModeBadge({super.key, required this.mode});
  final SessionMode mode;

  @override
  Widget build(BuildContext context) {
    final isQuiz = mode == SessionMode.quiz;
    final color = isQuiz ? AppConstants.warning : AppConstants.primary;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
      decoration: BoxDecoration(
        color: color.withValues(alpha: .1),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Text(isQuiz ? 'Quiz' : 'Punch-In',
          style: TextStyle(
              color: color, fontSize: 11, fontWeight: FontWeight.w700)),
    );
  }
}

class SessionCard extends StatefulWidget {
  const SessionCard({
    super.key,
    required this.item,
    required this.serverOffset,
    required this.onOpen,
    this.onArchive,
  });

  final ActiveStudentSession item;
  final Duration serverOffset;
  final VoidCallback onOpen;
  final VoidCallback? onArchive;

  @override
  State<SessionCard> createState() => _SessionCardState();
}

class _SessionCardState extends State<SessionCard> {
  bool _expired = false;

  @override
  void didUpdateWidget(covariant SessionCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.item.session.id != widget.item.session.id ||
        oldWidget.item.session.expiresAt != widget.item.session.expiresAt) {
      _expired = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final session = widget.item.session;
    final quiz = session.mode == SessionMode.quiz;
    final color = quiz ? AppConstants.warning : AppConstants.primary;
    return Card(
      clipBehavior: Clip.antiAlias,
      child: Padding(
        padding: const EdgeInsets.all(15),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Container(
              width: 43,
              height: 43,
              decoration: BoxDecoration(
                color: color.withValues(alpha: .1),
                borderRadius: BorderRadius.circular(14),
              ),
              child: Icon(
                quiz ? Icons.quiz_outlined : Icons.location_on_outlined,
                color: color,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(session.className,
                        style: Theme.of(context)
                            .textTheme
                            .titleSmall
                            ?.copyWith(fontWeight: FontWeight.w800)),
                    const SizedBox(height: 3),
                    Text(widget.item.teacherName,
                        style: Theme.of(context)
                            .textTheme
                            .bodySmall
                            ?.copyWith(color: Theme.of(context).hintColor)),
                  ]),
            ),
            if (widget.onArchive != null)
              IconButton(
                tooltip: 'Archive session',
                onPressed: widget.onArchive,
                icon: const Icon(Icons.archive_outlined),
              ),
            ModeBadge(mode: session.mode),
          ]),
          const SizedBox(height: 14),
          Row(children: [
            const Icon(Icons.timer_outlined, size: 19),
            const SizedBox(width: 7),
            const Text('Time remaining'),
            const Spacer(),
            CountdownTimer(
              expiryTime: session.expiresAt,
              serverOffset: widget.serverOffset,
              style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 18),
              onExpired: () {
                if (mounted && !_expired) setState(() => _expired = true);
              },
            ),
          ]),
          const SizedBox(height: 12),
          SizedBox(
            width: double.infinity,
            child: FilledButton(
              onPressed: _expired ? null : widget.onOpen,
              child: const Text('Open'),
            ),
          ),
        ]),
      ),
    );
  }
}

class ClassCard extends StatelessWidget {
  const ClassCard({
    super.key,
    required this.classroom,
    required this.onTap,
    required this.onLongPress,
  });
  final EnrolledClass classroom;
  final VoidCallback onTap;
  final VoidCallback onLongPress;

  @override
  Widget build(BuildContext context) => Card(
        child: InkWell(
          onTap: onTap,
          onLongPress: onLongPress,
          borderRadius: BorderRadius.circular(20),
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Row(children: [
              Container(
                width: 48,
                height: 48,
                decoration: BoxDecoration(
                  color: AppConstants.primary.withValues(alpha: .1),
                  borderRadius: BorderRadius.circular(15),
                ),
                child: const Icon(Icons.menu_book_outlined,
                    color: AppConstants.primary),
              ),
              const SizedBox(width: 13),
              Expanded(
                child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(classroom.name,
                          style: Theme.of(context)
                              .textTheme
                              .titleMedium
                              ?.copyWith(fontWeight: FontWeight.w800)),
                      if (classroom.semester.isNotEmpty) ...[
                        const SizedBox(height: 3),
                        Text(classroom.semester,
                            style: Theme.of(context)
                                .textTheme
                                .bodySmall
                                ?.copyWith(color: Theme.of(context).hintColor)),
                      ],
                      const SizedBox(height: 5),
                      Text('Teacher · ${classroom.teacherName}',
                          style: Theme.of(context)
                              .textTheme
                              .bodySmall
                              ?.copyWith(color: Theme.of(context).hintColor)),
                    ]),
              ),
              const Icon(Icons.chevron_right),
            ]),
          ),
        ),
      );
}

class LocationStatusCard extends StatelessWidget {
  const LocationStatusCard({
    super.key,
    required this.position,
    required this.loading,
    required this.error,
    required this.onRefresh,
    required this.onSettings,
    this.distanceMeters,
    this.radiusMeters,
  });

  final Position? position;
  final bool loading;
  final String? error;
  final VoidCallback onRefresh;
  final VoidCallback onSettings;

  /// Straight-line distance to the teacher's session point, shown next to the
  /// accuracy so the student knows how far they are before punching in.
  final double? distanceMeters;

  /// Radius of the attendance area, used to colour [distanceMeters].
  final int? radiusMeters;

  Color _distanceColor(BuildContext context) {
    final distance = distanceMeters;
    final radius = radiusMeters;
    if (distance == null || radius == null) {
      return Theme.of(context).hintColor;
    }
    return isWithinAttendanceRadius(
      distanceMeters: distance,
      radiusMeters: radius.toDouble(),
      accuracyMeters: position?.accuracy ?? 0,
    )
        ? AppConstants.success
        : AppConstants.error;
  }

  @override
  Widget build(BuildContext context) {
    final status = loading
        ? 'Getting your location…'
        : position != null
            ? 'Location permission granted'
            : error ?? 'Location permission is needed.';
    final statusColor = loading
        ? Theme.of(context).hintColor
        : position != null
            ? AppConstants.success
            : AppConstants.error;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(15),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            const Icon(Icons.location_on_outlined, color: AppConstants.primary),
            const SizedBox(width: 8),
            const Expanded(
              child: Text('Location status',
                  style: TextStyle(fontWeight: FontWeight.w700)),
            ),
            TextButton.icon(
              onPressed: loading ? null : onRefresh,
              icon: const Icon(Icons.refresh, size: 18),
              label: const Text('Refresh'),
            ),
          ]),
          if (loading) const LinearProgressIndicator(),
          const SizedBox(height: 7),
          Text(status,
              style: TextStyle(
                color: statusColor,
                fontWeight: FontWeight.w600,
                fontSize: 13,
              )),
          if (position != null) ...[
            const SizedBox(height: 5),
            // A Wrap keeps both readouts on one line when they fit and moves the
            // distance to a second line on narrow screens instead of clipping it.
            Wrap(
              spacing: 12,
              runSpacing: 2,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text('Accuracy ±${position!.accuracy.round()} m',
                    style: Theme.of(context)
                        .textTheme
                        .bodySmall
                        ?.copyWith(color: Theme.of(context).hintColor)),
                if (distanceMeters != null)
                  Text(
                    'Distance to teacher ${distanceMeters!.round()} m',
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                      color: _distanceColor(context),
                    ),
                  ),
              ],
            ),
          ],
          if (!loading && error != null)
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: TextButton(
                onPressed: onSettings,
                child: const Text('Open location settings'),
              ),
            ),
        ]),
      ),
    );
  }
}

class PrimaryButton extends StatelessWidget {
  const PrimaryButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.loading = false,
    this.icon,
    this.circular = false,
    this.size = 190,
  });

  final String label;
  final VoidCallback? onPressed;
  final bool loading;
  final IconData? icon;
  final bool circular;
  final double size;

  @override
  Widget build(BuildContext context) {
    final button = FilledButton(
      onPressed: loading ? null : onPressed,
      style: circular
          ? FilledButton.styleFrom(
              shape: const CircleBorder(),
              backgroundColor: AppConstants.primary,
              disabledBackgroundColor:
                  AppConstants.primary.withValues(alpha: .35),
            )
          : null,
      child: loading
          ? const SizedBox(
              width: 22,
              height: 22,
              child: CircularProgressIndicator(
                strokeWidth: 2,
                color: Colors.white,
              ),
            )
          : circular
              ? Column(mainAxisSize: MainAxisSize.min, children: [
                  if (icon != null) ...[
                    Icon(icon, size: 48),
                    const SizedBox(height: 4),
                  ],
                  Text(label,
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                          fontWeight: FontWeight.w800, letterSpacing: 1)),
                ])
              : Row(mainAxisSize: MainAxisSize.min, children: [
                  if (icon != null) ...[
                    Icon(icon),
                    const SizedBox(width: 8),
                  ],
                  Text(label),
                ]),
    );
    if (!circular) return button;
    return SizedBox(width: size, height: size, child: button);
  }
}

class ConfirmDialog {
  const ConfirmDialog._();

  static Future<bool> show(
    BuildContext context, {
    required String title,
    required String message,
    String confirmLabel = 'Confirm',
    String cancelLabel = 'Cancel',
    bool destructive = false,
  }) async =>
      await showDialog<bool>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: Text(title),
          content: Text(message),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: Text(cancelLabel),
            ),
            FilledButton(
              style: destructive
                  ? FilledButton.styleFrom(
                      backgroundColor: AppConstants.error,
                    )
                  : null,
              onPressed: () => Navigator.of(dialogContext).pop(true),
              child: Text(confirmLabel),
            ),
          ],
        ),
      ) ??
      false;
}

class QuestionCard extends StatelessWidget {
  const QuestionCard({
    super.key,
    required this.number,
    required this.question,
    required this.child,
  });

  final int number;
  final String question;
  final Widget child;

  @override
  Widget build(BuildContext context) => Card(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child:
              Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('QUESTION $number',
                style: Theme.of(context).textTheme.labelSmall?.copyWith(
                      color: AppConstants.primary,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 1,
                    )),
            const SizedBox(height: 8),
            Text(question,
                style: Theme.of(context)
                    .textTheme
                    .titleLarge
                    ?.copyWith(fontWeight: FontWeight.w800)),
            const SizedBox(height: 16),
            child,
          ]),
        ),
      );
}

class OptionTile extends StatelessWidget {
  const OptionTile({
    super.key,
    required this.index,
    required this.text,
    required this.selected,
    required this.onTap,
  });

  final int index;
  final String text;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final color =
        selected ? AppConstants.primary : Theme.of(context).dividerColor;
    return Card(
      color: selected
          ? AppConstants.primary.withValues(alpha: .08)
          : Theme.of(context).colorScheme.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(15),
        side: BorderSide(color: color, width: selected ? 1.5 : .7),
      ),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(15),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 12),
          child: Row(children: [
            CircleAvatar(
              radius: 16,
              backgroundColor: selected
                  ? AppConstants.primary
                  : Theme.of(context).colorScheme.surfaceContainerHighest,
              child: Text(String.fromCharCode(65 + index),
                  style: TextStyle(
                    color:
                        selected ? Colors.white : Theme.of(context).hintColor,
                    fontSize: 12,
                    fontWeight: FontWeight.w800,
                  )),
            ),
            const SizedBox(width: 12),
            Expanded(child: Text(text)),
            Radio<int>(value: index),
          ]),
        ),
      ),
    );
  }
}

class StudentAttendanceTile extends StatelessWidget {
  const StudentAttendanceTile(
      {super.key,
      required this.record,
      this.onArchive,
      this.onRestore,
      this.onDelete,
      this.onLongPress});
  final StudentAttendanceRecord record;
  final VoidCallback? onArchive;
  final VoidCallback? onRestore;
  final VoidCallback? onDelete;
  final VoidCallback? onLongPress;

  @override
  Widget build(BuildContext context) {
    final date = record.submittedAt;
    final dateText = '${date.day.toString().padLeft(2, '0')}/'
        '${date.month.toString().padLeft(2, '0')}/${date.year} · '
        '${date.hour.toString().padLeft(2, '0')}:${date.minute.toString().padLeft(2, '0')}';
    final present = record.status == 'present';
    final color = present ? AppConstants.success : AppConstants.error;
    return Card(
      child: ListTile(
        onLongPress: onLongPress,
        leading: CircleAvatar(
          backgroundColor: color.withValues(alpha: .1),
          child: Icon(present ? Icons.check : Icons.close, color: color),
        ),
        title: Text(record.className,
            style: const TextStyle(fontWeight: FontWeight.w700)),
        subtitle: Text(
          '$dateText · ${record.mode == SessionMode.quiz ? 'Quiz' : 'Punch-In'}',
        ),
        trailing: Row(mainAxisSize: MainAxisSize.min, children: [
          Column(mainAxisAlignment: MainAxisAlignment.center, children: [
            StatusChip(status: record.status),
            if (record.needsGrading)
              const Text('Pending grade', style: TextStyle(fontSize: 10)),
            if (record.score != null) ...[
              const SizedBox(height: 4),
              Text('${record.score}/${record.scoreTotal ?? 5}',
                  style: Theme.of(context).textTheme.labelSmall),
            ],
          ]),
          if (onArchive != null)
            IconButton(
              tooltip: 'Archive from history',
              onPressed: onArchive,
              icon: const Icon(Icons.archive_outlined),
            ),
          if (onRestore != null)
            IconButton(
              tooltip: 'Restore to history',
              onPressed: onRestore,
              icon: const Icon(Icons.unarchive_outlined),
            ),
          if (onDelete != null)
            IconButton(
              tooltip: 'Delete history record',
              onPressed: onDelete,
              icon: const Icon(Icons.delete_outline),
            ),
        ]),
      ),
    );
  }
}

/// State of the punch-in button. It drives the colour of [PunchInButton].
enum PunchInButtonState { idle, accepted, rejected }

/// The circular PUNCH IN button.
///
/// The button is an [AnimatedContainer], so its colour, size and shadow animate
/// whenever [state] changes: it turns green when the attempt is accepted and red
/// when it is rejected, then returns to the app's primary colour when idle.
class PunchInButton extends StatelessWidget {
  const PunchInButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.state = PunchInButtonState.idle,
    this.loading = false,
    this.icon,
    this.size = 190,
  });

  final String label;
  final VoidCallback? onPressed;
  final PunchInButtonState state;
  final bool loading;
  final IconData? icon;
  final double size;

  @override
  Widget build(BuildContext context) {
    final color = switch (state) {
      PunchInButtonState.idle => AppConstants.primary,
      PunchInButtonState.accepted => AppConstants.success,
      PunchInButtonState.rejected => AppConstants.error,
    };
    final settled = state != PunchInButtonState.idle;
    final enabled = !loading && onPressed != null;
    final text = switch (state) {
      PunchInButtonState.idle => label,
      PunchInButtonState.accepted => 'ACCEPTED',
      PunchInButtonState.rejected => 'REJECTED',
    };
    return AnimatedContainer(
      duration: const Duration(milliseconds: 320),
      curve: Curves.easeOutCubic,
      width: settled ? size + 12 : size,
      height: settled ? size + 12 : size,
      decoration: BoxDecoration(
        color: enabled || settled ? color : color.withValues(alpha: .35),
        shape: BoxShape.circle,
        boxShadow: [
          BoxShadow(
            color: color.withValues(alpha: settled ? .38 : .18),
            blurRadius: settled ? 28 : 16,
            spreadRadius: settled ? 5 : 0,
          ),
        ],
      ),
      child: Material(
        color: Colors.transparent,
        shape: const CircleBorder(),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          customBorder: const CircleBorder(),
          onTap: enabled ? onPressed : null,
          child: Center(
            child: loading
                ? const SizedBox(
                    width: 22,
                    height: 22,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: Colors.white,
                    ),
                  )
                : Column(mainAxisSize: MainAxisSize.min, children: [
                    if (icon != null) ...[
                      Icon(icon, size: 48, color: Colors.white),
                      const SizedBox(height: 4),
                    ],
                    Text(
                      text,
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 1,
                      ),
                    ),
                  ]),
          ),
        ),
      ),
    );
  }
}
