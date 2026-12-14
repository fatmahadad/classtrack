import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';
import '../../core/constants/app_constants.dart';
import '../../core/utils/app_localizations.dart';
import '../../models/user_profile.dart';
import '../../providers/auth_provider.dart';
import '../../providers/locale_provider.dart';
import '../../widgets/brand_mark.dart';

class RegisterScreen extends StatefulWidget {
  const RegisterScreen({super.key});
  @override
  State<RegisterScreen> createState() => _RegisterScreenState();
}

class _RegisterScreenState extends State<RegisterScreen> {
  final _formKey = GlobalKey<FormState>();
  final _name = TextEditingController();
  final _email = TextEditingController();
  final _password = TextEditingController();
  final _confirmPassword = TextEditingController();
  final _studentId = TextEditingController();
  bool _hidePassword = true;
  bool _hideConfirmPassword = true;

  @override
  void dispose() {
    _name.dispose();
    _email.dispose();
    _password.dispose();
    _confirmPassword.dispose();
    _studentId.dispose();
    super.dispose();
  }

  Future<void> _register() async {
    if (!_formKey.currentState!.validate()) return;
    final auth = context.read<AuthProvider>();
    final success = await auth.register(
      name: _name.text.trim(),
      email: _email.text.trim(),
      password: _password.text,
      role: UserRole.student,
      studentId: _studentId.text.trim(),
    );
    if (!mounted) return;
    if (success) {
      context.go('/student');
    } else {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(auth.error ?? T.of(context, 'error')),
        backgroundColor: AppConstants.error,
      ));
    }
  }

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthProvider>();
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(
        leading: IconButton(
            onPressed: () => context.go('/login'),
            icon: const Icon(Icons.arrow_back)),
        actions: [
          TextButton.icon(
            onPressed: context.read<LocaleProvider>().toggle,
            icon: const Icon(Icons.language),
            label: Text(Localizations.localeOf(context).languageCode == 'en'
                ? 'عربي'
                : 'English'),
          ),
        ],
      ),
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(24, 12, 24, 32),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 440),
              child: Form(
                key: _formKey,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const BrandMark(),
                    const SizedBox(height: 30),
                    Text(T.of(context, 'createAccount'),
                        style: theme.textTheme.headlineMedium
                            ?.copyWith(fontWeight: FontWeight.w800)),
                    const SizedBox(height: 7),
                    Text(T.of(context, 'joinClassOn'),
                        style: theme.textTheme.bodyLarge
                            ?.copyWith(color: theme.hintColor)),
                    const SizedBox(height: 24),
                    Text(T.of(context, 'iAm'),
                        style: theme.textTheme.labelLarge),
                    const SizedBox(height: 9),
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.symmetric(
                          horizontal: 16, vertical: 14),
                      decoration: BoxDecoration(
                        color: theme.colorScheme.surface,
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(color: theme.dividerColor),
                      ),
                      child: Row(
                        children: [
                          const Icon(Icons.school_outlined,
                              color: AppConstants.primary),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Text(T.of(context, 'student'),
                                style: theme.textTheme.bodyLarge),
                          ),
                          const Icon(Icons.check_circle_outline,
                              color: AppConstants.primary),
                        ],
                      ),
                    ),
                    const SizedBox(height: 18),
                    _label(context, T.of(context, 'fullName')),
                    TextFormField(
                      controller: _name,
                      textCapitalization: TextCapitalization.words,
                      textInputAction: TextInputAction.next,
                      decoration: InputDecoration(
                          prefixIcon: const Icon(Icons.person_outline),
                          hintText: T.of(context, 'yourName')),
                      validator: (value) =>
                          value == null || value.trim().length < 2
                              ? 'Enter your full name.'
                              : null,
                    ),
                    const SizedBox(height: 15),
                    _label(context, T.of(context, 'email')),
                    TextFormField(
                      controller: _email,
                      keyboardType: TextInputType.emailAddress,
                      textInputAction: TextInputAction.next,
                      decoration: const InputDecoration(
                          prefixIcon: Icon(Icons.mail_outline),
                          hintText: 'you@school.edu'),
                      validator: (value) => value == null ||
                              !RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$')
                                  .hasMatch(value.trim())
                          ? 'Enter a valid email address.'
                          : null,
                    ),
                    const SizedBox(height: 15),
                    _label(context, T.of(context, 'studentId')),
                    TextFormField(
                      controller: _studentId,
                      textInputAction: TextInputAction.next,
                      decoration: InputDecoration(
                          prefixIcon: const Icon(Icons.badge_outlined),
                          hintText: T.of(context, 'yourStudentId')),
                      validator: (value) =>
                          value == null || value.trim().isEmpty
                              ? 'Enter your student ID.'
                              : null,
                    ),
                    const SizedBox(height: 15),
                    _label(context, T.of(context, 'password')),
                    TextFormField(
                      controller: _password,
                      obscureText: _hidePassword,
                      textInputAction: TextInputAction.next,
                      decoration: InputDecoration(
                        prefixIcon: const Icon(Icons.lock_outline),
                        hintText: 'At least 6 characters',
                        suffixIcon: IconButton(
                          onPressed: () =>
                              setState(() => _hidePassword = !_hidePassword),
                          icon: Icon(_hidePassword
                              ? Icons.visibility_outlined
                              : Icons.visibility_off_outlined),
                        ),
                      ),
                      validator: (value) => value == null || value.length < 6
                          ? 'Use at least 6 characters.'
                          : null,
                    ),
                    const SizedBox(height: 15),
                    _label(context, T.of(context, 'confirmPassword')),
                    TextFormField(
                      controller: _confirmPassword,
                      obscureText: _hideConfirmPassword,
                      textInputAction: TextInputAction.done,
                      onFieldSubmitted: (_) => _register(),
                      decoration: InputDecoration(
                        prefixIcon: const Icon(Icons.lock_outline),
                        hintText: T.of(context, 'reenterPassword'),
                        suffixIcon: IconButton(
                          onPressed: () => setState(() =>
                              _hideConfirmPassword = !_hideConfirmPassword),
                          icon: Icon(_hideConfirmPassword
                              ? Icons.visibility_outlined
                              : Icons.visibility_off_outlined),
                        ),
                      ),
                      validator: (value) => value != _password.text
                          ? T.of(context, 'passwordMismatch')
                          : null,
                    ),
                    const SizedBox(height: 24),
                    ElevatedButton(
                      onPressed: auth.loading ? null : _register,
                      child: auth.loading
                          ? const SizedBox(
                              width: 22,
                              height: 22,
                              child: CircularProgressIndicator(
                                  strokeWidth: 2, color: Colors.white))
                          : Text(T.of(context, 'createAccount')),
                    ),
                    const SizedBox(height: 14),
                    Center(
                      child: Wrap(
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Text(T.of(context, 'alreadyAccount')),
                          TextButton(
                              onPressed: () => context.go('/login'),
                              child: Text(T.of(context, 'login'))),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _label(BuildContext context, String label) => Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: Text(label, style: Theme.of(context).textTheme.labelLarge),
      );
}
