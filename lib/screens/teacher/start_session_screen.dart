import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:geolocator/geolocator.dart';
import 'package:provider/provider.dart';
import '../../core/constants/app_constants.dart';
import '../../models/teacher_models.dart';
import '../../services/location_service.dart';
import '../../services/teacher_repository.dart';
import '../../widgets/app_states.dart';

class StartSessionScreen extends StatefulWidget {
  const StartSessionScreen({super.key, required this.classId});
  final String classId;
  @override
  State<StartSessionScreen> createState() => _StartSessionScreenState();
}

class _StartSessionScreenState extends State<StartSessionScreen>
    with WidgetsBindingObserver {
  SessionMode _mode = SessionMode.punchIn;
  bool _assignmentQuiz = true;
  double _radius = 50;
  int _punchDurationMinutes = 2;
  int _quizDurationMinutes = 2;
  Position? _position;
  bool _locating = false, _starting = false;
  String? _locationError, _quizId;
  late Future<TeacherClass> _classFuture;
  int get _selectedDurationMinutes =>
      _mode == SessionMode.quiz ? _quizDurationMinutes : _punchDurationMinutes;

  void _setDuration(int value) {
    setState(() {
      if (_mode == SessionMode.quiz) {
        _quizDurationMinutes = value;
      } else {
        _punchDurationMinutes = value;
      }
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _classFuture = context.read<TeacherRepository>().getClass(widget.classId);
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) => _refreshLocation());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed &&
        _locationError != null &&
        !_locating) {
      _refreshLocation();
    }
  }

  Future<void> _openLocationSettings() async {
    final enabled = await Geolocator.isLocationServiceEnabled();
    final opened = enabled
        ? await Geolocator.openAppSettings()
        : await Geolocator.openLocationSettings();
    if (!opened && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
        content:
            Text('Open your device location settings and enable location.'),
      ));
    }
  }

  Future<void> _refreshLocation() async {
    setState(() {
      _locating = true;
      _locationError = null;
    });
    try {
      final position =
          await context.read<LocationService>().getCurrentPosition();
      if (!mounted) return;
      setState(() => _position = position);
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _position = null;
        _locationError = error.toString().replaceFirst('Exception: ', '');
      });
    } finally {
      if (mounted) setState(() => _locating = false);
    }
  }

  Future<void> _editQuiz() async {
    final quizId = await context.push<String>(
        '/teacher/class/${widget.classId}/quiz-builder?assignment=$_assignmentQuiz');
    if (mounted && quizId != null) setState(() => _quizId = quizId);
  }

  Future<void> _start(TeacherClass classroom) async {
    final position = _position;
    if (position == null) return;
    if (_mode == SessionMode.quiz && _quizId == null) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content: Text('Add and save quiz questions before starting.')));
      return;
    }
    setState(() => _starting = true);
    try {
      final session = await context.read<TeacherRepository>().startSession(
          classroom: classroom,
          mode: _mode,
          radiusMeters: _radius.round(),
          durationMinutes: _selectedDurationMinutes,
          latitude: position.latitude,
          longitude: position.longitude,
          quizId: _quizId,
          assignmentQuiz: _assignmentQuiz);
      if (mounted) context.push('/teacher/session/${session.id}');
    } catch (error) {
      if (mounted) {
        final message = error.toString().replaceFirst('Exception: ', '');
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content: Text(message), backgroundColor: AppConstants.error));
      }
    } finally {
      if (mounted) setState(() => _starting = false);
    }
  }

  void _reloadClass() {
    setState(() {
      _classFuture = context.read<TeacherRepository>().getClass(widget.classId);
    });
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
                    message: (snapshot.error ?? 'Could not load this class.')
                        .toString()
                        .replaceFirst('Exception: ', ''),
                    onRetry: _reloadClass));
          }
          final classroom = snapshot.data!;
          return Scaffold(
            appBar: AppBar(title: const Text('Start Session')),
            body: SafeArea(
                child: ListView(
                    padding: const EdgeInsets.fromLTRB(18, 6, 18, 20),
                    children: [
                  Text(classroom.name,
                      style: Theme.of(context)
                          .textTheme
                          .titleLarge
                          ?.copyWith(fontWeight: FontWeight.w800)),
                  const SizedBox(height: 4),
                  Text('${classroom.semester} · Choose a session mode',
                      style: Theme.of(context)
                          .textTheme
                          .bodyMedium
                          ?.copyWith(color: Theme.of(context).hintColor)),
                  const SizedBox(height: 20),
                  Row(children: [
                    Expanded(
                        child: _ModeCard(
                            mode: SessionMode.punchIn,
                            selected: _mode == SessionMode.punchIn,
                            onTap: () =>
                                setState(() => _mode = SessionMode.punchIn))),
                    const SizedBox(width: 12),
                    Expanded(
                        child: _ModeCard(
                            mode: SessionMode.quiz,
                            selected: _mode == SessionMode.quiz,
                            onTap: () =>
                                setState(() => _mode = SessionMode.quiz)))
                  ]),
                  const SizedBox(height: 22),
                  _durationCard(),
                  const SizedBox(height: 14),
                  Card(
                      child: Padding(
                          padding: const EdgeInsets.all(16),
                          child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(children: [
                                  const Icon(Icons.radar,
                                      color: AppConstants.primary),
                                  const SizedBox(width: 10),
                                  const Expanded(
                                      child: Text('Attendance radius',
                                          style: TextStyle(
                                              fontWeight: FontWeight.w700))),
                                  Text('${_radius.round()} m',
                                      style: const TextStyle(
                                          fontWeight: FontWeight.w800,
                                          color: AppConstants.primary))
                                ]),
                                Slider(
                                    value: _radius,
                                    min: 10,
                                    max: 200,
                                    divisions: 19,
                                    label: '${_radius.round()} m',
                                    onChanged: (value) =>
                                        setState(() => _radius = value)),
                                const Row(
                                    mainAxisAlignment:
                                        MainAxisAlignment.spaceBetween,
                                    children: [Text('10 m'), Text('200 m')]),
                              ]))),
                  const SizedBox(height: 14),
                  _locationCard(),
                  if (_mode == SessionMode.quiz) ...[
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title:
                          const Text('Assignment format: five MCQ questions'),
                      subtitle:
                          const Text('Turn off to keep using a flexible quiz.'),
                      value: _assignmentQuiz,
                      onChanged: (value) => setState(() {
                        _assignmentQuiz = value;
                        _quizId = null;
                      }),
                    ),
                    const SizedBox(height: 12),
                    OutlinedButton.icon(
                        onPressed: _editQuiz,
                        icon: const Icon(Icons.edit_note),
                        label: Text(_quizId == null
                            ? 'Add quiz questions'
                            : 'Edit quiz questions · Saved')),
                  ],
                  const SizedBox(height: 14),
                  Container(
                      padding: const EdgeInsets.all(13),
                      decoration: BoxDecoration(
                          color: AppConstants.warning.withValues(alpha: .1),
                          borderRadius: BorderRadius.circular(14)),
                      child: Row(children: [
                        const Icon(Icons.timer_outlined,
                            color: AppConstants.warning),
                        const SizedBox(width: 10),
                        Expanded(
                            child: Text(
                                'Session is valid for $_selectedDurationMinutes minutes',
                                style: const TextStyle(
                                    fontWeight: FontWeight.w600)))
                      ])),
                ])),
            bottomNavigationBar: SafeArea(
                minimum: const EdgeInsets.fromLTRB(18, 8, 18, 12),
                child: ElevatedButton(
                    onPressed: _position == null || _starting
                        ? null
                        : () => _start(classroom),
                    child: _starting
                        ? const SizedBox(
                            width: 22,
                            height: 22,
                            child: CircularProgressIndicator(
                                strokeWidth: 2, color: Colors.white))
                        : const Text('START'))),
          );
        },
      );

  Widget _locationCard() => Card(
      child: Padding(
          padding: const EdgeInsets.all(16),
          child:
              Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              const Icon(Icons.location_on_outlined,
                  color: AppConstants.primary),
              const SizedBox(width: 8),
              const Expanded(
                  child: Text('Session location',
                      style: TextStyle(fontWeight: FontWeight.w700))),
              TextButton.icon(
                  onPressed: _locating ? null : _refreshLocation,
                  icon: const Icon(Icons.refresh, size: 18),
                  label: const Text('Refresh'))
            ]),
            const SizedBox(height: 4),
            if (_locating) const LinearProgressIndicator(),
            if (!_locating && _position != null) ...[
              Text('Location permission granted',
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: AppConstants.success,
                      fontWeight: FontWeight.w600)),
              const SizedBox(height: 6),
              SelectableText(
                  'Lat ${_position!.latitude.toStringAsFixed(6)}\nLng ${_position!.longitude.toStringAsFixed(6)}'),
            ],
            if (!_locating && _position == null)
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                      _locationError ??
                          'Location permission is needed to start.',
                      style: Theme.of(context)
                          .textTheme
                          .bodySmall
                          ?.copyWith(color: AppConstants.error)),
                  TextButton.icon(
                    onPressed: _openLocationSettings,
                    icon: const Icon(Icons.settings_outlined),
                    label: const Text('Open location settings'),
                  ),
                ],
              ),
          ])));

  Widget _durationCard() => Card(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child:
              Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              const Icon(Icons.timer_outlined, color: AppConstants.primary),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  _mode == SessionMode.quiz
                      ? 'Quiz duration'
                      : 'Punch-In duration',
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
              ),
              Text('$_selectedDurationMinutes min',
                  style: const TextStyle(
                      fontWeight: FontWeight.w800,
                      color: AppConstants.primary)),
            ]),
            Slider(
              value: _selectedDurationMinutes.toDouble(),
              min: 1,
              max: 30,
              divisions: 29,
              label: '$_selectedDurationMinutes min',
              onChanged: (value) => _setDuration(value.round()),
            ),
            const Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [Text('1 min'), Text('30 min')],
            ),
          ]),
        ),
      );
}

