import 'package:flutter/material.dart';

import '../../../app_services.dart';
import '../../../domain/models/employee.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/status_badge.dart';

/// Admin Employee Directory with search, department filter, add/edit, deactivate, and delete.
class AdminEmployeesScreen extends StatefulWidget {
  const AdminEmployeesScreen({
    super.key,
    required this.services,
    required this.admin,
  });

  final AppServices services;
  final Employee admin;

  @override
  State<AdminEmployeesScreen> createState() => _AdminEmployeesScreenState();
}

class _AdminEmployeesScreenState extends State<AdminEmployeesScreen> {
  List<Employee> _employees = const [];
  List<String> _departments = const ['All'];
  String _selectedDepartment = 'All';
  String _query = '';
  bool _includeInactive = true;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    final depts = await widget.services.employeeRepository.getDepartments();
    final list = await widget.services.employeeRepository.getEmployees(
      actor: widget.admin,
      query: _query,
      department: _selectedDepartment,
      includeInactive: _includeInactive,
    );
    if (!mounted) return;
    setState(() {
      _departments = ['All', ...depts];
      if (!_departments.contains(_selectedDepartment)) {
        _selectedDepartment = 'All';
      }
      _employees = list;
      _loading = false;
    });
  }

  Future<void> _openEditor({Employee? existing}) async {
    final codeCtrl = TextEditingController(text: existing?.employeeCode ?? '');
    final nameCtrl = TextEditingController(text: existing?.fullName ?? '');
    final emailCtrl = TextEditingController(text: existing?.email ?? '');
    final phoneCtrl = TextEditingController(text: existing?.phone ?? '');
    final addressCtrl = TextEditingController(text: existing?.address ?? '');
    final deptCtrl = TextEditingController(text: existing?.department ?? 'General');
    final desigCtrl = TextEditingController(text: existing?.designation ?? 'Staff');
    final passCtrl = TextEditingController(text: existing == null ? 'emp123' : '');
    final basicCtrl = TextEditingController(text: '25000');
    final hraCtrl = TextEditingController(text: '10000');
    final otherCtrl = TextEditingController(text: '5000');
    var role = existing?.role ?? UserRole.employee;

    final saved = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      builder: (context) {
        return StatefulBuilder(
          builder: (context, setModalState) {
            return Padding(
              padding: EdgeInsets.only(
                left: 20,
                right: 20,
                top: 20,
                bottom: MediaQuery.of(context).viewInsets.bottom + 20,
              ),
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      existing == null ? 'Add New Employee' : 'Edit Employee',
                      style: const TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: codeCtrl,
                      enabled: existing == null,
                      decoration: const InputDecoration(labelText: 'Employee ID (e.g. EMP005)'),
                    ),
                    const SizedBox(height: 10),
                    TextField(
                      controller: nameCtrl,
                      decoration: const InputDecoration(labelText: 'Full Name'),
                    ),
                    const SizedBox(height: 10),
                    TextField(
                      controller: emailCtrl,
                      decoration: const InputDecoration(
                        labelText: 'Email (Optional)',
                      ),
                    ),
                    const SizedBox(height: 10),
                    TextField(
                      controller: phoneCtrl,
                      decoration: const InputDecoration(
                        labelText: 'Phone (Optional)',
                      ),
                    ),
                    const SizedBox(height: 10),
                    TextField(
                      controller: addressCtrl,
                      decoration: const InputDecoration(
                        labelText: 'Address (Optional)',
                      ),
                    ),
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: deptCtrl,
                            decoration: const InputDecoration(labelText: 'Department'),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: TextField(
                            controller: desigCtrl,
                            decoration: const InputDecoration(labelText: 'Designation'),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    DropdownButtonFormField<UserRole>(
                      initialValue: role,
                      decoration: const InputDecoration(labelText: 'Role'),
                      items: UserRole.values
                          .map((r) => DropdownMenuItem(
                                value: r,
                                child: Text(r.value.toUpperCase()),
                              ))
                          .toList(),
                      onChanged: (v) {
                        if (v != null) setModalState(() => role = v);
                      },
                    ),
                    if (existing == null) ...[
                      const SizedBox(height: 10),
                      TextField(
                        controller: passCtrl,
                        decoration: const InputDecoration(labelText: 'Initial Password'),
                      ),
                      const SizedBox(height: 10),
                      Row(
                        children: [
                          Expanded(
                            child: TextField(
                              controller: basicCtrl,
                              keyboardType: TextInputType.number,
                              decoration: const InputDecoration(labelText: 'Basic (₹)'),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: TextField(
                              controller: hraCtrl,
                              keyboardType: TextInputType.number,
                              decoration: const InputDecoration(labelText: 'HRA (₹)'),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: TextField(
                              controller: otherCtrl,
                              keyboardType: TextInputType.number,
                              decoration: const InputDecoration(labelText: 'Other (₹)'),
                            ),
                          ),
                        ],
                      ),
                    ],
                    const SizedBox(height: 16),
                    ElevatedButton(
                      onPressed: () async {
                        try {
                          if (existing == null) {
                            await widget.services.employeeRepository
                                .createEmployee(
                              actor: widget.admin,
                              employeeCode: codeCtrl.text,
                              fullName: nameCtrl.text,
                              email: emailCtrl.text,
                              phone: phoneCtrl.text,
                              address: addressCtrl.text,
                              department: deptCtrl.text,
                              designation: desigCtrl.text,
                              role: role,
                              password: passCtrl.text,
                              basicSalary:
                                  double.tryParse(basicCtrl.text) ?? 25000,
                              hra: double.tryParse(hraCtrl.text) ?? 10000,
                              otherAllowances:
                                  double.tryParse(otherCtrl.text) ?? 5000,
                            );
                          } else {
                            await widget.services.employeeRepository
                                .updateEmployee(
                              actor: widget.admin,
                              updated: existing.copyWith(
                                fullName: nameCtrl.text.trim(),
                                email: emailCtrl.text.trim(),
                                phone: phoneCtrl.text.trim(),
                                address: addressCtrl.text.trim(),
                                department: deptCtrl.text.trim(),
                                designation: desigCtrl.text.trim(),
                                role: role,
                              ),
                            );
                          }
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
                      child: Text(existing == null ? 'Create Employee' : 'Save Changes'),
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );

    if (saved == true) {
      await _load();
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Employees')),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _openEditor(),
        icon: const Icon(Icons.person_add),
        label: const Text('Add Employee'),
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              children: [
                TextField(
                  decoration: const InputDecoration(
                    hintText: 'Search by name, ID, department, designation...',
                    prefixIcon: Icon(Icons.search),
                  ),
                  onChanged: (v) {
                    _query = v;
                    _load();
                  },
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: DropdownButtonFormField<String>(
                        initialValue: _selectedDepartment,
                        decoration: const InputDecoration(
                          labelText: 'Department',
                          isDense: true,
                        ),
                        items: _departments
                            .map((d) => DropdownMenuItem(value: d, child: Text(d)))
                            .toList(),
                        onChanged: (v) {
                          if (v != null) {
                            _selectedDepartment = v;
                            _load();
                          }
                        },
                      ),
                    ),
                    const SizedBox(width: 10),
                    FilterChip(
                      label: const Text('Show Inactive'),
                      selected: _includeInactive,
                      onSelected: (v) {
                        _includeInactive = v;
                        _load();
                      },
                    ),
                  ],
                ),
              ],
            ),
          ),
          Expanded(
            child: _loading
                ? const Center(child: CircularProgressIndicator())
                : ListView.builder(
                    padding: const EdgeInsets.fromLTRB(12, 0, 12, 80),
                    itemCount: _employees.length,
                    itemBuilder: (context, index) {
                      final emp = _employees[index];
                      return Card(
                        margin: const EdgeInsets.only(bottom: 8),
                        child: ListTile(
                          leading: EmployeeAvatar(
                            initials: emp.initials,
                            photoPath: emp.photoPath,
                          ),
                          title: Row(
                            children: [
                              Expanded(
                                child: Text(
                                  '${emp.fullName} (${emp.employeeCode})',
                                  style: const TextStyle(fontWeight: FontWeight.w800),
                                ),
                              ),
                              if (!emp.isActive)
                                const StatusBadge(
                                  label: 'Inactive',
                                  color: AppTheme.absentRed,
                                ),
                            ],
                          ),
                          subtitle: Text(
                            '${emp.department} • ${emp.designation}\n${emp.email}',
                          ),
                          isThreeLine: true,
                          trailing: PopupMenuButton<String>(
                            onSelected: (action) async {
                              try {
                                if (action == 'edit') {
                                  await _openEditor(existing: emp);
                                } else if (action == 'toggle') {
                                  await widget.services.employeeRepository
                                      .setEmployeeActiveStatus(
                                    actor: widget.admin,
                                    employeeId: emp.id,
                                    isActive: !emp.isActive,
                                  );
                                  widget.services.notifyDataChanged();
                                  await _load();
                                } else if (action == 'delete') {
                                  await widget.services.employeeRepository
                                      .deleteEmployee(
                                    actor: widget.admin,
                                    employeeId: emp.id,
                                  );
                                  widget.services.notifyDataChanged();
                                  await _load();
                                }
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
                            itemBuilder: (_) => [
                              const PopupMenuItem(
                                value: 'edit',
                                child: Text('Edit Details'),
                              ),
                              PopupMenuItem(
                                value: 'toggle',
                                child: Text(emp.isActive ? 'Deactivate' : 'Activate'),
                              ),
                              const PopupMenuItem(
                                value: 'delete',
                                child: Text(
                                  'Delete Permanently',
                                  style: TextStyle(color: AppTheme.absentRed),
                                ),
                              ),
                            ],
                          ),
                        ),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }
}
