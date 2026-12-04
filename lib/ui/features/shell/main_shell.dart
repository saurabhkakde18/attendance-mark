import 'package:flutter/material.dart';

import '../../../app_services.dart';
import '../attendance/attendance_screen.dart';
import '../auth/auth_view_model.dart';
import '../calendar/calendar_screen.dart';
import '../home/home_screen.dart';
import '../profile/profile_screen.dart';
import '../salary/salary_screen.dart';

/// Root 5-tab navigation shell: Home, Attendance, Calendar, Salary, Profile.
class MainShell extends StatefulWidget {
  const MainShell({
    super.key,
    required this.services,
    required this.authViewModel,
  });

  final AppServices services;
  final AuthViewModel authViewModel;

  @override
  State<MainShell> createState() => _MainShellState();
}

class _MainShellState extends State<MainShell> {
  int _selectedIndex = 0;

  @override
  Widget build(BuildContext context) {
    final user = widget.authViewModel.currentUser!;
    final pages = [
      HomeScreen(
        services: widget.services,
        authViewModel: widget.authViewModel,
        onNavigateTab: (index) => setState(() => _selectedIndex = index),
      ),
      AttendanceScreen(
        services: widget.services,
        employee: user,
      ),
      CalendarScreen(
        services: widget.services,
        employee: user,
      ),
      SalaryScreen(
        services: widget.services,
        employee: user,
      ),
      ProfileScreen(
        services: widget.services,
        authViewModel: widget.authViewModel,
      ),
    ];

    return Scaffold(
      body: IndexedStack(
        index: _selectedIndex,
        children: pages,
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _selectedIndex,
        onDestinationSelected: (index) {
          setState(() => _selectedIndex = index);
        },
        destinations: const [
          NavigationDestination(
            icon: Icon(Icons.dashboard_outlined),
            selectedIcon: Icon(Icons.dashboard),
            label: 'Home',
          ),
          NavigationDestination(
            icon: Icon(Icons.access_time_outlined),
            selectedIcon: Icon(Icons.access_time_filled),
            label: 'Attendance',
          ),
          NavigationDestination(
            icon: Icon(Icons.calendar_month_outlined),
            selectedIcon: Icon(Icons.calendar_month),
            label: 'Calendar',
          ),
          NavigationDestination(
            icon: Icon(Icons.account_balance_wallet_outlined),
            selectedIcon: Icon(Icons.account_balance_wallet),
            label: 'Salary',
          ),
          NavigationDestination(
            icon: Icon(Icons.person_outline),
            selectedIcon: Icon(Icons.person),
            label: 'Profile',
          ),
        ],
      ),
    );
  }
}
