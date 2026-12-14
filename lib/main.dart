import 'dart:async';

import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:provider/provider.dart';
import 'core/app_router.dart';
import 'core/theme/app_theme.dart';
import 'firebase_options.dart';
import 'providers/auth_provider.dart';
import 'providers/classroom_provider.dart';
import 'providers/student_attendance_provider.dart';
import 'providers/locale_provider.dart';
import 'providers/theme_provider.dart';
import 'services/auth_service.dart';
import 'services/attendance_service.dart';
import 'services/classroom_repository.dart';
import 'services/location_service.dart';
import 'services/teacher_repository.dart';
import 'services/student_repository.dart';
import 'services/push_notification_service.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  var firebaseReady = false;
  try {
    await Firebase.initializeApp(
      options: DefaultFirebaseOptions.currentPlatform,
    );
    firebaseReady = true;
  } catch (error) {
    debugPrint('Firebase initialization failed: $error');
  }
  runApp(ClassTrackApp(firebaseReady: firebaseReady));
  unawaited(PushNotificationService(firebaseReady: firebaseReady).initialize());
}

class ClassTrackApp extends StatelessWidget {
  const ClassTrackApp({super.key, required this.firebaseReady});
  final bool firebaseReady;
  @override
  Widget build(BuildContext context) => MultiProvider(
          providers: [
            ChangeNotifierProvider(create: (_) => ThemeProvider()),
            ChangeNotifierProvider(create: (_) => LocaleProvider()),
            ChangeNotifierProvider(
                create: (_) =>
                    AuthProvider(AuthService(firebaseReady: firebaseReady))),
            Provider(
                create: (_) =>
                    ClassroomRepository(firebaseReady: firebaseReady)),
            ProxyProvider<ClassroomRepository, AttendanceService>(
                update: (_, repo, previous) =>
                    previous ?? AttendanceService(repo)),
            ProxyProvider<ClassroomRepository, ClassroomProvider>(
                update: (_, repo, previous) =>
                    previous ?? ClassroomProvider(repo)),
            Provider(
                create: (_) => LocationService(firebaseReady: firebaseReady)),
            Provider(
                create: (_) => TeacherRepository(firebaseReady: firebaseReady)),
            Provider(
                create: (_) => StudentRepository(firebaseReady: firebaseReady)),
            ChangeNotifierProxyProvider2<LocationService, StudentRepository,
                StudentAttendanceProvider>(
              create: (context) => StudentAttendanceProvider(
                locationService: context.read<LocationService>(),
                repository: context.read<StudentRepository>(),
              ),
              update: (_, location, repository, previous) =>
                  previous ??
                  StudentAttendanceProvider(
                    locationService: location,
                    repository: repository,
                  ),
            ),
          ],
          child: Consumer2<ThemeProvider, LocaleProvider>(
              builder: (context, theme, locale, _) => MaterialApp.router(
                    title: 'ClassTrack',
                    scaffoldMessengerKey: appScaffoldMessengerKey,
                    debugShowCheckedModeBanner: false,
                    theme: AppTheme.light,
                    darkTheme: AppTheme.dark,
                    themeMode: theme.mode,
                    locale: locale.locale,
                    supportedLocales: const [Locale('en'), Locale('ar')],
                    localizationsDelegates: const [
                      GlobalMaterialLocalizations.delegate,
                      GlobalWidgetsLocalizations.delegate,
                      GlobalCupertinoLocalizations.delegate
                    ],
                    routerConfig: AppRouter.router,
                  )));
}
