import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../../../app_services.dart';
import '../../../domain/models/company_settings.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/formatters.dart';
import '../../core/widgets/status_badge.dart';
import '../../core/widgets/sync_status_pill.dart';
import '../admin/admin_dashboard_screen.dart';
import '../auth/auth_view_model.dart';

/// Employee profile with manual detail entry (address, email, phone), photo, theme, sync & logout.
class ProfileScreen extends StatefulWidget {
  const ProfileScreen({
    super.key,
    required this.services,
    required this.authViewModel,
  });

  final AppServices services;
  final AuthViewModel authViewModel;

  @override
  State<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends State<ProfileScreen> {
  CompanySettings? _companySettings;

  @override
  void initState() {
    super.initState();
    _loadCompany();
  }

  Future<void> _loadCompany() async {
    final s = await widget.services.companyRepository.getSettings();
    if (mounted) setState(() => _companySettings = s);
  }

  Future<void> _pickProfilePhoto() async {
    final user = widget.authViewModel.currentUser;
    if (user == null) return;
    final picker = ImagePicker();
    final picked = await picker.pickImage(
      source: ImageSource.gallery,
      maxWidth: 600,
      imageQuality: 85,
    );
    if (picked == null) return;

    final appDir = await getApplicationDocumentsDirectory();
    final photosDir = Directory(p.join(appDir.path, 'profile_photos'));
    if (!await photosDir.exists()) {
      await photosDir.create(recursive: true);
    }
    final ext = p.extension(picked.path).toLowerCase();
    final dest = File(
      p.join(photosDir.path, '${user.id}$ext'),
    );
    await File(picked.path).copy(dest.path);

    await widget.services.employeeRepository.updateEmployee(
      actor: user,
      updated: user.copyWith(photoPath: dest.path),
    );
    final mime = ext == '.png'
        ? 'image/png'
        : (ext == '.webp' ? 'image/webp' : 'image/jpeg');
    await widget.services.syncService.tryBestEffortBucketUpload(
      objectPath: 'profile-photos/${user.id}$ext',
      bytes: await dest.readAsBytes(),
      contentType: mime,
    );
    await widget.authViewModel.refreshCurrentUser();
    widget.services.notifyDataChanged();
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Profile photo updated.'),
          backgroundColor: AppTheme.presentGreen,
        ),
      );
    }
  }

  Future<void> _openManualProfileEntry() async {
    final user = widget.authViewModel.currentUser;
    if (user == null) return;

    final nameCtrl = TextEditingController(text: user.fullName);
    final emailCtrl = TextEditingController(text: user.email);
    final phoneCtrl = TextEditingController(text: user.phone);
    final addressCtrl = TextEditingController(text: user.address);
    final companyNameCtrl = TextEditingController(
      text: _companySettings?.companyName ?? '',
    );
    final companyAddressCtrl = TextEditingController(
      text: _companySettings?.companyAddress ?? '',
    );

    final saved = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      builder: (context) {
        return SafeArea(
          top: false,
          child: Padding(
            padding: EdgeInsets.only(
              left: 20,
              right: 20,
              top: 20,
              bottom: MediaQuery.of(context).viewInsets.bottom + 24,
            ),
            child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Text(
                  'Edit Personal Details',
                  style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
                ),
                const SizedBox(height: 12),
                TextField(
                  key: const Key('profile_edit_name'),
                  controller: nameCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Full Name',
                    prefixIcon: Icon(Icons.person_outline),
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  key: const Key('profile_edit_email'),
                  controller: emailCtrl,
                  keyboardType: TextInputType.emailAddress,
                  decoration: const InputDecoration(
                    labelText: 'Email Address (Optional)',
                    hintText: 'name@company.com',
                    prefixIcon: Icon(Icons.email_outlined),
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  key: const Key('profile_edit_phone'),
                  controller: phoneCtrl,
                  keyboardType: TextInputType.phone,
                  decoration: const InputDecoration(
                    labelText: 'Phone Number (Optional)',
                    hintText: '+91 98765 43210',
                    prefixIcon: Icon(Icons.phone_outlined),
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  key: const Key('profile_edit_address'),
                  controller: addressCtrl,
                  maxLines: 2,
                  decoration: const InputDecoration(
                    labelText: 'Home Address (Optional)',
                    hintText: 'Enter street, city, state, PIN',
                    prefixIcon: Icon(Icons.home_outlined),
                  ),
                ),
                if (user.isAdmin && _companySettings != null) ...[
                  const Divider(height: 24),
                  const Text(
                    'Company Details',
                    style: TextStyle(fontWeight: FontWeight.w800),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: companyNameCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Company Name',
                      prefixIcon: Icon(Icons.business_outlined),
                    ),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: companyAddressCtrl,
                    maxLines: 2,
                    decoration: const InputDecoration(
                      labelText: 'Company Address',
                      prefixIcon: Icon(Icons.location_on_outlined),
                    ),
                  ),
                ],
                const SizedBox(height: 16),
                ElevatedButton(
                  key: const Key('profile_save_button'),
                  onPressed: () async {
                    try {
                      await widget.services.employeeRepository.updateEmployee(
                        actor: user,
                        updated: user.copyWith(
                          fullName: nameCtrl.text.trim().isEmpty
                              ? user.fullName
                              : nameCtrl.text.trim(),
                          email: emailCtrl.text.trim().toLowerCase(),
                          phone: phoneCtrl.text.trim(),
                          address: addressCtrl.text.trim(),
                        ),
                      );
                      if (user.isAdmin && _companySettings != null) {
                        await widget.services.companyRepository.updateSettings(
                          actor: user,
                          updated: _companySettings!.copyWith(
                            companyName: companyNameCtrl.text.trim().isEmpty
                                ? _companySettings!.companyName
                                : companyNameCtrl.text.trim(),
                            companyAddress: companyAddressCtrl.text.trim(),
                          ),
                        );
                      }
                      await widget.authViewModel.refreshCurrentUser();
                      await _loadCompany();
                      widget.services.notifyDataChanged();
                      if (context.mounted) Navigator.pop(context, true);
                    } catch (e) {
                      if (context.mounted) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(
                            content: Text(e.toString()),
                            backgroundColor: AppTheme.absentRed,
                          ),
                        );
                      }
                    }
                  },
                  child: const Text('Save Details'),
                ),
              ],
            ),
          ),
        ),
        );
      },
    );

    if (saved == true && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Profile details saved.'),
          backgroundColor: AppTheme.presentGreen,
        ),
      );
    }
  }

  Future<void> _exportBackup() async {
    final user = widget.authViewModel.currentUser;
    if (user == null) return;
    try {
      final file = await widget.services.syncService.exportBackupFile(
        actor: user,
      );
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Backup saved: ${file.path}')),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Backup failed: $e')),
        );
      }
    }
  }

  Future<void> _restoreBackup() async {
    final user = widget.authViewModel.currentUser;
    if (user == null) return;
    try {
      final result = await FilePicker.platform.pickFiles(
        type: FileType.custom,
        allowedExtensions: ['json'],
      );
      if (result == null || result.files.single.path == null) return;
      final content = await File(result.files.single.path!).readAsString();
      final count = await widget.services.syncRepository.restoreBackupJson(
        actor: user,
        jsonContent: content,
      );
      widget.services.notifyDataChanged();
      await widget.authViewModel.refreshCurrentUser();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Restored $count record(s) successfully.'),
            backgroundColor: AppTheme.presentGreen,
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Restore failed: $e'),
            backgroundColor: AppTheme.absentRed,
          ),
        );
      }
    }
  }

  Future<void> _uploadBackupToBucket() async {
    final user = widget.authViewModel.currentUser;
    if (user == null) return;
    try {
      final path = await widget.services.syncService.uploadBackupToBucket(
        actor: user,
      );
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Uploaded backup to Supabase bucket: $path'),
            backgroundColor: AppTheme.presentGreen,
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Supabase bucket backup failed: $e'),
            backgroundColor: AppTheme.absentRed,
          ),
        );
      }
    }
  }

  Future<void> _restoreFromBucket() async {
    final user = widget.authViewModel.currentUser;
    if (user == null) return;
    try {
      final files = await widget.services.syncService.listBucketBackups();
      if (!mounted) return;
      if (files.isEmpty) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('No backup JSON files found in Supabase bucket.'),
          ),
        );
        return;
      }

      final pickedPath = await showDialog<String>(
        context: context,
        builder: (ctx) => SimpleDialog(
          title: const Text('Select Backup from Supabase Bucket'),
          children: files
              .map(
                (f) => SimpleDialogOption(
                  onPressed: () => Navigator.pop(ctx, f),
                  child: Text(f),
                ),
              )
              .toList(),
        ),
      );
      if (pickedPath == null) return;

      final restored = await widget.services.syncService.restoreBackupFromBucket(
        actor: user,
        objectPath: pickedPath,
      );
      widget.services.notifyDataChanged();
      await widget.authViewModel.refreshCurrentUser();
      await _loadCompany();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Restored $restored record(s) from $pickedPath.'),
            backgroundColor: AppTheme.presentGreen,
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Bucket restore failed: $e'),
            backgroundColor: AppTheme.absentRed,
          ),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([widget.authViewModel, widget.services]),
      builder: (context, _) {
        final user = widget.authViewModel.currentUser!;
        return Scaffold(
          appBar: AppBar(
            title: const Text('Profile & Settings'),
            actions: [
              Padding(
                padding: const EdgeInsets.only(right: 12),
                child: SyncStatusPill(syncService: widget.services.syncService),
              ),
            ],
          ),
          body: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(18),
                  child: Row(
                    children: [
                      Stack(
                        children: [
                          EmployeeAvatar(
                            initials: user.initials,
                            photoPath: user.photoPath,
                            radius: 34,
                          ),
                          Positioned(
                            bottom: 0,
                            right: 0,
                            child: InkWell(
                              onTap: _pickProfilePhoto,
                              child: const CircleAvatar(
                                radius: 13,
                                backgroundColor: AppTheme.greenAccent,
                                child: Icon(
                                  Icons.camera_alt,
                                  size: 14,
                                  color: Colors.white,
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(width: 16),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              user.fullName,
                              style: const TextStyle(
                                fontSize: 18,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              '${user.employeeCode} • ${user.designation}',
                              style: const TextStyle(fontSize: 13),
                            ),
                            Text(
                              '${user.department} • Joined ${AppFormatters.shortDate(user.joinedDate)}',
                              style: const TextStyle(
                                fontSize: 12,
                                color: Colors.grey,
                              ),
                            ),
                            const SizedBox(height: 6),
                            StatusBadge(
                              label: user.isAdmin ? 'Administrator' : 'Employee',
                              color: user.isAdmin
                                  ? AppTheme.navyPrimary
                                  : AppTheme.greenDark,
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 12),
              Card(
                child: Column(
                  children: [
                    ListTile(
                      leading: const Icon(Icons.person_pin_outlined),
                      title: const Text(
                        'Personal & Contact Info',
                        style: TextStyle(fontWeight: FontWeight.w800),
                      ),
                      trailing: TextButton.icon(
                        key: const Key('profile_edit_details_btn'),
                        onPressed: _openManualProfileEntry,
                        icon: const Icon(Icons.edit_outlined, size: 18),
                        label: const Text('Edit'),
                      ),
                    ),
                    const Divider(height: 1),
                    ListTile(
                      leading: const Icon(Icons.email_outlined),
                      title: const Text('Email'),
                      subtitle: Text(
                        user.email.isEmpty
                            ? 'Not added (Tap to enter manually)'
                            : user.email,
                      ),
                      onTap: _openManualProfileEntry,
                    ),
                    const Divider(height: 1),
                    ListTile(
                      leading: const Icon(Icons.phone_outlined),
                      title: const Text('Phone'),
                      subtitle: Text(
                        user.phone.isEmpty
                            ? 'Not added (Tap to enter manually)'
                            : user.phone,
                      ),
                      onTap: _openManualProfileEntry,
                    ),
                    const Divider(height: 1),
                    ListTile(
                      leading: const Icon(Icons.home_outlined),
                      title: const Text('Address'),
                      subtitle: Text(
                        user.address.isEmpty
                            ? 'Not added (Tap to enter manually)'
                            : user.address,
                      ),
                      onTap: _openManualProfileEntry,
                    ),
                    const Divider(height: 1),
                    ListTile(
                      leading: const Icon(Icons.business_outlined),
                      title: Text(
                        _companySettings?.companyName ?? 'Attendence Mark',
                      ),
                      subtitle: Text(
                        (_companySettings?.companyAddress ?? '').isEmpty
                            ? 'Company address not set'
                            : _companySettings!.companyAddress,
                      ),
                      onTap: user.isAdmin ? _openManualProfileEntry : null,
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'Appearance',
                        style: TextStyle(
                          fontWeight: FontWeight.w800,
                          fontSize: 15,
                        ),
                      ),
                      const SizedBox(height: 10),
                      SegmentedButton<ThemeMode>(
                        segments: const [
                          ButtonSegment(
                            value: ThemeMode.light,
                            label: Text('Light'),
                            icon: Icon(Icons.light_mode_outlined),
                          ),
                          ButtonSegment(
                            value: ThemeMode.dark,
                            label: Text('Dark'),
                            icon: Icon(Icons.dark_mode_outlined),
                          ),
                          ButtonSegment(
                            value: ThemeMode.system,
                            label: Text('Auto'),
                            icon: Icon(Icons.brightness_auto_outlined),
                          ),
                        ],
                        selected: {widget.services.themeMode},
                        onSelectionChanged: (val) {
                          widget.services.setThemeMode(val.first);
                        },
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 12),
              Card(
                child: Column(
                  children: [
                    if (user.isAdmin) ...[
                      ListTile(
                        leading: const Icon(
                          Icons.admin_panel_settings,
                          color: AppTheme.navyPrimary,
                        ),
                        title: const Text(
                          'Open Admin Panel',
                          style: TextStyle(fontWeight: FontWeight.w700),
                        ),
                        subtitle: const Text(
                          'Employees, salaries, leaves, reports & audit logs',
                        ),
                        trailing: const Icon(Icons.chevron_right),
                        onTap: () {
                          Navigator.of(context).push(
                            MaterialPageRoute<void>(
                              builder: (_) => AdminDashboardScreen(
                                services: widget.services,
                                admin: user,
                              ),
                            ),
                          );
                        },
                      ),
                      const Divider(height: 1),
                    ],
                    ListTile(
                      leading: const Icon(Icons.sync_outlined),
                      title: const Text('Sync Queue to Supabase Now'),
                      subtitle: Text(
                        widget.services.syncService.lastStatusMessage,
                      ),
                      onTap: () async {
                        final res =
                            await widget.services.syncService.syncNow();
                        if (context.mounted) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(content: Text(res.message)),
                          );
                        }
                      },
                    ),
                    const Divider(height: 1),
                    ListTile(
                      leading: const Icon(Icons.cloud_sync_outlined),
                      title: const Text('Push & Pull Supabase Data'),
                      subtitle: Text(
                        'Bucket: ${_companySettings?.supabaseBucket ?? 'attendence-mark-files'}',
                      ),
                      onTap: () async {
                        final res = await widget.services.syncService
                            .pullAndSyncSupabase();
                        widget.services.notifyDataChanged();
                        await widget.authViewModel.refreshCurrentUser();
                        await _loadCompany();
                        if (context.mounted) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(content: Text(res.message)),
                          );
                        }
                      },
                    ),
                    const Divider(height: 1),
                    ListTile(
                      leading: const Icon(Icons.cloud_upload_outlined),
                      title: const Text('Upload Backup to Supabase Bucket'),
                      subtitle: const Text(
                        'Save full JSON snapshot in attendence-mark-files',
                      ),
                      onTap: _uploadBackupToBucket,
                    ),
                    const Divider(height: 1),
                    ListTile(
                      leading: const Icon(Icons.notifications_active_outlined),
                      title: const Text('Send Test OUT Reminder'),
                      subtitle: const Text(
                        'Verify local reminder notification delivery',
                      ),
                      onTap: () async {
                        await widget.services.notificationService
                            .showNotification(
                          title: 'Attendence Mark Reminder',
                          body:
                              'Remember to Mark OUT when you finish your work session.',
                        );
                        if (context.mounted) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            const SnackBar(
                              content: Text('Test notification dispatched.'),
                            ),
                          );
                        }
                      },
                    ),
                    const Divider(height: 1),
                    ListTile(
                      leading: const Icon(Icons.backup_outlined),
                      title: const Text('Backup Data (JSON)'),
                      subtitle: const Text('Save & share local database backup'),
                      onTap: _exportBackup,
                    ),
                    if (user.isAdmin) ...[
                      const Divider(height: 1),
                      ListTile(
                        leading: const Icon(Icons.restore_outlined),
                        title: const Text('Restore Data from Backup'),
                        subtitle: const Text('Import JSON database backup'),
                        onTap: _restoreBackup,
                      ),
                      const Divider(height: 1),
                      ListTile(
                        leading: const Icon(Icons.cloud_download_outlined),
                        title: const Text('Restore from Supabase Bucket'),
                        subtitle: const Text(
                          'Pull JSON backup from attendence-mark-files',
                        ),
                        onTap: _restoreFromBucket,
                      ),
                      const Divider(height: 1),
                      ListTile(
                        leading: const Icon(
                          Icons.delete_sweep_outlined,
                          color: AppTheme.absentRed,
                        ),
                        title: const Text(
                          'Reset All Data (Clean Start)',
                          style: TextStyle(color: AppTheme.absentRed),
                        ),
                        subtitle: const Text(
                          'Remove all employees, punches & slips',
                        ),
                        onTap: () async {
                          final confirm = await showDialog<bool>(
                            context: context,
                            builder: (ctx) => AlertDialog(
                              title: const Text('Reset All Data?'),
                              content: const Text(
                                'This permanently clears all employees, attendance punches, leaves, and salary slips so you can start completely fresh.',
                              ),
                              actions: [
                                TextButton(
                                  onPressed: () => Navigator.pop(ctx, false),
                                  child: const Text('Cancel'),
                                ),
                                ElevatedButton(
                                  style: ElevatedButton.styleFrom(
                                    backgroundColor: AppTheme.absentRed,
                                  ),
                                  onPressed: () => Navigator.pop(ctx, true),
                                  child: const Text('Reset Everything'),
                                ),
                              ],
                            ),
                          );
                          if (confirm == true) {
                            await widget.services.database.clearAllData();
                            widget.services.notifyDataChanged();
                            await widget.authViewModel.logout();
                          }
                        },
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(height: 18),
              OutlinedButton.icon(
                style: OutlinedButton.styleFrom(
                  foregroundColor: AppTheme.absentRed,
                  side: const BorderSide(color: AppTheme.absentRed),
                  padding: const EdgeInsets.symmetric(vertical: 14),
                ),
                onPressed: () async {
                  await widget.authViewModel.logout();
                },
                icon: const Icon(Icons.logout),
                label: const Text(
                  'Logout',
                  style: TextStyle(fontWeight: FontWeight.w700),
                ),
              ),
              const SizedBox(height: 20),
            ],
          ),
        );
      },
    );
  }
}
