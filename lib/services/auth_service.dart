import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';

import '../models/user_profile.dart';

class AuthService {
  AuthService({required this.firebaseReady});
  final bool firebaseReady;

  Future<UserProfile?> restoreSession() async {
    if (!firebaseReady) return null;
    final currentUser = FirebaseAuth.instance.currentUser;
    if (currentUser == null) return null;
    final doc = await FirebaseFirestore.instance
        .collection('users')
        .doc(currentUser.uid)
        .get();
    if (!doc.exists || doc.data() == null) {
      await FirebaseAuth.instance.signOut();
      return null;
    }
    return UserProfile.fromMap(currentUser.uid, doc.data()!);
  }

  Future<UserProfile> signIn(String email, String password) async {
    if (firebaseReady) {
      final credential = await FirebaseAuth.instance
          .signInWithEmailAndPassword(email: email, password: password);
      final id = credential.user!.uid;
      final doc =
          await FirebaseFirestore.instance.collection('users').doc(id).get();
      if (!doc.exists || doc.data() == null) {
        await FirebaseAuth.instance.signOut();
        throw Exception(
            'Your account profile was not found. Please contact your school administrator.');
      }
      return UserProfile.fromMap(id, doc.data()!);
    }
    throw Exception(
        'Firebase is not configured yet. Connect Firebase before signing in.');
  }

  Future<UserProfile> register(
      {required String name,
      required String email,
      required String password,
      required UserRole role,
      String? studentId}) async {
    if (!firebaseReady) {
      throw Exception(
          'Firebase is not configured yet. Connect Firebase before creating an account.');
    }

    final credential = await FirebaseAuth.instance
        .createUserWithEmailAndPassword(email: email, password: password);
    final user = credential.user!;
    try {
      await FirebaseFirestore.instance.collection('users').doc(user.uid).set({
        'name': name.trim(),
        'email': email,
        'role': role.name,
        'studentId': role == UserRole.student ? studentId?.trim() : null,
        'notificationsEnabled': true,
        'createdAt': FieldValue.serverTimestamp(),
      });
      return UserProfile(
          id: user.uid,
          name: name.trim(),
          email: email,
          role: role,
          studentId: studentId);
    } catch (_) {
      await user.delete();
      rethrow;
    }
  }

  Future<void> updateProfile({
    bool? notificationsEnabled,
  }) async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) throw Exception('Sign in again to update your profile.');
    final updates = <String, Object>{};
    if (notificationsEnabled != null) {
      updates['notificationsEnabled'] = notificationsEnabled;
    }
    if (updates.isEmpty) return;
    await FirebaseFirestore.instance
        .collection('users')
        .doc(user.uid)
        .update(updates);
  }

  Future<void> signOut() async {
    if (firebaseReady) await FirebaseAuth.instance.signOut();
  }
}