class _ModeCard extends StatelessWidget {
  const _ModeCard(
      {required this.mode, required this.selected, required this.onTap});
  final SessionMode mode;
  final bool selected;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) {
    final quiz = mode == SessionMode.quiz;
    final color = quiz ? AppConstants.warning : AppConstants.primary;
    return Card(
        color: selected ? color.withValues(alpha: .09) : null,
        child: InkWell(
            onTap: onTap,
            borderRadius: BorderRadius.circular(20),
            child: Padding(
                padding:
                    const EdgeInsets.symmetric(vertical: 20, horizontal: 14),
                child: Column(children: [
                  Container(
                      width: 52,
                      height: 52,
                      decoration: BoxDecoration(
                          color: color.withValues(alpha: .12),
                          borderRadius: BorderRadius.circular(17)),
                      child: Icon(
                          quiz ? Icons.quiz_outlined : Icons.location_searching,
                          color: color,
                          size: 27)),
                  const SizedBox(height: 10),
                  Text(quiz ? 'Quiz' : 'Punch-In',
                      style: Theme.of(context)
                          .textTheme
                          .titleMedium
                          ?.copyWith(fontWeight: FontWeight.w800)),
                  const SizedBox(height: 3),
                  Text(quiz ? 'Attendance + questions' : 'Location check-in',
                      textAlign: TextAlign.center,
                      style: Theme.of(context)
                          .textTheme
                          .labelSmall
                          ?.copyWith(color: Theme.of(context).hintColor)),
                  if (selected) ...[
                    const SizedBox(height: 8),
                    Icon(Icons.check_circle, size: 18, color: color)
                  ],
                ]))));
  }
}
