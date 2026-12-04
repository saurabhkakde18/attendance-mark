import 'dart:io';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../../../app_services.dart';
import '../../../domain/models/audit_log.dart';
import '../../../domain/models/company_settings.dart';
import '../../../domain/models/employee.dart';
import '../../../domain/models/holiday.dart';
import '../../../domain/use_cases/attendance_calculator.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/formatters.dart';

/// Admin company branding, holidays, weekly off, optional late-timing, sync & audit logs.
class AdminSettingsScreen extends StatefulWidget {
  const AdminSettingsScreen({
    super.key,
    required this.services,
    required this.admin,
  });

  final AppServices services;
  final Employee admin;

  @override
  State<AdminSettingsScreen> createState() => _AdminSettingsScreenState();
}

class _AdminSettingsScreenState extends State<AdminSettingsScreen>
    with SingleTickerProviderStateMixin {
  late final TabController _tabController;
  CompanySettings? _settings;
  List<Holiday> _holidays = const [];
  List<AuditLog> _logs = const [];
  bool _loading = true;

  final _companyNameCtrl = TextEditingController();
  final _companyAddrCtrl = TextEditingController();
  final _syncUrlCtrl = TextEditingController();
  final _supabaseUrlCtrl = TextEditingController();
  final _supabaseKeyCtrl = TextEditingController();
  final _supabaseBucketCtrl = TextEditingController();
  final _reminderHoursCtrl = TextEditingController();
  bool _supabaseBusy = false;
  String? _supabaseStatusMsg;
  bool? _supabaseStatusOk;

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 3, vsync: this);
    _load();
  }

  @override
  void dispose() {
    _tabController.dispose();
    _companyNameCtrl.dispose();
    _companyAddrCtrl.dispose();
    _syncUrlCtrl.dispose();
    _supabaseUrlCtrl.dispose();
    _supabaseKeyCtrl.dispose();
    _supabaseBucketCtrl.dispose();
    _reminderHoursCtrl.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    final s = await widget.services.companyRepository.getSettings();
    final h = await widget.services.companyRepository.getHolidays();
    final logs = await widget.services.auditRepository.getLogs(
      actor: widget.admin,
      limit: 100,
    );
    _companyNameCtrl.text = s.companyName;
    _companyAddrCtrl.text = s.companyAddress;
    _syncUrlCtrl.text = s.syncEndpoint;
    _supabaseUrlCtrl.text = s.supabaseUrl;
    _supabaseKeyCtrl.text = s.supabaseAnonKey;
    _supabaseBucketCtrl.text = s.supabaseBucket;
    _reminderHoursCtrl.text = '${s.outReminderHours}';
    if (!mounted) return;
    setState(() {
      _settings = s;
      _holidays = h;
      _logs = logs;
      _loading = false;
    });
  }

  Future<void> _pickLogo() async {
    final s = _settings;
    if (s == null) return;
    final picker = ImagePicker();
    final picked = await picker.pickImage(
      source: ImageSource.gallery,
      maxWidth: 600,
    );
    if (picked == null) return;
    final ext = p.extension(picked.path).toLowerCase();
    final dir = await getApplicationDocumentsDirectory();
    final dest = File(p.join(dir.path, 'company_logo$ext'));
    await File(picked.path).copy(dest.path);
    final updated = await widget.services.companyRepository.updateSettings(
      actor: widget.admin,
      updated: s.copyWith(logoPath: dest.path),
    );
    final mime = ext == '.png'
        ? 'image/png'
        : (ext == '.webp' ? 'image/webp' : 'image/jpeg');
    await widget.services.syncService.tryBestEffortBucketUpload(
      objectPath: 'company-logos/company_logo$ext',
      bytes: await dest.readAsBytes(),
      contentType: mime,
    );
    widget.services.notifyDataChanged();
    setState(() => _settings = updated);
  }

  Future<void> _saveCompanySettings() async {
    final s = _settings;
    if (s == null) return;
    final updated = await widget.services.companyRepository.updateSettings(
      actor: widget.admin,
      updated: s.copyWith(
        companyName: _companyNameCtrl.text.trim(),
        companyAddress: _companyAddrCtrl.text.trim(),
        syncEndpoint: _syncUrlCtrl.text.trim(),
        supabaseUrl: _supabaseUrlCtrl.text.trim(),
        supabaseAnonKey: _supabaseKeyCtrl.text.trim(),
        supabaseBucket: _supabaseBucketCtrl.text.trim(),
        outReminderHours: int.tryParse(_reminderHoursCtrl.text) ?? 10,
      ),
    );
    widget.services.notifyDataChanged();
    setState(() => _settings = updated);
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Company settings saved.'),
          backgroundColor: AppTheme.presentGreen,
        ),
      );
    }
    await _load();
  }

  Future<void> _runSupabaseAction(Future<void> Function() action) async {
    if (_supabaseBusy) return;
    setState(() => _supabaseBusy = true);
    try {
      await action();
    } finally {
      if (mounted) setState(() => _supabaseBusy = false);
    }
  }

  Future<void> _testSupabase() async {
    await _runSupabaseAction(() async {
      await _saveSupabaseFieldsOnly();
      final status = await widget.services.syncService.testSupabaseConnection();
      if (!mounted) return;
      setState(() {
        _supabaseStatusOk = status.ok;
        _supabaseStatusMsg = status.message;
      });
    });
  }

  Future<void> _saveSupabaseFieldsOnly() async {
    final s = _settings;
    if (s == null) return;
    final updated = await widget.services.companyRepository.updateSettings(
      actor: widget.admin,
      updated: s.copyWith(
        supabaseUrl: _supabaseUrlCtrl.text.trim(),
        supabaseAnonKey: _supabaseKeyCtrl.text.trim(),
        supabaseBucket: _supabaseBucketCtrl.text.trim(),
      ),
    );
    _settings = updated;
    widget.services.notifyDataChanged();
  }

  Future<void> _pushAllSupabase() async {
    await _runSupabaseAction(() async {
      await _saveSupabaseFieldsOnly();
      final res = await widget.services.syncService.pushAllToSupabase();
      if (!mounted) return;
      setState(() {
        _supabaseStatusOk = res.failedCount == 0;
        _supabaseStatusMsg = res.message;
      });
    });
  }

  Future<void> _pullSupabase() async {
    await _runSupabaseAction(() async {
      await _saveSupabaseFieldsOnly();
      final res = await widget.services.syncService.pullAndSyncSupabase();
      widget.services.notifyDataChanged();
      await _load();
      if (!mounted) return;
      setState(() {
        _supabaseStatusOk = res.failedCount == 0;
        _supabaseStatusMsg = res.message;
      });
    });
  }

  Future<void> _uploadBucketBackup() async {
    await _runSupabaseAction(() async {
      await _saveSupabaseFieldsOnly();
      try {
        final path = await widget.services.syncService.uploadBackupToBucket(
          actor: widget.admin,
        );
        if (!mounted) return;
        setState(() {
          _supabaseStatusOk = true;
          _supabaseStatusMsg =
              'Uploaded JSON backup to "${_supabaseBucketCtrl.text.trim()}/$path".';
        });
      } catch (e) {
        if (!mounted) return;
        setState(() {
          _supabaseStatusOk = false;
          _supabaseStatusMsg = 'Bucket upload failed: $e';
        });
      }
    });
  }

  Future<void> _addHoliday() async {
    DateTime pickedDate = DateTime.now();
    final titleCtrl = TextEditingController();
    final descCtrl = TextEditingController();

    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setDlgState) => AlertDialog(
          title: const Text('Add Holiday'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              OutlinedButton.icon(
                onPressed: () async {
                  final d = await showDatePicker(
                    context: context,
                    initialDate: pickedDate,
                    firstDate: DateTime(2024),
                    lastDate: DateTime(2030),
                  );
                  if (d != null) setDlgState(() => pickedDate = d);
                },
                icon: const Icon(Icons.date_range),
                label: Text(AppFormatters.shortDate(pickedDate)),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: titleCtrl,
                decoration: const InputDecoration(labelText: 'Holiday Title'),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: descCtrl,
                decoration: const InputDecoration(labelText: 'Description (Optional)'),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Cancel'),
            ),
            ElevatedButton(
              onPressed: () async {
                if (titleCtrl.text.trim().isEmpty) return;
                await widget.services.companyRepository.addHoliday(
                  actor: widget.admin,
                  holidayDate: AttendanceCalculator.toDateKey(pickedDate),
                  title: titleCtrl.text,
                  description: descCtrl.text,
                );
                widget.services.notifyDataChanged();
                if (context.mounted) Navigator.pop(context, true);
              },
              child: const Text('Add'),
            ),
          ],
        ),
      ),
    );
    if (ok == true) await _load();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Company, Holidays & Audit'),
        bottom: TabBar(
          controller: _tabController,
          labelColor: Colors.white,
          unselectedLabelColor: Colors.white70,
          indicatorColor: AppTheme.greenAccent,
          tabs: const [
            Tab(text: 'Company'),
            Tab(text: 'Holidays'),
            Tab(text: 'Audit Log'),
          ],
        ),
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : TabBarView(
              controller: _tabController,
              children: [
                _buildCompanyTab(),
                _buildHolidaysTab(),
                _buildAuditTab(),
              ],
            ),
    );
  }

  Widget _buildCompanyTab() {
    final s = _settings!;
    const weekdayLabels = {
      DateTime.monday: 'Mon',
      DateTime.tuesday: 'Tue',
      DateTime.wednesday: 'Wed',
      DateTime.thursday: 'Thu',
      DateTime.friday: 'Fri',
      DateTime.saturday: 'Sat',
      DateTime.sunday: 'Sun',
    };

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Container(
                      width: 56,
                      height: 56,
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(color: Colors.grey.shade300),
                        image: (s.logoPath != null && File(s.logoPath!).existsSync())
                            ? DecorationImage(
                                image: FileImage(File(s.logoPath!)),
                                fit: BoxFit.cover,
                              )
                            : null,
                      ),
                      child: (s.logoPath == null || !File(s.logoPath!).existsSync())
                          ? Padding(
                              padding: const EdgeInsets.all(4),
                              child: Image.asset(
                                'assets/images/app_logo.png',
                                fit: BoxFit.contain,
                              ),
                            )
                          : null,
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: _pickLogo,
                        icon: const Icon(Icons.image_outlined),
                        label: const Text('Change Company Logo'),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                TextField(
                  controller: _companyNameCtrl,
                  decoration: const InputDecoration(labelText: 'Company Name'),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: _companyAddrCtrl,
                  maxLines: 2,
                  decoration: const InputDecoration(labelText: 'Company Address'),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: _reminderHoursCtrl,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(
                    labelText: 'Forgotten Mark OUT Reminder (Hours)',
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: _syncUrlCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Optional Remote Sync Webhook/API URL',
                    hintText: 'Leave blank for offline-first local cloud mirror',
                  ),
                ),
                const SizedBox(height: 14),
                const Text(
                  'Weekly Off Days',
                  style: TextStyle(fontWeight: FontWeight.w800),
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 6,
                  children: weekdayLabels.entries.map((entry) {
                    final selected = s.weeklyOffDays.contains(entry.key);
                    return FilterChip(
                      label: Text(entry.value),
                      selected: selected,
                      onSelected: (v) {
                        final list = [...s.weeklyOffDays];
                        if (v && !list.contains(entry.key)) {
                          list.add(entry.key);
                        } else if (!v) {
                          list.remove(entry.key);
                        }
                        setState(() {
                          _settings = s.copyWith(weeklyOffDays: list);
                        });
                      },
                    );
                  }).toList(),
                ),
                const Divider(height: 24),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Optional Fixed Timing for Late Report'),
                  subtitle: const Text(
                    'Disabled by default — employees can punch IN/OUT anytime',
                  ),
                  value: s.fixedOfficeTimingEnabled,
                  onChanged: (v) {
                    setState(() {
                      _settings = s.copyWith(
                        fixedOfficeTimingEnabled: v,
                        officeStartMinutes: v ? (s.officeStartMinutes ?? 570) : null,
                        clearOfficeStartMinutes: !v,
                      );
                    });
                  },
                ),
                const SizedBox(height: 12),
                ElevatedButton(
                  onPressed: _saveCompanySettings,
                  child: const Text('Save Settings'),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 14),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    const Icon(Icons.cloud_done_outlined,
                        color: AppTheme.navyPrimary),
                    const SizedBox(width: 8),
                    const Expanded(
                      child: Text(
                        'Supabase Cloud & Storage Bucket',
                        style: TextStyle(
                          fontWeight: FontWeight.w800,
                          fontSize: 15,
                        ),
                      ),
                    ),
                    if (_supabaseBusy)
                      const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      ),
                  ],
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: _supabaseUrlCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Supabase Project URL',
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: _supabaseKeyCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Supabase Publishable Key',
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: _supabaseBucketCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Supabase Storage Bucket Name',
                    hintText: 'attendence-mark-files',
                  ),
                ),
                if (_supabaseStatusMsg != null) ...[
                  const SizedBox(height: 12),
                  Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: (_supabaseStatusOk == true
                              ? AppTheme.presentGreen
                              : AppTheme.holidayOrange)
                          .withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(
                        color: _supabaseStatusOk == true
                            ? AppTheme.presentGreen
                            : AppTheme.holidayOrange,
                      ),
                    ),
                    child: Text(
                      _supabaseStatusMsg!,
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: _supabaseStatusOk == true
                            ? AppTheme.presentGreen
                            : AppTheme.holidayOrange,
                      ),
                    ),
                  ),
                ],
                const SizedBox(height: 12),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    OutlinedButton.icon(
                      onPressed: _supabaseBusy ? null : _testSupabase,
                      icon: const Icon(Icons.wifi_tethering),
                      label: const Text('Test Connection'),
                    ),
                    ElevatedButton.icon(
                      onPressed: _supabaseBusy ? null : _pushAllSupabase,
                      icon: const Icon(Icons.cloud_upload_outlined),
                      label: const Text('Push All Data'),
                    ),
                    OutlinedButton.icon(
                      onPressed: _supabaseBusy ? null : _pullSupabase,
                      icon: const Icon(Icons.cloud_download_outlined),
                      label: const Text('Pull & Sync'),
                    ),
                    OutlinedButton.icon(
                      onPressed: _supabaseBusy ? null : _uploadBucketBackup,
                      icon: const Icon(Icons.folder_zip_outlined),
                      label: const Text('Backup to Bucket'),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildHolidaysTab() {
    return Scaffold(
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _addHoliday,
        icon: const Icon(Icons.add),
        label: const Text('Add Holiday'),
      ),
      body: ListView.builder(
        padding: const EdgeInsets.fromLTRB(14, 14, 14, 80),
        itemCount: _holidays.length,
        itemBuilder: (context, index) {
          final h = _holidays[index];
          return Card(
            margin: const EdgeInsets.only(bottom: 8),
            child: ListTile(
              leading: const CircleAvatar(
                backgroundColor: AppTheme.holidayOrange,
                child: Icon(Icons.celebration, color: Colors.white),
              ),
              title: Text(h.title, style: const TextStyle(fontWeight: FontWeight.w800)),
              subtitle: Text('${h.holidayDate} ${h.description.isNotEmpty ? '• ${h.description}' : ''}'),
              trailing: IconButton(
                icon: const Icon(Icons.delete_outline, color: AppTheme.absentRed),
                onPressed: () async {
                  await widget.services.companyRepository.deleteHoliday(
                    actor: widget.admin,
                    holidayId: h.id,
                  );
                  widget.services.notifyDataChanged();
                  await _load();
                },
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _buildAuditTab() {
    if (_logs.isEmpty) {
      return const Center(child: Text('No admin audit log entries yet.'));
    }
    return ListView.builder(
      padding: const EdgeInsets.all(14),
      itemCount: _logs.length,
      itemBuilder: (context, index) {
        final log = _logs[index];
        return Card(
          margin: const EdgeInsets.only(bottom: 8),
          child: ListTile(
            leading: const Icon(Icons.history_edu, color: AppTheme.navyPrimary),
            title: Text(log.summary, style: const TextStyle(fontWeight: FontWeight.w700)),
            subtitle: Text(
              'By ${log.actorName} • ${AppFormatters.shortDate(log.createdAt)} ${AppFormatters.time12h(log.createdAt)}${log.reason != null ? '\nReason: ${log.reason}' : ''}',
            ),
            isThreeLine: log.reason != null,
          ),
        );
      },
    );
  }
}
