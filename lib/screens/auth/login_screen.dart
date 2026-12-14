import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';
import '../../core/constants/app_constants.dart';
import '../../core/utils/app_localizations.dart';
import '../../models/user_profile.dart';
import '../../providers/auth_provider.dart';
import '../../providers/locale_provider.dart';
import '../../widgets/brand_mark.dart';

class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key});
  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final _form = GlobalKey<FormState>();
  final _email = TextEditingController();
  final _password = TextEditingController();
  bool _hide = true;
  @override
  void dispose() {
    _email.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (!_form.currentState!.validate()) return;
    final auth = context.read<AuthProvider>();
    final ok = await auth.signIn(_email.text.trim(), _password.text);
    if (!mounted) return;
    if (ok) {
      context.go(auth.user!.role == UserRole.teacher ? '/teacher' : '/student');
    } else {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(auth.error ?? T.of(context, 'error')),
          backgroundColor: AppConstants.error));
    }
  }

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthProvider>();
    String t(String k) => T.of(context, k);
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.symmetric(horizontal: 26, vertical: 28),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 430),
              child: Form(
                key: _form,
                child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            const BrandMark(),
                            TextButton.icon(
                                onPressed:
                                    context.read<LocaleProvider>().toggle,
                                icon: const Icon(Icons.language),
                                label: Text(Localizations.localeOf(context)
                                            .languageCode ==
                                        'en'
                                    ? 'عربي'
                                    : 'English'))
                          ]),
                      const SizedBox(height: 54),
                      Container(
                          width: 56,
                          height: 56,
                          decoration: BoxDecoration(
                              color:
                                  AppConstants.primary.withValues(alpha: .09),
                              borderRadius: BorderRadius.circular(18)),
                          child: const Icon(Icons.waving_hand_rounded,
                              color: AppConstants.primary, size: 28)),
                      const SizedBox(height: 22),
                      Text(t('welcome'),
                          style: Theme.of(context)
                              .textTheme
                              .headlineMedium
                              ?.copyWith(
                                  fontWeight: FontWeight.w800,
                                  letterSpacing: -.7)),
                      const SizedBox(height: 8),
                      Text(t('signIn'),
                          style: Theme.of(context)
                              .textTheme
                              .bodyLarge
                              ?.copyWith(color: Theme.of(context).hintColor)),
                      const SizedBox(height: 28),
                      Text(t('email'),
                          style: Theme.of(context).textTheme.labelLarge),
                      const SizedBox(height: 8),
                      TextFormField(
                          controller: _email,
                          keyboardType: TextInputType.emailAddress,
                          textInputAction: TextInputAction.next,
                          decoration: const InputDecoration(
                              prefixIcon: Icon(Icons.mail_outline),
                              hintText: 'you@school.edu'),
                          validator: (v) => v == null ||
                                  !RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$')
                                      .hasMatch(v.trim())
                              ? 'Enter a valid email address'
                              : null),
                      const SizedBox(height: 17),
                      Text(t('password'),
                          style: Theme.of(context).textTheme.labelLarge),
                      const SizedBox(height: 8),
                      TextFormField(
                          controller: _password,
                          obscureText: _hide,
                          textInputAction: TextInputAction.done,
                          onFieldSubmitted: (_) => _submit(),
                          decoration: InputDecoration(
                              prefixIcon: const Icon(Icons.lock_outline),
                              hintText: '••••••••',
                              suffixIcon: IconButton(
                                  onPressed: () =>
                                      setState(() => _hide = !_hide),
                                  icon: Icon(_hide
                                      ? Icons.visibility_outlined
                                      : Icons.visibility_off_outlined))),
                          validator: (v) => v == null || v.length < 6
                              ? 'Password must be at least 6 characters'
                              : null),
                      const SizedBox(height: 24),
                      ElevatedButton(
                          onPressed: auth.loading ? null : _submit,
                          child: auth.loading
                              ? const SizedBox(
                                  width: 22,
                                  height: 22,
                                  child: CircularProgressIndicator(
                                      strokeWidth: 2, color: Colors.white))
                              : Text(t('login'))),
                      const SizedBox(height: 16),
                      Center(
                          child: Wrap(
                              alignment: WrapAlignment.center,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              children: [
                            Text('${t('noAccount')} ',
                                style: Theme.of(context).textTheme.bodyMedium),
                            TextButton(
                                onPressed: () => context.go('/register'),
                                child: Text(t('createAccount')))
                          ])),
                      const SizedBox(height: 35),
                      Center(
                          child: Text(t('attendanceTagline'),
                              style: Theme.of(context)
                                  .textTheme
                                  .labelMedium
                                  ?.copyWith(
                                      color: Theme.of(context).hintColor))),
                    ]),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
