import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import '../../../../core/utils/formatters.dart';
import '../../../../core/widgets/responsive_widgets.dart';
import '../../../../core/providers/notifications_provider.dart';
import '../../../audit/data/audit_service.dart';
import '../../../lease_contracts/data/lease_api_service.dart';
import '../../../lease_contracts/data/lease_contract_model.dart';
import '../../../lease_contracts/providers/lease_contracts_provider.dart';
import '../../../onboarding/onboarding_provider.dart';

class AmortisationPage extends ConsumerStatefulWidget {
  const AmortisationPage({super.key});

  @override
  ConsumerState<AmortisationPage> createState() => _AmortisationPageState();
}

class _AmortisationPageState extends ConsumerState<AmortisationPage> {
  final Map<String, bool> _selectedLeases = {};
  String _filterScope = 'ALL';
  bool _showROU = true;
  bool _exactFigures = true;

  final _exactFmt = NumberFormat('#,##,##0.00', 'en_IN');

  @override
  Widget build(BuildContext context) {
    final contracts = ref.watch(leaseContractsProvider);

    // Auto-select the first contract if none are selected yet so the schedule
    // displays immediately instead of showing an empty screen.
    final hadAnySelected = _selectedLeases.values.any((v) => v);
    for (var i = 0; i < contracts.length; i++) {
      final c = contracts[i];
      if (!_selectedLeases.containsKey(c.id)) {
        _selectedLeases[c.id] = !hadAnySelected && i == 0;
      }
    }

    final filteredContracts = contracts.where((c) {
      if (_filterScope != 'ALL' && c.scope != _filterScope) return false;
      return true;
    }).toList();

    final selectedContracts = filteredContracts
        .where((c) => _selectedLeases[c.id] == true)
        .toList();

    if (selectedContracts.isNotEmpty &&
        !ref.read(onboardingProgressProvider).scheduleReviewed) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          ref.read(onboardingProgressProvider.notifier).markScheduleReviewed();
        }
      });
    }

    return SingleChildScrollView(
      padding: responsivePagePadding(context),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // ─── Header ─────────────────────────
          const Text(
            'Lease Amortisation',
            style: TextStyle(
              fontSize: 26,
              fontWeight: FontWeight.bold,
              color: Color(0xFF0F172A),
            ),
          ),
          const SizedBox(height: 4),
          const Text(
            'View liability amortisation and ROU asset depreciation schedules.',
            style: TextStyle(color: Color(0xFF64748B), fontSize: 15),
          ),

          const SizedBox(height: 20),

          // ─── Responsive Controls ─────────────
          Wrap(
            spacing: 12,
            runSpacing: 10,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              // Scope Filter
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 2,
                ),
                decoration: BoxDecoration(
                  color: Colors.white,
                  border: Border.all(color: const Color(0xFFE2E8F0)),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: DropdownButton<String>(
                  value: _filterScope,
                  underline: const SizedBox(),
                  items: ['ALL', 'PROPERTY', 'VEHICLE', 'EQUIPMENT', 'OTHER']
                      .map(
                        (s) => DropdownMenuItem(
                          value: s,
                          child: Text('Scope: $s'),
                        ),
                      )
                      .toList(),
                  onChanged: (v) => setState(() => _filterScope = v!),
                ),
              ),
              TextButton.icon(
                icon: const Icon(Icons.checklist, size: 18),
                label: const Text('Select All Listed'),
                onPressed: () {
                  setState(() {
                    for (final c in filteredContracts) {
                      _selectedLeases[c.id] = true;
                    }
                  });
                },
              ),
              TextButton.icon(
                icon: const Icon(Icons.clear_all, size: 18),
                label: const Text('Clear All'),
                onPressed: () {
                  setState(() {
                    for (final c in filteredContracts) {
                      _selectedLeases[c.id] = false;
                    }
                  });
                },
              ),
              FilterChip(
                selected: _showROU,
                label: const Text('Show ROU Depreciation'),
                onSelected: (v) => setState(() => _showROU = v),
                selectedColor: const Color(0xFFEEF2FF),
                checkmarkColor: const Color(0xFF4F46E5),
              ),
              FilterChip(
                selected: _exactFigures,
                label: Text(_exactFigures ? 'Exact ₹ Figures' : 'Compact (L/Cr)'),
                onSelected: (v) => setState(() => _exactFigures = v),
                selectedColor: const Color(0xFFECFDF5),
                checkmarkColor: const Color(0xFF059669),
              ),
            ],
          ),

          const SizedBox(height: 16),
          // Lease Selection Chips
          if (filteredContracts.isNotEmpty)
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: filteredContracts.map((c) {
                final isSel = _selectedLeases[c.id] == true;
                return FilterChip(
                  selected: isSel,
                  label: Text('${c.title} (${c.termMonths}mo)'),
                  onSelected: (v) => setState(() => _selectedLeases[c.id] = v),
                  selectedColor: const Color(0xFFEEF2FF),
                  checkmarkColor: const Color(0xFF4F46E5),
                );
              }).toList(),
            ),

          const SizedBox(height: 24),

          if (contracts.isEmpty)
            _buildEmptyState()
          else if (selectedContracts.isEmpty)
            _buildSelectPrompt()
          else ...[
            // ─── Summary Cards ────────────────
            _buildSummaryCards(selectedContracts),
            const SizedBox(height: 24),
            // ─── Schedule Tables ───────────────
            if (selectedContracts.length == 1)
              Padding(
                padding: const EdgeInsets.only(bottom: 24),
                child: _buildScheduleTable(selectedContracts.first),
              )
            else
              Padding(
                padding: const EdgeInsets.only(bottom: 24),
                child: _buildAggregatedScheduleTable(selectedContracts),
              ),
          ],
        ],
      ),
    );
  }

  Widget _buildEmptyState() {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(vertical: 64),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFFE2E8F0)),
      ),
      child: const Column(
        children: [
          Icon(Icons.table_chart_outlined, size: 48, color: Color(0xFFCBD5E1)),
          SizedBox(height: 16),
          Text(
            'No lease contracts available',
            style: TextStyle(
              fontSize: 18,
              fontWeight: FontWeight.w600,
              color: Color(0xFF334155),
            ),
          ),
          SizedBox(height: 8),
          Text(
            'Create contracts in the Lease Contracts tab first.',
            style: TextStyle(color: Color(0xFF94A3B8)),
          ),
        ],
      ),
    );
  }

  Widget _buildSelectPrompt() {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(vertical: 48),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFFE2E8F0)),
      ),
      child: const Column(
        children: [
          Icon(Icons.touch_app_outlined, size: 48, color: Color(0xFFCBD5E1)),
          SizedBox(height: 16),
          Text(
            'Select one or more leases to view their amortisation schedules',
            style: TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.w600,
              color: Color(0xFF334155),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSummaryCards(List<LeaseContractModel> selectedContracts) {
    double totalInitialLiability = 0;
    double totalInitialROU = 0;
    double totalInterest = 0;
    double totalDepreciation = 0;

    for (var c in selectedContracts) {
      totalInitialLiability += c.initialLiability;
      totalInitialROU += c.initialROU;
      totalInterest += c.schedule.fold<double>(
        0,
        (s, r) => s + ((r['interest'] as num?) ?? 0).toDouble(),
      );
      totalDepreciation += c.schedule.fold<double>(
        0,
        (s, r) => s + ((r['depreciation'] as num?) ?? 0).toDouble(),
      );
    }

    return ResponsiveGrid(
      desktopCols: 4,
      tabletCols: 2,
      mobileCols: 1,
      children: [
        _kpi(
          'Total Opening Liability',
          '₹${_fmt(totalInitialLiability)}',
          Icons.account_balance,
          const Color(0xFF4F46E5),
        ),
        _kpi(
          'Total Interest Exp',
          '₹${_fmt(totalInterest)}',
          Icons.show_chart,
          const Color(0xFFF59E0B),
        ),
        _kpi(
          'Total Initial ROU',
          '₹${_fmt(totalInitialROU)}',
          Icons.real_estate_agent,
          const Color(0xFF8B5CF6),
        ),
        _kpi(
          'Total Depreciation',
          '₹${_fmt(totalDepreciation)}',
          Icons.trending_down,
          const Color(0xFF10B981),
        ),
      ],
    );
  }

  Widget _kpi(String title, String value, IconData icon, Color color) {
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFFE2E8F0)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Expanded(
                child: Text(
                  title,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: Color(0xFF64748B),
                    fontSize: 13,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ),
              Icon(icon, color: color.withAlpha(128), size: 20),
            ],
          ),
          const SizedBox(height: 12),
          Text(
            value,
            style: const TextStyle(
              fontSize: 22,
              fontWeight: FontWeight.bold,
              color: Color(0xFF0F172A),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildScheduleTable(LeaseContractModel c) {
    final modByPeriod = <int, LeaseModificationRecord>{};
    for (final m in c.modificationHistory) {
      modByPeriod[m.effectivePeriod] = m;
    }

    // First pass: detect whether any period has an amendment/remeasurement so we
    // only show the dedicated Remeasurement columns when needed.
    bool hasAnyMod = modByPeriod.isNotEmpty;
    if (!hasAnyMod) {
      for (var i = 1; i < c.schedule.length; i++) {
        final prev = c.schedule[i - 1];
        final cur = c.schedule[i];
        final prevCL = ((prev['closingBalance'] as num?) ?? 0).toDouble();
        final curOL = ((cur['openingBalance'] as num?) ?? 0).toDouble();
        final prevCR = ((prev['closingRou'] as num?) ?? 0).toDouble();
        final curOR = ((cur['openingRou'] as num?) ?? 0).toDouble();
        if (cur['isModificationPoint'] == true ||
            (curOL - prevCL).abs() > 0.5 ||
            (curOR - prevCR).abs() > 0.5) {
          hasAnyMod = true;
          break;
        }
      }
    }

    final tableRows = <DataRow>[];
    bool seenAmendment = false;
    final detectedSummaries = <String>[];

    for (var idx = 0; idx < c.schedule.length; idx++) {
      final row = c.schedule[idx];
      final periodNum = ((row['period'] as num?)?.toInt()) ?? (idx + 1);
      final revisedOpeningLiab = ((row['openingBalance'] as num?) ?? 0).toDouble();
      final payment = ((row['payment'] as num?) ?? 0).toDouble();
      final interest = ((row['interest'] as num?) ?? 0).toDouble();
      final closing = ((row['closingBalance'] as num?) ?? 0).toDouble();
      final principal =
          ((row['principalReduction'] as num?)?.toDouble()) ??
          (payment - interest);
      final revisedOpeningRou = ((row['openingRou'] as num?) ?? 0).toDouble();
      final closingRou = ((row['closingRou'] as num?) ?? 0).toDouble();
      final depreciation = ((row['depreciation'] as num?) ?? 0).toDouble();

      final prevRow = idx > 0 ? c.schedule[idx - 1] : null;
      final prevClosingLiab = prevRow != null
          ? ((prevRow['closingBalance'] as num?) ?? 0).toDouble()
          : revisedOpeningLiab;
      final prevClosingRou = prevRow != null
          ? ((prevRow['closingRou'] as num?) ?? 0).toDouble()
          : revisedOpeningRou;
      final prevPayment = prevRow != null
          ? ((prevRow['payment'] as num?) ?? 0).toDouble()
          : payment;

      final modRec = modByPeriod[periodNum];
      final liabJump = idx > 0 ? (revisedOpeningLiab - prevClosingLiab) : 0.0;
      final rouJump = idx > 0 ? (revisedOpeningRou - prevClosingRou) : 0.0;
      final isModPoint =
          modRec != null ||
          row['isModificationPoint'] == true ||
          (idx > 0 && (liabJump.abs() > 0.5 || rouJump.abs() > 0.5));

      final double liabAdj = isModPoint
          ? (modRec != null
                ? (modRec.newLiability - modRec.previousLiability)
                : liabJump)
          : 0.0;
      final double rouAdj = isModPoint
          ? (modRec != null ? modRec.rouAdjustment : rouJump)
          : 0.0;

      // Exact carry-forward from previous period so P(n-1) Closing == P(n) Opening
      final displayOpeningLiab = isModPoint ? prevClosingLiab : revisedOpeningLiab;
      final displayOpeningRou = isModPoint ? prevClosingRou : revisedOpeningRou;

      if (isModPoint) {
        seenAmendment = true;
        final reasonText = (modRec?.reason.isNotEmpty == true)
            ? modRec!.reason
            : ((payment - prevPayment).abs() > 0.5
                  ? 'Rent ₹${_fmt(prevPayment)} → ₹${_fmt(payment)}'
                  : 'Lease Remeasured');
        final modDate = row['date'] != null
            ? formatDateStrDdMmYyyy(row['date'])
            : (modRec != null
                  ? formatDateDdMmYyyy(modRec.effectiveDate)
                  : 'P$periodNum');

        detectedSummaries.add(
          'Effective $modDate (P$periodNum): $reasonText · Liab Remeas. ${_signedAmt(liabAdj)} · ROU Remeas. ${_signedAmt(rouAdj)} · P$periodNum Interest ₹${_fmt(interest)}, Principal ₹${_fmt(principal)}, Dep. ₹${_fmt(depreciation)}',
        );
      }

      final dateLabel = row['date'] != null
          ? '${formatDateStrDdMmYyyy(row['date'])} (P$periodNum)'
          : 'Period $periodNum';

      tableRows.add(
        DataRow(
          color: isModPoint
              ? WidgetStateProperty.all(const Color(0xFFFEF3C7))
              : (seenAmendment
                    ? WidgetStateProperty.all(const Color(0xFFF0F7FF))
                    : null),
          cells: [
            DataCell(
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    dateLabel,
                    style: TextStyle(
                      fontWeight: FontWeight.w600,
                      color: isModPoint
                          ? const Color(0xFF92400E)
                          : const Color(0xFF0F172A),
                    ),
                  ),
                  if (isModPoint) ...[
                    const SizedBox(width: 6),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 6,
                        vertical: 2,
                      ),
                      decoration: BoxDecoration(
                        color: const Color(0xFFD97706),
                        borderRadius: BorderRadius.circular(4),
                      ),
                      child: const Text(
                        'AMENDED',
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: 9.5,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
            DataCell(
              Text(
                '₹${_fmt(displayOpeningLiab)}',
                style: TextStyle(
                  fontWeight: isModPoint ? FontWeight.w600 : FontWeight.normal,
                ),
              ),
            ),
            if (hasAnyMod) ...[
              DataCell(
                isModPoint
                    ? Text(
                        _signedAmt(liabAdj),
                        style: const TextStyle(
                          fontWeight: FontWeight.w800,
                          color: Color(0xFFB45309),
                        ),
                      )
                    : const Text('—', style: TextStyle(color: Color(0xFFCBD5E1))),
              ),
              DataCell(
                Text(
                  '₹${_fmt(revisedOpeningLiab)}',
                  style: TextStyle(
                    fontWeight: isModPoint ? FontWeight.bold : FontWeight.normal,
                    color: isModPoint
                        ? const Color(0xFF92400E)
                        : const Color(0xFF334155),
                  ),
                ),
              ),
            ],
            DataCell(
              Text(
                '₹${_fmt(payment)}',
                style: TextStyle(
                  color: const Color(0xFF2563EB),
                  fontWeight: isModPoint ? FontWeight.bold : FontWeight.w500,
                ),
              ),
            ),
            DataCell(
              Text(
                '₹${_fmt(interest)}',
                style: TextStyle(
                  color: const Color(0xFFD97706),
                  fontWeight: isModPoint ? FontWeight.bold : FontWeight.normal,
                ),
              ),
            ),
            DataCell(
              Text(
                '₹${_fmt(principal)}',
                style: TextStyle(
                  fontWeight: isModPoint ? FontWeight.bold : FontWeight.normal,
                ),
              ),
            ),
            DataCell(
              Text(
                '₹${_fmt(closing)}',
                style: const TextStyle(fontWeight: FontWeight.w600),
              ),
            ),
            if (_showROU) ...[
              DataCell(
                Text(
                  '₹${_fmt(displayOpeningRou.clamp(0, double.infinity))}',
                  style: TextStyle(
                    color: const Color(0xFF7C3AED),
                    fontWeight: isModPoint
                        ? FontWeight.w600
                        : FontWeight.normal,
                  ),
                ),
              ),
              if (hasAnyMod)
                DataCell(
                  isModPoint
                      ? Text(
                          _signedAmt(rouAdj),
                          style: const TextStyle(
                            fontWeight: FontWeight.w800,
                            color: Color(0xFFB45309),
                          ),
                        )
                      : const Text('—', style: TextStyle(color: Color(0xFFCBD5E1))),
                ),
              DataCell(
                Text(
                  '₹${_fmt(depreciation)}',
                  style: TextStyle(
                    color: const Color(0xFF059669),
                    fontWeight: isModPoint ? FontWeight.bold : FontWeight.normal,
                  ),
                ),
              ),
              DataCell(
                Text(
                  '₹${_fmt(closingRou.clamp(0, double.infinity))}',
                  style: const TextStyle(
                    color: Color(0xFF7C3AED),
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ],
        ),
      );
    }

    return Container(
      width: double.infinity,
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFFE2E8F0)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.all(20),
            child: Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 12,
              runSpacing: 8,
              children: [
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Amortisation Schedule: ${c.title}',
                      style: const TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w600,
                        color: Color(0xFF0F172A),
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '${c.schedule.length} periods  •  ${c.paymentFrequency}  •  Current IBR ${c.discountRate}%',
                      style: const TextStyle(
                        color: Color(0xFF64748B),
                        fontSize: 12.5,
                      ),
                    ),
                  ],
                ),
                OutlinedButton.icon(
                  onPressed: () async {
                    try {
                      await LeaseApiService.downloadExcel(
                        LeaseFormData(
                          title: c.title,
                          leaseTermMonths: c.termMonths,
                          monthlyPayment: c.monthlyPayment,
                          initialDiscountRate: c.discountRate,
                          commencementDate: c.commencementDate,
                          endDate: c.endDate,
                          possessionDate: c.possessionDate,
                          rentSlabs: c.rentSlabs.isNotEmpty
                              ? c.rentSlabs.map((s) => s.toJson()).toList()
                              : null,
                          advanceAdjustedPeriods: c.advanceAdjustedPeriods,
                          initialDirectCosts: c.initialDirectCosts,
                          prepaidLeasePayments: c.prepaidLeasePayments,
                          leaseIncentives: c.leaseIncentives,
                          restorationCosts: c.restorationCosts,
                          securityDeposit: c.securityDeposit,
                          paymentFrequency: c.paymentFrequency,
                          paymentTiming: c.paymentTiming,
                          ibrType: c.ibrType,
                        ),
                        schedule: c.schedule,
                        initialLiability: c.initialLiability,
                        initialROU: c.initialROU,
                        status: c.status,
                        modificationHistory: c.modificationHistory
                            .map((m) => m.toJson())
                            .toList(),
                      );
                      ref.read(notificationsProvider.notifier).notify(
                        title: 'Amortisation Excel Exported',
                        message:
                            'Working paper for "${c.title}" (${c.schedule.length} periods) downloaded.',
                        category: NotificationCategory.reports,
                        severity: NotificationSeverity.success,
                        actionRoute: '/amortisation',
                        actionLabel: 'View schedule',
                      );
                      ref.read(auditServiceProvider).logEvent(
                        action: 'Schedule Exported',
                        module: 'Reporting',
                        details:
                            'Downloaded amortisation Excel working paper for "${c.title}" (${c.schedule.length} periods).',
                      );
                      if (mounted) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(
                            content: Text('Excel downloaded for "${c.title}"'),
                            backgroundColor: const Color(0xFF10B981),
                          ),
                        );
                      }
                    } catch (e) {
                      if (mounted) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(
                            content: Text('Export failed: $e'),
                            backgroundColor: const Color(0xFFEF4444),
                          ),
                        );
                      }
                    }
                  },
                  icon: const Icon(Icons.download, size: 16),
                  label: const Text('Export Excel'),
                ),
              ],
            ),
          ),

          // Highlighted Amendment Summary Strip & Color Legend
          if (detectedSummaries.isNotEmpty)
            Container(
              width: double.infinity,
              margin: const EdgeInsets.fromLTRB(20, 0, 20, 14),
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: const Color(0xFFFFFBEB),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: const Color(0xFFFDE68A)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Row(
                    children: [
                      Icon(
                        Icons.auto_fix_high,
                        size: 16,
                        color: Color(0xFFB45309),
                      ),
                      SizedBox(width: 6),
                      Text(
                        'Amendment Highlighted in Schedule Below',
                        style: TextStyle(
                          fontWeight: FontWeight.bold,
                          fontSize: 13,
                          color: Color(0xFF92400E),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  ...detectedSummaries.map(
                    (s) => Padding(
                      padding: const EdgeInsets.only(bottom: 3),
                      child: Text(
                        '• $s',
                        style: const TextStyle(
                          fontSize: 12.5,
                          color: Color(0xFF78350F),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 16,
                    runSpacing: 6,
                    children: [
                      _legendDot(Colors.white, 'Original Schedule', bordered: true),
                      _legendDot(
                        const Color(0xFFFEF3C7),
                        'Amended Period (Opening + Remeas. − Principal = Closing)',
                      ),
                      _legendDot(const Color(0xFFF0F7FF), 'Revised Schedule (Post-Amendment)'),
                    ],
                  ),
                ],
              ),
            ),

          const Divider(color: Color(0xFFE2E8F0), height: 1),
          ScrollableDataTable(
            child: DataTable(
              headingRowColor: WidgetStateProperty.all(const Color(0xFFF8FAFC)),
              headingTextStyle: const TextStyle(
                fontWeight: FontWeight.w600,
                color: Color(0xFF475569),
                fontSize: 13,
              ),
              dataTextStyle: const TextStyle(
                color: Color(0xFF334155),
                fontSize: 13,
              ),
              dataRowMinHeight: 42,
              dataRowMaxHeight: 46,
              columns: [
                const DataColumn(label: Text('Date / Period')),
                const DataColumn(label: Text('Opening Liab')),
                if (hasAnyMod) ...[
                  const DataColumn(label: Text('Liab Remeas. (+/−)')),
                  const DataColumn(label: Text('Revised Liab')),
                ],
                const DataColumn(label: Text('Payment')),
                const DataColumn(label: Text('Interest')),
                const DataColumn(label: Text('Principal')),
                const DataColumn(label: Text('Closing Liab')),
                if (_showROU) ...[
                  const DataColumn(label: Text('Opening ROU')),
                  if (hasAnyMod)
                    const DataColumn(label: Text('ROU Remeas. (+/−)')),
                  const DataColumn(label: Text('Depreciation')),
                  const DataColumn(label: Text('Closing ROU')),
                ],
              ],
              rows: tableRows,
            ),
          ),
        ],
      ),
    );
  }

  Widget _legendDot(Color color, String label, {bool bordered = false}) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 12,
          height: 12,
          decoration: BoxDecoration(
            color: color,
            borderRadius: BorderRadius.circular(3),
            border: Border.all(
              color: bordered ? const Color(0xFFCBD5E1) : const Color(0xFFD97706).withAlpha(80),
            ),
          ),
        ),
        const SizedBox(width: 5),
        Text(
          label,
          style: const TextStyle(fontSize: 11.5, color: Color(0xFF475569)),
        ),
      ],
    );
  }

  String _signedAmt(double v) =>
      '${v >= 0 ? '+' : '-'}₹${_fmt(v.abs())}';

  Widget _buildAggregatedScheduleTable(List<LeaseContractModel> contracts) {
    // Aggregate data by Calendar Month (YYYY-MM) while separating amendment
    // remeasurements cleanly into dedicated Liability & ROU Remeasurement columns.
    final Map<String, Map<String, double>> agg = {};
    final Map<String, List<String>> modEventsByMonth = {};
    final Map<String, List<String>> newLeasesByMonth = {};
    bool hasAnyPortfolioMod = false;

    for (final c in contracts) {
      final modByPeriod = <int, LeaseModificationRecord>{};
      for (final m in c.modificationHistory) {
        modByPeriod[m.effectivePeriod] = m;
      }

      for (int i = 0; i < c.schedule.length; i++) {
        final row = c.schedule[i];
        final rawDate = row['date']?.toString();
        final bucketKey = (rawDate != null && rawDate.length >= 7)
            ? rawDate.substring(0, 7)
            : 'P${(i + 1).toString().padLeft(4, '0')}';

        agg.putIfAbsent(
          bucketKey,
          () => {
            'carryOpeningLiab': 0.0,
            'liabRemeas': 0.0,
            'revisedOpeningLiab': 0.0,
            'payment': 0.0,
            'interest': 0.0,
            'closingBalance': 0.0,
            'carryOpeningRou': 0.0,
            'rouRemeas': 0.0,
            'depreciation': 0.0,
            'closingRou': 0.0,
          },
        );

        final periodNum = ((row['period'] as num?)?.toInt()) ?? (i + 1);
        final revisedOpenLiab = ((row['openingBalance'] as num?) ?? 0).toDouble();
        final revisedOpenRou = ((row['openingRou'] as num?) ?? 0).toDouble();
        final payment = ((row['payment'] as num?) ?? 0).toDouble();
        final interest = ((row['interest'] as num?) ?? 0).toDouble();
        final closingLiab = ((row['closingBalance'] as num?) ?? 0).toDouble();
        final depreciation = ((row['depreciation'] as num?) ?? 0).toDouble();
        final closingRou = ((row['closingRou'] as num?) ?? 0).toDouble();

        final prevRow = i > 0 ? c.schedule[i - 1] : null;
        final prevClosingLiab = prevRow != null
            ? ((prevRow['closingBalance'] as num?) ?? 0).toDouble()
            : revisedOpenLiab;
        final prevClosingRou = prevRow != null
            ? ((prevRow['closingRou'] as num?) ?? 0).toDouble()
            : revisedOpenRou;

        final modRec = modByPeriod[periodNum];
        final liabJump = i > 0 ? (revisedOpenLiab - prevClosingLiab) : 0.0;
        final rouJump = i > 0 ? (revisedOpenRou - prevClosingRou) : 0.0;
        final isModPoint =
            modRec != null ||
            row['isModificationPoint'] == true ||
            (i > 0 && (liabJump.abs() > 0.5 || rouJump.abs() > 0.5));

        final double liabAdj = isModPoint
            ? (modRec != null
                  ? (modRec.newLiability - modRec.previousLiability)
                  : liabJump)
            : 0.0;
        final double rouAdj = isModPoint
            ? (modRec != null ? modRec.rouAdjustment : rouJump)
            : 0.0;

        if (isModPoint) {
          hasAnyPortfolioMod = true;
          final reasonTxt = (modRec?.reason.isNotEmpty == true)
              ? modRec!.reason
              : 'Amended / Remeasured';
          modEventsByMonth
              .putIfAbsent(bucketKey, () => [])
              .add(
                '${c.title}: $reasonTxt (Liab ${_signedAmt(liabAdj)}, ROU ${_signedAmt(rouAdj)})',
              );
        }

        if (i == 0) {
          newLeasesByMonth
              .putIfAbsent(bucketKey, () => [])
              .add('${c.title} (+₹${_fmt(revisedOpenLiab)})');
        }

        final carryLiab = isModPoint ? prevClosingLiab : revisedOpenLiab;
        final carryRou = isModPoint ? prevClosingRou : revisedOpenRou;

        final periodData = agg[bucketKey]!;
        periodData['carryOpeningLiab'] =
            periodData['carryOpeningLiab']! + carryLiab;
        periodData['liabRemeas'] = periodData['liabRemeas']! + liabAdj;
        periodData['revisedOpeningLiab'] =
            periodData['revisedOpeningLiab']! + revisedOpenLiab;
        periodData['payment'] = periodData['payment']! + payment;
        periodData['interest'] = periodData['interest']! + interest;
        periodData['closingBalance'] =
            periodData['closingBalance']! + closingLiab;
        periodData['carryOpeningRou'] =
            periodData['carryOpeningRou']! + carryRou;
        periodData['rouRemeas'] = periodData['rouRemeas']! + rouAdj;
        periodData['depreciation'] = periodData['depreciation']! + depreciation;
        periodData['closingRou'] = periodData['closingRou']! + closingRou;
      }
    }

    final sortedKeys = agg.keys.toList()..sort();
    final firstMonth = sortedKeys.isNotEmpty ? sortedKeys.first : '';

    return Container(
      width: double.infinity,
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFFE2E8F0)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.all(20),
            child: Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 12,
              runSpacing: 6,
              children: [
                const Text(
                  'Calendar-Aligned Aggregated Portfolio Schedule',
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w600,
                    color: Color(0xFF0F172A),
                  ),
                ),
                Text(
                  '${contracts.length} Leases Selected',
                  style: const TextStyle(
                    color: Color(0xFF64748B),
                    fontSize: 13,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ],
            ),
          ),

          // Highlighted Portfolio Amendments & Mid-Stream Additions Summary
          if (modEventsByMonth.isNotEmpty)
            Container(
              width: double.infinity,
              margin: const EdgeInsets.fromLTRB(20, 0, 20, 14),
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: const Color(0xFFFFFBEB),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: const Color(0xFFFDE68A)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Row(
                    children: [
                      Icon(
                        Icons.auto_fix_high,
                        size: 16,
                        color: Color(0xFFB45309),
                      ),
                      SizedBox(width: 6),
                      Text(
                        'Portfolio Amendments Highlighted Below',
                        style: TextStyle(
                          fontWeight: FontWeight.bold,
                          fontSize: 13,
                          color: Color(0xFF92400E),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  ...modEventsByMonth.entries.expand(
                    (e) => e.value.map(
                      (msg) => Padding(
                        padding: const EdgeInsets.only(bottom: 3),
                        child: Text(
                          '• ${e.key} — $msg',
                          style: const TextStyle(
                            fontSize: 12.5,
                            color: Color(0xFF78350F),
                          ),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 16,
                    runSpacing: 6,
                    children: [
                      _legendDot(
                        Colors.white,
                        'Standard Month',
                        bordered: true,
                      ),
                      _legendDot(
                        const Color(0xFFFEF3C7),
                        'Month With Amendment (Dedicated Remeas. Columns)',
                      ),
                      _legendDot(
                        const Color(0xFFECFDF5),
                        'New Lease Commenced',
                      ),
                    ],
                  ),
                ],
              ),
            ),

          const Divider(color: Color(0xFFE2E8F0), height: 1),
          ScrollableDataTable(
            child: DataTable(
              headingRowColor: WidgetStateProperty.all(const Color(0xFFF8FAFC)),
              headingTextStyle: const TextStyle(
                fontWeight: FontWeight.w600,
                color: Color(0xFF475569),
                fontSize: 13,
              ),
              dataTextStyle: const TextStyle(
                color: Color(0xFF334155),
                fontSize: 13,
              ),
              dataRowMinHeight: 42,
              dataRowMaxHeight: 46,
              columns: [
                const DataColumn(label: Text('Calendar Month')),
                const DataColumn(label: Text('Total Opening')),
                if (hasAnyPortfolioMod) ...[
                  const DataColumn(label: Text('Liab Remeas. (+/−)')),
                  const DataColumn(label: Text('Revised Liab')),
                ],
                const DataColumn(label: Text('Total Payment')),
                const DataColumn(label: Text('Total Interest')),
                const DataColumn(label: Text('Total Principal')),
                const DataColumn(label: Text('Total Closing')),
                if (_showROU) ...[
                  const DataColumn(label: Text('Total ROU Opening')),
                  if (hasAnyPortfolioMod)
                    const DataColumn(label: Text('ROU Remeas. (+/−)')),
                  const DataColumn(label: Text('Total Depreciation')),
                  const DataColumn(label: Text('Total ROU Closing')),
                ],
              ],
              rows: sortedKeys.map((monthKey) {
                final row = agg[monthKey]!;
                final isAmendedMonth = modEventsByMonth.containsKey(monthKey);
                final hasNewLease =
                    monthKey != firstMonth &&
                    newLeasesByMonth.containsKey(monthKey);

                final payment = row['payment']!;
                final interest = row['interest']!;
                final principal =
          ((row['principalReduction'] as num?)?.toDouble()) ??
          (payment - interest);
                final liabRemeas = row['liabRemeas']!;
                final rouRemeas = row['rouRemeas']!;

                return DataRow(
                  color: isAmendedMonth
                      ? WidgetStateProperty.all(const Color(0xFFFEF3C7))
                      : (hasNewLease
                            ? WidgetStateProperty.all(const Color(0xFFECFDF5))
                            : null),
                  cells: [
                    DataCell(
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            monthKey,
                            style: TextStyle(
                              fontWeight: FontWeight.w600,
                              color: isAmendedMonth
                                  ? const Color(0xFF92400E)
                                  : const Color(0xFF0F172A),
                            ),
                          ),
                          if (isAmendedMonth) ...[
                            const SizedBox(width: 6),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 6,
                                vertical: 2,
                              ),
                              decoration: BoxDecoration(
                                color: const Color(0xFFD97706),
                                borderRadius: BorderRadius.circular(4),
                              ),
                              child: const Text(
                                'AMENDED',
                                style: TextStyle(
                                  color: Colors.white,
                                  fontSize: 9.5,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                            ),
                          ],
                          if (hasNewLease) ...[
                            const SizedBox(width: 6),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 6,
                                vertical: 2,
                              ),
                              decoration: BoxDecoration(
                                color: const Color(0xFF10B981),
                                borderRadius: BorderRadius.circular(4),
                              ),
                              child: const Text(
                                '+NEW',
                                style: TextStyle(
                                  color: Colors.white,
                                  fontSize: 9.5,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                    DataCell(
                      Text(
                        '₹${_fmt(row['carryOpeningLiab']!)}',
                        style: TextStyle(
                          fontWeight: isAmendedMonth
                              ? FontWeight.w600
                              : FontWeight.normal,
                        ),
                      ),
                    ),
                    if (hasAnyPortfolioMod) ...[
                      DataCell(
                        liabRemeas.abs() > 0.01
                            ? Text(
                                _signedAmt(liabRemeas),
                                style: const TextStyle(
                                  fontWeight: FontWeight.w800,
                                  color: Color(0xFFB45309),
                                ),
                              )
                            : const Text(
                                '—',
                                style: TextStyle(color: Color(0xFFCBD5E1)),
                              ),
                      ),
                      DataCell(
                        Text(
                          '₹${_fmt(row['revisedOpeningLiab']!)}',
                          style: TextStyle(
                            fontWeight: isAmendedMonth
                                ? FontWeight.bold
                                : FontWeight.normal,
                            color: isAmendedMonth
                                ? const Color(0xFF92400E)
                                : const Color(0xFF334155),
                          ),
                        ),
                      ),
                    ],
                    DataCell(
                      Text(
                        '₹${_fmt(payment)}',
                        style: TextStyle(
                          color: const Color(0xFF2563EB),
                          fontWeight: isAmendedMonth
                              ? FontWeight.bold
                              : FontWeight.w500,
                        ),
                      ),
                    ),
                    DataCell(
                      Text(
                        '₹${_fmt(interest)}',
                        style: TextStyle(
                          color: const Color(0xFFD97706),
                          fontWeight: isAmendedMonth
                              ? FontWeight.bold
                              : FontWeight.normal,
                        ),
                      ),
                    ),
                    DataCell(
                      Text(
                        '₹${_fmt(principal)}',
                        style: TextStyle(
                          fontWeight: isAmendedMonth
                              ? FontWeight.bold
                              : FontWeight.normal,
                        ),
                      ),
                    ),
                    DataCell(
                      Text(
                        '₹${_fmt(row['closingBalance']!)}',
                        style: const TextStyle(fontWeight: FontWeight.w600),
                      ),
                    ),
                    if (_showROU) ...[
                      DataCell(
                        Text(
                          '₹${_fmt(row['carryOpeningRou']!.clamp(0, double.infinity))}',
                          style: TextStyle(
                            color: const Color(0xFF7C3AED),
                            fontWeight: isAmendedMonth
                                ? FontWeight.w600
                                : FontWeight.normal,
                          ),
                        ),
                      ),
                      if (hasAnyPortfolioMod)
                        DataCell(
                          rouRemeas.abs() > 0.01
                              ? Text(
                                  _signedAmt(rouRemeas),
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w800,
                                    color: Color(0xFFB45309),
                                  ),
                                )
                              : const Text(
                                  '—',
                                  style: TextStyle(color: Color(0xFFCBD5E1)),
                                ),
                        ),
                      DataCell(
                        Text(
                          '₹${_fmt(row['depreciation']!)}',
                          style: TextStyle(
                            color: const Color(0xFF059669),
                            fontWeight: isAmendedMonth
                                ? FontWeight.bold
                                : FontWeight.normal,
                          ),
                        ),
                      ),
                      DataCell(
                        Text(
                          '₹${_fmt(row['closingRou']!.clamp(0, double.infinity))}',
                          style: const TextStyle(
                            color: Color(0xFF7C3AED),
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ],
                  ],
                );
              }).toList(),
            ),
          ),
        ],
      ),
    );
  }

  String _fmt(double v) {
    if (_exactFigures) return _exactFmt.format(v);
    if (v.abs() >= 10000000) return '${(v / 10000000).toStringAsFixed(2)} Cr';
    if (v.abs() >= 100000) return '${(v / 100000).toStringAsFixed(2)} L';
    return v.toStringAsFixed(2);
  }
}
