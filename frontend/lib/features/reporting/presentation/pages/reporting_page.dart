import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;
import '../../../../core/storage/web_storage.dart';
import '../../../../core/utils/formatters.dart';
import '../../../../core/widgets/responsive_widgets.dart';
import '../../../../core/providers/notifications_provider.dart';
import '../../../../core/providers/user_provider.dart';
import '../../../audit/data/audit_service.dart';
import '../../../lease_contracts/data/lease_contract_model.dart';
import '../../../lease_contracts/providers/lease_contracts_provider.dart';
import '../../../lease_contracts/data/lease_api_service.dart';
import '../../../onboarding/onboarding_provider.dart';

class ReportingPage extends ConsumerStatefulWidget {
  const ReportingPage({super.key});
  @override
  ConsumerState<ReportingPage> createState() => _ReportingPageState();
}

class _ReportingPageState extends ConsumerState<ReportingPage> {
  static String _defaultFyStartDdMmYyyy(DateTime refDate, {int fyStartMonth = 4}) {
    final fyYear = refDate.month >= fyStartMonth ? refDate.year : refDate.year - 1;
    return formatDateDdMmYyyy(DateTime(fyYear, fyStartMonth, 1));
  }

  late final TextEditingController _periodStartCtrl;
  final _dateCtrl = TextEditingController(
    text: formatDateDdMmYyyy(DateTime.now()),
  );
  final _taxRateCtrl = TextEditingController(text: '25.0');
  final Map<String, bool> _selectedLeases = {};
  Map<String, dynamic>? _reportData;
  bool _isReportStale = false;
  bool _isLoading = false;
  bool _isExporting = false;
  bool _showYearWise = false;
  String? _lockedUntilDate;

  @override
  void initState() {
    super.initState();
    final fyPref = ref.read(userProfileProvider).financialYearStart;
    final fyStartMonth = fyPref.startsWith('January')
        ? 1
        : (fyPref.startsWith('July') ? 7 : 4);
    _periodStartCtrl = TextEditingController(
      text: _defaultFyStartDdMmYyyy(DateTime.now(), fyStartMonth: fyStartMonth),
    );
    final savedLock = readLocalStorage('fintools_period_lock_until');
    if (savedLock != null && savedLock.isNotEmpty) {
      _lockedUntilDate = savedLock;
    }
    _periodStartCtrl.addListener(_markStaleIfReportLoaded);
    _dateCtrl.addListener(_markStaleIfReportLoaded);
    _taxRateCtrl.addListener(_markStaleIfReportLoaded);
  }

  void _markStaleIfReportLoaded() {
    if (_reportData != null && !_isReportStale && mounted) {
      setState(() => _isReportStale = true);
    }
  }

  @override
  void dispose() {
    _periodStartCtrl.dispose();
    _dateCtrl.dispose();
    _taxRateCtrl.dispose();
    super.dispose();
  }

