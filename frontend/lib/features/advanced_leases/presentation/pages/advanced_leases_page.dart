import 'dart:convert';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import '../../../../core/storage/web_storage.dart';
import '../../../../core/utils/formatters.dart';
import '../../../../core/providers/notifications_provider.dart';
import '../../../audit/data/audit_service.dart';
import '../../../../core/widgets/responsive_widgets.dart';
import '../../../lease_contracts/data/lease_api_service.dart';
import '../../../lease_contracts/data/lease_contract_model.dart';
import '../../../lease_contracts/providers/lease_contracts_provider.dart';

class AdvancedLeasesPage extends ConsumerStatefulWidget {
  final String? initialTab;
  const AdvancedLeasesPage({super.key, this.initialTab});

  @override
  ConsumerState<AdvancedLeasesPage> createState() => _AdvancedLeasesPageState();
}

class _AdvancedLeasesPageState extends ConsumerState<AdvancedLeasesPage> {
  int _activeTab = 0;

  // ── Tab 0: Sublease ──
  String? _subSourceLeaseId;
  final _subHeadRouCtrl = TextEditingController(text: '2000000');
  final _subHeadRemTermCtrl = TextEditingController(text: '36');
  final _subHeadIbrCtrl = TextEditingController(text: '9.0');
  final _subStartCtrl = TextEditingController(text: '01-04-2025');
  final _subTermCtrl = TextEditingController(text: '36');
  final _subRentCtrl = TextEditingController(text: '70000');
  final _subAreaPctCtrl = TextEditingController(text: '100');
  Map<String, dynamic>? _subResult;
  bool _subLoading = false;

  // ── Tab 1: Sale & Leaseback ──
  bool _slbIsSale = true;
  bool _slbHasVariable = true;
  final _slbCarryingCtrl = TextEditingController(text: '1000000');
  final _slbFairValueCtrl = TextEditingController(text: '1800000');
  final _slbProceedsCtrl = TextEditingController(text: '1800000');
  final _slbAnnualRentCtrl = TextEditingController(text: '120000');
  final _slbYearsCtrl = TextEditingController(text: '5');
  final _slbIbrCtrl = TextEditingController(text: '5.0');
  final _slbDateCtrl = TextEditingController(text: '01-04-2025');
  Map<String, dynamic>? _slbResult;
  bool _slbLoading = false;

  // ── Tab 2: Lessor ──
  final _lesFvCtrl = TextEditingController(text: '1000000');
  final _lesCarryCtrl = TextEditingController(text: '850000');
  final _lesLifeCtrl = TextEditingController(text: '48');
  final _lesTermCtrl = TextEditingController(text: '48');
  final _lesRentCtrl = TextEditingController(text: '25000');
  final _lesRateCtrl = TextEditingController(text: '9.0');
  final _lesRvCtrl = TextEditingController(text: '0');
  final _lesDateCtrl = TextEditingController(text: '01-04-2025');
  bool _lesTransfer = false;
  bool _lesBargain = false;
  bool _lesSpecialized = false;
  Map<String, dynamic>? _lesResult;
  bool _lesLoading = false;

  // ── Tab 3: Foreign Currency (Ind AS 21 FX) ──
  String? _selectedFxLeaseId;
  final _fxSpotCtrl = TextEditingController(text: '83.00');
  final _fxAvgCtrl = TextEditingController(text: '84.50');
  final _fxCloseCtrl = TextEditingController(text: '86.00');
  Map<String, dynamic>? _fxResult;
  bool _fxLoading = false;

  final _inrFmt = NumberFormat.currency(
    locale: 'en_IN',
    symbol: '₹',
    decimalDigits: 0,
  );

  static int _tabIndexFromKey(String? key) {
    switch (key) {
      case 'slb':
        return 1;
      case 'lessor':
        return 2;
      case 'fx':
        return 3;
      case 'sublease':
      default:
        return 0;
    }
  }

  @override
  void initState() {
    super.initState();
    _activeTab = _tabIndexFromKey(widget.initialTab);
    WidgetsBinding.instance.addPostFrameCallback((_) => _autoRunForTab(_activeTab));
  }

