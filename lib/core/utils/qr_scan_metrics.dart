import 'package:flutter/foundation.dart';

/// Development-only aggregate for ten successful classroom QR detections.
class QrScanMetrics {
  QrScanMetrics._();

  static final List<int> _milliseconds = [];
  static const int sampleLimit = 10;
  static int get completedSamples => _milliseconds.length;

  static void recordSuccessfulScan(Duration elapsed) {
    if (!kDebugMode || _milliseconds.length >= sampleLimit) return;
    final value = elapsed.inMilliseconds;
    _milliseconds.add(value);
    debugPrint('QR_SCAN_MS attempt ${_milliseconds.length}: $value');
    if (_milliseconds.length == sampleLimit) {
      final total = _milliseconds.fold<int>(0, (sum, item) => sum + item);
      final min = _milliseconds.reduce((a, b) => a < b ? a : b);
      final max = _milliseconds.reduce((a, b) => a > b ? a : b);
      debugPrint(
        'QR_SCAN_SUMMARY_MS count=$sampleLimit average=${(total / sampleLimit).toStringAsFixed(1)} min=$min max=$max',
      );
    }
  }

  static void noteCancelled() {
    if (kDebugMode) {
      debugPrint('QR_SCAN_CANCELLED (not counted as a successful detection)');
    }
  }

  @visibleForTesting
  static void resetForTests() => _milliseconds.clear();
}
