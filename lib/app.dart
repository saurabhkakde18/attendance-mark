import 'package:flutter/material.dart';

import 'app_services.dart';
import 'ui/core/theme/app_theme.dart';
import 'ui/features/auth/auth_view_model.dart';
import 'ui/features/auth/forgot_password_screen.dart';
import 'ui/features/auth/login_screen.dart';
import 'ui/features/shell/main_shell.dart';

/// Root MaterialApp widget wiring theme mode, authentication gate, and main navigation shell.
class AttendenceMarkApp extends StatefulWidget {
  const AttendenceMarkApp({
    super.key,
    required this.services,
  });

  final AppServices services;

  @override
  State<AttendenceMarkApp> createState() => _AttendenceMarkAppState();
}

class _AttendenceMarkAppState extends State<AttendenceMarkApp> {
  late final AuthViewModel _authViewModel;

  @override
  void initState() {
    super.initState();
    _authViewModel = AuthViewModel(services: widget.services)..initialize();
  }

  @override
  void dispose() {
    _authViewModel.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([widget.services, _authViewModel]),
      builder: (context, _) {
        return MaterialApp(
          title: 'Attendence Mark',
          debugShowCheckedModeBanner: false,
          theme: AppTheme.lightTheme(),
          darkTheme: AppTheme.darkTheme(),
          themeMode: widget.services.themeMode,
          home: _buildHome(),
        );
      },
    );
  }

  Widget _buildHome() {
    if (_authViewModel.isLoading && !_authViewModel.isAuthenticated) {
      return const Scaffold(
        body: Center(child: CircularProgressIndicator()),
      );
    }

    if (!_authViewModel.isAuthenticated) {
      return LoginScreen(
        authViewModel: _authViewModel,
        onOpenForgotPassword: (_) => ForgotPasswordScreen(
          onReset: ({
            required String identifier,
            required String recoveryPin,
            required String newPassword,
          }) {
            return widget.services.authRepository.resetPassword(
              identifier: identifier,
              recoveryPin: recoveryPin,
              newPassword: newPassword,
            );
          },
        ),
      );
    }

    return MainShell(
      services: widget.services,
      authViewModel: _authViewModel,
    );
  }
}
