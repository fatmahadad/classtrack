import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import '../../core/constants/app_constants.dart';
import '../../core/utils/app_localizations.dart';
import '../../screens/shared/profile_screen.dart';
import 'student_classes_screen.dart';
import 'student_home_screen.dart';

class StudentShell extends StatefulWidget {
  const StudentShell({super.key});

  @override
  State<StudentShell> createState() => _StudentShellState();
}

class _StudentShellState extends State<StudentShell> {
  int _index = 0;
  int _classesVersion = 0;
  int _homeVersion = 0;

  @override
  Widget build(BuildContext context) {
    final titles = [
      T.of(context, 'home'),
      T.of(context, 'myClasses'),
      T.of(context, 'profile')
    ];
    final pages = [
      StudentHomeScreen(key: ValueKey(_homeVersion)),
      StudentClassesScreen(key: ValueKey(_classesVersion)),
      const ProfileScreen(showAppBar: false),
    ];

    return Scaffold(
      appBar: AppBar(
        title: Text(titles[_index]),
        actions: [
          if (_index == 0)
            IconButton(
              tooltip: T.of(context, 'history'),
              onPressed: () => context.push('/student/history'),
              icon: const Icon(Icons.history),
            ),
        ],
      ),
      body: IndexedStack(index: _index, children: pages),
      floatingActionButton: _index == 1
          ? FloatingActionButton.extended(
              onPressed: () async {
                final messenger = ScaffoldMessenger.of(context);
                final joined = await showJoinClassDialog(context);
                if (joined && mounted) {
                  setState(() => _classesVersion++);
                  messenger.showSnackBar(
                    SnackBar(
                      content: Text(T.of(context, 'joinedClass')),
                      backgroundColor: Colors.green.shade700,
                    ),
                  );
                }
              },
              backgroundColor: AppConstants.primary,
              foregroundColor: Colors.white,
              icon: const Icon(Icons.add),
              label: Text(T.of(context, 'joinClassAction')),
            )
          : null,
      bottomNavigationBar: NavigationBar(
        selectedIndex: _index,
        onDestinationSelected: (value) => setState(() {
          _index = value;
          if (value == 0) _homeVersion++;
          if (value == 1) _classesVersion++;
        }),
        destinations: [
          NavigationDestination(
            icon: Icon(Icons.home_outlined),
            selectedIcon: Icon(Icons.home),
            label: T.of(context, 'home'),
          ),
          NavigationDestination(
            icon: Icon(Icons.class_outlined),
            selectedIcon: Icon(Icons.class_),
            label: T.of(context, 'myClasses'),
          ),
          NavigationDestination(
            icon: Icon(Icons.person_outline),
            selectedIcon: Icon(Icons.person),
            label: T.of(context, 'profile'),
          ),
        ],
      ),
    );
  }
}
