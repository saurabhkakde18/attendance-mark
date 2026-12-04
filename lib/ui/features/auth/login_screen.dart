import 'package:flutter/material.dart';

import '../../core/theme/app_theme.dart';
import 'auth_view_model.dart';

/// Secure ID-only login screen (no email/phone needed) with first-run Admin setup.
class LoginScreen extends StatefulWidget {
  const LoginScreen({
    super.key,
    required this.authViewModel,
    required this.onOpenForgotPassword,
  });

  final AuthViewModel authViewModel;
  final Widget Function(BuildContext) onOpenForgotPassword;

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final _formKey = GlobalKey<FormState>();
  final _identifierController = TextEditingController();
  final _passwordController = TextEditingController();

  // First-time setup controllers (shown only when zero users exist in database).
  final _companyController = TextEditingController(text: 'Attendence Mark');
  final _adminIdController = TextEditingController(text: 'ADM001');
  final _adminNameController = TextEditingController();
  final _setupPasswordController = TextEditingController();
  final _recoveryPinController = TextEditingController(text: '1234');

  bool _obscurePassword = true;
  bool _adminMode = false;

  @override
  void dispose() {
    _identifierController.dispose();
    _passwordController.dispose();
    _companyController.dispose();
    _adminIdController.dispose();
    _adminNameController.dispose();
    _setupPasswordController.dispose();
    _recoveryPinController.dispose();
    super.dispose();
  }

