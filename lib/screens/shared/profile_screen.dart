import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';

import '../../core/utils/app_localizations.dart';
import '../../models/user_profile.dart';
import '../../providers/auth_provider.dart';
import '../../providers/locale_provider.dart';
import '../../providers/theme_provider.dart';
import '../../services/push_notification_service.dart';

class ProfileScreen extends StatefulWidget {
  const ProfileScreen({super.key, this.showAppBar = true});
  final bool showAppBar;

  @override
  State<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends State<ProfileScreen> {
  bool _notificationBusy = false;

  Future<void> _setNotifications(bool enabled) async {
    final auth = context.read<AuthProvider>();
    setState(() => _notificationBusy = true);
    try {
      if (enabled && !kIsWeb) {
        final settings = await FirebaseMessaging.instance.requestPermission(
          alert: true,
          badge: true,
          sound: true,
        );
        if (settings.authorizationStatus == AuthorizationStatus.denied) {
          _showMessage(
              'Allow notifications in your device settings to receive session alerts.');
          return;
        }
        await PushNotificationService.registerCurrentDeviceToken();
      }
      await auth.updateProfile(notificationsEnabled: enabled);
      _showMessage(enabled ? 'Notifications enabled.' : 'Notifications muted.');
    } catch (error) {
      _showMessage(error.toString().replaceFirst('Exception: ', ''));
    } finally {
      if (mounted) setState(() => _notificationBusy = false);
    }
  }

  void _showMessage(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthProvider>();
    final user = auth.user;
    String t(String k) => T.of(context, k);
    return Scaffold(
      appBar: widget.showAppBar
          ? AppBar(
              title: Text(t('profile')),
              leading: IconButton(
                onPressed: () => context.pop(),
                icon: const Icon(Icons.arrow_back),
              ),
            )
          : null,
      body: SafeArea(
        child: ListView(padding: const EdgeInsets.all(20), children: [
          Card(
            child: Padding(
              padding: const EdgeInsets.all(20),
              child: Column(children: [
                Row(children: [
                  _ProfileAvatar(name: user?.name, photoUrl: user?.photoUrl),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(user?.name ?? 'ClassTrack user',
                            style: Theme.of(context)
                                .textTheme
                                .titleMedium
                                ?.copyWith(fontWeight: FontWeight.bold)),
                        Text(user?.email ?? '',
                            style: Theme.of(context).textTheme.bodySmall),
                      ],
                    ),
                  ),
                  Chip(
                    label: Text(user?.role == UserRole.teacher
                        ? t('teacher')
                        : t('student')),
                  ),
                ]),
              ]),
            ),
          ),
          const SizedBox(height: 22),
          Text(t('settings'),
              style: Theme.of(context)
                  .textTheme
                  .titleMedium
                  ?.copyWith(fontWeight: FontWeight.bold)),
          const SizedBox(height: 10),
          Card(
            child: Column(children: [
              ListTile(
                leading: const Icon(Icons.language),
                title: Text(t('language')),
                trailing: TextButton(
                  onPressed: context.read<LocaleProvider>().toggle,
                  child: Text(
                    Localizations.localeOf(context).languageCode == 'en'
                        ? 'English'
                        : 'العربية',
                  ),
                ),
              ),
              const Divider(height: 1, indent: 54),
              Consumer<ThemeProvider>(
                builder: (context, provider, _) => SwitchListTile(
                  secondary: const Icon(Icons.dark_mode_outlined),
                  title: Text(t('darkMode')),
                  value: provider.mode == ThemeMode.dark,
                  onChanged: (_) => provider.toggle(),
                ),
              ),
              const Divider(height: 1, indent: 54),
              SwitchListTile(
                secondary: const Icon(Icons.notifications_active_outlined),
                title: const Text('Session notifications'),
                subtitle: Text(_notificationBusy
                    ? 'Saving preference…'
                    : 'Alerts when a teacher starts attendance or a quiz'),
                value: user?.notificationsEnabled ?? true,
                onChanged: _notificationBusy || user == null
                    ? null
                    : _setNotifications,
              ),
            ]),
          ),
          const SizedBox(height: 18),
          OutlinedButton.icon(
            onPressed: () async {
              await context.read<AuthProvider>().signOut();
              if (context.mounted) context.go('/login');
            },
            icon: const Icon(Icons.logout),
            label: Text(t('signOut')),
          ),
        ]),
      ),
    );
  }
}

class _ProfileAvatar extends StatelessWidget {
  const _ProfileAvatar({required this.name, required this.photoUrl});

  final String? name;
  final String? photoUrl;

  @override
  Widget build(BuildContext context) {
    final initial = (name?.isNotEmpty ?? false) ? name![0].toUpperCase() : 'C';
    return CircleAvatar(
      radius: 32,
      backgroundColor: Theme.of(context).colorScheme.primaryContainer,
      child: photoUrl == null || photoUrl!.isEmpty
          ? Text(initial,
              style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 22))
          : ClipOval(
              child: Image.network(
                photoUrl!,
                width: 64,
                height: 64,
                fit: BoxFit.cover,
                errorBuilder: (_, __, ___) => Center(
                  child: Text(initial,
                      style: const TextStyle(
                          fontWeight: FontWeight.bold, fontSize: 22)),
                ),
              ),
            ),
    );
  }
}
