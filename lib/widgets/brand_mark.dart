import 'package:flutter/material.dart';
import '../core/constants/app_constants.dart';

class BrandMark extends StatelessWidget {
  const BrandMark({super.key, this.compact = false});
  final bool compact;
  @override
  Widget build(BuildContext context) =>
      Row(mainAxisSize: MainAxisSize.min, children: [
        Container(
            width: compact ? 38 : 48,
            height: compact ? 38 : 48,
            decoration: BoxDecoration(
                color: AppConstants.primary,
                borderRadius: BorderRadius.circular(14)),
            child: Icon(Icons.auto_awesome_rounded,
                color: Colors.white, size: compact ? 21 : 27)),
        const SizedBox(width: 10),
        Text('ClassTrack',
            style: TextStyle(
                fontWeight: FontWeight.w800,
                fontSize: compact ? 18 : 22,
                letterSpacing: -.5,
                color: Theme.of(context).colorScheme.onSurface))
      ]);
}
