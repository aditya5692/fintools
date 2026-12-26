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
  bool _exactFigures = true;
  bool _isCoreFinancingEntity = false; // Ind AS 118 / IFRS 18 Para 65 main business activity toggle
  String _activeSection = 'STATUTORY'; // STATUTORY, INDAS118, MATURITY, ROLLFORWARD, LEASES, ALL
  String? _lockedUntilDate;
  String? _lastContractsSignature;

  String _computeContractsSignature(List<LeaseContractModel> contracts) {
    return contracts
        .map(
          (c) =>
              '${c.id}:${c.status}:${c.schedule.length}:${c.modificationHistory.length}:${c.terminationDate?.toIso8601String() ?? ''}:${c.initialLiability.toStringAsFixed(2)}',
        )
        .join('|');
  }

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
          _lastContractsSignature = _computeContractsSignature(contracts);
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
      final profile = ref.read(userProfileProvider);
      await LeaseApiService.exportPortfolio(
        repIso.isNotEmpty ? repIso : _dateCtrl.text.trim(),
        selected.map((c) => c.toApiMap()).toList(),
        periodStartDate: startIso.isNotEmpty ? startIso : null,
        taxRate: double.tryParse(_taxRateCtrl.text.trim()) ?? 25.0,
        companyName: profile.companyName,
        cinNumber: profile.cinNumber,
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

    // Auto-refresh Disclosures report if underlying contracts were modified/terminated/added
    final currentSig = _computeContractsSignature(contracts);
    if (_reportData != null &&
        _lastContractsSignature != null &&
        currentSig != _lastContractsSignature &&
        !_isLoading) {
      _lastContractsSignature = currentSig;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && contracts.isNotEmpty) {
          _generateReport(contracts);
        }
      });
    }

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
            'Select a reporting period, tax rate, and leases below to view Ind AS 116 disclosures or export the formula-linked Audit Pack Excel.',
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
            if (_reportData != null) ...[
              _reportSummary(),
              const SizedBox(height: 18),
              _sectionSwitcher(),
              const SizedBox(height: 18),
              if (_activeSection == 'STATUTORY' || _activeSection == 'ALL') ...[
                _comparativeDisclosureTable(),
                const SizedBox(height: 20),
              ],
              if (_activeSection == 'INDAS118' || _activeSection == 'ALL') ...[
                _indAs118PresentationSection(),
                const SizedBox(height: 20),
              ],
              if (_activeSection == 'MATURITY' || _activeSection == 'ALL') ...[
                _disclosures(),
                const SizedBox(height: 20),
              ],
              if (_activeSection == 'ROLLFORWARD' || _activeSection == 'ALL') ...[
                _rollForwardAndReconciliation(),
                const SizedBox(height: 20),
              ],
              if (_activeSection == 'LEASES' || _activeSection == 'ALL')
                _leaseDetails(),
            ],
          ],
        ],
      ),
    );
  }

  Widget _sectionSwitcher() {
    const sections = [
      ('STATUTORY', 'Statutory Note (3-Col)', Icons.table_chart_outlined),
      ('INDAS118', 'Ind AS 118 / IFRS 18', Icons.auto_awesome_outlined),
      ('MATURITY', 'Maturity & Deferred Tax', Icons.pie_chart_outline),
      ('ROLLFORWARD', 'Roll-Forwards & Cash Flows', Icons.compare_arrows),
      ('LEASES', 'Lease-wise Breakdown', Icons.list_alt),
      ('ALL', 'View All', Icons.view_agenda_outlined),
    ];
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: const Color(0xFFE2E8F0)),
      ),
      child: Wrap(
        spacing: 8,
        runSpacing: 8,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: sections.map((entry) {
          final isSel = _activeSection == entry.$1;
          return ChoiceChip(
            avatar: Icon(
              entry.$3,
              size: 16,
              color: isSel ? const Color(0xFF4F46E5) : const Color(0xFF64748B),
            ),
            label: Text(
              entry.$2,
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: isSel ? FontWeight.w700 : FontWeight.w500,
                color: isSel ? const Color(0xFF312E81) : const Color(0xFF475569),
              ),
            ),
            selected: isSel,
            selectedColor: const Color(0xFFEEF2FF),
            side: BorderSide(
              color: isSel ? const Color(0xFF818CF8) : const Color(0xFFE2E8F0),
            ),
            onSelected: (_) => setState(() => _activeSection = entry.$1),
          );
        }).toList(),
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
        FilterChip(
          selected: _exactFigures,
          label: Text(
            _exactFigures ? 'Exact ₹ Figures' : 'Compact (L / Cr)',
            style: TextStyle(
              fontSize: 12.5,
              fontWeight: FontWeight.w600,
              color: _exactFigures
                  ? const Color(0xFF047857)
                  : const Color(0xFF475569),
            ),
          ),
          selectedColor: const Color(0xFFECFDF5),
          checkmarkColor: const Color(0xFF047857),
          onSelected: (v) => setState(() => _exactFigures = v),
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
        Tooltip(
          message:
              'Downloads the multi-sheet Audit Pack Excel for the Period Start, Reporting Date, Tax Rate & Leases selected here (no separate popup needed).',
          child: ElevatedButton.icon(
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
              _isExporting ? 'Exporting...' : 'Export Audit Pack Excel',
            ),
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFF10B981),
              foregroundColor: Colors.white,
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
            ),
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

  Widget _indAs118PresentationSection() {
    final s = _reportData!['summary'] as Map<String, dynamic>;
    final comp = (s['comparative'] as Map<String, dynamic>?) ?? {};
    final cum = (comp['cumulative'] as Map<String, dynamic>?) ?? s;
    final beg = comp['beginning'] as Map<String, dynamic>?;

    final cur118 = s['indAs118Presentation'] as Map<String, dynamic>?;
    final cum118 =
        (cum['indAs118Presentation'] as Map<String, dynamic>?) ?? cur118;
    final beg118 = beg?['indAs118Presentation'] as Map<String, dynamic>?;
    if (cur118 == null) return const SizedBox.shrink();

    double numAt(Map<String, dynamic>? root, String cat, String key) {
      final sub = root?[cat] as Map<String, dynamic>?;
      return ((sub?[key] as num?) ?? 0).toDouble();
    }

    // Operating category components
    final opDepCum = numAt(cum118, 'operatingCategory', 'rouDepreciationExpense');
    final opDepBeg = numAt(beg118, 'operatingCategory', 'rouDepreciationExpense');
    final opDepCur = numAt(cur118, 'operatingCategory', 'rouDepreciationExpense');

    final opStCum = numAt(cum118, 'operatingCategory', 'shortTermLeaseExpense');
    final opStBeg = numAt(beg118, 'operatingCategory', 'shortTermLeaseExpense');
    final opStCur = numAt(cur118, 'operatingCategory', 'shortTermLeaseExpense');

    final opLvCum = numAt(cum118, 'operatingCategory', 'lowValueLeaseExpense');
    final opLvBeg = numAt(beg118, 'operatingCategory', 'lowValueLeaseExpense');
    final opLvCur = numAt(cur118, 'operatingCategory', 'lowValueLeaseExpense');

    final opVarCum = numAt(cum118, 'operatingCategory', 'variableLeaseExpense');
    final opVarBeg = numAt(beg118, 'operatingCategory', 'variableLeaseExpense');
    final opVarCur = numAt(cur118, 'operatingCategory', 'variableLeaseExpense');

    final opModCum = numAt(cum118, 'operatingCategory', 'modificationGainLoss');
    final opModBeg = numAt(beg118, 'operatingCategory', 'modificationGainLoss');
    final opModCur = numAt(cur118, 'operatingCategory', 'modificationGainLoss');

    final opTermCum = numAt(cum118, 'operatingCategory', 'terminationGainLoss');
    final opTermBeg = numAt(beg118, 'operatingCategory', 'terminationGainLoss');
    final opTermCur = numAt(cur118, 'operatingCategory', 'terminationGainLoss');

    final opSubCum = numAt(cum118, 'operatingCategory', 'subleaseIncome');
    final opSubBeg = numAt(beg118, 'operatingCategory', 'subleaseIncome');
    final opSubCur = numAt(cur118, 'operatingCategory', 'subleaseIncome');

    // Financing category components
    final finIntCum = numAt(cum118, 'financingCategory', 'leaseLiabilityInterestExpense');
    final finIntBeg = numAt(beg118, 'financingCategory', 'leaseLiabilityInterestExpense');
    final finIntCur = numAt(cur118, 'financingCategory', 'leaseLiabilityInterestExpense');

    final finFxCum = numAt(cum118, 'financingCategory', 'fxDifferencesOnLeaseLiability');
    final finFxBeg = numAt(beg118, 'financingCategory', 'fxDifferencesOnLeaseLiability');
    final finFxCur = numAt(cur118, 'financingCategory', 'fxDifferencesOnLeaseLiability');

    // Para 65 Core Financing entity shift (if toggled, lease interest moves to Operating)
    final netOpCum =
        numAt(cum118, 'operatingCategory', 'netOperatingImpact') -
        (_isCoreFinancingEntity ? finIntCum : 0);
    final netOpBeg =
        numAt(beg118, 'operatingCategory', 'netOperatingImpact') -
        (_isCoreFinancingEntity ? finIntBeg : 0);
    final netOpCur =
        numAt(cur118, 'operatingCategory', 'netOperatingImpact') -
        (_isCoreFinancingEntity ? finIntCur : 0);

    final netFinCum = _isCoreFinancingEntity
        ? finFxCum
        : numAt(cum118, 'financingCategory', 'netFinancingImpact');
    final netFinBeg = _isCoreFinancingEntity
        ? finFxBeg
        : numAt(beg118, 'financingCategory', 'netFinancingImpact');
    final netFinCur = _isCoreFinancingEntity
        ? finFxCur
        : numAt(cur118, 'financingCategory', 'netFinancingImpact');

    final totalPbtCum = netOpCum + netFinCum;
    final totalPbtBeg = netOpBeg + netFinBeg;
    final totalPbtCur = netOpCur + netFinCur;

    // MPM Bridge components
    final mpmCur = (cur118['mpmLeaseEbitdaBridge'] as Map<String, dynamic>?) ?? {};
    final mpmCum = (cum118?['mpmLeaseEbitdaBridge'] as Map<String, dynamic>?) ?? mpmCur;
    final mpmBeg = beg118?['mpmLeaseEbitdaBridge'] as Map<String, dynamic>?;
    final cashRentCum = ((mpmCum['leaseCashRentPaid'] as num?) ?? 0).toDouble();
    final cashRentBeg = ((mpmBeg?['leaseCashRentPaid'] as num?) ?? 0).toDouble();
    final cashRentCur = ((mpmCur['leaseCashRentPaid'] as num?) ?? 0).toDouble();
    final mpmNetCum = ((mpmCum['netOperatingProfitToPreIndAs116EbitdaAdjust'] as num?) ?? 0).toDouble();
    final mpmNetBeg = ((mpmBeg?['netOperatingProfitToPreIndAs116EbitdaAdjust'] as num?) ?? 0).toDouble();
    final mpmNetCur = ((mpmCur['netOperatingProfitToPreIndAs116EbitdaAdjust'] as num?) ?? 0).toDouble();
    final mpmTaxRate = ((mpmCur['applicableTaxRatePct'] as num?) ?? 25.0).toDouble();
    final mpmTaxCum = ((mpmCum['estimatedTaxEffectOnBridge'] as num?) ?? 0).toDouble();
    final mpmTaxBeg = ((mpmBeg?['estimatedTaxEffectOnBridge'] as num?) ?? 0).toDouble();
    final mpmTaxCur = ((mpmCur['estimatedTaxEffectOnBridge'] as num?) ?? 0).toDouble();

    // Cash Flow components (Amended Ind AS 7 / IAS 7)
    final cfCur = (s['cashFlowDisclosure'] as Map<String, dynamic>?) ?? {};
    final cfPrincipal = ((cfCur['principalPaidFinancing'] as num?) ?? 0).toDouble();
    final cfInterest = ((cfCur['interestPaidFinancing'] as num?) ?? 0).toDouble();
    final cfTermPen = ((cfCur['terminationPenaltyPaid'] as num?) ?? 0).toDouble();
    final cfExemptOp = ((cfCur['shortTermAndLowValueOperating'] as num?) ?? 0).toDouble();
    final cfVarOp = ((cfCur['variableLeasePaymentsOperating'] as num?) ?? 0).toDouble();
    final cfTotalOutflow = ((cfCur['totalCashOutflowForLeases'] as num?) ?? 0).toDouble();

    final depByClass = (cur118['depreciationByAssetClass'] as List?) ?? const [];
    final repDateDisp = formatDateStrDdMmYyyy(s['reportingDate']);
    final startDateDisp = s['periodStartDate'] != null
        ? formatDateStrDdMmYyyy(s['periodStartDate'])
        : 'Inception';
    final priorCutoff = comp['priorCutoffDate']?.toString();
    final begDateDisp =
        priorCutoff != null ? formatDateStrDdMmYyyy(priorCutoff) : '—';

    String fmtPnl(double v) {
      if (v.abs() < 0.005) return '—';
      return v < 0 ? '(₹${_f(v.abs())})' : '₹${_f(v)}';
    }

    DataRow pnlRow(
      String label,
      double cumV,
      double begV,
      double curV,
      String note, {
      bool isHeader = false,
      bool isSubtotal = false,
      Color? bg,
    }) {
      if (isHeader) {
        return DataRow(
          color: WidgetStateProperty.all(bg ?? const Color(0xFFEEF2FF)),
          cells: [
            DataCell(
              Text(
                label,
                style: const TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w800,
                  color: Color(0xFF312E81),
                ),
              ),
            ),
            const DataCell(Text('')),
            const DataCell(Text('')),
            const DataCell(Text('')),
            DataCell(
              Text(
                note,
                style: const TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w700,
                  color: Color(0xFF4338CA),
                ),
              ),
            ),
          ],
        );
      }
      final style = TextStyle(
        fontSize: 12.5,
        fontWeight: isSubtotal ? FontWeight.w700 : FontWeight.normal,
        color: const Color(0xFF0F172A),
      );
      return DataRow(
        color: bg != null ? WidgetStateProperty.all(bg) : null,
        cells: [
          DataCell(Text(label, style: style)),
          DataCell(Text(fmtPnl(cumV), style: style)),
          DataCell(Text(beg != null ? fmtPnl(begV) : '—', style: style)),
          DataCell(Text(fmtPnl(curV), style: style)),
          DataCell(
            Text(
              note,
              style: TextStyle(
                fontSize: 11.5,
                fontWeight: isSubtotal ? FontWeight.w600 : FontWeight.normal,
                color: const Color(0xFF475569),
              ),
            ),
          ),
        ],
      );
    }

    final ebitdaDiffText = mpmNetCur <= 0
        ? 'Under Ind AS 116, Operating Profit is higher than Pre-Ind AS 116 EBITDA by ₹${_f(mpmNetCur.abs())} (because ₹${_f(cashRentCur)} of cash rent is removed from Operating and replaced by ₹${_f(opDepCur)} of ROU depreciation, while ₹${_f(finIntCur)} of lease interest moves below Operating Profit into Financing).'
        : 'For this period, Operating Profit is lower than Pre-Ind AS 116 EBITDA by ₹${_f(mpmNetCur)} after adjusting ₹${_f(opDepCur)} of ROU depreciation against ₹${_f(cashRentCur)} of contractual cash rent.';

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // ── Header & Entity Classification Toggle ──────────────────────────
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(20),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: const Color(0xFFC7D2FE)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Wrap(
                spacing: 12,
                runSpacing: 10,
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 9,
                              vertical: 3,
                            ),
                            decoration: BoxDecoration(
                              color: const Color(0xFF4F46E5),
                              borderRadius: BorderRadius.circular(12),
                            ),
                            child: const Text(
                              'IND AS 118 / IFRS 18',
                              style: TextStyle(
                                color: Colors.white,
                                fontSize: 10.5,
                                fontWeight: FontWeight.w800,
                                letterSpacing: 0.4,
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          const Text(
                            'Financial Statement Presentation & MPM Disclosures',
                            style: TextStyle(
                              fontSize: 16.5,
                              fontWeight: FontWeight.w800,
                              color: Color(0xFF0F172A),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 4),
                      const Text(
                        'Mandatory from Apr 1, 2027 (Ind AS 118) / Jan 1, 2027 (IFRS 18) with retrospective FY 2026–27 comparatives. Expenses shown in parentheses (₹).',
                        style: TextStyle(fontSize: 12.5, color: Color(0xFF64748B)),
                      ),
                    ],
                  ),
                  FilterChip(
                    selected: _isCoreFinancingEntity,
                    label: Text(
                      _isCoreFinancingEntity
                          ? 'Entity: Core Financing / NBFC (Para 65)'
                          : 'Entity: General Corporate (Standard)',
                      style: const TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    selectedColor: const Color(0xFFEEF2FF),
                    checkmarkColor: const Color(0xFF4F46E5),
                    onSelected: (v) =>
                        setState(() => _isCoreFinancingEntity = v),
                  ),
                ],
              ),
              const SizedBox(height: 16),

              // 4 Executive KPI Cards for instant understanding
              ResponsiveGrid(
                desktopCols: 4,
                tabletCols: 2,
                mobileCols: 1,
                spacing: 12,
                runSpacing: 12,
                children: [
                  _sc(
                    'Operating Category Impact',
                    fmtPnl(netOpCur),
                    const Color(0xFF4F46E5),
                  ),
                  _sc(
                    'Financing Category Impact',
                    fmtPnl(netFinCur),
                    const Color(0xFFD97706),
                  ),
                  _sc(
                    'Total Lease PBT Impact',
                    fmtPnl(totalPbtCur),
                    const Color(0xFF0F172A),
                  ),
                  _sc(
                    'MPM EBITDA Bridge (Net)',
                    fmtPnl(mpmNetCur),
                    const Color(0xFF059669),
                  ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 18),

        // ── SECTION A: Statement of Profit or Loss Category Classification ──
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(20),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: const Color(0xFFE2E8F0)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'A. Statement of Profit or Loss — Lease Category Classification',
                style: TextStyle(
                  fontSize: 15.5,
                  fontWeight: FontWeight.w700,
                  color: Color(0xFF0F172A),
                ),
              ),
              const SizedBox(height: 4),
              const Text(
                'Splits every lease P&L item into the mandatory Ind AS 118 / IFRS 18 categories (Operating, Investing, Financing). Operating + Investing + Financing equals total lease impact on Profit Before Tax.',
                style: TextStyle(fontSize: 12.5, color: Color(0xFF64748B)),
              ),
              const SizedBox(height: 14),
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: DataTable(
                  headingRowColor: WidgetStateProperty.all(
                    const Color(0xFF0F172A),
                  ),
                  headingTextStyle: const TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.bold,
                    fontSize: 12.5,
                  ),
                  dataRowMinHeight: 38,
                  dataRowMaxHeight: 46,
                  columns: [
                    const DataColumn(
                      label: Text('Statement of Profit or Loss Line Item'),
                    ),
                    DataColumn(
                      label: Text('Cumulative\n(→ $repDateDisp)'),
                      numeric: true,
                    ),
                    DataColumn(
                      label: Text('Beginning\n(→ $begDateDisp)'),
                      numeric: true,
                    ),
                    DataColumn(
                      label: Text('Current Period\n($startDateDisp → $repDateDisp)'),
                      numeric: true,
                    ),
                    const DataColumn(label: Text('Ind AS 118 / IFRS 18 Rule')),
                  ],
                  rows: [
                    pnlRow(
                      '1. OPERATING CATEGORY',
                      0,
                      0,
                      0,
                      'Para 52 & 83 — Main business operations',
                      isHeader: true,
                    ),
                    pnlRow(
                      '   Depreciation of Right-of-Use (ROU) Assets',
                      -opDepCum,
                      -opDepBeg,
                      -opDepCur,
                      'Operating expense (disaggregated by nature below)',
                    ),
                    if ((opStCum + opStCur).abs() > 0.01)
                      pnlRow(
                        '   Short-Term Lease Expense (Ind AS 116.5)',
                        -opStCum,
                        -opStBeg,
                        -opStCur,
                        'Operating expense (straight-line exempt)',
                      ),
                    if ((opLvCum + opLvCur).abs() > 0.01)
                      pnlRow(
                        '   Low-Value Asset Lease Expense (Ind AS 116.5)',
                        -opLvCum,
                        -opLvBeg,
                        -opLvCur,
                        'Operating expense (straight-line exempt)',
                      ),
                    if ((opVarCum + opVarCur).abs() > 0.01)
                      pnlRow(
                        '   Variable Lease Payments Expense',
                        -opVarCum,
                        -opVarBeg,
                        -opVarCur,
                        'Operating expense (Ind AS 116.53(e))',
                      ),
                    if ((opModCum + opModCur).abs() > 0.01)
                      pnlRow(
                        '   Gain / (Loss) on Lease Modifications',
                        opModCum,
                        opModBeg,
                        opModCur,
                        'Operating — operational contract remeasurement',
                      ),
                    if ((opTermCum + opTermCur).abs() > 0.01)
                      pnlRow(
                        '   Gain / (Loss) on Early Lease Terminations',
                        opTermCum,
                        opTermBeg,
                        opTermCur,
                        'Operating — operational ROU/Liability exit',
                      ),
                    if ((opSubCum + opSubCur).abs() > 0.01)
                      pnlRow(
                        '   Sublease Income (Operating & Finance)',
                        opSubCum,
                        opSubBeg,
                        opSubCur,
                        'Operating (head-lease interest stays in Financing)',
                      ),
                    if (_isCoreFinancingEntity)
                      pnlRow(
                        '   Interest Expense on Lease Liabilities (Para 65)',
                        -finIntCum,
                        -finIntBeg,
                        -finIntCur,
                        'Shifted to Operating for Core Financing / NBFCs',
                      ),
                    pnlRow(
                      'Subtotal — Net Lease Impact in OPERATING PROFIT',
                      netOpCum,
                      netOpBeg,
                      netOpCur,
                      'Included in mandatory Operating Profit subtotal',
                      isSubtotal: true,
                      bg: const Color(0xFFF8FAFC),
                    ),
                    pnlRow(
                      '2. INVESTING CATEGORY',
                      0,
                      0,
                      0,
                      'Para 53 — Standalone financial assets',
                      isHeader: true,
                      bg: const Color(0xFFF1F5F9),
                    ),
                    pnlRow(
                      '   Interest Income on Security Deposits (Ind AS 109)',
                      0,
                      0,
                      0,
                      'Investing (see Deposit Unwinding in Amortisation)',
                    ),
                    pnlRow(
                      '3. FINANCING CATEGORY',
                      0,
                      0,
                      0,
                      'Para 60–61 & B65 — Type-2 Liability Interest',
                      isHeader: true,
                      bg: const Color(0xFFFFFBEB),
                    ),
                    if (!_isCoreFinancingEntity)
                      pnlRow(
                        '   Interest Expense on Lease Liabilities',
                        -finIntCum,
                        -finIntBeg,
                        -finIntCur,
                        'Mandatory Financing (no offset vs sublease income)',
                      ),
                    if ((finFxCum + finFxCur).abs() > 0.01)
                      pnlRow(
                        '   FX Gain / (Loss) on Lease Liabilities',
                        finFxCum,
                        finFxBeg,
                        finFxCur,
                        'Follows underlying liability category (Para B65)',
                      ),
                    pnlRow(
                      'Subtotal — Net Lease Impact in FINANCING CATEGORY',
                      netFinCum,
                      netFinBeg,
                      netFinCur,
                      'Presented below Operating Profit',
                      isSubtotal: true,
                      bg: const Color(0xFFFFFBEB),
                    ),
                    pnlRow(
                      'TOTAL LEASE IMPACT ON PROFIT BEFORE TAX (1 + 2 + 3)',
                      totalPbtCum,
                      totalPbtBeg,
                      totalPbtCur,
                      'Reconciles 100% to Ind AS 116 P&L Note',
                      isSubtotal: true,
                      bg: const Color(0xFFEEF2FF),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 18),

        // ── SECTION B: Audited MPM Reconciliation Bridge (Para 121–125) ────
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(20),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: const Color(0xFFE2E8F0)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'B. Audited MPM Reconciliation — Operating Profit to Pre-Ind AS 116 EBITDA (Para 121–125)',
                style: TextStyle(
                  fontSize: 15.5,
                  fontWeight: FontWeight.w700,
                  color: Color(0xFF0F172A),
                ),
              ),
              const SizedBox(height: 4),
              const Text(
                'Required in a single audited footnote whenever management reports "Pre-Ind AS 116 EBITDA" or "Adjusted EBITDA" in investor decks or press releases.',
                style: TextStyle(fontSize: 12.5, color: Color(0xFF64748B)),
              ),
              const SizedBox(height: 12),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: const Color(0xFFECFDF5),
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: const Color(0xFFA7F3D0)),
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Icon(
                      Icons.lightbulb_outline,
                      size: 17,
                      color: Color(0xFF047857),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        ebitdaDiffText,
                        style: const TextStyle(
                          fontSize: 12.5,
                          color: Color(0xFF065F46),
                          height: 1.45,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 14),
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: DataTable(
                  headingRowColor: WidgetStateProperty.all(
                    const Color(0xFF312E81),
                  ),
                  headingTextStyle: const TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.bold,
                    fontSize: 12.5,
                  ),
                  dataRowMinHeight: 38,
                  dataRowMaxHeight: 46,
                  columns: const [
                    DataColumn(label: Text('MPM Reconciling Step')),
                    DataColumn(label: Text('Cumulative'), numeric: true),
                    DataColumn(label: Text('Beginning'), numeric: true),
                    DataColumn(label: Text('Current Period'), numeric: true),
                    DataColumn(label: Text('Explanation')),
                  ],
                  rows: [
                    pnlRow(
                      '(+) Add Back: ROU Asset Depreciation',
                      opDepCum,
                      opDepBeg,
                      opDepCur,
                      'Reverses non-cash Ind AS 116 depreciation in Operating Profit',
                    ),
                    if ((opModCum + opTermCum + opModCur + opTermCur).abs() > 0.01)
                      pnlRow(
                        '(-)/(+) Reverse: Non-Cash Mod & Term (Gain) / Loss',
                        -(opModCum + opTermCum),
                        -(opModBeg + opTermBeg),
                        -(opModCur + opTermCur),
                        'Eliminates non-cash derecognition / modification P&L',
                      ),
                    pnlRow(
                      '(-) Less: Contractual Cash Rent Paid (Capitalised Leases)',
                      -cashRentCum,
                      -cashRentBeg,
                      -cashRentCur,
                      'Deducts actual lease cash rent (Principal + Interest)',
                    ),
                    pnlRow(
                      '(=) Net Lease Adjustment (Operating Profit → Pre-Ind AS 116 EBITDA)',
                      mpmNetCum,
                      mpmNetBeg,
                      mpmNetCur,
                      'Add to Ind AS 118 Operating Profit to derive Pre-Ind AS 116 EBITDA',
                      isSubtotal: true,
                      bg: const Color(0xFFEEF2FF),
                    ),
                    pnlRow(
                      'Memo: Income Tax Effect on Bridge (${mpmTaxRate.toStringAsFixed(1)}%)',
                      mpmTaxCum,
                      mpmTaxBeg,
                      mpmTaxCur,
                      'Mandatory tax effect disclosure per Para 123(c)',
                    ),
                    if ((opStCur + opLvCur + opVarCur).abs() > 0.01)
                      pnlRow(
                        'Memo: Short-Term, Low-Value & Variable Rent (No Adj.)',
                        opStCum + opLvCum + opVarCum,
                        opStBeg + opLvBeg + opVarBeg,
                        opStCur + opLvCur + opVarCur,
                        'Already expensed in both Operating Profit & Pre-Ind AS 116 EBITDA',
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 18),

        // ── SECTION C & D: Amended Ind AS 7 Cash Flows + Para 83 Nature Disaggregation
        ResponsiveGrid(
          desktopCols: 2,
          tabletCols: 1,
          mobileCols: 1,
          spacing: 18,
          runSpacing: 18,
          children: [
            Container(
              padding: const EdgeInsets.all(20),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: const Color(0xFFE2E8F0)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'C. Amended Ind AS 7 / IAS 7 Cash Flow Map',
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                      color: Color(0xFF0F172A),
                    ),
                  ),
                  const SizedBox(height: 4),
                  const Text(
                    'Indirect Cash Flows must now start from Operating Profit (not PBT), and Lease Interest Paid is mandatorily a Financing outflow.',
                    style: TextStyle(fontSize: 12, color: Color(0xFF64748B)),
                  ),
                  const SizedBox(height: 12),
                  DataTable(
                    headingRowHeight: 36,
                    dataRowMinHeight: 36,
                    dataRowMaxHeight: 42,
                    columnSpacing: 16,
                    columns: const [
                      DataColumn(label: Text('Cash Flow Line')),
                      DataColumn(label: Text('Category')),
                      DataColumn(label: Text('Current Period'), numeric: true),
                    ],
                    rows: [
                      DataRow(cells: [
                        const DataCell(Text('Lease Principal Repaid', style: TextStyle(fontSize: 12.5))),
                        const DataCell(Text('Financing', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: Color(0xFFD97706)))),
                        DataCell(Text('₹${_f(cfPrincipal)}', style: const TextStyle(fontSize: 12.5))),
                      ]),
                      DataRow(cells: [
                        const DataCell(Text('Lease Interest Paid', style: TextStyle(fontSize: 12.5))),
                        DataCell(Text(
                          _isCoreFinancingEntity ? 'Operating (Para 65)' : 'Financing (Mandatory)',
                          style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: Color(0xFFD97706)),
                        )),
                        DataCell(Text('₹${_f(cfInterest)}', style: const TextStyle(fontSize: 12.5))),
                      ]),
                      if (cfTermPen > 0.01)
                        DataRow(cells: [
                          const DataCell(Text('Termination Penalty Paid', style: TextStyle(fontSize: 12.5))),
                          const DataCell(Text('Financing', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: Color(0xFFD97706)))),
                          DataCell(Text('₹${_f(cfTermPen)}', style: const TextStyle(fontSize: 12.5))),
                        ]),
                      DataRow(cells: [
                        const DataCell(Text('Short-Term / Low-Value / Variable', style: TextStyle(fontSize: 12.5))),
                        const DataCell(Text('Operating', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: Color(0xFF4F46E5)))),
                        DataCell(Text('₹${_f(cfExemptOp + cfVarOp)}', style: const TextStyle(fontSize: 12.5))),
                      ]),
                      DataRow(
                        color: WidgetStateProperty.all(const Color(0xFFF8FAFC)),
                        cells: [
                          const DataCell(Text('Total Cash Outflow (Ind AS 116.53(g))', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.bold))),
                          const DataCell(Text('')),
                          DataCell(Text('₹${_f(cfTotalOutflow)}', style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.bold))),
                        ],
                      ),
                    ],
                  ),
                ],
              ),
            ),
            Container(
              padding: const EdgeInsets.all(20),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: const Color(0xFFE2E8F0)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'D. ROU Depreciation by Nature (Para 83)',
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                      color: Color(0xFF0F172A),
                    ),
                  ),
                  const SizedBox(height: 4),
                  const Text(
                    'Mandatory note disaggregating total depreciation by nature when the Statement of P&L presents operating expenses by function.',
                    style: TextStyle(fontSize: 12, color: Color(0xFF64748B)),
                  ),
                  const SizedBox(height: 12),
                  DataTable(
                    headingRowHeight: 36,
                    dataRowMinHeight: 36,
                    dataRowMaxHeight: 42,
                    columns: const [
                      DataColumn(label: Text('ROU Asset Class')),
                      DataColumn(label: Text('Current Period Dep.'), numeric: true),
                    ],
                    rows: [
                      ...depByClass.map((e) {
                        final val = ((e['depreciationForPeriod'] as num?) ?? 0).toDouble();
                        return DataRow(cells: [
                          DataCell(Text(e['assetClass']?.toString() ?? 'OTHER', style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w500))),
                          DataCell(Text('₹${_f(val)}', style: const TextStyle(fontSize: 12.5))),
                        ]);
                      }),
                      DataRow(
                        color: WidgetStateProperty.all(const Color(0xFFF8FAFC)),
                        cells: [
                          const DataCell(Text('Total ROU Depreciation (Operating)', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.bold))),
                          DataCell(Text('₹${_f(opDepCur)}', style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.bold))),
                        ],
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _comparativeDisclosureTable() {
    final s = _reportData!['summary'] as Map<String, dynamic>;
    final comp = (s['comparative'] as Map<String, dynamic>?) ?? {};
    final cum = (comp['cumulative'] as Map<String, dynamic>?) ?? s;
    final beg = comp['beginning'] as Map<String, dynamic>?;
    final priorCutoff = comp['priorCutoffDate']?.toString();
    final repDateDisp = formatDateStrDdMmYyyy(s['reportingDate']);
    final startDateDisp = s['periodStartDate'] != null
        ? formatDateStrDdMmYyyy(s['periodStartDate'])
        : 'Inception';
    final begDateDisp = priorCutoff != null
        ? formatDateStrDdMmYyyy(priorCutoff)
        : '—';

    double n(dynamic v) => (v as num?)?.toDouble() ?? 0.0;
    double rouSum(Map<String, dynamic>? m, String key) {
      if (m == null) return 0.0;
      final list = (m['rouRollForwardByAssetClass'] as List?) ?? [];
      return list.fold<double>(
        0.0,
        (acc, e) => acc + n((e as Map<String, dynamic>)[key]),
      );
    }

    final cumLiab = (cum['liabilityReconciliation'] as Map<String, dynamic>?) ?? {};
    final begLiab = (beg?['liabilityReconciliation'] as Map<String, dynamic>?) ?? {};
    final curLiab = (s['liabilityReconciliation'] as Map<String, dynamic>?) ?? {};

    final cumCf = (cum['cashFlowDisclosure'] as Map<String, dynamic>?) ?? {};
    final begCf = (beg?['cashFlowDisclosure'] as Map<String, dynamic>?) ?? {};
    final curCf = (s['cashFlowDisclosure'] as Map<String, dynamic>?) ?? {};

    final cumMat = (cum['totalMaturityAnalysis'] as Map<String, dynamic>?) ?? {};
    final begMat = (beg?['totalMaturityAnalysis'] as Map<String, dynamic>?) ?? {};

    final rows = <DataRow>[];
    void addSection(String title, String std) {
      rows.add(
        DataRow(
          color: WidgetStateProperty.all(const Color(0xFFEEF2FF)),
          cells: [
            DataCell(
              Text(
                title,
                style: const TextStyle(
                  fontWeight: FontWeight.w700,
                  color: Color(0xFF1E1B4B),
                  fontSize: 13,
                ),
              ),
            ),
            const DataCell(Text('')),
            const DataCell(Text('')),
            const DataCell(Text('')),
            DataCell(
              Text(
                std,
                style: const TextStyle(
                  fontWeight: FontWeight.w600,
                  color: Color(0xFF3730A3),
                  fontSize: 12,
                ),
              ),
            ),
          ],
        ),
      );
    }

    void addLine(
      String label,
      double cumVal,
      double begVal,
      double curVal,
      String note, {
      bool isBold = false,
      Color? curColor,
    }) {
      rows.add(
        DataRow(
          cells: [
            DataCell(
              Text(
                label,
                style: TextStyle(
                  fontWeight: isBold ? FontWeight.w700 : FontWeight.normal,
                  color: const Color(0xFF0F172A),
                  fontSize: 13,
                ),
              ),
            ),
            DataCell(
              Text(
                '₹${_f(cumVal)}',
                style: TextStyle(
                  fontWeight: isBold ? FontWeight.w700 : FontWeight.w500,
                  fontSize: 13,
                ),
              ),
            ),
            DataCell(
              Text(
                beg != null ? '₹${_f(begVal)}' : '—',
                style: TextStyle(
                  fontWeight: isBold ? FontWeight.w700 : FontWeight.normal,
                  color: const Color(0xFF475569),
                  fontSize: 13,
                ),
              ),
            ),
            DataCell(
              Text(
                '₹${_f(curVal)}',
                style: TextStyle(
                  fontWeight: isBold ? FontWeight.w700 : FontWeight.w600,
                  color: curColor ?? const Color(0xFF0F172A),
                  fontSize: 13,
                ),
              ),
            ),
            DataCell(
              Text(
                note,
                style: const TextStyle(
                  color: Color(0xFF64748B),
                  fontSize: 12,
                ),
              ),
            ),
          ],
        ),
      );
    }

    // 1. Balance Sheet
    addSection(
      '1. Balance Sheet Classification (As of Reporting Date)',
      'Ind AS 116.47 / Schedule III',
    );
    final cumBsRou = n(cum['totalClosingROU']);
    final begBsRou = n(beg?['totalClosingROU']);
    addLine(
      'Right-of-Use (ROU) Assets — Carrying Amount',
      cumBsRou,
      begBsRou,
      cumBsRou - begBsRou,
      'Net Period Movement (Cumulative − Beginning)',
      isBold: true,
    );
    final cumBsLiab = n(cum['totalClosingLiability']);
    final begBsLiab = n(beg?['totalClosingLiability']);
    addLine(
      'Total Lease Liabilities — Carrying Amount',
      cumBsLiab,
      begBsLiab,
      cumBsLiab - begBsLiab,
      'Net Period Movement (Cumulative − Beginning)',
      isBold: true,
    );
    final cumCurL = n(cum['totalCurrentLeaseLiability']);
    final begCurL = n(beg?['totalCurrentLeaseLiability']);
    addLine(
      '   Current Lease Liabilities (Due ≤ 12 months)',
      cumCurL,
      begCurL,
      cumCurL - begCurL,
      'Principal maturing ≤ 12m',
    );
    final cumNonCurL = n(cum['totalNonCurrentLeaseLiability']);
    final begNonCurL = n(beg?['totalNonCurrentLeaseLiability']);
    addLine(
      '   Non-Current Lease Liabilities (Due > 12 months)',
      cumNonCurL,
      begNonCurL,
      cumNonCurL - begNonCurL,
      'Total Liability − Current',
    );

    // 2. Profit & Loss
    addSection(
      '2. Statement of Profit & Loss',
      'Ind AS 116.53(a)–(b), 46(a) / Ind AS 21',
    );
    final cumInt = n(cum['totalInterestForPeriod']);
    final begInt = n(beg?['totalInterestForPeriod']);
    addLine(
      'Interest Expense on Lease Liabilities',
      cumInt,
      begInt,
      beg != null ? (cumInt - begInt) : n(s['totalInterestForPeriod']),
      'Current Period = Cumulative − Beginning',
      curColor: const Color(0xFFD97706),
    );
    final cumDep = n(cum['totalDepreciationForPeriod']);
    final begDep = n(beg?['totalDepreciationForPeriod']);
    addLine(
      'Depreciation Expense on ROU Assets',
      cumDep,
      begDep,
      beg != null ? (cumDep - begDep) : n(s['totalDepreciationForPeriod']),
      'Current Period = Cumulative − Beginning',
      curColor: const Color(0xFF059669),
    );
    final cumSt = n(cum['totalShortTermLeaseExpense']);
    final begSt = n(beg?['totalShortTermLeaseExpense']);
    if (cumSt != 0 || begSt != 0 || n(s['totalShortTermLeaseExpense']) != 0) {
      addLine(
        'Short-Term Lease Expense (Ind AS 116.53(c))',
        cumSt,
        begSt,
        beg != null ? (cumSt - begSt) : n(s['totalShortTermLeaseExpense']),
        'Exempt ≤ 12m leases',
      );
    }
    final cumLv = n(cum['totalLowValueLeaseExpense']);
    final begLv = n(beg?['totalLowValueLeaseExpense']);
    if (cumLv != 0 || begLv != 0 || n(s['totalLowValueLeaseExpense']) != 0) {
      addLine(
        'Low-Value Asset Lease Expense (Ind AS 116.53(d))',
        cumLv,
        begLv,
        beg != null ? (cumLv - begLv) : n(s['totalLowValueLeaseExpense']),
        'Exempt low-value leases',
      );
    }
    final cumVar = n(cum['totalVariableLeaseExpense']);
    final begVar = n(beg?['totalVariableLeaseExpense']);
    if (cumVar != 0 || begVar != 0 || n(s['totalVariableLeaseExpense']) != 0) {
      addLine(
        'Variable Lease Expense (Ind AS 116.53(e))',
        cumVar,
        begVar,
        beg != null ? (cumVar - begVar) : n(s['totalVariableLeaseExpense']),
        'Not included in Liability',
      );
    }
    final cumSub = n(cum['totalSubleaseIncome']);
    final begSub = n(beg?['totalSubleaseIncome']);
    if (cumSub != 0 || begSub != 0 || n(s['totalSubleaseIncome']) != 0) {
      addLine(
        'Income from Subleasing ROU Assets (Ind AS 116.53(f))',
        cumSub,
        begSub,
        beg != null ? (cumSub - begSub) : n(s['totalSubleaseIncome']),
        'Sublease income',
      );
    }
    final cumModGl = n(cum['totalGainLossOnModification']);
    final begModGl = n(beg?['totalGainLossOnModification']);
    addLine(
      'Gain / (Loss) on Lease Modifications',
      cumModGl,
      begModGl,
      beg != null ? (cumModGl - begModGl) : n(s['totalGainLossOnModification']),
      'Ind AS 116.46(a)–(b)',
    );
    final cumTermGl = n(cum['totalGainLossOnTermination']);
    final begTermGl = n(beg?['totalGainLossOnTermination']);
    addLine(
      'Gain / (Loss) on Early Lease Termination',
      cumTermGl,
      begTermGl,
      beg != null ? (cumTermGl - begTermGl) : n(s['totalGainLossOnTermination']),
      'Derecognised Liability − ROU − Penalty',
      curColor: const Color(0xFF047857),
    );
    final cumFx = n(cum['totalFxTranslationDifference']);
    final begFx = n(beg?['totalFxTranslationDifference']);
    addLine(
      'Foreign Exchange Gain / (Loss) on Lease Liabilities',
      cumFx,
      begFx,
      beg != null ? (cumFx - begFx) : n(s['totalFxTranslationDifference']),
      'Ind AS 21.28',
    );

    // 3. ROU Asset Roll-Forward
    addSection(
      '3. Right-of-Use (ROU) Asset Roll-Forward',
      'Ind AS 116.53(a), (h), (j)',
    );
    final cumRouAdd = rouSum(cum, 'additions');
    final begRouAdd = rouSum(beg, 'additions');
    final cumRouMod = rouSum(cum, 'modifications');
    final begRouMod = rouSum(beg, 'modifications');
    final cumRouDerec = rouSum(cum, 'derecognitions');
    final begRouDerec = rouSum(beg, 'derecognitions');
    addLine(
      'Opening Carrying Amount (ROU)',
      0,
      0,
      beg != null ? begBsRou : rouSum(s, 'openingRou'),
      'Current Opening = Beginning Closing ROU',
    );
    addLine(
      'Add: Additions during the Period',
      cumRouAdd,
      begRouAdd,
      beg != null ? (cumRouAdd - begRouAdd) : rouSum(s, 'additions'),
      'New leases commenced',
    );
    addLine(
      'Add / (Less): Modifications & Remeasurements',
      cumRouMod,
      begRouMod,
      beg != null ? (cumRouMod - begRouMod) : rouSum(s, 'modifications'),
      'Ind AS 116.39–46',
    );
    addLine(
      'Less: Depreciation Charge for the Period',
      cumDep,
      begDep,
      beg != null ? (cumDep - begDep) : n(s['totalDepreciationForPeriod']),
      'Ties to P&L Depreciation',
    );
    addLine(
      'Less: Derecognitions on Termination',
      cumRouDerec,
      begRouDerec,
      beg != null ? (cumRouDerec - begRouDerec) : rouSum(s, 'derecognitions'),
      'Carrying ROU derecognised',
    );
    addLine(
      'Closing Carrying Amount (ROU)',
      cumBsRou,
      begBsRou,
      n(s['totalClosingROU']),
      'Reconciles to Balance Sheet (0.00 diff)',
      isBold: true,
      curColor: const Color(0xFF7C3AED),
    );

    // 4. Lease Liability Movement Reconciliation
    addSection(
      '4. Lease Liability Movement Reconciliation',
      'Ind AS 7.44A',
    );
    final cumLAdd = n(cumLiab['additions']);
    final begLAdd = n(begLiab['additions']);
    final cumLMod = n(cumLiab['modifications']);
    final begLMod = n(begLiab['modifications']);
    final cumLFx = n(cumLiab['fxTranslationDifference']);
    final begLFx = n(begLiab['fxTranslationDifference']);
    final cumLPay = n(cumLiab['cashPayments']);
    final begLPay = n(begLiab['cashPayments']);
    final cumLTerm = n(cumLiab['terminationsDerecognized']);
    final begLTerm = n(begLiab['terminationsDerecognized']);
    addLine(
      'Opening Lease Liability',
      0,
      0,
      beg != null ? begBsLiab : n(curLiab['openingLiability']),
      'Current Opening = Beginning Closing Liability',
    );
    addLine(
      'Add: Additions during the Period',
      cumLAdd,
      begLAdd,
      beg != null ? (cumLAdd - begLAdd) : n(curLiab['additions']),
      'New leases commenced',
    );
    addLine(
      'Add / (Less): Lease Modifications & Remeasurements',
      cumLMod,
      begLMod,
      beg != null ? (cumLMod - begLMod) : n(curLiab['modifications']),
      'Ind AS 116.39–46',
    );
    addLine(
      'Add / (Less): Foreign Exchange Translation (Ind AS 21)',
      cumLFx,
      begLFx,
      beg != null ? (cumLFx - begLFx) : n(curLiab['fxTranslationDifference']),
      'Ind AS 21',
    );
    addLine(
      'Add: Interest Accretion',
      cumInt,
      begInt,
      beg != null ? (cumInt - begInt) : n(curLiab['interestAccretion']),
      'Ties to P&L Interest',
    );
    addLine(
      'Less: Cash Payments (Liability Reduction)',
      cumLPay,
      begLPay,
      beg != null ? (cumLPay - begLPay) : n(curLiab['cashPayments']),
      'Excl. Day-0 advance & term. penalty',
    );
    addLine(
      'Less: Derecognitions on Termination',
      cumLTerm,
      begLTerm,
      beg != null ? (cumLTerm - begLTerm) : n(curLiab['terminationsDerecognized']),
      'Carrying Liability derecognised',
    );
    addLine(
      'Closing Lease Liability',
      cumBsLiab,
      begBsLiab,
      n(curLiab['closingLiability']),
      'Reconciles to Balance Sheet (0.00 diff)',
      isBold: true,
      curColor: const Color(0xFF4F46E5),
    );

    // 5. Cash Flow Disclosures (Ind AS 116.53(g) / Ind AS 7)
    addSection(
      '5. Cash Flow Disclosures (Financing & Operating)',
      'Ind AS 116.53(g) / Ind AS 7',
    );
    final cumCfPrin = n(cumCf['principalPaidFinancing']);
    final begCfPrin = n(begCf['principalPaidFinancing']);
    addLine(
      'Principal Paid — Financing Activities',
      cumCfPrin,
      begCfPrin,
      beg != null ? (cumCfPrin - begCfPrin) : n(curCf['principalPaidFinancing']),
      'Ind AS 7 financing outflow',
    );
    final cumCfInt = n(cumCf['interestPaidFinancing']);
    final begCfInt = n(begCf['interestPaidFinancing']);
    addLine(
      'Interest Paid — Financing Activities',
      cumCfInt,
      begCfInt,
      beg != null ? (cumCfInt - begCfInt) : n(curCf['interestPaidFinancing']),
      'Ind AS 7.33',
    );
    final cumCfTot = n(cumCf['totalCashOutflowForLeases']);
    final begCfTot = n(begCf['totalCashOutflowForLeases']);
    addLine(
      'Total Cash Outflow for Leases (Ind AS 116.53(g))',
      cumCfTot,
      begCfTot,
      beg != null ? (cumCfTot - begCfTot) : n(curCf['totalCashOutflowForLeases']),
      'All lease cash outflows (incl. Day-0, penalty & exempt)',
      isBold: true,
    );

    // 6. Deferred Tax & Maturity Headline
    addSection(
      '6. Deferred Tax (Ind AS 12) & Maturity Summary',
      'Ind AS 12 / Ind AS 116.58',
    );
    final cumDta = n(cum['totalDeferredTaxAsset']);
    final begDta = n(beg?['totalDeferredTaxAsset']);
    addLine(
      'Gross Deferred Tax Asset (DTA)',
      cumDta,
      begDta,
      cumDta - begDta,
      'Current Period = DTA Movement',
    );
    final cumDtl = n(cum['totalDeferredTaxLiability']);
    final begDtl = n(beg?['totalDeferredTaxLiability']);
    addLine(
      'Gross Deferred Tax Liability (DTL)',
      cumDtl,
      begDtl,
      cumDtl - begDtl,
      'Current Period = DTL Movement',
    );
    final cumNetDt = n(cum['netDeferredTax']);
    final begNetDt = n(beg?['netDeferredTax']);
    addLine(
      'Net Deferred Tax Asset / (Liability) & Period Movement',
      cumNetDt,
      begNetDt,
      cumNetDt - begNetDt,
      'Current Period = P&L Deferred Tax Impact',
      isBold: true,
    );
    final cumTempDiff = n(cum['totalTemporaryTimingDifference']);
    final begTempDiff = n(beg?['totalTemporaryTimingDifference']);
    addLine(
      'Net Temporary Timing Difference (Closing Liab − Closing ROU)',
      cumTempDiff,
      begTempDiff,
      cumTempDiff - begTempDiff,
      'Ind AS 12 basis',
    );
    final cumUndisc = n(cumMat['totalUndiscountedLeasePayments']);
    final begUndisc = n(begMat['totalUndiscountedLeasePayments']);
    addLine(
      'Total Undiscounted Lease Payments (Recognized)',
      cumUndisc,
      begUndisc,
      cumUndisc - begUndisc,
      'Net change in remaining commitment',
    );
    final cumFfc = n(cumMat['lessFutureFinanceCharges']);
    final begFfc = n(begMat['lessFutureFinanceCharges']);
    addLine(
      'Less: Future Finance Charges',
      cumFfc,
      begFfc,
      cumFfc - begFfc,
      'Remaining future interest',
    );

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
            padding: const EdgeInsets.fromLTRB(20, 14, 20, 12),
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
                      'Ind AS 116 Statutory Disclosure Schedule (Cumulative | Beginning | Current Period)',
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                        color: Color(0xFF0F172A),
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      'Cumulative: Inception → $repDateDisp   •   Beginning: Inception → $begDateDisp   •   Current Period: $startDateDisp → $repDateDisp  (Matches Audit Pack Excel 1:1)',
                      style: const TextStyle(
                        fontSize: 12.5,
                        color: Color(0xFF64748B),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          const Divider(color: Color(0xFFE2E8F0), height: 1),
          ScrollableDataTable(
            child: DataTable(
              headingRowColor: WidgetStateProperty.all(const Color(0xFF312E81)),
              headingTextStyle: const TextStyle(
                fontWeight: FontWeight.w600,
                color: Colors.white,
                fontSize: 12.5,
              ),
              dataRowMinHeight: 38,
              dataRowMaxHeight: 44,
              columns: [
                const DataColumn(label: Text('Disclosure Line Item / Statutory Note')),
                DataColumn(
                  label: Text('Cumulative\n(→ $repDateDisp)'),
                  numeric: true,
                ),
                DataColumn(
                  label: Text('Beginning\n(→ $begDateDisp)'),
                  numeric: true,
                ),
                DataColumn(
                  label: Text('Current Period\n($startDateDisp → $repDateDisp)'),
                  numeric: true,
                ),
                const DataColumn(label: Text('Reference / Basis')),
              ],
              rows: rows,
            ),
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
                      DataColumn(label: Text('Modifications')),
                      DataColumn(label: Text('Depreciation')),
                      DataColumn(label: Text('Impairment')),
                      DataColumn(label: Text('Derecognitions')),
                      DataColumn(label: Text('Closing ROU')),
                    ],
                    rows: [
                      ...rouRows.map((raw) {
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
                              Text('₹${_f(((r['openingRou'] as num?) ?? 0).toDouble())}'),
                            ),
                            DataCell(
                              Text('₹${_f(((r['additions'] as num?) ?? 0).toDouble())}'),
                            ),
                            DataCell(
                              Text('₹${_f(((r['modifications'] as num?) ?? 0).toDouble())}'),
                            ),
                            DataCell(
                              Text(
                                '₹${_f(((r['depreciationForPeriod'] as num?) ?? 0).toDouble())}',
                                style: const TextStyle(color: Color(0xFF10B981)),
                              ),
                            ),
                            DataCell(
                              Text(
                                '₹${_f(((r['impairmentForPeriod'] as num?) ?? 0).toDouble())}',
                              ),
                            ),
                            DataCell(
                              Text(
                                '₹${_f(((r['derecognitions'] as num?) ?? 0).toDouble())}',
                                style: const TextStyle(color: Color(0xFFDC2626)),
                              ),
                            ),
                            DataCell(
                              Text(
                                '₹${_f(((r['closingRou'] as num?) ?? 0).toDouble())}',
                                style: const TextStyle(
                                  fontWeight: FontWeight.w700,
                                  color: Color(0xFF8B5CF6),
                                ),
                              ),
                            ),
                          ],
                        );
                      }),
                      if (rouRows.length > 1)
                        DataRow(
                          color: WidgetStateProperty.all(const Color(0xFFF1F5F9)),
                          cells: [
                            const DataCell(
                              Text('TOTAL', style: TextStyle(fontWeight: FontWeight.w700)),
                            ),
                            DataCell(
                              Text(
                                '${rouRows.fold<int>(0, (acc, r) => acc + (((r as Map)['leaseCount'] as num?)?.toInt() ?? 0))}',
                                style: const TextStyle(fontWeight: FontWeight.w700),
                              ),
                            ),
                            ...[
                              'openingRou',
                              'additions',
                              'modifications',
                              'depreciationForPeriod',
                              'impairmentForPeriod',
                              'derecognitions',
                              'closingRou',
                            ].map((k) {
                              final sumVal = rouRows.fold<double>(
                                0.0,
                                (acc, r) => acc + (((r as Map)[k] as num?)?.toDouble() ?? 0.0),
                              );
                              return DataCell(
                                Text(
                                  '₹${_f(sumVal)}',
                                  style: const TextStyle(fontWeight: FontWeight.w700),
                                ),
                              );
                            }),
                          ],
                        ),
                    ],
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
                    'Add / (Less): Lease Modifications (Liability)',
                    liabRecon['modifications'] ?? 0,
                  ),
                  _discRow(
                    'Add / (Less): Foreign Exchange Translation (Ind AS 21)',
                    liabRecon['fxTranslationDifference'] ?? 0,
                  ),
                  _discRow(
                    'Less: Cash Lease Payments',
                    liabRecon['cashPayments'] ?? 0,
                  ),
                  _discRow(
                    'Less: Terminations Derecognised (Liability)',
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
        const SizedBox(height: 24),
        // 3. Dedicated Separate Breakdown: Modifications, Terminations & Foreign Exchange (Ind AS 116 / Ind AS 21)
        () {
          final modSum =
              (s['modificationsSummary'] as Map<String, dynamic>?) ?? {};
          final termSum =
              (s['terminationsSummary'] as Map<String, dynamic>?) ?? {};
          final fxSum = (s['fxSummary'] as Map<String, dynamic>?) ?? {};
          final modLiab =
              (modSum['liabilityAdjustment'] as num?)?.toDouble() ??
              ((liabRecon['modifications'] as num?)?.toDouble() ?? 0.0);
          final modRou = (modSum['rouAdjustment'] as num?)?.toDouble() ?? 0.0;
          final modGL =
              (modSum['gainLossPnl'] as num?)?.toDouble() ??
              ((s['totalGainLossOnModification'] as num?)?.toDouble() ?? 0.0);
          final termLiab =
              (termSum['liabilityDerecognized'] as num?)?.toDouble() ??
              ((liabRecon['terminationsDerecognized'] as num?)?.toDouble() ??
                  0.0);
          final termRou =
              (termSum['rouDerecognized'] as num?)?.toDouble() ?? 0.0;
          final termPen = (termSum['penaltyPaid'] as num?)?.toDouble() ?? 0.0;
          final termGL =
              (termSum['gainLossPnl'] as num?)?.toDouble() ??
              ((s['totalGainLossOnTermination'] as num?)?.toDouble() ?? 0.0);
          final fxLiab =
              (fxSum['liabilityFxDifference'] as num?)?.toDouble() ??
              ((liabRecon['fxTranslationDifference'] as num?)?.toDouble() ??
                  0.0);

          return Container(
            width: double.infinity,
            padding: const EdgeInsets.all(20),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: const Color(0xFFE2E8F0)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Separate Event Impact Disclosures: Modifications, Terminations & FX Changes',
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                    color: Color(0xFF0F172A),
                  ),
                ),
                const SizedBox(height: 4),
                const Text(
                  'Ind AS 116.39–46 (Modifications & Terminations) and Ind AS 21 (Foreign Exchange Translation) presented separately.',
                  style: TextStyle(fontSize: 12.5, color: Color(0xFF64748B)),
                ),
                const SizedBox(height: 16),
                ResponsiveGrid(
                  desktopCols: 3,
                  tabletCols: 1,
                  mobileCols: 1,
                  spacing: 16,
                  runSpacing: 16,
                  children: [
                    // Card A: Modifications
                    Container(
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: const Color(0xFFFFFBEB),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: const Color(0xFFFDE68A)),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            '1. Lease Modifications (Ind AS 116.39–46)',
                            style: TextStyle(
                              fontWeight: FontWeight.bold,
                              fontSize: 13.5,
                              color: Color(0xFF92400E),
                            ),
                          ),
                          const SizedBox(height: 10),
                          _discRow('Lease Liability Adj.', modLiab),
                          _discRow('ROU Asset Adj.', modRou),
                          const Divider(height: 14),
                          _discRow(
                            'Gain / (Loss) in P&L',
                            modGL,
                            isBold: true,
                          ),
                        ],
                      ),
                    ),
                    // Card B: Terminations
                    Container(
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: const Color(0xFFFEF2F2),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: const Color(0xFFFCA5A5)),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            '2. Early Terminations (Ind AS 116.46(a))',
                            style: TextStyle(
                              fontWeight: FontWeight.bold,
                              fontSize: 13.5,
                              color: Color(0xFF991B1B),
                            ),
                          ),
                          const SizedBox(height: 10),
                          _discRow('Lease Liability Derec.', termLiab),
                          _discRow('ROU Asset Derec.', termRou),
                          if (termPen > 0)
                            _discRow('Settlement Penalty', termPen),
                          const Divider(height: 14),
                          _discRow(
                            termGL >= 0
                                ? 'Gain on Termination (P&L)'
                                : 'Loss on Termination (P&L)',
                            termGL,
                            isBold: true,
                          ),
                        ],
                      ),
                    ),
                    // Card C: Foreign Exchange (Ind AS 21)
                    Container(
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: const Color(0xFFF0F9FF),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: const Color(0xFFBAE6FD)),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            '3. Foreign Exchange Impact (Ind AS 21)',
                            style: TextStyle(
                              fontWeight: FontWeight.bold,
                              fontSize: 13.5,
                              color: Color(0xFF075985),
                            ),
                          ),
                          const SizedBox(height: 10),
                          _discRow('Lease Liability FX Diff.', fxLiab),
                          _discRow('ROU Asset FX (Non-monetary)', 0),
                          const Divider(height: 14),
                          _discRow(
                            'FX Gain / (Loss) in P&L',
                            fxLiab,
                            isBold: true,
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ],
            ),
          );
        }(),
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
    if (_exactFigures) {
      return '$sign${formatInr(absV, decimals: 2)}';
    }
    if (absV >= 10000000) return '$sign${(absV / 10000000).toStringAsFixed(2)} Cr';
    if (absV >= 100000) return '$sign${(absV / 100000).toStringAsFixed(2)} L';
    return '$sign${formatInr(absV, decimals: 2)}';
  }
}
