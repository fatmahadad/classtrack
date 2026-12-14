import 'package:classtrack/core/utils/qr_scan_metrics.dart';
import 'package:classtrack/screens/student/student_classes_screen.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('extracts supported join codes and ignores invalid QR content', () {
    expect(extractClassJoinCode('RQXHCY'), 'RQXHCY');
    expect(extractClassJoinCode('https://example.test/join?code=rqxHcy'),
        'RQXHCY');
    expect(extractClassJoinCode('not a classroom code'), isNull);
    expect(extractClassJoinCode('ABCD01'), isNull);
  });

  test('development scan measurements stop after ten successful detections',
      () {
    QrScanMetrics.resetForTests();
    for (var index = 0; index < 12; index++) {
      QrScanMetrics.recordSuccessfulScan(Duration(milliseconds: 100 + index));
    }
    expect(QrScanMetrics.completedSamples, 10);
    QrScanMetrics.resetForTests();
  });
}
