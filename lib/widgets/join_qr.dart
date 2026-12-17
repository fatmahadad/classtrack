import 'package:flutter/material.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../core/constants/app_constants.dart';

/// The QR code a student scans to join a class.
///
/// The payload is the six-character join code itself, which is exactly what
/// the student scanner accepts (`extractClassJoinCode`), so the same code can
/// be read aloud, copied, or scanned.
class JoinQrCard extends StatelessWidget {
  const JoinQrCard({super.key, required this.joinCode, this.size = 196});

  final String joinCode;
  final double size;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(mainAxisSize: MainAxisSize.min, children: [
      Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: theme.dividerColor),
        ),
        child: QrImageView(
          data: joinCode,
          version: QrVersions.auto,
          size: size,
          backgroundColor: Colors.white,
          eyeStyle: const QrEyeStyle(
            eyeShape: QrEyeShape.square,
            color: Color(0xFF101828),
          ),
          dataModuleStyle: const QrDataModuleStyle(
            dataModuleShape: QrDataModuleShape.square,
            color: Color(0xFF101828),
          ),
        ),
      ),
      const SizedBox(height: 14),
      Text(joinCode,
          style: const TextStyle(
              fontSize: 26,
              letterSpacing: 5,
              fontWeight: FontWeight.w800,
              color: AppConstants.primary)),
      const SizedBox(height: 4),
      Text('Students scan this in ClassTrack to join',
          textAlign: TextAlign.center,
          style: theme.textTheme.bodySmall?.copyWith(color: theme.hintColor)),
    ]);
  }
}
