import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../core/constants/app_constants.dart';
import '../../core/utils/app_localizations.dart';
import '../../providers/auth_provider.dart';
import '../../providers/classroom_provider.dart';
import '../../services/attendance_service.dart';
import '../../services/location_service.dart';
import '../../widgets/app_states.dart';

class ClassroomHome extends StatefulWidget {
  const ClassroomHome({super.key, required this.teacher});
  final bool teacher;
  @override
  State<ClassroomHome> createState() => _ClassroomHomeState();
}

class _ClassroomHomeState extends State<ClassroomHome> {
  bool _loaded = false;
  final Set<String> _checked = {};
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_loaded) {
      _loaded = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) context.read<ClassroomProvider>().load();
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final classes = context.watch<ClassroomProvider>();
    final user = context.watch<AuthProvider>().user;
    String t(String k) => T.of(context, k);
    if (classes.loading && classes.classes.isEmpty) {
      return Scaffold(
          appBar: AppBar(title: const Text('ClassTrack')),
          body: const LoadingState());
    }
    if (classes.error != null && classes.classes.isEmpty) {
      return Scaffold(
          appBar: AppBar(title: const Text('ClassTrack')),
          body: ErrorState(message: classes.error!, onRetry: classes.load));
    }
    final name = user?.name.split(' ').first ?? '';
    return Scaffold(
        body: SafeArea(
            child: RefreshIndicator(
                onRefresh: classes.load,
                child: CustomScrollView(slivers: [
                  SliverPadding(
                      padding: const EdgeInsets.fromLTRB(20, 18, 20, 26),
                      sliver: SliverList(
                          delegate: SliverChildListDelegate([
                        Row(children: [
                          Expanded(
                              child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                Text('${t('hello')} $name',
                                    style: Theme.of(context)
                                        .textTheme
                                        .headlineSmall
                                        ?.copyWith(
                                            fontWeight: FontWeight.w800,
                                            letterSpacing: -.6)),
                                const SizedBox(height: 5),
                                Text(t('overview'),
                                    style: Theme.of(context)
                                        .textTheme
                                        .bodyMedium
                                        ?.copyWith(
                                            color: Theme.of(context).hintColor))
                              ])),
                          Container(
                              width: 45,
                              height: 45,
                              decoration: BoxDecoration(
                                  color: Theme.of(context)
                                      .colorScheme
                                      .primaryContainer,
                                  borderRadius: BorderRadius.circular(16)),
                              child: Center(
                                  child: Text(name[0],
                                      style: const TextStyle(
                                          fontWeight: FontWeight.bold,
                                          color: AppConstants.primary,
                                          fontSize: 18))))
                        ]),
                        const SizedBox(height: 22),
                        _stats(context, teacher: widget.teacher),
                        const SizedBox(height: 26),
                        Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Text(
                                  widget.teacher
                                      ? t('classes')
                                      : t('myCourses'),
                                  style: Theme.of(context)
                                      .textTheme
                                      .titleLarge
                                      ?.copyWith(fontWeight: FontWeight.w800)),
                              TextButton(
                                  onPressed: () => ScaffoldMessenger.of(context)
                                      .showSnackBar(
                                          SnackBar(content: Text(t('seeAll')))),
                                  child: Text(t('seeAll')))
                            ]),
                        const SizedBox(height: 10),
                        if (classes.classes.isEmpty)
                          const EmptyState()
                        else
                          ...classes.classes.take(3).map((c) => Padding(
                              padding: const EdgeInsets.only(bottom: 12),
                              child: _courseCard(context, c.name, c.code,
                                  c.teacher, c.time, Color(c.color),
                                  isTeacher: widget.teacher,
                                  checked: _checked.contains(c.id),
                                  onCheck: () => _checkIn(c.id)))),
                        const SizedBox(height: 16),
                        Text(widget.teacher ? t('recent') : t('upcoming'),
                            style: Theme.of(context)
                                .textTheme
                                .titleLarge
                                ?.copyWith(fontWeight: FontWeight.w800)),
                        const SizedBox(height: 12),
                        const EmptyState(),
                      ]))),
                ]))));
  }

  Widget _stats(BuildContext context, {required bool teacher}) =>
      Row(children: [
        _StatCard(
            value: '0',
            label:
                teacher ? T.of(context, 'students') : T.of(context, 'present'),
            icon: Icons.people_alt_outlined,
            color: AppConstants.primary),
        const SizedBox(width: 10),
        _StatCard(
            value: '0',
            label:
                teacher ? T.of(context, 'classes') : T.of(context, 'upcoming'),
            icon: Icons.calendar_month_outlined,
            color: AppConstants.success),
        const SizedBox(width: 10),
        _StatCard(
            value: '0',
            label: T.of(context, 'activeQuiz'),
            icon: Icons.quiz_outlined,
            color: AppConstants.warning)
      ]);
  Widget _courseCard(BuildContext context, String name, String code,
          String instructor, String time, Color color,
          {required bool isTeacher,
          required bool checked,
          required VoidCallback onCheck}) =>
      Card(
          child: Padding(
              padding: const EdgeInsets.all(15),
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(children: [
                      Container(
                          width: 43,
                          height: 43,
                          decoration: BoxDecoration(
                              color: color.withValues(alpha: .10),
                              borderRadius: BorderRadius.circular(13)),
                          child: Icon(Icons.menu_book_outlined, color: color)),
                      const SizedBox(width: 12),
                      Expanded(
                          child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                            Text(name,
                                style: Theme.of(context)
                                    .textTheme
                                    .titleSmall
                                    ?.copyWith(fontWeight: FontWeight.w700)),
                            const SizedBox(height: 3),
                            Text('$code  ·  $instructor',
                                style: Theme.of(context)
                                    .textTheme
                                    .bodySmall
                                    ?.copyWith(
                                        color: Theme.of(context).hintColor))
                          ])),
                      const Icon(Icons.more_horiz)
                    ]),
                    const Padding(
                        padding: EdgeInsets.symmetric(vertical: 13),
                        child: Divider(height: 1)),
                    Row(children: [
                      Icon(Icons.schedule,
                          color: Theme.of(context).hintColor, size: 17),
                      const SizedBox(width: 6),
                      Expanded(
                          child: Text(time,
                              style: Theme.of(context).textTheme.bodySmall)),
                      if (!isTeacher)
                        SizedBox(
                            height: 36,
                            child: FilledButton.tonal(
                                onPressed: checked ? null : onCheck,
                                style: FilledButton.styleFrom(
                                    padding: const EdgeInsets.symmetric(
                                        horizontal: 12)),
                                child: Text(checked
                                    ? 'Checked in'
                                    : T.of(context, 'checkIn'))))
                      else
                        Text('See roster  ›',
                            style: Theme.of(context)
                                .textTheme
                                .labelMedium
                                ?.copyWith(
                                    color: AppConstants.primary,
                                    fontWeight: FontWeight.w700))
                    ])
                  ])));
  Future<void> _checkIn(String id) async {
    try {
      final locationService = context.read<LocationService>();
      final attendanceService = context.read<AttendanceService>();
      final location = await locationService.getCurrentPosition();
      await attendanceService.checkIn(id, location);
      if (!mounted) return;
      setState(() => _checked.add(id));
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(T.of(context, 'attendanceMarked')),
          backgroundColor: AppConstants.success));
    } catch (e) {
      if (!mounted) return;
      final text = e.toString();
      final msg = text.startsWith('Exception: ')
          ? text.substring(11)
          : 'We could not record your attendance. Please try again.';
      ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(msg), backgroundColor: AppConstants.error));
    }
  }
}

class _StatCard extends StatelessWidget {
  const _StatCard(
      {required this.value,
      required this.label,
      required this.icon,
      required this.color});
  final String value, label;
  final IconData icon;
  final Color color;
  @override
  Widget build(BuildContext context) => Expanded(
      child: Card(
          child: Padding(
              padding: const EdgeInsets.fromLTRB(10, 12, 8, 12),
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(icon, color: color, size: 19),
                    const SizedBox(height: 8),
                    Text(value,
                        style: Theme.of(context)
                            .textTheme
                            .titleLarge
                            ?.copyWith(fontWeight: FontWeight.w800)),
                    Text(label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context)
                            .textTheme
                            .labelSmall
                            ?.copyWith(color: Theme.of(context).hintColor))
                  ]))));
}