  Future<void> _submitLogin() async {
    if (!_formKey.currentState!.validate()) return;
    final ok = await widget.authViewModel.login(
      identifier: _identifierController.text,
      password: _passwordController.text,
      requireAdmin: _adminMode,
    );
    if (!ok && mounted) {
      final msg = widget.authViewModel.error ?? 'Login failed';
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(msg),
          backgroundColor: AppTheme.absentRed,
        ),
      );
    }
  }

  Future<void> _submitInitialSetup() async {
    if (!_formKey.currentState!.validate()) return;
    final ok = await widget.authViewModel.setupInitialAdmin(
      companyName: _companyController.text,
      employeeCode: _adminIdController.text,
      fullName: _adminNameController.text,
      password: _setupPasswordController.text,
      recoveryPin: _recoveryPinController.text,
    );
    if (!ok && mounted) {
      final msg = widget.authViewModel.error ?? 'Setup failed';
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(msg),
          backgroundColor: AppTheme.absentRed,
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: widget.authViewModel,
      builder: (context, _) {
        final needsInitialSetup = !widget.authViewModel.hasAnyUsers;

        return Scaffold(
          body: SafeArea(
            child: Center(
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(24),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 440),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Container(
                        padding: const EdgeInsets.all(22),
                        decoration: BoxDecoration(
                          gradient: const LinearGradient(
                            colors: [
                              AppTheme.navyPrimary,
                              AppTheme.navySecondary,
                            ],
                            begin: Alignment.topLeft,
                            end: Alignment.bottomRight,
                          ),
                          borderRadius: BorderRadius.circular(24),
                        ),
                        child: Column(
                          children: [
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 16,
                                vertical: 10,
                              ),
                              decoration: BoxDecoration(
                                color: Colors.white,
                                borderRadius: BorderRadius.circular(18),
                              ),
                              child: Image.asset(
                                'assets/images/app_logo.png',
                                height: 82,
                                fit: BoxFit.contain,
                              ),
                            ),
                            const SizedBox(height: 14),
                            const Text(
                              'Attendence Mark',
                              style: TextStyle(
                                color: Colors.white,
                                fontSize: 23,
                                fontWeight: FontWeight.w800,
                                letterSpacing: 0.3,
                              ),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              needsInitialSetup
                                  ? 'First-Time Admin Setup'
                                  : 'Employee Attendance & Salary Management',
                              style: TextStyle(
                                color: Colors.white.withValues(alpha: 0.85),
                                fontSize: 13,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 20),
                      Card(
                        child: Padding(
                          padding: const EdgeInsets.all(20),
                          child: needsInitialSetup
                              ? _buildSetupForm()
                              : _buildLoginForm(),
                        ),
                      ),
                      const SizedBox(height: 12),
                      TextButton.icon(
                        onPressed: widget.authViewModel.isLoading
                            ? null
                            : () async {
                                final msg = await widget.authViewModel
                                    .pullFromSupabaseAndRefresh();
                                if (context.mounted) {
                                  ScaffoldMessenger.of(context).showSnackBar(
                                    SnackBar(content: Text(msg)),
                                  );
                                }
                              },
                        icon: const Icon(Icons.cloud_download_outlined),
                        label: Text(
                          needsInitialSetup
                              ? 'Already have data? Restore from Supabase'
                              : 'Sync Employees & Data from Supabase',
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _buildSetupForm() {
    return Form(
      key: _formKey,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Text(
            'Create your Admin account to get started. You can add employees, company address, and optional contact details inside.',
            style: TextStyle(fontSize: 13, color: Colors.grey),
          ),
          const SizedBox(height: 16),
          TextFormField(
            controller: _companyController,
            decoration: const InputDecoration(
              labelText: 'Company Name',
              prefixIcon: Icon(Icons.business_outlined),
            ),
          ),
          const SizedBox(height: 12),
          TextFormField(
            controller: _adminIdController,
            decoration: const InputDecoration(
              labelText: 'Admin ID (used for login)',
              hintText: 'e.g. ADM001',
              prefixIcon: Icon(Icons.badge_outlined),
            ),
            validator: (v) =>
                (v == null || v.trim().isEmpty) ? 'Required' : null,
          ),
          const SizedBox(height: 12),
          TextFormField(
            controller: _adminNameController,
            decoration: const InputDecoration(
              labelText: 'Full Name',
              prefixIcon: Icon(Icons.person_outline),
            ),
            validator: (v) =>
                (v == null || v.trim().isEmpty) ? 'Required' : null,
          ),
          const SizedBox(height: 12),
          TextFormField(
            controller: _setupPasswordController,
            obscureText: _obscurePassword,
            decoration: InputDecoration(
              labelText: 'Password (min 6 characters)',
              prefixIcon: const Icon(Icons.lock_outline),
              suffixIcon: IconButton(
                onPressed: () {
                  setState(() => _obscurePassword = !_obscurePassword);
                },
                icon: Icon(
                  _obscurePassword
                      ? Icons.visibility_outlined
                      : Icons.visibility_off_outlined,
                ),
              ),
            ),
            validator: (v) =>
                (v == null || v.length < 6) ? 'Minimum 6 characters' : null,
          ),
          const SizedBox(height: 12),
          TextFormField(
            controller: _recoveryPinController,
            keyboardType: TextInputType.number,
            decoration: const InputDecoration(
              labelText: 'Recovery PIN (for password reset)',
              prefixIcon: Icon(Icons.pin_outlined),
            ),
          ),
          const SizedBox(height: 18),
          ElevatedButton(
            key: const Key('setup_admin_button'),
            onPressed:
                widget.authViewModel.isLoading ? null : _submitInitialSetup,
            child: widget.authViewModel.isLoading
                ? const SizedBox(
                    height: 20,
                    width: 20,
                    child: CircularProgressIndicator(
                      strokeWidth: 2.2,
                      color: Colors.white,
                    ),
                  )
                : const Text('Create Admin Account & Start'),
          ),
        ],
      ),
    );
  }

  Widget _buildLoginForm() {
    return Form(
      key: _formKey,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SegmentedButton<bool>(
            segments: const [
              ButtonSegment(
                value: false,
                label: Text('Employee'),
                icon: Icon(Icons.person_outline),
              ),
              ButtonSegment(
                value: true,
                label: Text('Admin Panel'),
                icon: Icon(Icons.admin_panel_settings_outlined),
              ),
            ],
            selected: {_adminMode},
            onSelectionChanged: (val) {
              setState(() => _adminMode = val.first);
            },
          ),
          const SizedBox(height: 18),
          TextFormField(
            key: const Key('login_id_field'),
            controller: _identifierController,
            decoration: const InputDecoration(
              labelText: 'Employee / Admin ID',
              hintText: 'Enter your ID (e.g. ADM001 or EMP001)',
              prefixIcon: Icon(Icons.badge_outlined),
            ),
            textInputAction: TextInputAction.next,
            validator: (v) =>
                (v == null || v.trim().isEmpty) ? 'Required' : null,
          ),
          const SizedBox(height: 14),
          TextFormField(
            key: const Key('login_password_field'),
            controller: _passwordController,
            obscureText: _obscurePassword,
            decoration: InputDecoration(
              labelText: 'Password',
              prefixIcon: const Icon(Icons.lock_outline),
              suffixIcon: IconButton(
                onPressed: () {
                  setState(() {
                    _obscurePassword = !_obscurePassword;
                  });
                },
                icon: Icon(
                  _obscurePassword
                      ? Icons.visibility_outlined
                      : Icons.visibility_off_outlined,
                ),
              ),
            ),
            onFieldSubmitted: (_) => _submitLogin(),
            validator: (v) => (v == null || v.isEmpty) ? 'Required' : null,
          ),
          const SizedBox(height: 8),
          Align(
            alignment: Alignment.centerRight,
            child: TextButton(
              onPressed: () {
                Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: widget.onOpenForgotPassword,
                  ),
                );
              },
              child: const Text('Forgot Password?'),
            ),
          ),
          const SizedBox(height: 6),
          ElevatedButton(
            key: const Key('login_submit_button'),
            onPressed: widget.authViewModel.isLoading ? null : _submitLogin,
            child: widget.authViewModel.isLoading
                ? const SizedBox(
                    height: 20,
                    width: 20,
                    child: CircularProgressIndicator(
                      strokeWidth: 2.2,
                      color: Colors.white,
                    ),
                  )
                : Text(
                    _adminMode ? 'Sign In to Admin Panel' : 'Sign In',
                  ),
          ),
        ],
      ),
    );
  }
}
