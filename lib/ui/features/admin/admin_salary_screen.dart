import 'package:flutter/material.dart';
import 'package:uuid/uuid.dart';

import '../../../app_services.dart';
import '../../../domain/models/company_settings.dart';
import '../../../domain/models/employee.dart';
import '../../../domain/models/salary_component.dart';
import '../../../domain/models/salary_slip.dart';
import '../../../domain/models/salary_structure.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/formatters.dart';
import '../salary/salary_slip_preview_screen.dart';

/// Admin payroll editor: edit salary components, PF/PT/Bonus, and generate monthly slips.
class AdminSalaryScreen extends StatefulWidget {
  const AdminSalaryScreen({
    super.key,
    required this.services,
    required this.admin,
  });

  final AppServices services;
  final Employee admin;

  @override
  State<AdminSalaryScreen> createState() => _AdminSalaryScreenState();
}

class _AdminSalaryScreenState extends State<AdminSalaryScreen> {
  final _uuid = const Uuid();
  List<Employee> _employees = const [];
  Map<String, SalaryStructure> _structures = const {};
  Map<String, SalarySlip> _estimates = const {};
  CompanySettings? _settings;
  int _year = DateTime.now().year;
  int _month = DateTime.now().month;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    final settings = await widget.services.companyRepository.getSettings();
    final emps = await widget.services.employeeRepository.getEmployees(
      actor: widget.admin,
      includeInactive: false,
    );
    final structs = <String, SalaryStructure>{};
    final ests = <String, SalarySlip>{};
    for (final emp in emps) {
      structs[emp.id] = await widget.services.salaryRepository.getSalaryStructure(
        actor: widget.admin,
        employeeId: emp.id,
      );
      ests[emp.id] = await widget.services.salaryRepository.estimateMonthlySalary(
        actor: widget.admin,
        employeeId: emp.id,
        year: _year,
        month: _month,
      );
    }
    if (!mounted) return;
    setState(() {
      _settings = settings;
      _employees = emps;
      _structures = structs;
      _estimates = ests;
      _loading = false;
    });
  }

  Future<void> _batchGenerate() async {
    final slips = await widget.services.salaryRepository.generateAllSlipsForMonth(
      actor: widget.admin,
      year: _year,
      month: _month,
    );
    widget.services.notifyDataChanged();
    await _load();
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Generated ${slips.length} official salary slip(s) for ${AppFormatters.monthYear(_year, _month)}.',
          ),
          backgroundColor: AppTheme.presentGreen,
        ),
      );
    }
  }

  Future<void> _editEmployeeSalary(Employee employee) async {
    var structure = _structures[employee.id]!;
    final basicCtrl = TextEditingController(text: '${structure.basicSalary}');
    final pfAmountCtrl = TextEditingController(
      text: structure.pfAmount.toStringAsFixed(0),
    );
    final otherCtrl =
        TextEditingController(text: '${structure.otherAllowances}');
    final ptCtrl = TextEditingController(text: '${structure.ptAmount}');
    final pfRateCtrl = TextEditingController(text: '${structure.pfRatePercent}');
    final pfCapCtrl = TextEditingController(text: '${structure.pfWageCap}');
    final bonusCtrl = TextEditingController(text: '${structure.bonusAmount}');
    var pfEnabled = structure.pfEnabled;
    var pfCapEnabled = structure.pfCapEnabled;
    var pfCustomAmount = structure.pfCustomAmount;
    var bonusEnabled = structure.bonusEnabled;
    var components = [...structure.components];

    SalaryStructure buildDraft() {
      return structure.copyWith(
        basicSalary: double.tryParse(basicCtrl.text) ?? 0,
        otherAllowances: double.tryParse(otherCtrl.text) ?? 0,
        ptAmount: double.tryParse(ptCtrl.text) ?? 0,
        pfEnabled: pfEnabled,
        pfRatePercent: double.tryParse(pfRateCtrl.text) ?? 12,
        pfWageCap: double.tryParse(pfCapCtrl.text) ?? 15000,
        pfCapEnabled: pfCapEnabled,
        pfCustomAmount: pfCustomAmount,
        clearPfCustomAmount: pfCustomAmount == null,
        bonusEnabled: bonusEnabled,
        bonusAmount: double.tryParse(bonusCtrl.text) ?? 0,
        components: components,
      );
    }

    Future<void> openComponentDialog({
      SalaryComponent? existing,
      required StateSetter setModalState,
    }) async {
      final nameCtrl = TextEditingController(text: existing?.name ?? '');
      final amtCtrl = TextEditingController(
        text: existing != null ? '${existing.amountOrPercent}' : '',
      );
      var type = existing?.type ?? SalaryComponentType.earning;
      var mode = existing?.calcMode ?? ComponentCalcMode.fixed;

      final result = await showDialog<SalaryComponent>(
        context: context,
        builder: (context) => StatefulBuilder(
          builder: (context, setDlgState) => AlertDialog(
            title: Text(existing == null ? 'Add Component' : 'Edit Component'),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  TextField(
                    controller: nameCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Component Name',
                      hintText: 'e.g. Medical Allowance / Loan EMI',
                    ),
                  ),
                  const SizedBox(height: 10),
                  DropdownButtonFormField<SalaryComponentType>(
                    initialValue: type,
                    decoration: const InputDecoration(labelText: 'Type'),
                    items: SalaryComponentType.values
                        .map((t) => DropdownMenuItem(value: t, child: Text(t.label)))
                        .toList(),
                    onChanged: (v) {
                      if (v != null) setDlgState(() => type = v);
                    },
                  ),
                  const SizedBox(height: 10),
                  DropdownButtonFormField<ComponentCalcMode>(
                    initialValue: mode,
                    decoration: const InputDecoration(labelText: 'Calculation'),
                    items: ComponentCalcMode.values
                        .map((m) => DropdownMenuItem(value: m, child: Text(m.label)))
                        .toList(),
                    onChanged: (v) {
                      if (v != null) setDlgState(() => mode = v);
                    },
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: amtCtrl,
                    keyboardType: TextInputType.number,
                    decoration: InputDecoration(
                      labelText:
                          mode == ComponentCalcMode.fixed ? 'Amount (₹)' : 'Percent (%)',
                    ),
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context),
                child: const Text('Cancel'),
              ),
              ElevatedButton(
                onPressed: () {
                  final val = double.tryParse(amtCtrl.text) ?? 0;
                  if (nameCtrl.text.trim().isEmpty) return;
                  Navigator.pop(
                    context,
                    SalaryComponent(
                      id: existing?.id ?? _uuid.v4(),
                      employeeId: employee.id,
                      name: nameCtrl.text.trim(),
                      type: type,
                      calcMode: mode,
                      amountOrPercent: val,
                      isEnabled: true,
                      sortOrder: existing?.sortOrder ?? components.length + 1,
                      updatedAt: DateTime.now(),
                    ),
                  );
                },
                child: const Text('Save'),
              ),
            ],
          ),
        ),
      );

      if (result != null) {
        await widget.services.salaryRepository.upsertComponent(
          actor: widget.admin,
          component: result,
          isNew: existing == null,
        );
        setModalState(() {
          final idx = components.indexWhere((c) => c.id == result.id);
          if (idx >= 0) {
            components[idx] = result;
          } else {
            components.add(result);
          }
        });
      }
    }

    final saved = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      builder: (context) {
        return StatefulBuilder(
          builder: (context, setModalState) {
            final draft = buildDraft();
            return DraggableScrollableSheet(
              expand: false,
              initialChildSize: 0.9,
              maxChildSize: 0.95,
              builder: (context, scrollCtrl) {
                return ListView(
                  controller: scrollCtrl,
                  padding: EdgeInsets.fromLTRB(
                    20,
                    20,
                    20,
                    24 + MediaQuery.of(context).padding.bottom,
                  ),
                  children: [
                    Text(
                      'Edit Salary: ${employee.fullName} (${employee.employeeCode})',
                      style: const TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      'Live Gross: ${AppFormatters.currency(draft.grossSalary)}  •  PF: ${AppFormatters.currency(draft.pfAmount)}  •  PT: ${AppFormatters.currency(draft.ptAmount)}',
                      style: const TextStyle(
                        color: AppTheme.greenDark,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 14),
                    TextField(
                      controller: basicCtrl,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(labelText: 'Basic Salary (₹)'),
                      onChanged: (_) {
                        setModalState(() {
                          if (pfCustomAmount == null) {
                            pfAmountCtrl.text =
                                buildDraft().pfAmount.toStringAsFixed(0);
                          }
                        });
                      },
                    ),
                    const SizedBox(height: 10),
                    TextField(
                      controller: pfAmountCtrl,
                      keyboardType: TextInputType.number,
                      decoration: InputDecoration(
                        labelText: 'PF Amount (₹)',
                        helperText: pfCustomAmount != null
                            ? 'Custom fixed monthly PF amount'
                            : 'Auto-calculated (${pfRateCtrl.text}% rule) — type to override',
                        suffixIcon: pfCustomAmount != null
                            ? TextButton(
                                onPressed: () {
                                  setModalState(() {
                                    pfCustomAmount = null;
                                    pfEnabled = true;
                                    pfAmountCtrl.text = buildDraft()
                                        .pfAmount
                                        .toStringAsFixed(0);
                                  });
                                },
                                child: const Text('Auto'),
                              )
                            : null,
                      ),
                      onChanged: (val) {
                        setModalState(() {
                          final parsed = double.tryParse(val.trim()) ?? 0;
                          pfCustomAmount = parsed;
                          pfEnabled = parsed > 0;
                        });
                      },
                    ),
                    const SizedBox(height: 10),
                    TextField(
                      controller: otherCtrl,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(labelText: 'Other Allowances (₹)'),
                      onChanged: (_) => setModalState(() {}),
                    ),
                    const SizedBox(height: 10),
                    TextField(
                      controller: ptCtrl,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(
                        labelText: 'Professional Tax PT (Default ₹200)',
                      ),
                      onChanged: (_) => setModalState(() {}),
                    ),
                    const Divider(height: 24),
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text('Provident Fund (PF) Enabled'),
                      subtitle: Text('Monthly PF: ${AppFormatters.currency(draft.pfAmount)}'),
                      value: pfEnabled,
                      onChanged: (v) {
                        setModalState(() {
                          pfEnabled = v;
                          if (!v) {
                            pfCustomAmount = 0;
                            pfAmountCtrl.text = '0';
                          } else {
                            pfCustomAmount = null;
                            pfAmountCtrl.text =
                                buildDraft().pfAmount.toStringAsFixed(0);
                          }
                        });
                      },
                    ),
                    if (pfEnabled) ...[
                      Row(
                        children: [
                          Expanded(
                            child: TextField(
                              controller: pfRateCtrl,
                              keyboardType: TextInputType.number,
                              decoration: const InputDecoration(labelText: 'PF Rate (%)'),
                              onChanged: (_) {
                                setModalState(() {
                                  pfCustomAmount = null;
                                  pfAmountCtrl.text =
                                      buildDraft().pfAmount.toStringAsFixed(0);
                                });
                              },
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: TextField(
                              controller: pfCapCtrl,
                              keyboardType: TextInputType.number,
                              decoration: const InputDecoration(
                                labelText: 'Statutory Wage Cap (₹)',
                              ),
                              onChanged: (_) {
                                setModalState(() {
                                  pfCustomAmount = null;
                                  pfAmountCtrl.text =
                                      buildDraft().pfAmount.toStringAsFixed(0);
                                });
                              },
                            ),
                          ),
                        ],
                      ),
                      SwitchListTile(
                        contentPadding: EdgeInsets.zero,
                        title: const Text('Apply Statutory Wage Cap (₹15,000)'),
                        value: pfCapEnabled,
                        onChanged: (v) {
                          setModalState(() {
                            pfCapEnabled = v;
                            pfCustomAmount = null;
                            pfAmountCtrl.text =
                                buildDraft().pfAmount.toStringAsFixed(0);
                          });
                        },
                      ),
                    ],
                    const Divider(height: 24),
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text('Enable Bonus'),
                      subtitle: const Text('Disabled by default (₹0)'),
                      value: bonusEnabled,
                      onChanged: (v) => setModalState(() => bonusEnabled = v),
                    ),
                    if (bonusEnabled)
                      TextField(
                        controller: bonusCtrl,
                        keyboardType: TextInputType.number,
                        decoration: const InputDecoration(labelText: 'Bonus Amount (₹)'),
                        onChanged: (_) => setModalState(() {}),
                      ),
                    const Divider(height: 24),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        const Text(
                          'Custom Salary Components',
                          style: TextStyle(fontWeight: FontWeight.w800),
                        ),
                        TextButton.icon(
                          onPressed: () => openComponentDialog(
                            setModalState: setModalState,
                          ),
                          icon: const Icon(Icons.add),
                          label: const Text('Add'),
                        ),
                      ],
                    ),
                    ...components.map(
                      (c) => ListTile(
                        dense: true,
                        contentPadding: EdgeInsets.zero,
                        title: Text('${c.name} (${c.type.label})'),
                        subtitle: Text(
                          '${c.calcMode.label}: ${c.amountOrPercent} → ${AppFormatters.currency(c.computeAmount(basicSalary: draft.basicSalary, baseGross: draft.baseGross))}',
                        ),
                        trailing: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            IconButton(
                              icon: const Icon(Icons.edit_outlined, size: 20),
                              onPressed: () => openComponentDialog(
                                existing: c,
                                setModalState: setModalState,
                              ),
                            ),
                            IconButton(
                              icon: const Icon(
                                Icons.delete_outline,
                                size: 20,
                                color: AppTheme.absentRed,
                              ),
                              onPressed: () async {
                                await widget.services.salaryRepository
                                    .deleteComponent(
                                  actor: widget.admin,
                                  component: c,
                                );
                                setModalState(() {
                                  components.removeWhere((x) => x.id == c.id);
                                });
                              },
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 16),
                    ElevatedButton(
                      onPressed: () async {
                        await widget.services.salaryRepository
                            .updateSalaryStructure(
                          actor: widget.admin,
                          updated: buildDraft(),
                        );
                        widget.services.notifyDataChanged();
                        if (context.mounted) Navigator.pop(context, true);
                      },
                      child: const Text('Save Salary Structure'),
                    ),
                  ],
                );
              },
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
    final totalNet = _estimates.values.fold(0.0, (s, e) => s + e.netSalary);
    final totalPf = _estimates.values.fold(0.0, (s, e) => s + e.pfDeduction);
    final totalPt = _estimates.values.fold(0.0, (s, e) => s + e.ptDeduction);

    return Scaffold(
      appBar: AppBar(
        title: const Text('Salary & Payroll'),
        actions: [
          IconButton(
            tooltip: 'Previous Month',
            onPressed: () {
              final prev = DateTime(_year, _month - 1, 1);
              _year = prev.year;
              _month = prev.month;
              _load();
            },
            icon: const Icon(Icons.chevron_left),
          ),
          Center(
            child: Text(
              AppFormatters.monthYear(_year, _month),
              style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13),
            ),
          ),
          IconButton(
            tooltip: 'Next Month',
            onPressed: () {
              final next = DateTime(_year, _month + 1, 1);
              _year = next.year;
              _month = next.month;
              _load();
            },
            icon: const Icon(Icons.chevron_right),
          ),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.all(14),
              children: [
                Container(
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: AppTheme.navyPrimary,
                    borderRadius: BorderRadius.circular(18),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Monthly Expense • ${AppFormatters.monthYear(_year, _month)}',
                        style: TextStyle(
                          color: Colors.white.withValues(alpha: 0.8),
                          fontSize: 13,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        AppFormatters.currency(totalNet),
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 26,
                          fontWeight: FontWeight.w900,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        'Total PF: ${AppFormatters.currency(totalPf)}  •  Total PT: ${AppFormatters.currency(totalPt)}',
                        style: TextStyle(
                          color: Colors.white.withValues(alpha: 0.85),
                          fontSize: 12.5,
                        ),
                      ),
                      const SizedBox(height: 12),
                      SizedBox(
                        width: double.infinity,
                        child: ElevatedButton.icon(
                          style: ElevatedButton.styleFrom(
                            backgroundColor: AppTheme.greenAccent,
                            foregroundColor: Colors.white,
                          ),
                          onPressed: _batchGenerate,
                          icon: const Icon(Icons.receipt_long),
                          label: const Text('Generate All Monthly Salary Slips'),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 14),
                if (_settings != null)
                  Card(
                    margin: const EdgeInsets.only(bottom: 14),
                    child: Padding(
                      padding: const EdgeInsets.all(14),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            'Salary & Deduction Rules',
                            style: TextStyle(fontWeight: FontWeight.w800),
                          ),
                          const SizedBox(height: 8),
                          DropdownButtonFormField<AbsentDeductionMode>(
                            isExpanded: true,
                            initialValue: _settings!.absentDeductionMode,
                            decoration: const InputDecoration(
                              isDense: true,
                              labelText: 'Absent / Unpunch Rule',
                            ),
                            items: AbsentDeductionMode.values
                                .map(
                                  (m) => DropdownMenuItem(
                                    value: m,
                                    child: Text(m.label),
                                  ),
                                )
                                .toList(),
                            onChanged: (v) async {
                              if (v == null) return;
                              await widget.services.companyRepository
                                  .updateSettings(
                                actor: widget.admin,
                                updated: _settings!.copyWith(
                                  absentDeductionMode: v,
                                ),
                              );
                              widget.services.notifyDataChanged();
                              await _load();
                            },
                          ),
                          const SizedBox(height: 10),
                          DropdownButtonFormField<PfDeductionBasis>(
                            isExpanded: true,
                            initialValue: _settings!.pfDeductionBasis,
                            decoration: const InputDecoration(
                              isDense: true,
                              labelText: 'PF Deduction Rule',
                            ),
                            items: PfDeductionBasis.values
                                .map(
                                  (m) => DropdownMenuItem(
                                    value: m,
                                    child: Text(m.label),
                                  ),
                                )
                                .toList(),
                            onChanged: (v) async {
                              if (v == null) return;
                              await widget.services.companyRepository
                                  .updateSettings(
                                actor: widget.admin,
                                updated: _settings!.copyWith(
                                  pfDeductionBasis: v,
                                ),
                              );
                              widget.services.notifyDataChanged();
                              await _load();
                            },
                          ),
                        ],
                      ),
                    ),
                  ),
                ..._employees.map((emp) {
                  final struct = _structures[emp.id]!;
                  final est = _estimates[emp.id]!;
                  return Card(
                    margin: const EdgeInsets.only(bottom: 10),
                    child: Padding(
                      padding: const EdgeInsets.all(14),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Expanded(
                                child: Text(
                                  '${emp.fullName} (${emp.employeeCode})',
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w800,
                                    fontSize: 15,
                                  ),
                                ),
                              ),
                              Text(
                                AppFormatters.currency(est.netSalary),
                                style: const TextStyle(
                                  fontWeight: FontWeight.w900,
                                  color: AppTheme.greenDark,
                                  fontSize: 15,
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 4),
                          Text(
                            'Gross: ${AppFormatters.currency(struct.grossSalary, showDecimals: false)} • Present: ${est.presentDays}d • Hours: ${AppFormatters.hoursMinutes(est.totalWorkingSeconds)}\nPT: ₹${est.ptDeduction.toInt()} • PF: ₹${est.pfDeduction.toInt()} • Absent: ${est.absentDays}d (-₹${est.absentDeduction.toInt()})',
                            style: const TextStyle(fontSize: 12.5, color: Colors.grey),
                          ),
                          const SizedBox(height: 10),
                          Row(
                            children: [
                              OutlinedButton.icon(
                                onPressed: () => _editEmployeeSalary(emp),
                                icon: const Icon(Icons.edit, size: 16),
                                label: const Text('Edit Salary'),
                              ),
                              const SizedBox(width: 8),
                              ElevatedButton.icon(
                                onPressed: () async {
                                  final slip = await widget
                                      .services.salaryRepository
                                      .generateAndSaveSlip(
                                    actor: widget.admin,
                                    employeeId: emp.id,
                                    year: _year,
                                    month: _month,
                                  );
                                  widget.services.notifyDataChanged();
                                  if (context.mounted && _settings != null) {
                                    Navigator.of(context).push(
                                      MaterialPageRoute<void>(
                                        builder: (_) => SalarySlipPreviewScreen(
                                          services: widget.services,
                                          settings: _settings!,
                                          employee: emp,
                                          slip: slip,
                                        ),
                                      ),
                                    );
                                  }
                                },
                                icon: const Icon(Icons.picture_as_pdf, size: 16),
                                label: const Text('Generate Slip'),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  );
                }),
              ],
            ),
    );
  }
}
