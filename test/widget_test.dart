import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:classtrack/models/teacher_models.dart';
import 'package:classtrack/widgets/class_track_widgets.dart';

void main() {
  testWidgets('displays Present status', (tester) async {
    await tester.pumpWidget(const MaterialApp(
      home: Scaffold(body: StatusChip(status: 'present')),
    ));

    expect(find.text('Present'), findsOneWidget);
  });

  testWidgets('displays Rejected status', (tester) async {
    await tester.pumpWidget(const MaterialApp(
      home: Scaffold(body: StatusChip(status: 'rejected')),
    ));

    expect(find.text('Rejected'), findsOneWidget);
  });

  testWidgets('displays Quiz badge for quiz mode', (tester) async {
    await tester.pumpWidget(const MaterialApp(
      home: Scaffold(body: ModeBadge(mode: SessionMode.quiz)),
    ));

    expect(find.text('Quiz'), findsOneWidget);
  });

  testWidgets('formats countdown time as minutes and seconds', (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: CountdownTimer(
          expiryTime: DateTime.now().add(const Duration(minutes: 10)),
        ),
      ),
    ));

    final text = tester.widget<Text>(find.byType(Text)).data!;
    expect(text, matches(RegExp(r'^\d{2}:\d{2}$')));
    final parts = text.split(':').map(int.parse).toList();
    expect(parts[0], inInclusiveRange(9, 10));
    expect(parts[1], inInclusiveRange(0, 59));
  });
}
