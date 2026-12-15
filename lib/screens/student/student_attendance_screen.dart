import 'dart:async';

import 'package:cloud_functions/cloud_functions.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';

import '../../core/constants/app_constants.dart';
import '../../core/utils/attendance_rules.dart';
import '../../models/student_models.dart';
import '../../models/teacher_models.dart';
import '../../services/student_repository.dart';
import '../../providers/student_attendance_provider.dart';
import '../../core/utils/assignment_quiz_validator.dart';
import '../../core/utils/user_facing_error.dart';
import '../../widgets/app_states.dart';
import '../../widgets/class_track_widgets.dart';

class _AttendancePageData {
  const _AttendancePageData(this.session, this.questions, this.serverOffset);
  final AttendanceSession session;
  final List<QuizQuestion> questions;
  final Duration serverOffset;
}

class StudentAttendanceScreen extends StatefulWidget {
  const StudentAttendanceScreen({super.key, required this.sessionId});
  final String sessionId;

  @override
  State<StudentAttendanceScreen> createState() =>
      _StudentAttendanceScreenState();
}

class _StudentAttendanceScreenState extends State<StudentAttendanceScreen>
    with WidgetsBindingObserver {
  late Future<_AttendancePageData> _future;
  final _pageController = PageController();
  List<Object?> _answers = [];
  List<TextEditingController> _definitionAnswers = [];
  Timer? _timer;
  String? _clockSessionId;
  int _secondsRemaining = 0;
  int _page = 0;
  Position? _position;
  String? _locationError;
  StudentAttendanceOutcome? _outcome;
  bool _gettingLocation = true;
  bool _submitting = false;
  bool _autoSubmitted = false;
  bool _initialized = false;
  bool _quizStarted = false;
  bool _assignmentQuiz = false;
  List<QuizQuestion> _loadedQuestions = const [];

  /// How long the punch-in button shows its result colour before the result
  /// screen replaces it. Long enough to see the animation, short enough not to
  /// feel like a delay.
  static const _resultRevealDelay = Duration(milliseconds: 700);

  /// Colour state of the punch-in button while the attempt is in flight.
  PunchInButtonState _buttonState = PunchInButtonState.idle;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_initialized) return;
    _initialized = true;
    _future = _load();
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  Future<_AttendancePageData> _load() async {
    final repository = context.read<StudentRepository>();
    final attendanceProvider = context.read<StudentAttendanceProvider>();
    final loaded = await Future.wait([
      repository.getSession(widget.sessionId),
      repository.getServerTimeOffset(),
    ]);
    final session = loaded[0] as AttendanceSession;
    final serverOffset = loaded[1] as Duration;
    var questions = const <QuizQuestion>[];
    _assignmentQuiz = session.assignmentQuiz;
    if (session.mode == SessionMode.quiz) {
      final previous = await repository.getQuizSubmission(session.id);
      if (previous != null) {
        _outcome = previous;
        return _AttendancePageData(session, questions, serverOffset);
      }
      try {
        _position = await attendanceProvider.refreshLocation();
        if (_position == null) throw Exception('Location is unavailable.');
        _locationError = null;
      } catch (error) {
        _locationError = _friendlyLocationError(error);
        _outcome = StudentAttendanceOutcome(
          status: 'rejected',
          message: _locationError ?? 'Location is unavailable.',
        );
        return _AttendancePageData(session, questions, serverOffset);
      } finally {
        _gettingLocation = false;
      }
      final position = _position!;
      final distance = Geolocator.distanceBetween(
        position.latitude,
        position.longitude,
        session.latitude,
        session.longitude,
      );
      if (!isWithinAttendanceRadius(
        distanceMeters: distance,
        radiusMeters: session.radiusMeters.toDouble(),
        accuracyMeters: position.accuracy,
      )) {
        _outcome = const StudentAttendanceOutcome(
          status: 'rejected',
          message: 'You are outside the attendance area.',
        );
        return _AttendancePageData(session, questions, serverOffset);
      }
      questions = await repository.getQuizQuestions(session.quizId ?? '');
      _loadedQuestions = questions;
      final attempt = await repository.beginQuiz(
        sessionId: session.id,
        position: position,
      );
      if (attempt.status != 'opened') {
        _outcome = attempt;
        return _AttendancePageData(session, questions, serverOffset);
      }
      _quizStarted = true;
      _answers = List<Object?>.filled(questions.length, null);
      _definitionAnswers = List.generate(
        questions.length,
        (index) => TextEditingController(),
      );
    } else {
      await _refreshLocation();
    }
    return _AttendancePageData(session, questions, serverOffset);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed &&
        _locationError != null &&
        !_gettingLocation) {
      _reload();
    }
    if (_quizStarted &&
        _outcome == null &&
        (state == AppLifecycleState.paused ||
            state == AppLifecycleState.detached)) {
      _timer?.cancel();
      if (mounted) {
        setState(() {
          _quizStarted = false;
          _outcome = const StudentAttendanceOutcome(
            status: 'abandoned',
            message: 'The quiz ended because you left the app.',
          );
        });
      }
    }
  }

  Future<void> _refreshLocation() async {
    final attendanceProvider = context.read<StudentAttendanceProvider>();
    setState(() {
      _gettingLocation = true;
      _locationError = null;
    });
    try {
      final position = await attendanceProvider.refreshLocation();
      if (position == null) {
        throw Exception(attendanceProvider.locationError ??
            'Location permission is required.');
      }
      if (!mounted) return;
      setState(() => _position = position);
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _position = null;
        _locationError = _friendlyLocationError(error);
      });
    } finally {
      if (mounted) setState(() => _gettingLocation = false);
    }
  }

  String _friendlyLocationError(Object error) =>
      error.toString().replaceFirst('Exception: ', '');

  void _startClock(AttendanceSession session, Duration serverOffset) {
    if (_clockSessionId == session.id) return;
    _clockSessionId = session.id;
    final left = session.expiresAt
        .difference(DateTime.now().add(serverOffset))
        .inSeconds;
    _secondsRemaining = left.clamp(0, session.durationMinutes * 60).toInt();
    if (_secondsRemaining == 0 || session.closed) {
      WidgetsBinding.instance.addPostFrameCallback(
        (_) => _expire(session),
      );
      return;
    }
    _timer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted || _outcome != null) return;
      final remaining = session.expiresAt
          .difference(DateTime.now().add(serverOffset))
          .inSeconds;
      setState(() => _secondsRemaining =
          remaining.clamp(0, session.durationMinutes * 60).toInt());
      if (_secondsRemaining == 0) _expire(session);
    });
  }

  Future<void> _expire(AttendanceSession session) async {
    if (!mounted || _outcome != null || _autoSubmitted || _submitting) return;
    _autoSubmitted = true;
    _timer?.cancel();
    if (session.mode == SessionMode.quiz && _position != null) {
      await _submitQuiz(autoSubmit: true);
    } else {
      setState(() {
        _outcome = const StudentAttendanceOutcome(
          status: 'rejected',
          message: 'Session expired.',
        );
      });
    }
  }

  Future<void> _punchIn() async {
    final position = _position;
    if (position == null) {
      _showMessage('Get your location before punching in.');
      return;
    }
    setState(() => _submitting = true);
    StudentAttendanceOutcome outcome;
    try {
      outcome = await context
          .read<StudentAttendanceProvider>()
          .submitPunchIn(widget.sessionId);
    } on AttendanceSubmissionException catch (error) {
      outcome = StudentAttendanceOutcome(
        status: 'rejected',
        message: attendanceRejectionMessage(
            code: error.code, serverMessage: error.message),
      );
    } on FirebaseFunctionsException catch (error) {
      outcome = StudentAttendanceOutcome(
        status: 'rejected',
        message: _functionErrorMessage(error),
      );
    } catch (_) {
      outcome = const StudentAttendanceOutcome(
        status: 'rejected',
        message:
            'Could not record attendance. Check your connection and try again.',
      );
    }
    if (!mounted) return;
    // Turn the button green or red first, then open the result screen so the
    // student actually sees the colour change.
    setState(() => _buttonState = outcome.isPresent
        ? PunchInButtonState.accepted
        : PunchInButtonState.rejected);
    await Future<void>.delayed(_resultRevealDelay);
    if (!mounted) return;
    setState(() {
      _submitting = false;
      _outcome = outcome;
    });
  }

  Future<void> _submitQuiz({bool autoSubmit = false}) async {
    if (_submitting || _outcome != null) return;
    if (!autoSubmit && _answers.any((answer) => answer == null)) return;
    if (_assignmentQuiz &&
        !areAllAssignmentQuizAnswersSelected(_loadedQuestions, _answers)) {
      _showMessage('Answer all five questions before submitting.');
      return;
    }
    if (autoSubmit && _answers.any((answer) => answer == null)) {
      _timer?.cancel();
      setState(() {
        _quizStarted = false;
        _outcome = const StudentAttendanceOutcome(
          status: 'rejected',
          message: 'Time expired before all five answers were completed.',
        );
      });
      return;
    }
    if (!autoSubmit) {
      final confirmed = await ConfirmDialog.show(
        context,
        title: 'Submit quiz?',
        message: 'You cannot change your answers after submitting.',
        cancelLabel: 'Review answers',
        confirmLabel: 'Submit',
      );
      if (confirmed != true || !mounted) return;
    }
    final position = _position;
    if (position == null) {
      setState(() {
        _outcome = const StudentAttendanceOutcome(
          status: 'rejected',
          message: 'Location is unavailable. The session has expired.',
        );
      });
      return;
    }
    setState(() => _submitting = true);
    _timer?.cancel();
    try {
      final outcome = await context
          .read<StudentAttendanceProvider>()
          .submitQuiz(widget.sessionId, _answers);
      if (mounted) {
        setState(() {
          _quizStarted = false;
          _outcome = outcome;
        });
      }
    } on AttendanceSubmissionException catch (error) {
      if (mounted) {
        setState(() => _outcome = StudentAttendanceOutcome(
              status: 'rejected',
              message: attendanceRejectionMessage(
                  code: error.code, serverMessage: error.message),
            ));
      }
    } on Exception catch (error) {
      if (mounted) {
        final message = error.toString().replaceFirst('Exception: ', '');
        setState(() => _outcome = StudentAttendanceOutcome(
              status: 'rejected',
              message: message.isEmpty
                  ? 'Could not submit your quiz. Check your connection and try again.'
                  : message,
            ));
      }
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  String _functionErrorMessage(FirebaseFunctionsException error) =>
      switch (error.code) {
        'already-exists' => 'Already recorded.',
        'deadline-exceeded' || 'failed-precondition' => 'Session expired.',
        'not-found' => 'This session could not be found.',
        'permission-denied' => error.message ?? 'Attendance was rejected.',
        'unauthenticated' => 'Sign in again to submit your attendance.',
        _ => error.message ?? 'Could not submit attendance. Please try again.',
      };

  Future<void> _openLocationSettings() async {
    final enabled = await Geolocator.isLocationServiceEnabled();
    final opened = enabled
        ? await Geolocator.openAppSettings()
        : await Geolocator.openLocationSettings();
    if (!opened && mounted) {
      _showMessage('Open your device settings to allow location access.');
    }
  }

  void _showMessage(String message) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  void _selectQuestion(int index) {
    setState(() => _page = index);
    _pageController.animateToPage(
      index,
      duration: const Duration(milliseconds: 220),
      curve: Curves.easeOut,
    );
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _timer?.cancel();
    _pageController.dispose();
    for (final controller in _definitionAnswers) {
      controller.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<_AttendancePageData>(
        future: _future,
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.waiting) {
            return Scaffold(
              appBar: AppBar(),
              body: const LoadingState(label: 'Opening session…'),
            );
          }
          if (snapshot.hasError || !snapshot.hasData) {
            return Scaffold(
              appBar: AppBar(),
              body: ErrorState(
                message: _openErrorMessage(snapshot.error),
                onRetry: _reload,
              ),
            );
          }
          final data = snapshot.data!;
          _startClock(data.session, data.serverOffset);
          if (_outcome != null) return _resultScreen(data);
          return data.session.mode == SessionMode.quiz
              ? _quizScreen(data)
              : _punchInScreen(data);
        },
      );

  String _openErrorMessage(Object? error) {
    if (error is FirebaseException) {
      return switch (error.code) {
        'permission-denied' =>
          'You are not allowed to open this session. Check that you joined the class.',
        'not-found' => 'This session or its quiz could not be found.',
        'unavailable' =>
          'Connection unavailable. Check your internet and try again.',
        'deadline-exceeded' ||
        'failed-precondition' =>
          'This session has ended or its quiz is not available.',
        _ => 'Could not open the session. Please try again.',
      };
    }
    if (error is FirebaseFunctionsException) {
      return switch (error.code) {
        'permission-denied' =>
          'You are not allowed to open this session. Check that you joined the class.',
        'not-found' => 'This session or its quiz could not be found.',
        'unavailable' ||
        'deadline-exceeded' =>
          'This session has ended or your connection is unavailable.',
        _ => 'Could not open the session. Please try again.',
      };
    }
    final message = error?.toString().replaceFirst('Exception: ', '').trim();
    if (message == null || message.isEmpty) {
      return 'Could not open the session. Please try again.';
    }
    if (message.toLowerCase().contains('permission-denied')) {
      return 'You are not allowed to open this session. Check that you joined the class.';
    }
    if (message.toLowerCase().contains('not-found')) {
      return 'This session or its quiz could not be found.';
    }
    if (message.toLowerCase().contains('format') ||
        message.toLowerCase().contains('invalid quiz')) {
      return 'This quiz contains invalid questions. Ask the teacher to review it.';
    }
    return message;
  }

  void _reload() {
    setState(() {
      _outcome = null;
      _quizStarted = false;
      _buttonState = PunchInButtonState.idle;
      _future = _load();
    });
  }

  /// Distance from the student to the teacher's session point, or null while
  /// there is no position yet.
  double? _distanceTo(AttendanceSession session) {
    final position = _position;
    if (position == null) return null;
    return Geolocator.distanceBetween(
      position.latitude,
      position.longitude,
      session.latitude,
      session.longitude,
    );
  }

  Widget _punchInScreen(_AttendancePageData data) => Scaffold(
        appBar: AppBar(title: const Text('Punch-In Attendance')),
        body: SafeArea(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(18, 6, 18, 24),
            children: [
              _SessionInfoCard(session: data.session),
              const SizedBox(height: 12),
              _SessionCountdown(seconds: _secondsRemaining),
              const SizedBox(height: 14),
              LocationStatusCard(
                position: _position,
                loading: _gettingLocation,
                error: _locationError,
                distanceMeters: _distanceTo(data.session),
                radiusMeters: data.session.radiusMeters,
                onRefresh: _refreshLocation,
                onSettings: _openLocationSettings,
              ),
              const SizedBox(height: 25),
              Center(
                child: PunchInButton(
                  label: 'PUNCH IN',
                  icon: Icons.fingerprint,
                  state: _buttonState,
                  onPressed:
                      _position == null || _secondsRemaining == 0 || _submitting
                          ? null
                          : _punchIn,
                  loading:
                      _submitting && _buttonState == PunchInButtonState.idle,
                ),
              ),
              const SizedBox(height: 12),
              Text(
                _secondsRemaining == 0
                    ? 'This session has expired.'
                    : 'Your location is checked when you punch in.',
                textAlign: TextAlign.center,
                style: Theme.of(context)
                    .textTheme
                    .bodySmall
                    ?.copyWith(color: Theme.of(context).hintColor),
              ),
            ],
          ),
        ),
      );

  Widget _quizScreen(_AttendancePageData data) {
    final total = data.questions.length;
    final answered = _answers.where((answer) => answer != null).length;
    final color =
        _secondsRemaining <= 30 ? AppConstants.error : AppConstants.primary;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Quiz Attendance'),
        actions: [
          Padding(
            padding: const EdgeInsetsDirectional.only(end: 16),
            child: Center(
              child: Text(
                _clockText(_secondsRemaining),
                style: TextStyle(
                  fontWeight: FontWeight.w800,
                  color: color,
                ),
              ),
            ),
          ),
        ],
      ),
      body: SafeArea(
        child: Column(children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(18, 4, 18, 12),
            child: Column(children: [
              _SessionInfoCard(session: data.session, compact: true),
              const SizedBox(height: 13),
              Row(children: [
                Expanded(
                  child: Text('Question ${_page + 1} of $total',
                      style: const TextStyle(fontWeight: FontWeight.w700)),
                ),
                Text('$answered/$total answered',
                    style: Theme.of(context)
                        .textTheme
                        .bodySmall
                        ?.copyWith(color: Theme.of(context).hintColor)),
              ]),
              const SizedBox(height: 8),
              LinearProgressIndicator(value: answered / total),
            ]),
          ),
          Expanded(
            child: PageView.builder(
              controller: _pageController,
              physics: const NeverScrollableScrollPhysics(),
              itemCount: data.questions.length,
              onPageChanged: (index) => setState(() => _page = index),
              itemBuilder: (context, index) => _QuestionPage(
                number: index + 1,
                question: data.questions[index],
                answer: _answers[index],
                definitionController: _definitionAnswers[index],
                onAnswer: (value) => setState(() => _answers[index] = value),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(18, 4, 18, 14),
            child: Column(children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: List.generate(total, (index) {
                  final selected = index == _page;
                  final done = _answers[index] != null;
                  return InkWell(
                    onTap: () => _selectQuestion(index),
                    customBorder: const CircleBorder(),
                    child: Padding(
                      padding: const EdgeInsets.all(7),
                      child: AnimatedContainer(
                        duration: const Duration(milliseconds: 160),
                        width: selected ? 13 : 11,
                        height: selected ? 13 : 11,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: done
                              ? AppConstants.success
                              : selected
                                  ? AppConstants.primary
                                  : Theme.of(context)
                                      .colorScheme
                                      .surfaceContainerHighest,
                          border: selected
                              ? Border.all(
                                  color: AppConstants.primary
                                      .withValues(alpha: .35),
                                  width: 3,
                                )
                              : null,
                        ),
                      ),
                    ),
                  );
                }),
              ),
              const SizedBox(height: 8),
              Row(children: [
                OutlinedButton.icon(
                  onPressed:
                      _page == 0 ? null : () => _selectQuestion(_page - 1),
                  icon: const Icon(Icons.arrow_back),
                  label: const Text('Previous'),
                ),
                const Spacer(),
                if (_page < total - 1)
                  FilledButton.icon(
                    onPressed: () => _selectQuestion(_page + 1),
                    iconAlignment: IconAlignment.end,
                    icon: const Icon(Icons.arrow_forward),
                    label: const Text('Next'),
                  )
                else
                  FilledButton.icon(
                    onPressed: answered == total && !_submitting
                        ? () => _submitQuiz()
                        : null,
                    icon: _submitting
                        ? const SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: Colors.white,
                            ),
                          )
                        : const Icon(Icons.send),
                    label: const Text('Submit'),
                  ),
              ]),
            ]),
          ),
        ]),
      ),
    );
  }

  Widget _resultScreen(_AttendancePageData data) {
    final result = _outcome!;
    final present = result.isPresent;
    final alreadyRecorded = result.status == 'already-recorded';
    final color = present ? AppConstants.success : AppConstants.error;
    final isQuiz = data.session.mode == SessionMode.quiz;
    final message = result.message ??
        (present ? attendanceAcceptedMessage : 'Attendance was rejected.');
    return Scaffold(
      appBar: AppBar(title: const Text('Attendance Result')),
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              AnimatedContainer(
                duration: const Duration(milliseconds: 350),
                width: 112,
                height: 112,
                decoration: BoxDecoration(
                  color: color.withValues(alpha: .1),
                  shape: BoxShape.circle,
                ),
                child: Icon(
                  present ? Icons.check_rounded : Icons.close_rounded,
                  size: 70,
                  color: color,
                ),
              ),
              const SizedBox(height: 22),
              Text(
                present
                    ? 'Attendance recorded'
                    : alreadyRecorded
                        ? (isQuiz
                            ? 'Quiz already completed'
                            : 'Attendance already recorded')
                        : isQuiz && result.status == 'abandoned'
                            ? 'Quiz ended'
                            : isQuiz
                                ? 'Quiz not opened'
                                : 'Attendance not recorded',
                textAlign: TextAlign.center,
                style: Theme.of(context)
                    .textTheme
                    .headlineSmall
                    ?.copyWith(fontWeight: FontWeight.w800, color: color),
              ),
              const SizedBox(height: 9),
              Text(message, textAlign: TextAlign.center),
              if (!present && _locationError != null) ...[
                const SizedBox(height: 14),
                SizedBox(
                  width: double.infinity,
                  child: OutlinedButton.icon(
                    onPressed: _openLocationSettings,
                    icon: const Icon(Icons.location_on_outlined),
                    label: const Text('Open location settings'),
                  ),
                ),
                SizedBox(
                  width: double.infinity,
                  child: TextButton.icon(
                    onPressed: _reload,
                    icon: const Icon(Icons.refresh),
                    label: const Text('Try again'),
                  ),
                ),
              ],
              if (result.distanceMeters != null) ...[
                const SizedBox(height: 18),
                _ResultDetail(
                  icon: Icons.near_me_outlined,
                  label: 'Distance',
                  value: '${result.distanceMeters!.round()} m',
                ),
              ],
              if (isQuiz && result.score != null) ...[
                const SizedBox(height: 9),
                _ResultDetail(
                  icon: Icons.quiz_outlined,
                  label: 'Quiz score',
                  value:
                      '${result.score}/${result.scoreTotal ?? data.questions.length}',
                ),
              ],
              if (isQuiz && result.needsGrading) ...[
                const SizedBox(height: 9),
                const _ResultDetail(
                  icon: Icons.rate_review_outlined,
                  label: 'Written answers',
                  value: 'Waiting for teacher review',
                ),
              ],
              const SizedBox(height: 26),
              SizedBox(
                width: double.infinity,
                child: FilledButton(
                  onPressed: () => context.go('/student'),
                  child: const Text('Back to Home'),
                ),
              ),
            ]),
          ),
        ),
      ),
    );
  }

  String _clockText(int seconds) =>
      '${(seconds ~/ 60).toString().padLeft(2, '0')}:'
      '${(seconds % 60).toString().padLeft(2, '0')}';
}

