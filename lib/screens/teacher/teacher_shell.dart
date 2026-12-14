import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import '../../core/constants/app_constants.dart';
import '../../core/utils/app_localizations.dart';
import '../../screens/shared/profile_screen.dart';
import 'teacher_classes_screen.dart';
import 'teacher_sessions_screen.dart';

class TeacherShell extends StatefulWidget {
  const TeacherShell({super.key});
  @override
  State<TeacherShell> createState() => _TeacherShellState();
}

class _TeacherShellState extends State<TeacherShell> {
  int _index = 0;
  int _classesVersion = 0;
  int _sessionsVersion = 0;
  @override
  Widget build(BuildContext context) {
    final pages = [
      TeacherClassesScreen(key: ValueKey(_classesVersion)),
      TeacherSessionsScreen(key: ValueKey(_sessionsVersion)),
      const ProfileScreen(showAppBar: false)
    ];
    final titles = [
      T.of(context, 'classes'),
      T.of(context, 'sessions'),
      T.of(context, 'profile')
    ];
    return Scaffold(
      appBar: AppBar(
        title: Text(titles[_index]),
        actions: [
          if (_index == 0)
            IconButton(
                tooltip: 'Archived classes',
                onPressed: () => context.push('/teacher/archived-classes'),
                icon: const Icon(Icons.archive_outlined)),
          if (_index != 2)
            IconButton(
                tooltip: T.of(context, 'profileAction'),
                onPressed: () => setState(() => _index = 2),
                icon: const Icon(Icons.account_circle_outlined))
        ],
      ),
      body: IndexedStack(index: _index, children: pages),
      floatingActionButton: _index == 0
          ? FloatingActionButton.extended(
              onPressed: () async {
                final created =
                    await context.push<bool>('/teacher/create-class');
                if (created == true && mounted) {
                  setState(() => _classesVersion++);
                }
              },
              backgroundColor: AppConstants.primary,
              foregroundColor: Colors.white,
              icon: const Icon(Icons.add),
              label: Text(T.of(context, 'createClass')),
            )
          : null,
      bottomNavigationBar: NavigationBar(
        selectedIndex: _index,
        onDestinationSelected: (value) => setState(() {
          _index = value;
          if (value == 1) _sessionsVersion++;
        }),
        destinations: [
          NavigationDestination(
              icon: Icon(Icons.class_outlined),
              selectedIcon: Icon(Icons.class_),
              label: T.of(context, 'classes')),
          NavigationDestination(
              icon: Icon(Icons.event_note_outlined),
              selectedIcon: Icon(Icons.event_note),
              label: T.of(context, 'sessions')),
          NavigationDestination(
              icon: Icon(Icons.person_outline),
              selectedIcon: Icon(Icons.person),
              label: T.of(context, 'profile')),
        ],
      ),
    );
  }
}
