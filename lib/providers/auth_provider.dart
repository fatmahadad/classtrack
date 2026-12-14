import 'package:flutter/foundation.dart';

import '../models/user_profile.dart';
import '../services/auth_service.dart';

class AuthProvider extends ChangeNotifier {
  AuthProvider(this._service);
  final AuthService _service;
  UserProfile? user;
  bool loading = false;
  String? error;
  Future<void> restoreSession() async {
    loading = true;
    error = null;
    notifyListeners();
    try {
      user = await _service.restoreSession();
    } catch (e) {
      error = _friendlyError(e);
      user = null;
    } finally {
      loading = false;
      notifyListeners();
    }
  }

  Future<bool> signIn(String email, String password) async {
    loading = true;
    error = null;
    notifyListeners();
    try {
      user = await _service.signIn(email, password);
      return true;
    } catch (e) {
      error = _friendlyError(e);
      return false;
    } finally {
      loading = false;
      notifyListeners();
    }
  }

  Future<bool> register(
      {required String name,
      required String email,
      required String password,
      required UserRole role,
      String? studentId}) async {
    loading = true;
    error = null;
    notifyListeners();
    try {
      user = await _service.register(
          name: name,
          email: email,
          password: password,
          role: role,
          studentId: studentId);
      return true;
    } catch (e) {
      error = _friendlyError(e);
      return false;
    } finally {
      loading = false;
      notifyListeners();
    }
  }

  Future<void> updateProfile({
    bool? notificationsEnabled,
  }) async {
    final current = user;
    if (current == null) {
      throw Exception('Sign in again to update your profile.');
    }
    await _service.updateProfile(
      notificationsEnabled: notificationsEnabled,
    );
    user = current.copyWith(
      notificationsEnabled: notificationsEnabled,
    );
    notifyListeners();
  }

  String _friendlyError(Object error) {
    final text = error.toString();
    if (text.contains('email-already-in-use')) {
      return 'An account already exists for this email.';
    }
    if (text.contains('invalid-email')) return 'Enter a valid email address.';
    if (text.contains('weak-password')) {
      return 'Choose a stronger password with at least 6 characters.';
    }
    if (text.contains('wrong-password') ||
        text.contains('invalid-credential')) {
      return 'The email or password is incorrect. Please try again.';
    }
    if (text.contains('user-not-found')) {
      return 'No account was found for this email address.';
    }
    if (text.contains('network')) {
      return 'Connection problem. Check your internet and try again.';
    }
    return text.replaceFirst('Exception: ', '');
  }

  Future<void> signOut() async {
    await _service.signOut();
    user = null;
    notifyListeners();
  }
}
