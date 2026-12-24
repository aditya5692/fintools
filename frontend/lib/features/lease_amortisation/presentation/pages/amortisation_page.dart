import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import '../../../../core/utils/formatters.dart';
import '../../../../core/widgets/responsive_widgets.dart';
import '../../../../core/providers/notifications_provider.dart';
import '../../../../core/providers/user_provider.dart';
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
  String _selectedFy = 'ALL'; // 'ALL' or 'FY 2026-27'
  bool _showROU = true;
  bool _exactFigures = true;

  final _exactFmt = NumberFormat('#,##,##0.00', 'en_IN');

  int _fyStartMonth(String fyStartSetting) {
    if (fyStartSetting.startsWith('January')) return 1;
    if (fyStartSetting.startsWith('July')) return 7;
    return 4;
  }

  String _fyForMonthKey(String mk, int fyStartMonth) {
    final m = RegExp(r'^(\d{4})-(\d{2})$').firstMatch(mk);
    if (m == null) return 'Other';
    final y = int.parse(m.group(1)!);
    final mo = int.parse(m.group(2)!);
    if (fyStartMonth == 1) {
      return 'CY $y';
    }
    final startY = mo >= fyStartMonth ? y : y - 1;
    final endShort = ((startY + 1) % 100).toString().padLeft(2, '0');
    return 'FY $startY-$endShort';
  }

  List<String> _collectAvailableFys(
    List<LeaseContractModel> selectedContracts,
    int fyStartMonth,
  ) {
    final months = <String>{};
    for (final c in selectedContracts) {
      for (final row in c.schedule) {
        final rawDate = row['date']?.toString();
        if (rawDate != null && rawDate.length >= 7) {
          months.add(rawDate.substring(0, 7));
        }
      }
    }
    final sorted = months.toList()..sort();
    final fys = <String>[];
    for (final mk in sorted) {
      final fy = _fyForMonthKey(mk, fyStartMonth);
      if (fy != 'Other' && !fys.contains(fy)) fys.add(fy);
    }
    return fys;
  }

  @override
  Widget build(BuildContext context) {
    final contracts = ref.watch(leaseContractsProvider);
    final user = ref.watch(userProfileProvider);
    final fyStartMonth = _fyStartMonth(user.financialYearStart);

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
    final availableFys = _collectAvailableFys(selectedContracts, fyStartMonth);
    final activeFy = (_selectedFy != 'ALL' && availableFys.contains(_selectedFy))
        ? _selectedFy
        : 'ALL';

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
              if (availableFys.isNotEmpty)
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 2,
                  ),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    border: Border.all(
                      color: activeFy == 'ALL'
                          ? const Color(0xFFE2E8F0)
                          : const Color(0xFF4F46E5),
                    ),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: DropdownButton<String>(
                    value: activeFy,
                    underline: const SizedBox(),
                    items: [
                      const DropdownMenuItem(
                        value: 'ALL',
                        child: Text('Period: All Years'),
                      ),
                      ...availableFys.map(
                        (fy) => DropdownMenuItem(
                          value: fy,
                          child: Text('Period: $fy'),
                        ),
                      ),
                    ],
                    onChanged: (v) {
                      if (v != null) setState(() => _selectedFy = v);
                    },
                  ),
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
            _buildSummaryCards(selectedContracts, activeFy, fyStartMonth),
            const SizedBox(height: 24),
            // ─── Schedule Tables ───────────────
            if (selectedContracts.length == 1) ...[
              Padding(
                padding: const EdgeInsets.only(bottom: 24),
                child: _buildScheduleTable(
                  selectedContracts.first,
                  activeFy,
                  fyStartMonth,
                ),
              ),
              if (selectedContracts.first.securityDepositSchedule.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(bottom: 24),
                  child: _buildAuxiliaryScheduleCard(
                    title: 'Security Deposit Unwinding Schedule (Ind AS 109)',
                    subtitle:
                        'Effective interest income unwinding from fair value PV back to refundable nominal deposit.',
                    rows: selectedContracts.first.securityDepositSchedule,
                    openingKey: 'openingAsset',
                    incomeOrCostKey: 'interestIncome',
                    closingKey: 'closingAsset',
                    openingLabel: 'Opening Asset',
                    middleLabel: 'Interest Income',
                    closingLabel: 'Closing Asset',
                    accentColor: const Color(0xFF0EA5E9),
                  ),
                ),
              if (selectedContracts.first.restorationSchedule.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(bottom: 24),
                  child: _buildAuxiliaryScheduleCard(
                    title: 'Restoration Provision Unwinding Schedule (Ind AS 37)',
                    subtitle:
                        'Discount unwinding of estimated dismantling/restoration obligation over lease term.',
                    rows: selectedContracts.first.restorationSchedule,
                    openingKey: 'openingProvision',
                    incomeOrCostKey: 'financeCost',
                    closingKey: 'closingProvision',
                    openingLabel: 'Opening Provision',
                    middleLabel: 'Finance Cost',
                    closingLabel: 'Closing Provision',
                    accentColor: const Color(0xFFF59E0B),
                  ),
                ),
            ] else
              Padding(
                padding: const EdgeInsets.only(bottom: 24),
                child: _buildAggregatedScheduleTable(
                  selectedContracts,
                  fyStartMonth,
                ),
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

  Widget _buildSummaryCards(
    List<LeaseContractModel> selectedContracts,
    String activeFy,
    int fyStartMonth,
  ) {
    double totalOpeningLiability = 0;
    double totalOpeningROU = 0;
    double totalInterest = 0;
    double totalDepreciation = 0;
    final isFiltered = activeFy != 'ALL';

    for (var c in selectedContracts) {
      if (!isFiltered) {
        totalOpeningLiability += c.initialLiability;
        totalOpeningROU += c.initialROU;
        totalInterest += c.schedule.fold<double>(
          0,
          (s, r) => s + ((r['interest'] as num?) ?? 0).toDouble(),
        );
        totalDepreciation += c.schedule.fold<double>(
          0,
          (s, r) => s + ((r['depreciation'] as num?) ?? 0).toDouble(),
        );
      } else {
        final fyRows = c.schedule.where((r) {
          final d = r['date']?.toString();
          if (d == null || d.length < 7) return false;
          return _fyForMonthKey(d.substring(0, 7), fyStartMonth) == activeFy;
        }).toList();
        if (fyRows.isNotEmpty) {
          totalOpeningLiability +=
              ((fyRows.first['openingBalance'] as num?) ?? 0).toDouble();
          totalOpeningROU +=
              ((fyRows.first['openingRou'] as num?) ?? 0).toDouble();
          totalInterest += fyRows.fold<double>(
            0,
            (s, r) => s + ((r['interest'] as num?) ?? 0).toDouble(),
          );
          totalDepreciation += fyRows.fold<double>(
            0,
            (s, r) => s + ((r['depreciation'] as num?) ?? 0).toDouble(),
          );
        }
      }
    }

    final scopeSuffix = isFiltered ? ' ($activeFy)' : ' (All Years)';

    return ResponsiveGrid(
      desktopCols: 4,
      tabletCols: 2,
      mobileCols: 1,
      children: [
        _kpi(
          isFiltered ? 'Opening Liability$scopeSuffix' : 'Total Opening Liability',
          '₹${_fmt(totalOpeningLiability)}',
          Icons.account_balance,
          const Color(0xFF4F46E5),
        ),
        _kpi(
          'Interest Exp$scopeSuffix',
          '₹${_fmt(totalInterest)}',
          Icons.show_chart,
          const Color(0xFFF59E0B),
        ),
        _kpi(
          isFiltered ? 'Opening ROU$scopeSuffix' : 'Total Initial ROU',
          '₹${_fmt(totalOpeningROU)}',
          Icons.real_estate_agent,
          const Color(0xFF8B5CF6),
        ),
        _kpi(
          'Depreciation$scopeSuffix',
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

  Widget _buildScheduleTable(
    LeaseContractModel c,
    String activeFy,
    int fyStartMonth,
  ) {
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

      if (activeFy != 'ALL') {
        final rawD = row['date']?.toString();
        if (rawD == null ||
            rawD.length < 7 ||
            _fyForMonthKey(rawD.substring(0, 7), fyStartMonth) != activeFy) {
          continue;
        }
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

  Widget _buildAuxiliaryScheduleCard({
    required String title,
    required String subtitle,
    required List<Map<String, dynamic>> rows,
    required String openingKey,
    required String incomeOrCostKey,
    required String closingKey,
    required String openingLabel,
    required String middleLabel,
    required String closingLabel,
    required Color accentColor,
  }) {
    return Container(
      width: double.infinity,
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFFE2E8F0)),
      ),
      child: ExpansionTile(
        tilePadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 6),
        title: Text(
          '$title (${rows.length} periods)',
          style: const TextStyle(
            fontSize: 15,
            fontWeight: FontWeight.w600,
            color: Color(0xFF0F172A),
          ),
        ),
        subtitle: Text(
          subtitle,
          style: const TextStyle(fontSize: 12.5, color: Color(0xFF64748B)),
        ),
        children: [
          const Divider(height: 1, color: Color(0xFFE2E8F0)),
          ScrollableDataTable(
            child: DataTable(
              headingRowColor: WidgetStateProperty.all(const Color(0xFFF8FAFC)),
              columns: [
                const DataColumn(label: Text('Date / Period')),
                DataColumn(label: Text(openingLabel), numeric: true),
                DataColumn(label: Text(middleLabel), numeric: true),
                DataColumn(label: Text(closingLabel), numeric: true),
              ],
              rows: rows.map((r) {
                final p = r['period'] ?? '';
                final d = r['date'] != null
                    ? '${formatDateStrDdMmYyyy(r['date'])} (P$p)'
                    : 'Period $p';
                return DataRow(
                  cells: [
                    DataCell(Text(d)),
                    DataCell(
                      Text(
                        '₹${_fmt(((r[openingKey] as num?) ?? 0).toDouble())}',
                      ),
                    ),
                    DataCell(
                      Text(
                        '₹${_fmt(((r[incomeOrCostKey] as num?) ?? 0).toDouble())}',
                        style: TextStyle(
                          color: accentColor,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    DataCell(
                      Text(
                        '₹${_fmt(((r[closingKey] as num?) ?? 0).toDouble())}',
                        style: const TextStyle(fontWeight: FontWeight.w600),
                      ),
                    ),
                  ],
                );
              }).toList(),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildAggregatedScheduleTable(
    List<LeaseContractModel> contracts,
    int fyStartMonth,
  ) {
    // Aggregate data by Calendar Month (YYYY-MM) while separating amendment
    // remeasurements cleanly into dedicated Liability & ROU Remeasurement columns.
    final Map<String, Map<String, double>> agg = {};
    final Map<String, List<String>> activeLeasesByMonth = {};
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
            'principalReduction': 0.0,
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
        final principalRed =
            ((row['principalReduction'] as num?)?.toDouble()) ??
            (payment - interest);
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
        activeLeasesByMonth.putIfAbsent(bucketKey, () => []).add(c.title);
        periodData['carryOpeningLiab'] =
            periodData['carryOpeningLiab']! + carryLiab;
        periodData['liabRemeas'] = periodData['liabRemeas']! + liabAdj;
        periodData['revisedOpeningLiab'] =
            periodData['revisedOpeningLiab']! + revisedOpenLiab;
        periodData['payment'] = periodData['payment']! + payment;
        periodData['interest'] = periodData['interest']! + interest;
        periodData['principalReduction'] =
            periodData['principalReduction']! + principalRed;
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

    // Build dynamic Financial Year list honoring Workspace FY Start setting
    String fyForMonthKey(String mk) => _fyForMonthKey(mk, fyStartMonth);

    final availableFys = <String>[];
    for (final k in sortedKeys) {
      final fy = fyForMonthKey(k);
      if (fy != 'Other' && !availableFys.contains(fy)) {
        availableFys.add(fy);
      }
    }
    final activeFy = (_selectedFy != 'ALL' && availableFys.contains(_selectedFy))
        ? _selectedFy
        : 'ALL';
    final displayedKeys = activeFy == 'ALL'
        ? sortedKeys
        : sortedKeys.where((k) => fyForMonthKey(k) == activeFy).toList();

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
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Calendar-Aligned Aggregated Portfolio Schedule',
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w600,
                        color: Color(0xFF0F172A),
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '${contracts.length} Leases Selected  •  Showing ${displayedKeys.length} of ${sortedKeys.length} months (${displayedKeys.isNotEmpty ? '${_formatMonthKey(displayedKeys.first)} → ${_formatMonthKey(displayedKeys.last)}' : 'None'})',
                      style: const TextStyle(
                        color: Color(0xFF64748B),
                        fontSize: 12.5,
                      ),
                    ),
                  ],
                ),
                Wrap(
                  spacing: 10,
                  runSpacing: 8,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    if (availableFys.isNotEmpty)
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: const Color(0xFFF8FAFC),
                          border: Border.all(color: const Color(0xFFCBD5E1)),
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: DropdownButton<String>(
                          value: activeFy,
                          underline: const SizedBox(),
                          isDense: true,
                          items: [
                            const DropdownMenuItem(
                              value: 'ALL',
                              child: Text(
                                'All Years (Full Timeline)',
                                style: TextStyle(fontSize: 12.5),
                              ),
                            ),
                            ...availableFys.map(
                              (fy) => DropdownMenuItem(
                                value: fy,
                                child: Text(
                                  fy,
                                  style: const TextStyle(fontSize: 12.5),
                                ),
                              ),
                            ),
                          ],
                          onChanged: (v) {
                            if (v != null) setState(() => _selectedFy = v);
                          },
                        ),
                      ),
                    OutlinedButton.icon(
                      onPressed: () async {
                        try {
                          final todayIso = toIsoDateString(DateTime.now());
                          await LeaseApiService.exportPortfolio(
                            todayIso,
                            contracts.map((c) => c.toApiMap()).toList(),
                          );
                          ref.read(notificationsProvider.notifier).notify(
                            title: 'Consolidated Excel Exported',
                            message:
                                'Downloaded consolidated workbook with ${contracts.length} individual lease working tabs.',
                            category: NotificationCategory.reports,
                            severity: NotificationSeverity.success,
                            actionRoute: '/amortisation',
                            actionLabel: 'View schedules',
                          );
                          ref.read(auditServiceProvider).logEvent(
                            action: 'Excel Exported',
                            module: 'Amortisation',
                            details:
                                'Exported consolidated multi-lease Excel workbook for ${contracts.length} selected leases.',
                          );
                          if (mounted) {
                            ScaffoldMessenger.of(context).showSnackBar(
                              SnackBar(
                                content: Text(
                                  'Downloaded consolidated Excel with ${contracts.length} separate lease tabs',
                                ),
                                backgroundColor: const Color(0xFF10B981),
                              ),
                            );
                          }
                        } catch (e) {
                          if (mounted) {
                            ScaffoldMessenger.of(context).showSnackBar(
                              SnackBar(
                                content: Text('Excel export failed: $e'),
                                backgroundColor: const Color(0xFFEF4444),
                              ),
                            );
                          }
                        }
                      },
                      icon: const Icon(Icons.download, size: 16),
                      label: Text('Export Consolidated Excel (${contracts.length} Leases)'),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: const Color(0xFF3B82F6),
                        side: const BorderSide(color: Color(0xFF3B82F6)),
                      ),
                    ),
                  ],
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
                const DataColumn(label: Text('Active Leases')),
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
              rows: displayedKeys.map((monthKey) {
                final row = agg[monthKey]!;
                final activeList = activeLeasesByMonth[monthKey] ?? const [];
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
                            _formatMonthKey(monthKey),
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
                      Tooltip(
                        message: activeList.join(', '),
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 3,
                          ),
                          decoration: BoxDecoration(
                            color: activeList.length == contracts.length
                                ? const Color(0xFFECFDF5)
                                : const Color(0xFFF1F5F9),
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Text(
                            '${activeList.length} of ${contracts.length}',
                            style: TextStyle(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w600,
                              color: activeList.length == contracts.length
                                  ? const Color(0xFF047857)
                                  : const Color(0xFF475569),
                            ),
                          ),
                        ),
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

  String _formatMonthKey(String key) {
    final m = RegExp(r'^(\d{4})-(\d{2})$').firstMatch(key);
    if (m == null) return key;
    const months = [
      'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
      'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
    ];
    final idx = (int.tryParse(m.group(2)!) ?? 1) - 1;
    if (idx < 0 || idx >= 12) return key;
    return '${months[idx]}-${m.group(1)}';
  }

  String _fmt(double v) {
    if (_exactFigures) return _exactFmt.format(v);
    if (v.abs() >= 10000000) return '${(v / 10000000).toStringAsFixed(2)} Cr';
    if (v.abs() >= 100000) return '${(v / 100000).toStringAsFixed(2)} L';
    return v.toStringAsFixed(2);
  }
}
