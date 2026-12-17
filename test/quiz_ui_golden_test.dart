import 'dart:io';

import 'package:classtrack/core/theme/app_theme.dart';
import 'package:classtrack/models/teacher_models.dart';
import 'package:classtrack/widgets/join_qr.dart';
import 'package:classtrack/widgets/quiz_question_view.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';

/// Renders the real quiz widgets at phone size with real fonts, so the
/// screenshots in `goldens/` show what a student sees rather than a mock-up.
const _fontDir = '/home/sandbox/flutter/bin/cache/artifacts/material_fonts';

Future<void> _load(String family, List<String> files) async {
  final loader = FontLoader(family);
  for (final file in files) {
    final bytes = File('$_fontDir/$file').readAsBytesSync();
    loader.addFont(Future.value(ByteData.view(bytes.buffer)));
  }
  await loader.load();
}

Widget _phoneFrame({required Widget child, int current = 2}) => MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: AppTheme.light,
      home: Scaffold(
        appBar: AppBar(
          title: const Text('Quiz',
              style: TextStyle(
                  fontFamily: 'Poppins',
                  fontSize: 20,
                  fontWeight: FontWeight.w700)),
          actions: [
            Padding(
              padding: const EdgeInsetsDirectional.only(end: 14),
              child: Center(
                child: QuizCountdownPill(
                  seconds: 84,
                  urgent: false,
                ),
              ),
            ),
          ],
        ),
        body: SafeArea(
          child: Column(children: [
            QuizProgressBar(
              total: 7,
              current: current,
              answered: 3,
              answers: const [0, 1, null, 2, null, null, null],
              onSelect: (_) {},
            ),
            Expanded(child: child),
            QuizFooterBar(
              last: false,
              submitting: false,
              answered: 3,
              total: 7,
              onPrevious: () {},
              onNext: () {},
              onSubmit: null,
            ),
          ]),
        ),
      ),
    );

void main() {
  setUpAll(() async {
    // Poppins ships in assets/google_fonts, so no download is attempted.
    GoogleFonts.config.allowRuntimeFetching = false;
    // Register the bundled Poppins weights up front so every style resolves.
    final poppins = FontLoader('Poppins');
    for (final file in const [
      'assets/google_fonts/Poppins-Regular.ttf',
      'assets/google_fonts/Poppins-Medium.ttf',
      'assets/google_fonts/Poppins-SemiBold.ttf',
      'assets/google_fonts/Poppins-Bold.ttf',
    ]) {
      final bytes = File(file).readAsBytesSync();
      poppins.addFont(Future.value(ByteData.view(bytes.buffer)));
    }
    await poppins.load();
    await _load('Roboto', const [
      'Roboto-Regular.ttf',
      'Roboto-Medium.ttf',
      'Roboto-Bold.ttf',
      'Roboto-Black.ttf',
    ]);
    await _load('MaterialIcons', const ['MaterialIcons-Regular.otf']);
  });

  testWidgets('multiple choice question on a phone', (tester) async {
    tester.view.physicalSize = const Size(390 * 2, 844 * 2);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(_phoneFrame(
      child: QuizQuestionView(
        number: 3,
        total: 7,
        question: const QuizQuestion(
          question: 'Which OSI layer decides how a packet is routed between '
              'two different networks?',
          options: ['Data link', 'Network', 'Transport', 'Session'],
          correctIndex: 1,
        ),
        answer: 1,
        definitionController: TextEditingController(),
        onAnswer: (_) {},
      ),
    ));
    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('goldens/quiz_multiple_choice_phone.png'),
    );
  });

  testWidgets('written answer question on a phone', (tester) async {
    tester.view.physicalSize = const Size(390 * 2, 844 * 2);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(_phoneFrame(
      current: 6,
      child: QuizQuestionView(
        number: 7,
        total: 7,
        question: const QuizQuestion(
          question: 'Explain how a student is marked present when the quiz '
              'contains both multiple choice and written answers.',
          type: QuizQuestionType.definition,
          correctAnswer: 'The objective part counts on submit and the teacher '
              'marks the written part.',
        ),
        answer: null,
        definitionController: TextEditingController(),
        onAnswer: (_) {},
      ),
    ));
    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('goldens/quiz_written_answer_phone.png'),
    );
  });

  testWidgets('join QR dialog on a phone', (tester) async {
    tester.view.physicalSize = const Size(390 * 2, 844 * 2);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: AppTheme.light,
      home: Scaffold(
        appBar: AppBar(
            title: const Text('Software Engineering',
                style: TextStyle(
                    fontFamily: 'Poppins',
                    fontSize: 20,
                    fontWeight: FontWeight.w700))),
        body: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              const Text('Share this code or show the QR so students can join.',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontFamily: 'Poppins', fontSize: 14)),
              const SizedBox(height: 16),
              const JoinQrCard(joinCode: 'N6WTUZ'),
            ]),
          ),
        ),
      ),
    ));
    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('goldens/join_qr_phone.png'),
    );
  });
}
