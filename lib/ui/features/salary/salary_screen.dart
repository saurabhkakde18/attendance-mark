import 'package:flutter/material.dart';

import '../../../app_services.dart';
import '../../../domain/models/company_settings.dart';
import '../../../domain/models/employee.dart';
import '../../../domain/models/salary_slip.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/formatters.dart';
import 'salary_slip_preview_screen.dart';
import 'salary_view_model.dart';

/// Employee salary structure view, live monthly estimate, and historical PDF salary slips.
class SalaryScreen extends StatefulWidget {
  const SalaryScreen({
    super.key,
    required this.services,
    required this.employee,
  });

  final AppServices services;
  final Employee employee;

  @override
  State<SalaryScreen> createState() => _SalaryScreenState();
}

class _SalaryScreenState extends State<SalaryScreen> {
  late final SalaryViewModel _viewModel;

  @override
  void initState() {
    super.initState();
    _viewModel = SalaryViewModel(
      services: widget.services,
      employee: widget.employee,
    )..load();
  }

  @override
  void dispose() {
    _viewModel.dispose();
    super.dispose();
  }

  void _openSlip(SalarySlip slip) {
    final settings = _viewModel.settings;
    if (settings == null) return;
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => SalarySlipPreviewScreen(
          services: widget.services,
          settings: settings,
          employee: widget.employee,
          slip: slip,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Salary & Payslips')),
      body: ListenableBuilder(
        listenable: _viewModel,
        builder: (context, _) {
          if (_viewModel.isLoading) {
            return const Center(child: CircularProgressIndicator());
          }

          final est = _viewModel.currentEstimate;
          final structure = _viewModel.structure;

          return RefreshIndicator(
            onRefresh: _viewModel.load,
            child: ListView(
              padding: const EdgeInsets.all(16),
              children: [
                if (est != null) ...[
                  Container(
                    padding: const EdgeInsets.all(20),
                    decoration: BoxDecoration(
                      gradient: const LinearGradient(
                        colors: [AppTheme.navyPrimary, AppTheme.navySecondary],
                      ),
                      borderRadius: BorderRadius.circular(20),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '${AppFormatters.monthYear(est.year, est.month)} (Estimated)',
                          style: TextStyle(
                            color: Colors.white.withValues(alpha: 0.8),
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          AppFormatters.currency(est.netSalary),
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 30,
                            fontWeight: FontWeight.w900,
                          ),
                        ),
                        const SizedBox(height: 10),
                        Wrap(
                          spacing: 12,
                          runSpacing: 6,
                          children: [
                            _chip('Gross: ${AppFormatters.currency(est.grossSalary, showDecimals: false)}'),
                            _chip('Hours: ${AppFormatters.hoursMinutes(est.totalWorkingSeconds)}'),
                            _chip('Present: ${est.presentDays}d'),
                            _chip('PT: ${AppFormatters.currency(est.ptDeduction, showDecimals: false)}'),
                            _chip('PF: ${AppFormatters.currency(est.pfDeduction, showDecimals: false)}'),
                            if (est.unpaidLeaveDays > 0)
                              _chip('Unpaid (${est.unpaidLeaveDays}d): -${AppFormatters.currency(est.unpaidLeaveDeduction, showDecimals: false)}'),
                            if (est.absentDeduction > 0)
                              _chip('Absent (${est.absentDays}d): -${AppFormatters.currency(est.absentDeduction, showDecimals: false)}'),
                          ],
                        ),
                        const SizedBox(height: 14),
                        Row(
                          children: [
                            Expanded(
                              child: ElevatedButton.icon(
                                style: ElevatedButton.styleFrom(
                                  backgroundColor: AppTheme.greenAccent,
                                  foregroundColor: Colors.white,
                                ),
                                onPressed: () async {
                                  final slip = await _viewModel
                                      .generateCurrentMonthSlip();
                                  if (mounted) _openSlip(slip);
                                },
                                icon: const Icon(Icons.receipt_long),
                                label: const Text('Generate Current Slip'),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 16),
                ],
                if (_viewModel.settings != null && est != null)
                  Card(
                    margin: const EdgeInsets.only(bottom: 16),
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            'Absent / Unpunched Day Salary Option',
                            style: TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                          const SizedBox(height: 6),
                          Text(
                            'Absent Days: ${est.absentDays}d  •  Deduction: ${AppFormatters.currency(est.absentDeduction)}',
                            style: const TextStyle(
                              fontWeight: FontWeight.w700,
                              color: AppTheme.absentRed,
                            ),
                          ),
                          const SizedBox(height: 10),
                          if (widget.employee.isAdmin)
                            DropdownButtonFormField<AbsentDeductionMode>(
                              isExpanded: true,
                              initialValue:
                                  _viewModel.settings!.absentDeductionMode,
                              decoration: const InputDecoration(
                                isDense: true,
                                labelText: 'Absent Salary Calculation Rule',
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
                                  actor: widget.employee,
                                  updated: _viewModel.settings!.copyWith(
                                    absentDeductionMode: v,
                                  ),
                                );
                                widget.services.notifyDataChanged();
                              },
                            )
                          else
                            Text(
                              'Active Absent Policy: ${_viewModel.settings!.absentDeductionMode.label}',
                              style: const TextStyle(fontSize: 13),
                            ),
                          const SizedBox(height: 12),
                          if (widget.employee.isAdmin)
                            DropdownButtonFormField<PfDeductionBasis>(
                              isExpanded: true,
                              initialValue:
                                  _viewModel.settings!.pfDeductionBasis,
                              decoration: const InputDecoration(
                                isDense: true,
                                labelText: 'PF Deduction Calculation Rule',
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
                                  actor: widget.employee,
                                  updated: _viewModel.settings!.copyWith(
                                    pfDeductionBasis: v,
                                  ),
                                );
                                widget.services.notifyDataChanged();
                              },
                            )
                          else
                            Text(
                              'Active PF Rule: ${_viewModel.settings!.pfDeductionBasis.label}',
                              style: const TextStyle(fontSize: 13),
                            ),
                        ],
                      ),
                    ),
                  ),
                if (structure != null)
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            'Current Salary Structure',
                            style: TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                          const SizedBox(height: 10),
                          _row('Basic Salary', AppFormatters.currency(structure.basicSalary)),
                          if (structure.hra > 0)
                            _row('HRA', AppFormatters.currency(structure.hra)),
                          _row('Other Allowances', AppFormatters.currency(structure.otherAllowances)),
                          ...structure.components.map(
                            (c) => _row(
                              '${c.name} (${c.type.label})',
                              AppFormatters.currency(
                                c.computeAmount(
                                  basicSalary: structure.basicSalary,
                                  baseGross: structure.baseGross,
                                ),
                              ),
                            ),
                          ),
                          const Divider(),
                          _row('Gross Salary', AppFormatters.currency(structure.grossSalary), bold: true),
                          _row('Professional Tax (PT)', AppFormatters.currency(structure.ptAmount)),
                          _row(
                            'PF Amount (${structure.pfCustomAmount != null ? 'Fixed' : '${structure.pfRatePercent}%'})',
                            structure.pfEnabled
                                ? AppFormatters.currency(structure.pfAmount)
                                : 'Disabled',
                          ),
                          _row(
                            'Bonus',
                            structure.bonusEnabled
                                ? AppFormatters.currency(structure.bonusAmount)
                                : 'Disabled (₹0)',
                          ),
                        ],
                      ),
                    ),
                  ),
                const SizedBox(height: 16),
                const Text(
                  'Salary Slip History',
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
                ),
                const SizedBox(height: 8),
                if (_viewModel.slips.isEmpty)
                  const Card(
                    child: Padding(
                      padding: EdgeInsets.all(20),
                      child: Center(child: Text('No salary slips generated yet.')),
                    ),
                  )
                else
                  ..._viewModel.slips.map((slip) {
                    return Card(
                      margin: const EdgeInsets.only(bottom: 10),
                      child: ListTile(
                        leading: const CircleAvatar(
                          backgroundColor: AppTheme.navyPrimary,
                          child: Icon(
                            Icons.picture_as_pdf,
                            color: Colors.white,
                          ),
                        ),
                        title: Text(
                          AppFormatters.monthYear(slip.year, slip.month),
                          style: const TextStyle(fontWeight: FontWeight.w800),
                        ),
                        subtitle: Text(
                          'Present: ${slip.presentDays}d • Absent: ${slip.absentDays}d • Paid L: ${slip.paidLeaveDays}d • Unpaid: ${slip.unpaidLeaveDays}d',
                        ),
                        trailing: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          crossAxisAlignment: CrossAxisAlignment.end,
                          children: [
                            Text(
                              AppFormatters.currency(slip.netSalary),
                              style: const TextStyle(
                                fontWeight: FontWeight.w800,
                                color: AppTheme.greenDark,
                              ),
                            ),
                            const Text(
                              'View / Share',
                              style: TextStyle(fontSize: 11, color: Colors.grey),
                            ),
                          ],
                        ),
                        onTap: () => _openSlip(slip),
                      ),
                    );
                  }),
              ],
            ),
          );
        },
      ),
    );
  }

  Widget _chip(String text) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Text(
        text,
        style: const TextStyle(color: Colors.white, fontSize: 12),
      ),
    );
  }

  Widget _row(String label, String value, {bool bold = false}) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Expanded(
            child: Text(
              label,
              style: TextStyle(fontWeight: bold ? FontWeight.w800 : FontWeight.w500),
            ),
          ),
          const SizedBox(width: 8),
          Text(
            value,
            style: TextStyle(fontWeight: bold ? FontWeight.w800 : FontWeight.w600),
          ),
        ],
      ),
    );
  }
}
