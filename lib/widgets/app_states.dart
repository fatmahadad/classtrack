import 'package:flutter/material.dart';
import '../core/utils/app_localizations.dart';
import '../core/constants/app_constants.dart';

class LoadingState extends StatelessWidget {
  const LoadingState({super.key, this.label});
  final String? label;
  @override
  Widget build(BuildContext context) => Center(
      child: Padding(
          padding: const EdgeInsets.all(36),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            const CircularProgressIndicator(),
            const SizedBox(height: 16),
            Text(label ?? T.of(context, 'loading'))
          ])));
}

class EmptyState extends StatelessWidget {
  const EmptyState(
      {super.key,
      this.icon = Icons.inbox_outlined,
      this.title,
      this.message,
      this.action});
  final IconData icon;
  final String? title, message;
  final Widget? action;
  @override
  Widget build(BuildContext context) => Center(
      child: Padding(
          padding: const EdgeInsets.all(30),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Icon(icon,
                size: 44, color: AppConstants.primary.withValues(alpha: .55)),
            const SizedBox(height: 14),
            Text(title ?? T.of(context, 'noData'),
                style: Theme.of(context)
                    .textTheme
                    .titleMedium
                    ?.copyWith(fontWeight: FontWeight.w700)),
            const SizedBox(height: 6),
            Text(message ?? T.of(context, 'noDataHint'),
                textAlign: TextAlign.center,
                style: Theme.of(context)
                    .textTheme
                    .bodyMedium
                    ?.copyWith(color: Theme.of(context).hintColor)),
            if (action != null) ...[const SizedBox(height: 16), action!]
          ])));
}

class ErrorState extends StatelessWidget {
  const ErrorState({super.key, required this.message, required this.onRetry});
  final String message;
  final VoidCallback onRetry;
  @override
  Widget build(BuildContext context) => Center(
      child: Padding(
          padding: const EdgeInsets.all(28),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            const Icon(Icons.cloud_off_outlined,
                size: 42, color: AppConstants.error),
            const SizedBox(height: 12),
            Text(message, textAlign: TextAlign.center),
            const SizedBox(height: 16),
            OutlinedButton.icon(
                onPressed: onRetry,
                icon: const Icon(Icons.refresh),
                label: Text(T.of(context, 'retry')))
          ])));
}