class _SessionInfoCard extends StatelessWidget {
  const _SessionInfoCard({required this.session, this.compact = false});
  final AttendanceSession session;
  final bool compact;

  @override
  Widget build(BuildContext context) => Card(
        child: Padding(
          padding: EdgeInsets.all(compact ? 12 : 16),
          child: Row(children: [
            const CircleAvatar(
              backgroundColor: Color(0x141E4FD8),
              child: Icon(Icons.school_outlined, color: AppConstants.primary),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(session.className,
                        style: const TextStyle(fontWeight: FontWeight.w800)),
                    const SizedBox(height: 3),
                    Text(
                        '${session.semester} · ${session.radiusMeters} m radius',
                        style: Theme.of(context)
                            .textTheme
                            .bodySmall
                            ?.copyWith(color: Theme.of(context).hintColor)),
                  ]),
            ),
            ModeBadge(mode: session.mode),
          ]),
        ),
      );
}

class _SessionCountdown extends StatelessWidget {
  const _SessionCountdown({required this.seconds});
  final int seconds;

  @override
  Widget build(BuildContext context) {
    final color = seconds <= 30 ? AppConstants.error : AppConstants.primary;
    final time = '${(seconds ~/ 60).toString().padLeft(2, '0')}:'
        '${(seconds % 60).toString().padLeft(2, '0')}';
    return Card(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 13),
        child: Row(children: [
          Icon(Icons.timer_outlined, color: color),
          const SizedBox(width: 10),
          const Expanded(child: Text('Session ends in')),
          Text(time,
              style: TextStyle(
                color: color,
                fontSize: 20,
                fontWeight: FontWeight.w800,
              )),
        ]),
      ),
    );
  }
}

