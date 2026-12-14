import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geolocator/geolocator.dart';
import 'package:classtrack/core/constants/app_constants.dart';
import 'package:classtrack/models/student_models.dart';
import 'package:classtrack/models/teacher_models.dart';
import 'package:classtrack/widgets/class_track_widgets.dart';

void main() {
  testWidgets('statusChipDisplaysClosedStatus', (tester) async {
    await tester.pumpWidget(const MaterialApp(
      home: Scaffold(body: StatusChip(status: 'closed')),
    ));

    expect(find.text('Closed'), findsOneWidget);
  });

  testWidgets('statusChipDisplaysAbsentStatus', (tester) async {
    await tester.pumpWidget(const MaterialApp(
      home: Scaffold(body: StatusChip(status: 'absent')),
    ));

    expect(find.text('Absent'), findsOneWidget);
  });

  testWidgets('statusChipUsesPendingForUnknownStatus', (tester) async {
    await tester.pumpWidget(const MaterialApp(
      home: Scaffold(body: StatusChip(status: 'unknown')),
    ));

    expect(find.text('Pending'), findsOneWidget);
  });

  testWidgets('modeBadgeDisplaysPunchInForPunchInMode', (tester) async {
    await tester.pumpWidget(const MaterialApp(
      home: Scaffold(body: ModeBadge(mode: SessionMode.punchIn)),
    ));

    expect(find.text('Punch-In'), findsOneWidget);
  });

  testWidgets('countdownTimerCallsOnExpiredOnceForExpiredSession',
      (tester) async {
    var expirationCount = 0;
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: CountdownTimer(
          expiryTime: DateTime.now().subtract(const Duration(seconds: 1)),
          onExpired: () => expirationCount++,
        ),
      ),
    ));
    await tester.pump();
    await tester.pump();

    expect(expirationCount, 1);
    expect(find.text('00:00'), findsOneWidget);
  });

  testWidgets('countdownTimerAccountsForServerOffset', (tester) async {
    final expiryTime = DateTime.now().add(const Duration(seconds: 120));
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: CountdownTimer(
          expiryTime: expiryTime,
          serverOffset: const Duration(seconds: 30),
          builder: (_, seconds) => Text('$seconds'),
        ),
      ),
    ));

    final seconds = int.parse(tester.widget<Text>(find.byType(Text)).data!);
    expect(seconds, inInclusiveRange(89, 90));
  });

  testWidgets('countdownTimerUpdatesWhenExpiryChanges', (tester) async {
    var expirationCount = 0;
    Widget buildTimer(DateTime expiryTime) => MaterialApp(
          home: Scaffold(
            body: CountdownTimer(
              expiryTime: expiryTime,
              onExpired: () => expirationCount++,
            ),
          ),
        );

    await tester.pumpWidget(
        buildTimer(DateTime.now().add(const Duration(minutes: 5))));
    expect(find.text('00:00'), findsNothing);

    await tester.pumpWidget(
        buildTimer(DateTime.now().subtract(const Duration(seconds: 1))));
    await tester.pump();

    expect(find.text('00:00'), findsOneWidget);
    expect(expirationCount, 1);
  });

  testWidgets('classCardShowsClassDetailsAndCallsTapCallback',
      (tester) async {
    var taps = 0;
    const classroom = EnrolledClass(
      id: 'class-1',
      name: 'Biology',
      semester: 'Fall 2026',
      joinCode: 'ABC123',
      teacherName: 'Dr. Samir',
    );

    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: ClassCard(
          classroom: classroom,
          onTap: () => taps++,
          onLongPress: () {},
        ),
      ),
    ));

    expect(find.text('Biology'), findsOneWidget);
    expect(find.text('Fall 2026'), findsOneWidget);
    expect(find.text('Teacher · Dr. Samir'), findsOneWidget);
    await tester.tap(find.text('Biology'));
    expect(taps, 1);
  });

  testWidgets('sessionCardCallsOpenCallbackWhileActive', (tester) async {
    var opens = 0;
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: _sessionCard(
          expiresAt: DateTime.now().add(const Duration(minutes: 2)),
          onOpen: () => opens++,
        ),
      ),
    ));

    await tester.tap(find.text('Open'));
    expect(opens, 1);
    expect(find.text('Chemistry'), findsOneWidget);
    expect(find.text('Dr. Ali'), findsOneWidget);
  });

  testWidgets('sessionCardDisablesOpenAfterExpiry', (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: _sessionCard(
          expiresAt: DateTime.now().subtract(const Duration(seconds: 1)),
          onOpen: () {},
        ),
      ),
    ));
    await tester.pump();

    final openButton = tester.widget<FilledButton>(find.byType(FilledButton));
    expect(openButton.onPressed, isNull);
  });

  testWidgets('sessionCardShowsArchiveActionAndCallsCallback',
      (tester) async {
    var archives = 0;
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: _sessionCard(
          expiresAt: DateTime.now().add(const Duration(minutes: 2)),
          onOpen: () {},
          onArchive: () => archives++,
        ),
      ),
    ));

    await tester.tap(find.byTooltip('Archive session'));
    expect(archives, 1);
  });

  testWidgets('locationStatusCardShowsErrorAndCallsSettingsCallback',
      (tester) async {
    var openedSettings = 0;
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: LocationStatusCard(
          position: null,
          loading: false,
          error: 'Location permission is denied.',
          onRefresh: () {},
          onSettings: () => openedSettings++,
        ),
      ),
    ));

    expect(find.text('Location permission is denied.'), findsOneWidget);
    await tester.tap(find.text('Open location settings'));
    expect(openedSettings, 1);
  });

  testWidgets('punchInButtonAnimatesToGreenThenRed', (tester) async {
    Widget build(PunchInButtonState state) => MaterialApp(
          home: Scaffold(
            body: Center(
              child: PunchInButton(
                label: 'PUNCH IN',
                state: state,
                onPressed: () {},
              ),
            ),
          ),
        );

    Color buttonColor() {
      final container =
          tester.widget<AnimatedContainer>(find.byType(AnimatedContainer));
      return (container.decoration! as BoxDecoration).color!;
    }

    await tester.pumpWidget(build(PunchInButtonState.idle));
    expect(buttonColor(), AppConstants.primary);

    await tester.pumpWidget(build(PunchInButtonState.accepted));
    await tester.pumpAndSettle();
    expect(buttonColor(), AppConstants.success);
    expect(find.text('ACCEPTED'), findsOneWidget);

    await tester.pumpWidget(build(PunchInButtonState.rejected));
    await tester.pumpAndSettle();
    expect(buttonColor(), AppConstants.error);
    expect(find.text('REJECTED'), findsOneWidget);
  });

  testWidgets('locationStatusCardShowsDistanceNextToAccuracy',
      (tester) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    Widget build({required double distance}) => MaterialApp(
          home: Scaffold(
            body: LocationStatusCard(
              position: Position(
                latitude: 30.0001,
                longitude: 31.0,
                timestamp: DateTime(2026, 12, 15),
                accuracy: 8,
                altitude: 0,
                altitudeAccuracy: 0,
                heading: 0,
                headingAccuracy: 0,
                speed: 0,
                speedAccuracy: 0,
              ),
              loading: false,
              error: null,
              distanceMeters: distance,
              radiusMeters: 50,
              onRefresh: () {},
              onSettings: () {},
            ),
          ),
        );

    await tester.pumpWidget(build(distance: 18.4));
    expect(find.text('Accuracy \u00b18 m'), findsOneWidget);
    expect(find.text('Distance to teacher 18 m'), findsOneWidget);
    expect(
      tester.widget<Text>(find.text('Distance to teacher 18 m')).style?.color,
      AppConstants.success,
    );

    await tester.pumpWidget(build(distance: 80));
    expect(
      tester.widget<Text>(find.text('Distance to teacher 80 m')).style?.color,
      AppConstants.error,
    );
  });
}

SessionCard _sessionCard({
  required DateTime expiresAt,
  required VoidCallback onOpen,
  VoidCallback? onArchive,
}) {
  final now = DateTime.now();
  return SessionCard(
    item: ActiveStudentSession(
      session: AttendanceSession(
        id: 'session-1',
        classId: 'class-1',
        className: 'Chemistry',
        semester: 'Fall 2026',
        mode: SessionMode.punchIn,
        radiusMeters: 50,
        latitude: 30.0,
        longitude: 31.0,
        createdAt: now,
        expiresAt: expiresAt,
      ),
      teacherName: 'Dr. Ali',
    ),
    serverOffset: Duration.zero,
    onOpen: onOpen,
    onArchive: onArchive,
  );
}