  Future<void> _lockReportingPeriod() async {
    final cutoffDisplay = _dateCtrl.text.trim();
    final cutoff = normalizeToIsoDateOrEmpty(cutoffDisplay);
    if (cutoff.isEmpty) return;
    final cutoffDdMmYyyy = formatDateStrDdMmYyyy(cutoff);
    try {
      await LeaseApiService.createPeriodLock(
        lockedUntil: cutoff,
        reason: 'ICFR Period Close Lock from Reporting',
      );
      writeLocalStorage('fintools_period_lock_until', cutoff);
      ref
          .read(onboardingProgressProvider.notifier)
          .markDisclosuresGenerated();
      ref.read(notificationsProvider.notifier).notify(
        title: 'Reporting Period Locked (ICFR)',
        message:
            'Lease transactions locked on or before $cutoffDdMmYyyy to protect audited closing balances.',
        category: NotificationCategory.reports,
        severity: NotificationSeverity.warning,
        actionRoute: '/reporting',
        actionLabel: 'View disclosures',
      );
      ref.read(auditServiceProvider).logEvent(
        action: 'Period Locked',
        module: 'Reporting',
        details: 'ICFR Period Close Lock recorded through $cutoffDdMmYyyy.',
      );
      if (!mounted) return;
      setState(() => _lockedUntilDate = cutoff);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('ICFR Period Close Lock recorded through $cutoffDdMmYyyy'),
          backgroundColor: const Color(0xFF0F172A),
        ),
      );
    } catch (_) {
      writeLocalStorage('fintools_period_lock_until', cutoff);
      // Even if Postgres is offline, reflect local session close lock feedback
      ref.read(notificationsProvider.notifier).notify(
        title: 'Reporting Period Locked',
        message: 'Local ICFR period lock set through $cutoffDdMmYyyy.',
        category: NotificationCategory.reports,
        severity: NotificationSeverity.warning,
        actionRoute: '/reporting',
        actionLabel: 'View disclosures',
      );
      ref.read(auditServiceProvider).logEvent(
        action: 'Period Locked',
        module: 'Reporting',
        details: 'Local ICFR Period Close Lock recorded through $cutoffDdMmYyyy.',
      );
      if (!mounted) return;
      setState(() => _lockedUntilDate = cutoff);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Period lock set locally through $cutoffDdMmYyyy'),
          backgroundColor: const Color(0xFF4F46E5),
        ),
      );
    }
  }

  void _initSelections(List<LeaseContractModel> contracts) {
    for (final c in contracts) {
      _selectedLeases.putIfAbsent(c.id, () => true);
    }
  }

  Future<void> _generateReport(List<LeaseContractModel> contracts) async {
    setState(() => _isLoading = true);
    try {
      final selected = contracts
          .where((c) => _selectedLeases[c.id] == true)
          .toList();
      if (selected.isEmpty) throw Exception('Select at least one lease');

      final uri = Uri.parse('${LeaseApiService.baseUrl}/reporting');
      final headers = await LeaseApiService.authHeaders();
      final repIso = normalizeToIsoDateOrEmpty(_dateCtrl.text.trim());
      final startIso = normalizeToIsoDateOrEmpty(_periodStartCtrl.text.trim());
      final response = await http.post(
        uri,
        headers: headers,
        body: jsonEncode({
          'reportingDate': repIso.isNotEmpty ? repIso : _dateCtrl.text.trim(),
          if (startIso.isNotEmpty) 'periodStartDate': startIso,
          'taxRate': double.tryParse(_taxRateCtrl.text.trim()) ?? 25.0,
          'leases': selected.map((c) => c.toApiMap()).toList(),
        }),
      );
      if (response.statusCode == 200) {
        final body = jsonDecode(response.body) as Map<String, dynamic>;
        setState(() {
          _reportData = body['data'] as Map<String, dynamic>?;
          _isReportStale = false;
        });
        ref
            .read(onboardingProgressProvider.notifier)
            .markDisclosuresGenerated();
        ref.read(notificationsProvider.notifier).notify(
          title: 'Statutory Disclosures Generated',
          message:
              'Schedule III, maturity analysis & Ind AS 12 deferred tax computed for ${selected.length} lease(s) as of ${_dateCtrl.text.trim()}.',
          category: NotificationCategory.reports,
          severity: NotificationSeverity.success,
          actionRoute: '/reporting',
          actionLabel: 'View report',
        );
        ref.read(auditServiceProvider).logEvent(
          action: 'Disclosures Generated',
          module: 'Reporting',
          details:
              'Generated statutory disclosures for ${selected.length} lease(s) as of ${_dateCtrl.text.trim()} (Tax rate ${_taxRateCtrl.text.trim()}%).',
        );
      } else {
        throw Exception('Report error: ${response.body}');
      }
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Error: $e'),
          backgroundColor: const Color(0xFFEF4444),
        ),
      );
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  Future<void> _exportExcel(List<LeaseContractModel> contracts) async {
    setState(() => _isExporting = true);
    try {
      final selected = contracts
          .where((c) => _selectedLeases[c.id] == true)
          .toList();
      if (selected.isEmpty) throw Exception('Select at least one lease');
      final repIso = normalizeToIsoDateOrEmpty(_dateCtrl.text.trim());
      final startIso = normalizeToIsoDateOrEmpty(_periodStartCtrl.text.trim());
      await LeaseApiService.exportPortfolio(
        repIso.isNotEmpty ? repIso : _dateCtrl.text.trim(),
        selected.map((c) => c.toApiMap()).toList(),
        periodStartDate: startIso.isNotEmpty ? startIso : null,
      );
      ref
          .read(onboardingProgressProvider.notifier)
          .markDisclosuresGenerated();
      ref.read(notificationsProvider.notifier).notify(
        title: 'Audit Pack Excel Exported',
        message:
            'Formula-linked disclosure workbook downloaded for ${selected.length} lease(s) (${_dateCtrl.text.trim()}).',
        category: NotificationCategory.reports,
        severity: NotificationSeverity.success,
        actionRoute: '/reporting',
        actionLabel: 'Open reports',
      );
      ref.read(auditServiceProvider).logEvent(
        action: 'Excel Exported',
        module: 'Reporting',
        details:
            'Exported Audit Pack Excel workbook for ${selected.length} lease(s) as of ${_dateCtrl.text.trim()}.',
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Excel downloaded with linked workings'),
          backgroundColor: Color(0xFF10B981),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Export error: $e'),
          backgroundColor: const Color(0xFFEF4444),
        ),
      );
    } finally {
      if (mounted) setState(() => _isExporting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final contracts = ref.watch(leaseContractsProvider);
    _initSelections(contracts);
    final selectedCount = _selectedLeases.values.where((v) => v).length;

    return SingleChildScrollView(
      padding: responsivePagePadding(context),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Reportings',
            style: TextStyle(
              fontSize: 28,
              fontWeight: FontWeight.bold,
              color: Color(0xFF0F172A),
            ),
          ),
          const SizedBox(height: 4),
          const Text(
            'Select a reporting date, choose leases, and generate summary reports with downloadable Excel workings.',
            style: TextStyle(color: Color(0xFF64748B), fontSize: 15),
          ),
          const SizedBox(height: 24),
          if (contracts.isEmpty)
            _emptyState()
          else ...[
            _controlPanel(contracts, selectedCount),
            const SizedBox(height: 24),
            _leaseSelector(contracts),
            if (_reportData != null && _isReportStale) ...[
              const SizedBox(height: 16),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 12,
                ),
                decoration: BoxDecoration(
                  color: const Color(0xFFFFFBEB),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: const Color(0xFFF59E0B)),
                ),
                child: Row(
                  children: [
                    const Icon(
                      Icons.sync_problem_outlined,
                      color: Color(0xFFB45309),
                      size: 20,
                    ),
                    const SizedBox(width: 10),
                    const Expanded(
                      child: Text(
                        'Date range, tax rate, or lease selection changed since this report was generated. Refresh to update numbers.',
                        style: TextStyle(
                          color: Color(0xFF92400E),
                          fontSize: 13,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    ElevatedButton(
                      onPressed: _isLoading
                          ? null
                          : () => _generateReport(contracts),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xFFD97706),
                        foregroundColor: Colors.white,
                      ),
                      child: const Text('Refresh Now'),
                    ),
                  ],
                ),
              ),
            ],
            const SizedBox(height: 24),
            if (_reportData != null) _reportSummary(),
            if (_reportData != null) const SizedBox(height: 24),
            if (_reportData != null) _disclosures(),
            if (_reportData != null) const SizedBox(height: 24),
            if (_reportData != null) _rollForwardAndReconciliation(),
            if (_reportData != null) const SizedBox(height: 24),
            if (_reportData != null) _leaseDetails(),
          ],
        ],
      ),
    );
  }

  Widget _emptyState() => Container(
    width: double.infinity,
    padding: const EdgeInsets.symmetric(vertical: 64),
    decoration: BoxDecoration(
      color: Colors.white,
      borderRadius: BorderRadius.circular(12),
      border: Border.all(color: const Color(0xFFE2E8F0)),
    ),
    child: const Column(
      children: [
        Icon(Icons.assessment_outlined, size: 48, color: Color(0xFFCBD5E1)),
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

  Widget _controlPanel(
    List<LeaseContractModel> contracts,
    int selectedCount,
  ) => Container(
    width: double.infinity,
    padding: const EdgeInsets.all(20),
    decoration: BoxDecoration(
      color: Colors.white,
      borderRadius: BorderRadius.circular(12),
      border: Border.all(color: const Color(0xFFE2E8F0)),
    ),
    child: Wrap(
      spacing: 12,
      runSpacing: 12,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        SizedBox(
          width: 210,
          child: TextFormField(
            controller: _periodStartCtrl,
            decoration: InputDecoration(
              labelText: 'Period Start (Optional)',
              hintText: 'DD-MM-YYYY',
              border: const OutlineInputBorder(),
              prefixIcon: const Icon(Icons.date_range, size: 18),
              suffixIcon: IconButton(
                tooltip: 'Pick date',
                icon: const Icon(Icons.calendar_today, size: 16),
                onPressed: () async {
                  final init = parseFlexibleDate(_periodStartCtrl.text) ?? DateTime.now();
                  final d = await showDatePicker(
                    context: context,
                    initialDate: init,
                    firstDate: DateTime(2000),
                    lastDate: DateTime(2050),
                  );
                  if (d != null) setState(() => _periodStartCtrl.text = formatDateDdMmYyyy(d));
                },
              ),
              contentPadding: const EdgeInsets.symmetric(
                horizontal: 12,
                vertical: 12,
              ),
            ),
          ),
        ),
        SizedBox(
          width: 210,
          child: TextFormField(
            controller: _dateCtrl,
            decoration: InputDecoration(
              labelText: 'Reporting Date',
              hintText: 'DD-MM-YYYY',
              border: const OutlineInputBorder(),
              prefixIcon: const Icon(Icons.calendar_today, size: 18),
              suffixIcon: IconButton(
                tooltip: 'Pick date',
                icon: const Icon(Icons.edit_calendar, size: 16),
                onPressed: () async {
                  final init = parseFlexibleDate(_dateCtrl.text) ?? DateTime.now();
                  final d = await showDatePicker(
                    context: context,
                    initialDate: init,
                    firstDate: DateTime(2000),
                    lastDate: DateTime(2050),
                  );
                  if (d != null) setState(() => _dateCtrl.text = formatDateDdMmYyyy(d));
                },
              ),
              contentPadding: const EdgeInsets.symmetric(
                horizontal: 12,
                vertical: 12,
              ),
            ),
          ),
        ),
        SizedBox(
          width: 130,
          child: TextFormField(
            controller: _taxRateCtrl,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: const InputDecoration(
              labelText: 'Tax Rate (%)',
              border: OutlineInputBorder(),
              prefixIcon: Icon(Icons.percent, size: 18),
              contentPadding: EdgeInsets.symmetric(
                horizontal: 12,
                vertical: 12,
              ),
            ),
          ),
        ),
        Text(
          '$selectedCount of ${contracts.length} selected',
          style: const TextStyle(color: Color(0xFF64748B), fontSize: 13),
        ),
        OutlinedButton.icon(
          onPressed: _isLoading ? null : () => _generateReport(contracts),
          icon: _isLoading
              ? const SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : const Icon(Icons.assessment, size: 18),
          label: Text(_isLoading ? 'Generating...' : 'Generate Report'),
          style: OutlinedButton.styleFrom(
            foregroundColor: const Color(0xFF4F46E5),
            side: const BorderSide(color: Color(0xFF4F46E5)),
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
          ),
        ),
        OutlinedButton.icon(
          onPressed: _lockReportingPeriod,
          icon: Icon(
            _lockedUntilDate != null ? Icons.lock : Icons.lock_open,
            size: 16,
          ),
          label: Text(
            _lockedUntilDate != null
                ? 'Locked ≤ ${formatDateStrDdMmYyyy(_lockedUntilDate)}'
                : 'Lock Period (ICFR)',
          ),
          style: OutlinedButton.styleFrom(
            foregroundColor: const Color(0xFF0F172A),
            side: const BorderSide(color: Color(0xFFCBD5E1)),
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
          ),
        ),
        ElevatedButton.icon(
          onPressed: _isExporting ? null : () => _exportExcel(contracts),
          icon: _isExporting
              ? const SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: Colors.white,
                  ),
                )
              : const Icon(Icons.download, size: 18),
          label: Text(
            _isExporting ? 'Exporting...' : 'Download Excel',
          ),
          style: ElevatedButton.styleFrom(
            backgroundColor: const Color(0xFF10B981),
            foregroundColor: Colors.white,
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
          ),
        ),
      ],
    ),
  );

  Widget _leaseSelector(List<LeaseContractModel> contracts) => Container(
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
            const Text(
              'Select Leases for Report / Export',
              style: TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w600,
                color: Color(0xFF0F172A),
              ),
            ),
            Row(
              children: [
                TextButton(
                  onPressed: () => setState(() {
                    for (final c in contracts) {
                      _selectedLeases[c.id] = true;
                    }
                    if (_reportData != null) _isReportStale = true;
                  }),
                  child: const Text('Select All'),
                ),
                TextButton(
                  onPressed: () => setState(() {
                    for (final c in contracts) {
                      _selectedLeases[c.id] = false;
                    }
                    if (_reportData != null) _isReportStale = true;
                  }),
                  child: const Text('Deselect All'),
                ),
              ],
            ),
          ],
        ),
        const SizedBox(height: 12),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: contracts.map((c) {
            final sel = _selectedLeases[c.id] == true;
            return FilterChip(
              selected: sel,
              label: Text(
                '${c.title} (₹${_f(c.initialLiability)})',
                style: TextStyle(
                  fontSize: 13,
                  color: sel
                      ? const Color(0xFF4F46E5)
                      : const Color(0xFF475569),
                ),
              ),
              onSelected: (v) => setState(() {
                _selectedLeases[c.id] = v;
                if (_reportData != null) _isReportStale = true;
              }),
              selectedColor: const Color(0xFFEEF2FF),
              checkmarkColor: const Color(0xFF4F46E5),
            );
          }).toList(),
        ),
      ],
    ),
  );

  Widget _reportSummary() {
    final s = _reportData!['summary'] as Map<String, dynamic>;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFF4F46E5), width: 1.5),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                s['periodStartDate'] != null
                    ? 'Report Summary — ${formatDateStrDdMmYyyy(s['periodStartDate'])} to ${formatDateStrDdMmYyyy(s['reportingDate'])}'
                    : 'Report Summary — As of ${formatDateStrDdMmYyyy(s['reportingDate'])} (Single Month P&L)',
                style: const TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w600,
                  color: Color(0xFF0F172A),
                ),
              ),
              Wrap(
                spacing: 8,
                runSpacing: 6,
                children: [
                  _pill(
                    'Active',
                    '${s['activeLeases']}',
                    const Color(0xFF10B981),
                  ),
                  _pill(
                    'Expired',
                    '${s['expiredLeases']}',
                    const Color(0xFFF59E0B),
                  ),
                  if (((s['notYetCommencedLeases'] as num?) ?? 0) > 0)
                    _pill(
                      'Not Commenced',
                      '${s['notYetCommencedLeases']}',
                      const Color(0xFF3B82F6),
                    ),
                  if (((s['exemptLeases'] as num?) ?? 0) > 0)
                    _pill(
                      'Exempt',
                      '${s['exemptLeases']}',
                      const Color(0xFF8B5CF6),
                    ),
                ],
              ),
            ],
          ),
          const SizedBox(height: 20),
          ResponsiveGrid(
            desktopCols: 4,
            tabletCols: 2,
            mobileCols: 1,
            children: [
              _sc(
                'Total Liability',
                '₹${_f((s['totalClosingLiability'] as num).toDouble())}',
                const Color(0xFF4F46E5),
              ),
              _sc(
                'Total ROU',
                '₹${_f((s['totalClosingROU'] as num).toDouble())}',
                const Color(0xFF8B5CF6),
              ),
              _sc(
                s['periodStartDate'] != null
                    ? 'Period Interest'
                    : 'Current Month Interest',
                '₹${_f((s['totalInterestForPeriod'] as num).toDouble())}',
                const Color(0xFFF59E0B),
              ),
              _sc(
                s['periodStartDate'] != null
                    ? 'Period Depreciation'
                    : 'Current Month Depreciation',
                '₹${_f((s['totalDepreciationForPeriod'] as num).toDouble())}',
                const Color(0xFF10B981),
              ),
              _sc(
                'Current Liability (≤ 12m)',
                '₹${_f(((s['totalCurrentLeaseLiability'] as num?) ?? 0).toDouble())}',
                const Color(0xFF0EA5E9),
              ),
              _sc(
                'Non-Current Liability (> 12m)',
                '₹${_f(((s['totalNonCurrentLeaseLiability'] as num?) ?? 0).toDouble())}',
                const Color(0xFF6366F1),
              ),
              _sc(
                'Wtd. Avg. Remaining Term',
                '${((s['weightedAverageRemainingTermYears'] as num?) ?? 0).toStringAsFixed(2)} yrs',
                const Color(0xFF64748B),
              ),
              _sc(
                'Wtd. Avg. IBR',
                '${((s['weightedAverageDiscountRate'] as num?) ?? 0).toStringAsFixed(2)}%',
                const Color(0xFF0F172A),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _disclosures() {
    final s = _reportData!['summary'] as Map<String, dynamic>;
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
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
            child: Row(
              children: [
                const Text(
                  'Statutory Disclosures',
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w600,
                    color: Color(0xFF0F172A),
                  ),
                ),
                const Spacer(),
                const Text(
                  'Year-wise Breakdown',
                  style: TextStyle(color: Color(0xFF475569), fontSize: 13),
                ),
                Switch(
                  value: _showYearWise,
                  onChanged: (v) => setState(() => _showYearWise = v),
                  activeTrackColor: const Color(0xFF4F46E5),
                ),
              ],
            ),
          ),
          const Divider(color: Color(0xFFE2E8F0), height: 1),
          Padding(
            padding: const EdgeInsets.all(20),
            child: ResponsiveGrid(
              desktopCols: 2,
              tabletCols: 1,
              mobileCols: 1,
              spacing: 28,
              runSpacing: 24,
              children: [
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Maturity Analysis (Undiscounted Cash Flows)',
                      style: TextStyle(
                        fontWeight: FontWeight.w600,
                        color: Color(0xFF475569),
                      ),
                    ),
                    const SizedBox(height: 12),
                    if (!_showYearWise) ...[
                      _discRow(
                        'Not later than one year',
                        s['totalMaturityAnalysis']?['lessThanOneYear'] ?? 0,
                      ),
                      _discRow(
                        'Later than one year and not later than five years',
                        s['totalMaturityAnalysis']?['oneToFiveYears'] ?? 0,
                      ),
                      _discRow(
                        'Later than five years',
                        s['totalMaturityAnalysis']?['moreThanFiveYears'] ?? 0,
                      ),
                    ] else ...[
                      _discRow(
                        'Year 1',
                        s['totalMaturityAnalysis']?['year1'] ?? 0,
                      ),
                      _discRow(
                        'Year 2',
                        s['totalMaturityAnalysis']?['year2'] ?? 0,
                      ),
                      _discRow(
                        'Year 3',
                        s['totalMaturityAnalysis']?['year3'] ?? 0,
                      ),
                      _discRow(
                        'Year 4',
                        s['totalMaturityAnalysis']?['year4'] ?? 0,
                      ),
                      _discRow(
                        'Year 5',
                        s['totalMaturityAnalysis']?['year5'] ?? 0,
                      ),
                      _discRow(
                        'Year 6+',
                        s['totalMaturityAnalysis']?['year6Plus'] ?? 0,
                      ),
                    ],
                    const Divider(),
                    _discRow(
                      'Total Undiscounted Lease Payments',
                      s['totalMaturityAnalysis']?['totalUndiscountedLeasePayments'] ??
                          0,
                      isBold: true,
                    ),
                    _discRow(
                      'Less: Future Finance Charges',
                      s['totalMaturityAnalysis']?['lessFutureFinanceCharges'] ??
                          0,
                    ),
                    _discRow(
                      'Present Value of Lease Liability (Ind AS 116.58)',
                      s['totalMaturityAnalysis']?['presentValueOfLeaseLiability'] ??
                          s['totalClosingLiability'] ??
                          0,
                      isBold: true,
                    ),
                  ],
                ),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Deferred Tax (Ind AS 12 / IAS 12)',
                      style: TextStyle(
                        fontWeight: FontWeight.w600,
                        color: Color(0xFF475569),
                      ),
                    ),
                    const SizedBox(height: 12),
                    _discRow(
                      'Deferred Tax Asset (DTA)',
                      s['totalDeferredTaxAsset'] ?? s['deferredTaxAsset'] ?? 0,
                    ),
                    _discRow(
                      'Deferred Tax Liability (DTL)',
                      s['totalDeferredTaxLiability'] ??
                          s['deferredTaxLiability'] ??
                          0,
                    ),
                    const Divider(),
                    _discRow(
                      'Net Deferred Tax Position (DTA − DTL)',
                      s['netDeferredTax'] ??
                          (((s['totalDeferredTaxAsset'] as num?) ?? 0) -
                              ((s['totalDeferredTaxLiability'] as num?) ?? 0)),
                      isBold: true,
                    ),
                    _discRow(
                      'Net Temporary Timing Difference',
                      s['totalTemporaryTimingDifference'] ??
                          (((s['totalClosingLiability'] as num?) ?? 0) -
                              ((s['totalClosingROU'] as num?) ?? 0)),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _discRow(String label, dynamic value, {bool isBold = false}) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8.0),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Expanded(
            child: Text(
              label,
              style: TextStyle(
                fontSize: 14,
                color: const Color(0xFF334155),
                fontWeight: isBold ? FontWeight.w600 : FontWeight.normal,
              ),
            ),
          ),
          Text(
            '₹${_f((value as num?)?.toDouble() ?? 0)}',
            style: TextStyle(
              fontSize: 14,
              color: const Color(0xFF0F172A),
              fontWeight: isBold ? FontWeight.w700 : FontWeight.w500,
            ),
          ),
        ],
      ),
    );
  }

  Widget _rollForwardAndReconciliation() {
    final s = _reportData!['summary'] as Map<String, dynamic>;
    final rouRows = (s['rouRollForwardByAssetClass'] as List?) ?? [];
    final liabRecon =
        (s['liabilityReconciliation'] as Map<String, dynamic>?) ?? {};
    final cf = (s['cashFlowDisclosure'] as Map<String, dynamic>?) ?? {};

    return Column(
      children: [
        // 1. Asset-Class ROU Roll-Forward (Ind AS 116.53(a),(h),(j) & Schedule III)
        Container(
          width: double.infinity,
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: const Color(0xFFE2E8F0)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Padding(
                padding: EdgeInsets.all(20),
                child: Text(
                  'ROU Asset Roll-Forward by Asset Class (Ind AS 116.53 / Schedule III)',
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w600,
                    color: Color(0xFF0F172A),
                  ),
                ),
              ),
              const Divider(color: Color(0xFFE2E8F0), height: 1),
              if (rouRows.isEmpty)
                const Padding(
                  padding: EdgeInsets.all(20),
                  child: Text(
                    'No active ROU asset balances in selected period.',
                    style: TextStyle(color: Color(0xFF94A3B8)),
                  ),
                )
              else
                ScrollableDataTable(
                  child: DataTable(
                    headingRowColor: WidgetStateProperty.all(
                      const Color(0xFFF8FAFC),
                    ),
                    columns: const [
                      DataColumn(label: Text('Asset Class')),
                      DataColumn(label: Text('Leases')),
                      DataColumn(label: Text('Opening ROU')),
                      DataColumn(label: Text('Additions')),
                      DataColumn(label: Text('Depreciation')),
                      DataColumn(label: Text('Impairment')),
                      DataColumn(label: Text('Closing ROU')),
                    ],
                    rows: rouRows.map((raw) {
                      final r = raw as Map<String, dynamic>;
                      return DataRow(
                        cells: [
                          DataCell(
                            Text(
                              '${r['assetClass']}',
                              style: const TextStyle(
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                          DataCell(Text('${r['leaseCount']}')),
                          DataCell(
                            Text('₹${_f((r['openingRou'] as num).toDouble())}'),
                          ),
                          DataCell(
                            Text('₹${_f((r['additions'] as num).toDouble())}'),
                          ),
                          DataCell(
                            Text(
                              '₹${_f((r['depreciationForPeriod'] as num).toDouble())}',
                              style: const TextStyle(color: Color(0xFF10B981)),
                            ),
                          ),
                          DataCell(
                            Text(
                              '₹${_f((r['impairmentForPeriod'] as num).toDouble())}',
                            ),
                          ),
                          DataCell(
                            Text(
                              '₹${_f((r['closingRou'] as num).toDouble())}',
                              style: const TextStyle(
                                fontWeight: FontWeight.w700,
                                color: Color(0xFF8B5CF6),
                              ),
                            ),
                          ),
                        ],
                      );
                    }).toList(),
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: 24),
        // 2. Ind AS 7.44A Liability Movement & Cash Flow Note (Ind AS 116.53(g))
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(20),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: const Color(0xFFE2E8F0)),
          ),
          child: ResponsiveGrid(
            desktopCols: 2,
            tabletCols: 1,
            mobileCols: 1,
            spacing: 28,
            runSpacing: 24,
            children: [
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Lease Liability Movement Reconciliation (Ind AS 7.44A)',
                    style: TextStyle(
                      fontWeight: FontWeight.w600,
                      color: Color(0xFF475569),
                    ),
                  ),
                  const SizedBox(height: 12),
                  _discRow(
                    'Opening Lease Liability',
                    liabRecon['openingLiability'] ?? 0,
                  ),
                  _discRow(
                    'Add: New Lease Additions',
                    liabRecon['additions'] ?? 0,
                  ),
                  _discRow(
                    'Add: Interest Accretion',
                    liabRecon['interestAccretion'] ?? 0,
                  ),
                  _discRow(
                    'Add / (Less): Modifications & FX',
                    ((liabRecon['modifications'] as num?) ?? 0) +
                        ((liabRecon['fxTranslationDifference'] as num?) ?? 0),
                  ),
                  _discRow(
                    'Less: Cash Lease Payments',
                    liabRecon['cashPayments'] ?? 0,
                  ),
                  _discRow(
                    'Less: Terminations Derecognized',
                    liabRecon['terminationsDerecognized'] ?? 0,
                  ),
                  const Divider(),
                  _discRow(
                    'Closing Lease Liability',
                    liabRecon['closingLiability'] ?? 0,
                    isBold: true,
                  ),
                ],
              ),
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Cash Flow & Additional Ind AS 116.53 / 59 Disclosures',
                    style: TextStyle(
                      fontWeight: FontWeight.w600,
                      color: Color(0xFF475569),
                    ),
                  ),
                  const SizedBox(height: 12),
                  _discRow(
                    'Principal Paid — Financing (Ind AS 7)',
                    cf['principalPaidFinancing'] ?? 0,
                  ),
                  _discRow(
                    'Interest Paid — Financing (Ind AS 7.33)',
                    cf['interestPaidFinancing'] ?? 0,
                  ),
                  _discRow(
                    'Short-Term & Low-Value Expense (53(c)-(d))',
                    cf['shortTermAndLowValueOperating'] ?? 0,
                  ),
                  _discRow(
                    'Variable Lease Expense (53(e))',
                    cf['variableLeasePaymentsOperating'] ?? 0,
                  ),
                  _discRow(
                    'Leases Not Yet Commenced (59(b)(iv))',
                    s['totalUncommencedLeaseCommitments'] ?? 0,
                  ),
                  const Divider(),
                  _discRow(
                    'Total Cash Outflow for Leases (53(g))',
                    cf['totalCashOutflowForLeases'] ?? 0,
                    isBold: true,
                  ),
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _leaseDetails() {
    final details = (_reportData!['leaseDetails'] as List?) ?? [];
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
          const Padding(
            padding: EdgeInsets.all(20),
            child: Text(
              'Lease-wise Breakdown',
              style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w600,
                color: Color(0xFF0F172A),
              ),
            ),
          ),
          const Divider(color: Color(0xFFE2E8F0), height: 1),
          ScrollableDataTable(
            child: DataTable(
              headingRowColor: WidgetStateProperty.all(const Color(0xFFF8FAFC)),
              headingTextStyle: const TextStyle(
                fontWeight: FontWeight.w600,
                color: Color(0xFF475569),
                fontSize: 12,
              ),
              dataTextStyle: const TextStyle(
                color: Color(0xFF334155),
                fontSize: 13,
              ),
              columnSpacing: 16,
              columns: const [
                DataColumn(label: Text('Lease')),
                DataColumn(label: Text('Period')),
                DataColumn(label: Text('Closing Liab.')),
                DataColumn(label: Text('Interest')),
                DataColumn(label: Text('Payment')),
                DataColumn(label: Text('Closing ROU')),
                DataColumn(label: Text('Depreciation')),
                DataColumn(label: Text('Status')),
              ],
              rows: details.map((d) {
                final m = d as Map<String, dynamic>;
                final exp = m['isExpired'] == true;
                return DataRow(
                  cells: [
                    DataCell(
                      Text(
                        '${m['title']}',
                        style: const TextStyle(fontWeight: FontWeight.w600),
                      ),
                    ),
                    DataCell(Text('${m['reportingPeriod']}')),
                    DataCell(
                      Text(
                        '₹${_f((m['closingLiability'] as num).toDouble())}',
                        style: const TextStyle(fontWeight: FontWeight.w600),
                      ),
                    ),
                    DataCell(
                      Text(
                        '₹${_f((m['interestForPeriod'] as num).toDouble())}',
                        style: const TextStyle(color: Color(0xFFF59E0B)),
                      ),
                    ),
                    DataCell(
                      Text(
                        '₹${_f((m['paymentForPeriod'] as num).toDouble())}',
                        style: const TextStyle(color: Color(0xFF3B82F6)),
                      ),
                    ),
                    DataCell(
                      Text(
                        '₹${_f((m['closingROU'] as num).toDouble())}',
                        style: const TextStyle(
                          color: Color(0xFF8B5CF6),
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    DataCell(
                      Text(
                        '₹${_f((m['depreciationForPeriod'] as num).toDouble())}',
                        style: const TextStyle(color: Color(0xFF10B981)),
                      ),
                    ),
                    DataCell(
                      Builder(
                        builder: (_) {
                          final notCommenced = m['isNotYetCommenced'] == true;
                          final isExempt = m['isExempt'] == true;
                          final String statusLabel;
                          final Color statusColor;
                          if (notCommenced) {
                            statusLabel = 'Not Commenced';
                            statusColor = const Color(0xFF3B82F6);
                          } else if (isExempt) {
                            statusLabel = 'Exempt';
                            statusColor = const Color(0xFF8B5CF6);
                          } else if (exp) {
                            statusLabel = 'Expired';
                            statusColor = const Color(0xFFF59E0B);
                          } else {
                            statusLabel = 'Active';
                            statusColor = const Color(0xFF10B981);
                          }
                          return Text(
                            statusLabel,
                            style: TextStyle(
                              color: statusColor,
                              fontWeight: FontWeight.w600,
                              fontSize: 12,
                            ),
                          );
                        },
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

  Widget _sc(String label, String value, Color c) => Container(
    padding: const EdgeInsets.all(16),
    decoration: BoxDecoration(
      color: c.withAlpha(13),
      borderRadius: BorderRadius.circular(8),
      border: Border.all(color: c.withAlpha(51)),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontSize: 12,
            color: c,
            fontWeight: FontWeight.w500,
          ),
        ),
        const SizedBox(height: 6),
        Text(
          value,
          style: TextStyle(
            fontSize: 18,
            fontWeight: FontWeight.bold,
            color: c,
          ),
        ),
      ],
    ),
  );

  Widget _pill(String label, String value, Color c) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
    decoration: BoxDecoration(
      color: c.withAlpha(26),
      borderRadius: BorderRadius.circular(20),
    ),
    child: Text(
      '$label: $value',
      style: TextStyle(color: c, fontSize: 12, fontWeight: FontWeight.w600),
    ),
  );

  String _f(double v) {
    final absV = v.abs();
    final sign = v < 0 ? '-' : '';
    if (absV >= 10000000) return '$sign${(absV / 10000000).toStringAsFixed(2)} Cr';
    if (absV >= 100000) return '$sign${(absV / 100000).toStringAsFixed(2)} L';
    return '$sign${formatInr(absV, decimals: 2)}';
  }
}