class _QuestionPage extends StatelessWidget {
  const _QuestionPage({
    required this.number,
    required this.question,
    required this.answer,
    required this.definitionController,
    required this.onAnswer,
  });
  final int number;
  final QuizQuestion question;
  final Object? answer;
  final TextEditingController definitionController;
  final ValueChanged<Object?> onAnswer;

  @override
  Widget build(BuildContext context) {
    final Widget answerInput = switch (question.type) {
      QuizQuestionType.multipleChoice => RadioGroup<int>(
          groupValue: answer as int?,
          onChanged: (value) {
            if (value != null) onAnswer(value);
          },
          child: Column(children: [
            for (var index = 0; index < question.options.length; index++)
              OptionTile(
                index: index,
                text: question.options[index],
                selected: answer == index,
                onTap: () => onAnswer(index),
              ),
          ]),
        ),
      QuizQuestionType.trueFalse => RadioGroup<bool>(
          groupValue: answer as bool?,
          onChanged: (value) {
            if (value != null) onAnswer(value);
          },
          child: const Column(children: [
            ListTile(title: Text('True'), leading: Radio<bool>(value: true)),
            ListTile(title: Text('False'), leading: Radio<bool>(value: false)),
          ]),
        ),
      QuizQuestionType.definition => TextFormField(
          controller: definitionController,
          minLines: 4,
          maxLines: 8,
          textCapitalization: TextCapitalization.sentences,
          decoration: const InputDecoration(
            labelText: 'Your answer',
            alignLabelWithHint: true,
            border: OutlineInputBorder(),
          ),
          onChanged: (value) => onAnswer(value.trim().isEmpty ? null : value),
        ),
    };
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(18, 8, 18, 20),
      child: QuestionCard(
        number: number,
        question: question.question,
        child: answerInput,
      ),
    );
  }
}

class _ResultDetail extends StatelessWidget {
  const _ResultDetail(
      {required this.icon, required this.label, required this.value});
  final IconData icon;
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) => Container(
        width: double.infinity,
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: Theme.of(context)
              .colorScheme
              .surfaceContainerHighest
              .withValues(alpha: .45),
          borderRadius: BorderRadius.circular(14),
        ),
        child: Row(children: [
          Icon(icon, color: AppConstants.primary),
          const SizedBox(width: 10),
          Expanded(child: Text(label)),
          Text(value, style: const TextStyle(fontWeight: FontWeight.w800)),
        ]),
      );
}