  @override
  void didUpdateWidget(covariant AdvancedLeasesPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.initialTab != oldWidget.initialTab) {
      final nextIdx = _tabIndexFromKey(widget.initialTab);
      if (nextIdx != _activeTab) {
        setState(() => _activeTab = nextIdx);
        _autoRunForTab(nextIdx);
      }
    }
  }

  void _autoRunForTab(int idx) {
    if (idx == 0 && _subResult == null) _runSublease();
    if (idx == 1 && _slbResult == null) _runSlb();
    if (idx == 2 && _lesResult == null) _runLessor();
  }

  @override
  void dispose() {
    for (final c in [
      _subHeadRouCtrl,
      _subHeadRemTermCtrl,
      _subHeadIbrCtrl,
      _subStartCtrl,
      _subTermCtrl,
      _subRentCtrl,
      _subAreaPctCtrl,
      _slbCarryingCtrl,
      _slbFairValueCtrl,
      _slbProceedsCtrl,
      _slbAnnualRentCtrl,
      _slbYearsCtrl,
      _slbIbrCtrl,
      _slbDateCtrl,
      _lesFvCtrl,
      _lesCarryCtrl,
      _lesLifeCtrl,
      _lesTermCtrl,
      _lesRentCtrl,
      _lesRateCtrl,
      _lesRvCtrl,
      _lesDateCtrl,
      _fxSpotCtrl,
      _fxAvgCtrl,
      _fxCloseCtrl,
    ]) {
      c.dispose();
    }
    super.dispose();
  }

  // ─── API Runners ──────────────────────────────────────────────────────────

  Future<void> _runSublease() async {
    setState(() => _subLoading = true);
    try {
      final term = (int.tryParse(_subTermCtrl.text) ?? 36).clamp(1, 600);
      final rent = double.tryParse(_subRentCtrl.text) ?? 70000;
      final data = await LeaseApiService.computeSublease({
        'headLeaseRemainingRou': double.tryParse(_subHeadRouCtrl.text) ?? 0,
        'headLeaseRemainingTermMonths':
            int.tryParse(_subHeadRemTermCtrl.text) ?? 36,
        'headLeaseIbr': double.tryParse(_subHeadIbrCtrl.text) ?? 9.0,
        'subleaseStartDate': normalizeToIsoDateOrEmpty(_subStartCtrl.text.trim()).isNotEmpty
            ? normalizeToIsoDateOrEmpty(_subStartCtrl.text.trim())
            : _subStartCtrl.text.trim(),
        'subleaseTermMonths': term,
        'subleaseCashFlows': List<double>.filled(term, rent),
        'subleaseAreaProportion':
            ((double.tryParse(_subAreaPctCtrl.text) ?? 100) / 100.0).clamp(
              0.01,
              1.0,
            ),
      });
      if (mounted) setState(() => _subResult = data);
    } catch (e) {
      _showErr('Could not calculate sublease: $e');
    } finally {
      if (mounted) setState(() => _subLoading = false);
    }
  }

  Future<void> _runSlb() async {
    setState(() => _slbLoading = true);
    try {
      final years = (int.tryParse(_slbYearsCtrl.text) ?? 5).clamp(1, 50);
      final rent = double.tryParse(_slbAnnualRentCtrl.text) ?? 120000;
      final data = await LeaseApiService.computeSaleLeaseback({
        'isSaleUnderIndAs115': _slbIsSale,
        'carryingAmountOfAsset': double.tryParse(_slbCarryingCtrl.text) ?? 0,
        'fairValueOfAsset': double.tryParse(_slbFairValueCtrl.text) ?? 1,
        'saleProceeds': double.tryParse(_slbProceedsCtrl.text) ?? 0,
        'leasebackCashFlows': List<double>.filled(years, rent),
        'hasVariableLeasePayments': _slbHasVariable,
        'sellerLesseeIbr': double.tryParse(_slbIbrCtrl.text) ?? 5.0,
        'commencementDate': normalizeToIsoDateOrEmpty(_slbDateCtrl.text.trim()).isNotEmpty
            ? normalizeToIsoDateOrEmpty(_slbDateCtrl.text.trim())
            : _slbDateCtrl.text.trim(),
        'periodsPerYear': 1,
      });
      if (mounted) setState(() => _slbResult = data);
    } catch (e) {
      _showErr('Could not calculate Sale & Leaseback: $e');
    } finally {
      if (mounted) setState(() => _slbLoading = false);
    }
  }

  Future<void> _runLessor() async {
    setState(() => _lesLoading = true);
    try {
      final term = (int.tryParse(_lesTermCtrl.text) ?? 48).clamp(1, 600);
      final rent = double.tryParse(_lesRentCtrl.text) ?? 25000;
      final data = await LeaseApiService.computeLessor({
        'assetFairValue': double.tryParse(_lesFvCtrl.text) ?? 1,
        'assetCarryingAmount': double.tryParse(_lesCarryCtrl.text),
        'assetUsefulLifeMonths': int.tryParse(_lesLifeCtrl.text) ?? 48,
        'leaseTermMonths': term,
        'leaseReceipts': List<double>.filled(term, rent),
        'unguaranteedResidualValue': double.tryParse(_lesRvCtrl.text) ?? 0,
        'interestRateImplicitInLease': double.tryParse(_lesRateCtrl.text) ?? 9.0,
        'commencementDate': normalizeToIsoDateOrEmpty(_lesDateCtrl.text.trim()).isNotEmpty
            ? normalizeToIsoDateOrEmpty(_lesDateCtrl.text.trim())
            : _lesDateCtrl.text.trim(),
        'ownershipTransfersAtEnd': _lesTransfer,
        'hasBargainPurchaseOption': _lesBargain,
        'isSpecializedAsset': _lesSpecialized,
      });
      if (mounted) setState(() => _lesResult = data);
    } catch (e) {
      _showErr('Could not calculate lessor accounting: $e');
    } finally {
      if (mounted) setState(() => _lesLoading = false);
    }
  }

  Future<void> _runFx(LeaseContractModel lease) async {
    setState(() => _fxLoading = true);
    try {
      final spot = double.tryParse(_fxSpotCtrl.text) ?? 83.0;
      final avg = double.tryParse(_fxAvgCtrl.text) ?? 84.5;
      final close = double.tryParse(_fxCloseCtrl.text) ?? 86.0;
      final fxRates = lease.schedule
          .map(
            (r) => {
              'period': (r['period'] as num).toInt(),
              'averageRate': avg,
              'closingRate': close,
            },
          )
          .toList();
      final data = await LeaseApiService.translateFx(
        schedule: lease.schedule,
        commencementFxRate: spot,
        fxRates: fxRates,
      );
      if (mounted) setState(() => _fxResult = data);
    } catch (e) {
      _showErr('FX translation error: $e');
    } finally {
      if (mounted) setState(() => _fxLoading = false);
    }
  }

  void _downloadJournalsCsv(String filename, List<dynamic> entries) {
    final buf = StringBuffer('Account,Debit (INR),Credit (INR)\n');
    for (final raw in entries) {
      final e = raw as Map<String, dynamic>;
      final acct = '"${(e['account'] ?? '').toString().replaceAll('"', '""')}"';
      final dr = ((e['debit'] ?? e['dr'] ?? 0) as num).toStringAsFixed(2);
      final cr = ((e['credit'] ?? e['cr'] ?? 0) as num).toStringAsFixed(2);
      buf.writeln('$acct,$dr,$cr');
    }
    triggerBrowserDownload(
      Uint8List.fromList(utf8.encode(buf.toString())),
      filename,
      'text/csv',
    );
    final tabKey = widget.initialTab ?? 'sublease';
    ref.read(notificationsProvider.notifier).notify(
      title: 'Special Lease Journal Exported',
      message: 'Downloaded $filename (${entries.length} journal lines).',
      category: NotificationCategory.reports,
      severity: NotificationSeverity.success,
      actionRoute: '/advanced-leases?tab=$tabKey',
      actionLabel: 'Open module',
    );
    ref.read(auditServiceProvider).logEvent(
      action: 'Journal CSV Exported',
      module: 'Special Leases',
      details: 'Exported $filename (${entries.length} lines) from $tabKey module.',
    );
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('Downloaded $filename'),
        backgroundColor: const Color(0xFF10B981),
      ),
    );
  }

  void _showErr(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(msg), backgroundColor: const Color(0xFFEF4444)),
    );
  }

  // ─── Main Build (Dedicated Focused Page for Selected Special Lease) ──────

  (String, String) _pageMetaForTab(int idx) {
    switch (idx) {
      case 1:
        return (
          'Sale & Leaseback',
          'Ind AS 116.98–102A (incl. 2024 Amendment) · Enter deal terms on the left to compute immediate vs. deferred profit and Day-1 journal entry.',
        );
      case 2:
        return (
          'Lessor (Renting Out)',
          'Ind AS 116.61–97 · Classify Finance vs. Operating leases and generate the Day-1 lessor accounting entry.',
        );
      case 3:
        return (
          'Leases FX Conversion',
          'Ind AS 21 · Retranslate foreign-currency Lease Liabilities at closing FX rate while keeping ROU Asset at historical spot rate.',
        );
      default:
        return (
          'Sublease',
          'Ind AS 116.B58 · Classify Finance vs. Operating subleases, derecognise ROU, and generate Day-1 journal vouchers.',
        );
    }
  }

  @override
  Widget build(BuildContext context) {
    final portfolio = ref.watch(leaseContractsProvider);
    final meta = _pageMetaForTab(_activeTab);

    return SingleChildScrollView(
      padding: responsivePagePadding(context),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            meta.$1,
            style: const TextStyle(
              fontSize: 26,
              fontWeight: FontWeight.bold,
              color: Color(0xFF0F172A),
            ),
          ),
          const SizedBox(height: 4),
          Text(
            meta.$2,
            style: const TextStyle(color: Color(0xFF64748B), fontSize: 14.5),
          ),
          const SizedBox(height: 20),

          if (_activeTab == 0) _buildSubleaseWorkspace(portfolio),
          if (_activeTab == 1) _buildSlbWorkspace(),
          if (_activeTab == 2) _buildLessorWorkspace(),
          if (_activeTab == 3) _buildFxWorkspace(portfolio),
        ],
      ),
    );
  }

  // ─── Reusable 2-Column Split Layout ───────────────────────────────────────

  Widget _twoColumnWorkspace({
    required String plainEnglishBanner,
    required List<Widget> quickExamples,
    required Widget leftInputs,
    required Widget rightResults,
  }) {
    final isWide = MediaQuery.sizeOf(context).width >= 1020;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Plain-English 1-liner + quick examples bar
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: const Color(0xFFEEF2FF),
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: const Color(0xFFC7D2FE)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                plainEnglishBanner,
                style: const TextStyle(
                  fontSize: 13.5,
                  color: Color(0xFF312E81),
                  height: 1.45,
                ),
              ),
              if (quickExamples.isNotEmpty) ...[
                const SizedBox(height: 10),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    const Text(
                      'Try an example:',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        color: Color(0xFF4338CA),
                      ),
                    ),
                    ...quickExamples,
                  ],
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 18),
        if (isWide)
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(flex: 5, child: leftInputs),
              const SizedBox(width: 20),
              Expanded(flex: 6, child: rightResults),
            ],
          )
        else
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              leftInputs,
              const SizedBox(height: 18),
              rightResults,
            ],
          ),
      ],
    );
  }

  Widget _exampleChip(String label, VoidCallback onTap) {
    return ActionChip(
      label: Text(label, style: const TextStyle(fontSize: 12)),
      backgroundColor: Colors.white,
      side: const BorderSide(color: Color(0xFFC7D2FE)),
      onPressed: onTap,
    );
  }

  // ═══════════════════════════════════════════════════════════════════════════
  // TAB 0 — SUBLEASE (Ind AS 116.B58)
  // ═══════════════════════════════════════════════════════════════════════════

  Widget _buildSubleaseWorkspace(List<LeaseContractModel> portfolio) {
    final activeLeases = portfolio
        .where((l) => l.status != 'DRAFT' && l.status != 'TERMINATED')
        .toList();

    final left = _card(
      title: 'Step 1 · Enter Sublease Terms',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (activeLeases.isNotEmpty) ...[
            const Text(
              'Auto-fill from one of your existing leases (optional)',
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: Color(0xFF475569),
              ),
            ),
            const SizedBox(height: 6),
            DropdownButtonFormField<String>(
              initialValue: _subSourceLeaseId,
              isExpanded: true,
              decoration: const InputDecoration(
                isDense: true,
                border: OutlineInputBorder(),
                hintText: 'Choose an existing head lease...',
              ),
              items: activeLeases
                  .map(
                    (l) => DropdownMenuItem(
                      value: l.id,
                      child: Text(
                        '${l.title} (ROU ₹${_inrFmt.format(l.initialROU).replaceAll('₹', '')})',
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  )
                  .toList(),
              onChanged: (id) {
                final picked = activeLeases.firstWhere((l) => l.id == id);
                setState(() {
                  _subSourceLeaseId = id;
                  _subHeadRouCtrl.text = picked.initialROU.toStringAsFixed(0);
                  _subHeadRemTermCtrl.text = picked.termMonths.toString();
                  _subHeadIbrCtrl.text = picked.discountRate.toString();
                  _subTermCtrl.text = picked.termMonths.toString();
                });
                _runSublease();
              },
            ),
            const SizedBox(height: 16),
          ],
          ResponsiveGrid(
            desktopCols: 2,
            tabletCols: 2,
            mobileCols: 1,
            spacing: 12,
            runSpacing: 12,
            children: [
              _input(
                'Your Remaining ROU Asset (₹)',
                _subHeadRouCtrl,
                hint: 'Book value of your head lease ROU',
              ),
              _input(
                'Head Lease Remaining Months',
                _subHeadRemTermCtrl,
                hint: 'Months left on your main lease',
              ),
              _input(
                'Sublease Term (Months)',
                _subTermCtrl,
                hint: 'How long you sublet it out',
              ),
              _input(
                'Monthly Rent You Receive (₹)',
                _subRentCtrl,
                hint: 'Rent paid by sub-tenant',
              ),
              _input(
                'Discount Rate / Head IBR (%)',
                _subHeadIbrCtrl,
                hint: 'Usually your head lease IBR',
              ),
              _input(
                'Space Subleased (%)',
                _subAreaPctCtrl,
                hint: '100% = full space, 50% = half floor',
              ),
            ],
          ),
          const SizedBox(height: 16),
          SizedBox(
            width: double.infinity,
            child: ElevatedButton.icon(
              onPressed: _subLoading ? null : _runSublease,
              icon: _subLoading
                  ? const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: Colors.white,
                      ),
                    )
                  : const Icon(Icons.calculate_outlined, size: 18),
              label: Text(
                _subLoading ? 'Calculating...' : 'Calculate Sublease Accounting',
              ),
            ),
          ),
        ],
      ),
    );

    final right = _subResult == null
        ? _emptyResultCard('Click "Calculate" to see the sublease classification & journal entry.')
        : _buildSubleaseResult(_subResult!);

    return _twoColumnWorkspace(
      plainEnglishBanner:
          'When to use Sublease (Ind AS 116.B58): You already rent an office/warehouse and decide to sublet all or part of it to another company. If the sublease covers most of your remaining lease term (≥75%), it is a Finance Sublease (remove ROU, record a Receivable). Otherwise, it is an Operating Sublease (keep ROU, book rent income).',
      quickExamples: [
        _exampleChip('Full 36m Finance Sublease', () {
          _subHeadRouCtrl.text = '2000000';
          _subHeadRemTermCtrl.text = '36';
          _subTermCtrl.text = '36';
          _subRentCtrl.text = '70000';
          _subAreaPctCtrl.text = '100';
          _runSublease();
        }),
        _exampleChip('Short 12m Operating Sublease (50% floor)', () {
          _subHeadRouCtrl.text = '2000000';
          _subHeadRemTermCtrl.text = '48';
          _subTermCtrl.text = '12';
          _subRentCtrl.text = '40000';
          _subAreaPctCtrl.text = '50';
          _runSublease();
        }),
      ],
      leftInputs: left,
      rightResults: right,
    );
  }

  Widget _buildSubleaseResult(Map<String, dynamic> r) {
    final isFinance = r['classification'] == 'FINANCE_SUBLEASE';
    final jes = (r['journalEntries'] as List?) ?? const [];
    final sched = (r['receivableSchedule'] as List?) ?? const [];

    return _card(
      title: 'Step 2 · Accounting Verdict & Journal Entry',
      trailing: jes.isNotEmpty
          ? TextButton.icon(
              onPressed: () =>
                  _downloadJournalsCsv('sublease_day1_journal.csv', jes),
              icon: const Icon(Icons.download, size: 16),
              label: const Text('Journal CSV'),
            )
          : null,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _verdictBanner(
            isPositive: isFinance,
            title: isFinance
                ? 'FINANCE SUBLEASE — Derecognise ROU & Book Receivable'
                : 'OPERATING SUBLEASE — Keep ROU & Recognise Rent Income',
            subtitle: (r['classificationReason'] ?? '').toString(),
          ),
          if (isFinance) ...[
            const SizedBox(height: 12),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: const Color(0xFFF0FDFA),
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: const Color(0xFF5EEAD4)),
              ),
              child: const Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(
                    Icons.info_outline,
                    size: 17,
                    color: Color(0xFF0F766E),
                  ),
                  SizedBox(width: 9),
                  Expanded(
                    child: Text(
                      'Ind AS 118 / IFRS 18 Presentation Alert: Finance sublease interest income is classified in the Operating category, whereas interest expense on your head-lease liability MUST remain in the Financing category (no offset exception permitted).',
                      style: TextStyle(
                        fontSize: 12,
                        color: Color(0xFF134E4A),
                        height: 1.45,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
          const SizedBox(height: 16),
          ResponsiveGrid(
            desktopCols: 3,
            tabletCols: 3,
            mobileCols: 1,
            spacing: 10,
            runSpacing: 10,
            children: [
              _kpiBox(
                'ROU Derecognised',
                _inrFmt.format((r['rouDerecognized'] as num?) ?? 0),
                const Color(0xFF4F46E5),
              ),
              _kpiBox(
                'Sublease Receivable',
                _inrFmt.format((r['netInvestmentInSublease'] as num?) ?? 0),
                const Color(0xFF0EA5E9),
              ),
              _kpiBox(
                'Day-1 Gain / (Loss)',
                _inrFmt.format((r['gainLossOnSublease'] as num?) ?? 0),
                ((r['gainLossOnSublease'] as num?) ?? 0) >= 0
                    ? const Color(0xFF10B981)
                    : const Color(0xFFEF4444),
              ),
            ],
          ),
          const SizedBox(height: 16),
          _journalTable('Day-1 Journal Entry', jes),
          if (sched.isNotEmpty) ...[
            const SizedBox(height: 12),
            ExpansionTile(
              tilePadding: EdgeInsets.zero,
              title: Text(
                'View Receivable Unwinding Schedule (${sched.length} periods)',
                style: const TextStyle(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w600,
                  color: Color(0xFF4F46E5),
                ),
              ),
              children: [
                ScrollableDataTable(
                  child: DataTable(
                    headingRowHeight: 38,
                    dataRowMinHeight: 36,
                    dataRowMaxHeight: 40,
                    columns: const [
                      DataColumn(label: Text('Period')),
                      DataColumn(label: Text('Opening')),
                      DataColumn(label: Text('Receipt')),
                      DataColumn(label: Text('Interest Income')),
                      DataColumn(label: Text('Closing')),
                    ],
                    rows: sched.take(12).map((row) {
                      final m = row as Map<String, dynamic>;
                      return DataRow(
                        cells: [
                          DataCell(Text('${m['period']}')),
                          DataCell(Text(_inrFmt.format(m['openingReceivable'] ?? 0))),
                          DataCell(Text(_inrFmt.format(m['receipt'] ?? 0))),
                          DataCell(Text(_inrFmt.format(m['financeIncome'] ?? 0))),
                          DataCell(Text(_inrFmt.format(m['closingReceivable'] ?? 0))),
                        ],
                      );
                    }).toList(),
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  // ═══════════════════════════════════════════════════════════════════════════
  // TAB 1 — SALE & LEASEBACK + 2024 AMENDMENT (102A)
  // ═══════════════════════════════════════════════════════════════════════════

  Widget _buildSlbWorkspace() {
    final left = _card(
      title: 'Step 1 · Enter Asset Sale & Leaseback Terms',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ResponsiveGrid(
            desktopCols: 2,
            tabletCols: 2,
            mobileCols: 1,
            spacing: 12,
            runSpacing: 12,
            children: [
              _input(
                'Asset Book Value / Carrying Amt (₹)',
                _slbCarryingCtrl,
                hint: 'Net book value before sale',
              ),
              _input(
                'Market Fair Value of Asset (₹)',
                _slbFairValueCtrl,
                hint: 'Independent valuation',
              ),
              _input(
                'Actual Sale Price Received (₹)',
                _slbProceedsCtrl,
                hint: 'Cash received from buyer',
              ),
              _input(
                'Annual Leaseback Rent (₹)',
                _slbAnnualRentCtrl,
                hint: 'Rent paid back each year',
              ),
              _input('Leaseback Term (Years)', _slbYearsCtrl),
              _input('Seller-Lessee IBR (%)', _slbIbrCtrl),
            ],
          ),
          const SizedBox(height: 10),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            dense: true,
            title: const Text(
              'Qualifies as a Sale under Ind AS 115',
              style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
            ),
            subtitle: const Text(
              'Turn OFF if buyer does not obtain control (treated as a loan under Ind AS 109).',
              style: TextStyle(fontSize: 11.5),
            ),
            value: _slbIsSale,
            onChanged: (v) => setState(() => _slbIsSale = v),
          ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            dense: true,
            title: const Text(
              'Includes Variable Lease Payments (2024 Para 102A)',
              style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
            ),
            subtitle: const Text(
              'Prevents booking gain on the right-of-use portion retained.',
              style: TextStyle(fontSize: 11.5),
            ),
            value: _slbHasVariable,
            onChanged: (v) => setState(() => _slbHasVariable = v),
          ),
          const SizedBox(height: 12),
          SizedBox(
            width: double.infinity,
            child: ElevatedButton.icon(
              onPressed: _slbLoading ? null : _runSlb,
              icon: _slbLoading
                  ? const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: Colors.white,
                      ),
                    )
                  : const Icon(Icons.calculate_outlined, size: 18),
              label: Text(
                _slbLoading ? 'Calculating...' : 'Calculate Sale & Leaseback',
              ),
            ),
          ),
        ],
      ),
    );

    final right = _slbResult == null
        ? _emptyResultCard('Click "Calculate" to see how much profit is recognised immediately vs deferred in ROU.')
        : _buildSlbResult(_slbResult!);

    return _twoColumnWorkspace(
      plainEnglishBanner:
          'When to use Sale & Leaseback (Ind AS 116.98–102A): You sell an owned building or machine to raise cash and immediately lease it back. Under Ind AS 116, you can ONLY book profit on the portion transferred to the buyer — profit on the portion you still use stays reduced inside your ROU Asset.',
      quickExamples: [
        _exampleChip('At Fair Value + 2024 Para 102A', () {
          setState(() {
            _slbIsSale = true;
            _slbHasVariable = true;
            _slbCarryingCtrl.text = '1000000';
            _slbFairValueCtrl.text = '1800000';
            _slbProceedsCtrl.text = '1800000';
            _slbAnnualRentCtrl.text = '120000';
            _slbYearsCtrl.text = '5';
          });
          _runSlb();
        }),
        _exampleChip('Sold Above Fair Value (Extra Loan)', () {
          setState(() {
            _slbIsSale = true;
            _slbHasVariable = false;
            _slbCarryingCtrl.text = '1000000';
            _slbFairValueCtrl.text = '1800000';
            _slbProceedsCtrl.text = '2000000';
            _slbAnnualRentCtrl.text = '120000';
            _slbYearsCtrl.text = '5';
          });
          _runSlb();
        }),
        _exampleChip('Failed Sale (Financing Loan)', () {
          setState(() {
            _slbIsSale = false;
            _slbCarryingCtrl.text = '1000000';
            _slbFairValueCtrl.text = '1800000';
            _slbProceedsCtrl.text = '1800000';
          });
          _runSlb();
        }),
      ],
      leftInputs: left,
      rightResults: right,
    );
  }

  Widget _buildSlbResult(Map<String, dynamic> r) {
    final treatment = r['accountingTreatment']?.toString() ?? '';
    final isSale =
        treatment != 'FINANCING_TRANSACTION_INDAS109' &&
        treatment != 'FAILED_SALE_FINANCING';
    final jes = (r['journalEntries'] as List?) ?? const [];

    return _card(
      title: 'Step 2 · Profit Split & Day-1 Journal',
      trailing: jes.isNotEmpty
          ? TextButton.icon(
              onPressed: () =>
                  _downloadJournalsCsv('sale_leaseback_day1_journal.csv', jes),
              icon: const Icon(Icons.download, size: 16),
              label: const Text('Journal CSV'),
            )
          : null,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _verdictBanner(
            isPositive: isSale,
            title: isSale
                ? 'SALE & LEASEBACK RECOGNISED${r['amendment2024Applied'] == true ? ' (2024 Para 102A Active)' : ''}'
                : 'FAILED SALE — Treated as Ind AS 109 Financial Liability',
            subtitle: isSale
                ? 'Gain is split proportionally: only the portion transferred to the buyer hits P&L today.'
                : 'Asset stays on your balance sheet; cash received is booked as a borrowing.',
          ),
          const SizedBox(height: 16),
          ResponsiveGrid(
            desktopCols: 3,
            tabletCols: 3,
            mobileCols: 1,
            spacing: 10,
            runSpacing: 10,
            children: [
              _kpiBox(
                'ROU Asset Recognised',
                _inrFmt.format((r['rouAssetRecognized'] as num?) ?? 0),
                const Color(0xFF4F46E5),
              ),
              _kpiBox(
                'Gain Recognised in P&L',
                _inrFmt.format((r['gainLossRecognizedImmediately'] as num?) ?? 0),
                const Color(0xFF10B981),
              ),
              _kpiBox(
                'Gain Deferred in ROU',
                _inrFmt.format((r['gainDeferredInRou'] as num?) ?? 0),
                const Color(0xFFF59E0B),
              ),
            ],
          ),
          const SizedBox(height: 16),
          _journalTable('Day-1 Accounting Entry', jes),
        ],
      ),
    );
  }

  // ═══════════════════════════════════════════════════════════════════════════
  // TAB 2 — LESSOR ACCOUNTING (Ind AS 116.61–97)
  // ═══════════════════════════════════════════════════════════════════════════

  Widget _buildLessorWorkspace() {
    final left = _card(
      title: 'Step 1 · Enter Asset & Lease-Out Terms',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ResponsiveGrid(
            desktopCols: 2,
            tabletCols: 2,
            mobileCols: 1,
            spacing: 12,
            runSpacing: 12,
            children: [
              _input('Asset Fair Value (₹)', _lesFvCtrl),
              _input('Asset Cost / Carrying Amt (₹)', _lesCarryCtrl),
              _input('Asset Useful Life (Months)', _lesLifeCtrl),
              _input('Lease Term (Months)', _lesTermCtrl),
              _input('Monthly Rent Charged (₹)', _lesRentCtrl),
              _input('Implicit Interest Rate (%)', _lesRateCtrl),
            ],
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              FilterChip(
                label: const Text('Ownership transfers at end'),
                selected: _lesTransfer,
                onSelected: (v) => setState(() => _lesTransfer = v),
              ),
              FilterChip(
                label: const Text('Bargain purchase option'),
                selected: _lesBargain,
                onSelected: (v) => setState(() => _lesBargain = v),
              ),
              FilterChip(
                label: const Text('Customised / specialised asset'),
                selected: _lesSpecialized,
                onSelected: (v) => setState(() => _lesSpecialized = v),
              ),
            ],
          ),
          const SizedBox(height: 16),
          SizedBox(
            width: double.infinity,
            child: ElevatedButton.icon(
              onPressed: _lesLoading ? null : _runLessor,
              icon: _lesLoading
                  ? const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: Colors.white,
                      ),
                    )
                  : const Icon(Icons.calculate_outlined, size: 18),
              label: Text(
                _lesLoading ? 'Classifying...' : 'Classify & Compute Lessor Accounting',
              ),
            ),
          ),
        ],
      ),
    );

    final right = _lesResult == null
        ? _emptyResultCard('Click "Classify & Compute" to run the 5 Ind AS 116.63 finance-lease tests.')
        : _buildLessorResult(_lesResult!);

    return _twoColumnWorkspace(
      plainEnglishBanner:
          'When to use Lessor Accounting (Ind AS 116.61–97): YOUR company owns an asset (equipment, vehicle, or property) and rents it out to a customer. Fintools runs all 5 statutory Finance vs. Operating lease tests and builds the Day-1 journal entry.',
      quickExamples: [
        _exampleChip('Finance Lease (48m / 48m life)', () {
          setState(() {
            _lesFvCtrl.text = '1000000';
            _lesCarryCtrl.text = '850000';
            _lesLifeCtrl.text = '48';
            _lesTermCtrl.text = '48';
            _lesRentCtrl.text = '25000';
            _lesTransfer = false;
          });
          _runLessor();
        }),
        _exampleChip('Operating Lease (12m / 60m life)', () {
          setState(() {
            _lesFvCtrl.text = '1000000';
            _lesCarryCtrl.text = '850000';
            _lesLifeCtrl.text = '60';
            _lesTermCtrl.text = '12';
            _lesRentCtrl.text = '20000';
            _lesTransfer = false;
            _lesBargain = false;
            _lesSpecialized = false;
          });
          _runLessor();
        }),
      ],
      leftInputs: left,
      rightResults: right,
    );
  }

  Widget _buildLessorResult(Map<String, dynamic> r) {
    final isFinance = r['classification'] == 'FINANCE_LEASE';
    final criteria = ((r['triggeredCriteria'] as List?) ?? const []).join(', ');
    final jes = (r['journalEntries'] as List?) ?? const [];

    return _card(
      title: 'Step 2 · Classification & Lessor Entry',
      trailing: jes.isNotEmpty
          ? TextButton.icon(
              onPressed: () =>
                  _downloadJournalsCsv('lessor_day1_journal.csv', jes),
              icon: const Icon(Icons.download, size: 16),
              label: const Text('Journal CSV'),
            )
          : null,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _verdictBanner(
            isPositive: isFinance,
            title: isFinance
                ? 'FINANCE LEASE — Derecognise Asset & Book Lease Receivable'
                : 'OPERATING LEASE — Keep Asset on Books & Recognise Straight-Line Income',
            subtitle: criteria.isNotEmpty
                ? 'Triggered criteria: $criteria'
                : 'No finance-lease indicators triggered under Ind AS 116.63.',
          ),
          const SizedBox(height: 16),
          ResponsiveGrid(
            desktopCols: 3,
            tabletCols: 3,
            mobileCols: 1,
            spacing: 10,
            runSpacing: 10,
            children: [
              _kpiBox(
                'Net Investment (PV)',
                _inrFmt.format((r['netInvestmentInLease'] as num?) ?? 0),
                const Color(0xFF4F46E5),
              ),
              _kpiBox(
                'Unearned Finance Income',
                _inrFmt.format((r['unearnedFinanceIncome'] as num?) ?? 0),
                const Color(0xFF0EA5E9),
              ),
              _kpiBox(
                isFinance ? 'Selling Profit / (Loss)' : 'Monthly Rental Income',
                _inrFmt.format(
                  isFinance
                      ? ((r['sellingProfitLoss'] as num?) ?? 0)
                      : ((r['straightLineRentalIncomePerPeriod'] as num?) ?? 0),
                ),
                const Color(0xFF10B981),
              ),
            ],
          ),
          const SizedBox(height: 16),
          _journalTable('Day-1 Lessor Journal Entry', jes),
        ],
      ),
    );
  }

  // ═══════════════════════════════════════════════════════════════════════════
  // TAB 3 — FOREIGN CURRENCY LEASE FX TRANSLATION (Ind AS 21)
  // ═══════════════════════════════════════════════════════════════════════════

  Widget _buildFxWorkspace(List<LeaseContractModel> portfolio) {
    final active = portfolio.where((l) => l.schedule.isNotEmpty).toList();
    if (active.isEmpty) {
      return _card(
        title: 'No Leases Available Yet',
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Add at least one lease (or load the 3-lease sample portfolio from Dashboard) to run Foreign Currency FX retranslation under Ind AS 21.',
              style: TextStyle(color: Color(0xFF475569)),
            ),
            const SizedBox(height: 14),
            ElevatedButton(
              onPressed: () => context.go('/contracts'),
              child: const Text('Go to Lease Contracts'),
            ),
          ],
        ),
      );
    }

    final selectedLease = active.firstWhere(
      (l) => l.id == _selectedFxLeaseId,
      orElse: () => active.first,
    );

    final left = _card(
      title: 'Step 1 · Select Lease & Exchange Rates',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Select Lease Contract',
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: Color(0xFF475569),
            ),
          ),
          const SizedBox(height: 6),
          DropdownButtonFormField<String>(
            initialValue: selectedLease.id,
            isExpanded: true,
            decoration: const InputDecoration(
              isDense: true,
              border: OutlineInputBorder(),
            ),
            items: active
                .map(
                  (l) => DropdownMenuItem(
                    value: l.id,
                    child: Text(l.title, overflow: TextOverflow.ellipsis),
                  ),
                )
                .toList(),
            onChanged: (v) => setState(() => _selectedFxLeaseId = v),
          ),
          const SizedBox(height: 14),
          ResponsiveGrid(
            desktopCols: 3,
            tabletCols: 3,
            mobileCols: 1,
            spacing: 12,
            runSpacing: 12,
            children: [
              _input('Start Spot Rate', _fxSpotCtrl, hint: 'e.g. 83.00'),
              _input('Period Avg Rate', _fxAvgCtrl, hint: 'e.g. 84.50'),
              _input('Closing FX Rate', _fxCloseCtrl, hint: 'e.g. 86.00'),
            ],
          ),
          const SizedBox(height: 16),
          SizedBox(
            width: double.infinity,
            child: ElevatedButton.icon(
              onPressed: _fxLoading ? null : () => _runFx(selectedLease),
              icon: _fxLoading
                  ? const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: Colors.white,
                      ),
                    )
                  : const Icon(Icons.currency_exchange, size: 18),
              label: Text(
                _fxLoading
                    ? 'Translating...'
                    : 'Translate Liability & ROU (Ind AS 21)',
              ),
            ),
          ),
        ],
      ),
    );

    final right = _fxResult == null
        ? _emptyResultCard('Click "Translate" to see how closing FX rate revalues your Lease Liability (P&L FX Gain/Loss) while keeping ROU locked at historical spot rate.')
        : _buildFxResult(_fxResult!);

    return _twoColumnWorkspace(
      plainEnglishBanner:
          'When to use Foreign Currency FX (Ind AS 21): Your lease rent is billed in USD/EUR/GBP while your books are in INR. Under Ind AS 21, the ROU Asset stays frozen at the Day-1 spot rate, while the Lease Liability is revalued at every closing exchange rate — with the difference hitting P&L as FX Gain/Loss.',
      quickExamples: const [],
      leftInputs: left,
      rightResults: right,
    );
  }

  Widget _buildFxResult(Map<String, dynamic> r) {
    final totalFx = (r['totalFxGainLossFC'] as num?)?.toDouble() ?? 0;
    final rows = (r['rows'] as List?) ?? const [];

    return _card(
      title: 'Step 2 · Ind AS 21 FX Impact Summary',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _verdictBanner(
            isPositive: totalFx >= 0,
            title: totalFx >= 0
                ? 'NET FX GAIN: ${_inrFmt.format(totalFx.abs())}'
                : 'NET FX LOSS: ${_inrFmt.format(totalFx.abs())}',
            subtitle:
                'ROU Asset stayed fixed at historical start rate ${r['commencementFxRate']}; Lease Liability revalued at closing rate.',
          ),
          const SizedBox(height: 14),
          ScrollableDataTable(
            child: DataTable(
              headingRowHeight: 38,
              dataRowMinHeight: 36,
              dataRowMaxHeight: 40,
              columns: const [
                DataColumn(label: Text('Period')),
                DataColumn(label: Text('Closing Liab (INR)')),
                DataColumn(label: Text('FX Gain/(Loss)')),
                DataColumn(label: Text('Closing ROU (Historical)')),
              ],
              rows: rows.take(12).map((raw) {
                final m = raw as Map<String, dynamic>;
                final fx = (m['fxGainLossPnlFC'] as num?)?.toDouble() ?? 0;
                return DataRow(
                  cells: [
                    DataCell(Text('${m['period']}')),
                    DataCell(Text(_inrFmt.format(m['closingLiabilityFC'] ?? 0))),
                    DataCell(
                      Text(
                        _inrFmt.format(fx),
                        style: TextStyle(
                          fontWeight: FontWeight.w600,
                          color: fx >= 0
                              ? const Color(0xFF10B981)
                              : const Color(0xFFEF4444),
                        ),
                      ),
                    ),
                    DataCell(Text(_inrFmt.format(m['closingRouFC'] ?? 0))),
                  ],
                );
              }).toList(),
            ),
          ),
        ],
      ),
    );
  }

  // ─── Reusable Clean UI Helpers ────────────────────────────────────────────

  Widget _card({
    required String title,
    Widget? trailing,
    required Widget child,
  }) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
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
                  style: const TextStyle(
                    fontSize: 15.5,
                    fontWeight: FontWeight.bold,
                    color: Color(0xFF0F172A),
                  ),
                ),
              ),
              if (trailing != null) trailing,
            ],
          ),
          const Divider(height: 22, color: Color(0xFFE2E8F0)),
          child,
        ],
      ),
    );
  }

  Widget _emptyResultCard(String text) {
    return _card(
      title: 'Step 2 · Result Preview',
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 32),
        child: Center(
          child: Text(
            text,
            textAlign: TextAlign.center,
            style: const TextStyle(color: Color(0xFF64748B), fontSize: 14),
          ),
        ),
      ),
    );
  }

  Widget _verdictBanner({
    required bool isPositive,
    required String title,
    required String subtitle,
  }) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: isPositive ? const Color(0xFFECFDF5) : const Color(0xFFFEF3C7),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color: isPositive ? const Color(0xFFA7F3D0) : const Color(0xFFFDE68A),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: TextStyle(
              fontWeight: FontWeight.w800,
              fontSize: 13.5,
              color: isPositive
                  ? const Color(0xFF065F46)
                  : const Color(0xFF92400E),
            ),
          ),
          if (subtitle.isNotEmpty) ...[
            const SizedBox(height: 4),
            Text(
              subtitle,
              style: TextStyle(
                fontSize: 12.5,
                color: isPositive
                    ? const Color(0xFF047857)
                    : const Color(0xFF78350F),
                height: 1.4,
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _kpiBox(String label, String value, Color accent) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: const Color(0xFFF8FAFC),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: const Color(0xFFE2E8F0)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: const TextStyle(fontSize: 11.5, color: Color(0xFF64748B)),
          ),
          const SizedBox(height: 4),
          Text(
            value,
            style: TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.w800,
              color: accent,
            ),
          ),
        ],
      ),
    );
  }

  Widget _journalTable(String heading, List<dynamic> entries) {
    if (entries.isEmpty) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          heading,
          style: const TextStyle(
            fontWeight: FontWeight.w700,
            fontSize: 13.5,
            color: Color(0xFF0F172A),
          ),
        ),
        const SizedBox(height: 8),
        ScrollableDataTable(
          child: DataTable(
            headingRowColor: WidgetStateProperty.all(const Color(0xFFF8FAFC)),
            headingRowHeight: 36,
            dataRowMinHeight: 36,
            dataRowMaxHeight: 42,
            columns: const [
              DataColumn(label: Text('Account')),
              DataColumn(label: Text('Debit (Dr)')),
              DataColumn(label: Text('Credit (Cr)')),
            ],
            rows: entries.map((raw) {
              final e = raw as Map<String, dynamic>;
              final dr = ((e['debit'] ?? e['dr'] ?? 0) as num).toDouble();
              final cr = ((e['credit'] ?? e['cr'] ?? 0) as num).toDouble();
              return DataRow(
                cells: [
                  DataCell(Text((e['account'] ?? '').toString())),
                  DataCell(Text(dr > 0 ? _inrFmt.format(dr) : '—')),
                  DataCell(Text(cr > 0 ? _inrFmt.format(cr) : '—')),
                ],
              );
            }).toList(),
          ),
        ),
      ],
    );
  }

  Widget _input(String label, TextEditingController ctrl, {String? hint}) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: const TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w600,
            color: Color(0xFF334155),
          ),
        ),
        const SizedBox(height: 5),
        TextFormField(
          controller: ctrl,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          style: const TextStyle(fontSize: 13.5),
          decoration: InputDecoration(
            isDense: true,
            hintText: hint,
            hintStyle: const TextStyle(fontSize: 11.5, color: Color(0xFF94A3B8)),
            border: const OutlineInputBorder(),
          ),
        ),
      ],
    );
  }
}
