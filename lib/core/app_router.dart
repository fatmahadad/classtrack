import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';
import '../models/user_profile.dart';
import '../providers/auth_provider.dart';
import '../screens/auth/login_screen.dart';
import '../screens/auth/register_screen.dart';
import '../screens/auth/splash_screen.dart';
import '../screens/teacher/class_detail_screen.dart';
import '../screens/teacher/live_session_screen.dart';
import '../screens/teacher/quiz_builder_screen.dart';
import '../screens/teacher/session_results_screen.dart';
import '../screens/teacher/start_session_screen.dart';
import '../screens/teacher/teacher_classes_screen.dart';
import '../screens/teacher/teacher_archived_classes_screen.dart';
import '../screens/shared/profile_screen.dart';
import '../screens/student/student_shell.dart';
import '../screens/student/student_attendance_screen.dart';
import '../screens/student/student_history_screen.dart';
import '../screens/student/student_archived_sessions_screen.dart';
import '../screens/teacher/teacher_shell.dart';

class AppRouter {
  static final router = GoRouter(
      initialLocation: '/splash',
      redirect: (context, state) {
        final user = context.read<AuthProvider>().user;
        final path = state.matchedLocation;
        final isPublic =
            path == '/splash' || path == '/login' || path == '/register';
        if (user == null && !isPublic) return '/login';
        if (user != null && isPublic) {
          return user.role == UserRole.teacher ? '/teacher' : '/student';
        }
        if (user != null &&
            state.matchedLocation.startsWith('/teacher') &&
            user.role != UserRole.teacher) {
          return '/student';
        }
        if (user != null &&
            state.matchedLocation.startsWith('/student') &&
            user.role != UserRole.student) {
          return '/teacher';
        }
        return null;
      },
      routes: [
        GoRoute(path: '/splash', builder: (_, __) => const SplashScreen()),
        GoRoute(path: '/login', builder: (_, __) => const LoginScreen()),
        GoRoute(path: '/register', builder: (_, __) => const RegisterScreen()),
        GoRoute(path: '/teacher', builder: (_, __) => const TeacherShell()),
        GoRoute(
            path: '/teacher/archived-classes',
            builder: (_, __) => const TeacherArchivedClassesScreen()),
        GoRoute(
            path: '/teacher/create-class',
            builder: (_, __) => const CreateClassScreen()),
        GoRoute(
            path: '/teacher/class/:classId',
            builder: (_, state) =>
                ClassDetailScreen(classId: state.pathParameters['classId']!)),
        GoRoute(
            path: '/teacher/class/:classId/start',
            builder: (_, state) =>
                StartSessionScreen(classId: state.pathParameters['classId']!)),
        GoRoute(
            path: '/teacher/class/:classId/quiz-builder',
            builder: (_, state) => QuizBuilderScreen(
                  classId: state.pathParameters['classId']!,
                  assignmentFormat:
                      state.uri.queryParameters['assignment'] == 'true',
                )),
        GoRoute(
            path: '/teacher/session/:sessionId',
            builder: (_, state) => LiveSessionScreen(
                sessionId: state.pathParameters['sessionId']!)),
        GoRoute(
            path: '/teacher/session/:sessionId/results',
            builder: (_, state) => SessionResultsScreen(
                sessionId: state.pathParameters['sessionId']!)),
        GoRoute(path: '/student', builder: (_, __) => const StudentShell()),
        GoRoute(
            path: '/student/session/:sessionId',
            builder: (_, state) => StudentAttendanceScreen(
                sessionId: state.pathParameters['sessionId']!)),
        GoRoute(
            path: '/student/history',
            builder: (_, __) => const StudentHistoryScreen()),
        GoRoute(
            path: '/student/archived-sessions',
            builder: (_, __) => const StudentArchivedSessionsScreen()),
        GoRoute(path: '/profile', builder: (_, __) => const ProfileScreen()),
      ]);
}
