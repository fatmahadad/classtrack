import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../core/app_router.dart';
import '../firebase_options.dart';

final GlobalKey<ScaffoldMessengerState> appScaffoldMessengerKey =
    GlobalKey<ScaffoldMessengerState>();

@pragma('vm:entry-point')
Future<void> firebaseMessagingBackgroundHandler(RemoteMessage message) async {
  await Firebase.initializeApp(
    options: DefaultFirebaseOptions.currentPlatform,
  );
}

class PushNotificationService {
  PushNotificationService({required this.firebaseReady}) {
    _instance = this;
  }

  static PushNotificationService? _instance;
  static Future<void> registerCurrentDeviceToken() async {
    await _instance?._registerCurrentDeviceToken();
  }

  final bool firebaseReady;
  StreamSubscription<User?>? _authSubscription;
  StreamSubscription<String>? _tokenSubscription;
  StreamSubscription<RemoteMessage>? _messageSubscription;
  StreamSubscription<RemoteMessage>? _tapSubscription;

  Future<void> initialize() async {
    if (!firebaseReady ||
        kIsWeb ||
        defaultTargetPlatform != TargetPlatform.android) {
      return;
    }
    FirebaseMessaging.onBackgroundMessage(firebaseMessagingBackgroundHandler);
    final messaging = FirebaseMessaging.instance;
    final settings = await messaging.requestPermission(
      alert: true,
      badge: true,
      sound: true,
    );
    if (settings.authorizationStatus == AuthorizationStatus.denied) return;

    _authSubscription = FirebaseAuth.instance.authStateChanges().listen((user) {
      if (user != null) unawaited(_saveToken(user.uid));
    });
    _subscribeToTokenRefresh(messaging);
    _messageSubscription =
        FirebaseMessaging.onMessage.listen(_showForegroundMessage);
    _tapSubscription =
        FirebaseMessaging.onMessageOpenedApp.listen(_openMessage);
    final initialMessage = await messaging.getInitialMessage();
    if (initialMessage != null) {
      WidgetsBinding.instance
          .addPostFrameCallback((_) => _openMessage(initialMessage));
    }
  }

  void _subscribeToTokenRefresh(FirebaseMessaging messaging) {
    if (_tokenSubscription != null) return;
    _tokenSubscription = messaging.onTokenRefresh.listen((token) {
      final uid = FirebaseAuth.instance.currentUser?.uid;
      if (uid != null) unawaited(_storeToken(uid, token));
    });
  }

  Future<void> _registerCurrentDeviceToken() async {
    if (!firebaseReady ||
        kIsWeb ||
        defaultTargetPlatform != TargetPlatform.android) {
      return;
    }
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) throw Exception('Sign in to enable notifications.');
    final messaging = FirebaseMessaging.instance;
    final settings = await messaging.getNotificationSettings();
    if (settings.authorizationStatus == AuthorizationStatus.denied) {
      throw Exception('Allow notifications in your device settings first.');
    }
    _subscribeToTokenRefresh(messaging);
    await _saveToken(user.uid);
  }

  Future<void> _saveToken(String uid) async {
    final token = await FirebaseMessaging.instance.getToken();
    if (token != null && token.isNotEmpty) await _storeToken(uid, token);
  }

  Future<void> _storeToken(String uid, String token) =>
      FirebaseFirestore.instance.collection('users').doc(uid).set({
        'fcmTokens': FieldValue.arrayUnion([token])
      }, SetOptions(merge: true));

  void _showForegroundMessage(RemoteMessage message) {
    final notification = message.notification;
    final messenger = appScaffoldMessengerKey.currentState;
    if (notification == null || messenger == null) return;
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(
        content: Text(
            '${notification.title ?? 'New session'} · ${notification.body ?? ''}'),
        action: SnackBarAction(
          label: 'OPEN',
          onPressed: () => _openMessage(message),
        ),
      ));
  }

  void _openMessage(RemoteMessage message) {
    final sessionId = message.data['sessionId'];
    if (sessionId is! String || sessionId.isEmpty) return;
    AppRouter.router.go('/student/session/$sessionId');
  }

  Future<void> dispose() async {
    await _authSubscription?.cancel();
    await _tokenSubscription?.cancel();
    await _messageSubscription?.cancel();
    await _tapSubscription?.cancel();
  }
}
