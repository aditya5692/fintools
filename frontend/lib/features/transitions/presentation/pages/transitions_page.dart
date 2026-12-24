import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;
import '../../../../core/utils/formatters.dart';
import '../../../../core/widgets/responsive_widgets.dart';
import '../../../../core/providers/notifications_provider.dart';
import '../../../audit/data/audit_service.dart';
import '../../../lease_contracts/data/lease_contract_model.dart';
import '../../../lease_contracts/data/lease_api_service.dart';
import '../../../lease_contracts/providers/lease_contracts_provider.dart';
import '../widgets/bulk_adoption_panel.dart';
import '../widgets/bulk_migration_panel.dart';

class TransitionsPage extends ConsumerStatefulWidget {
  final String? initialApproach;
  const TransitionsPage({super.key, this.initialApproach});
  @override
  ConsumerState<TransitionsPage> createState() => _TransitionsPageState();
}

class _TransitionsPageState extends ConsumerState<TransitionsPage> {
  String _approach = 'MODIFIED_RETROSPECTIVE_C8B2';

  static String _approachFromQuery(String? q) {
    switch (q) {
      case 'c8b1':
        return 'MODIFIED_RETROSPECTIVE_C8B1';
      case 'full':
        return 'FULL_RETROSPECTIVE';
      case 'cutover':
        return 'MID_STREAM_CUTOVER';
      case 'c8b2':
      default:
        return 'MODIFIED_RETROSPECTIVE_C8B2';
    }
  }

  @override
  void initState() {
    super.initState();
    _approach = _approachFromQuery(widget.initialApproach);
  }

  @override
  void didUpdateWidget(covariant TransitionsPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.initialApproach != oldWidget.initialApproach) {
      setState(() {
        _approach = _approachFromQuery(widget.initialApproach);
        _result = null;
      });
    }
  }
  final _transDateCtrl = TextEditingController(text: '01-04-2026');
  final _origStartCtrl = TextEditingController(text: '01-04-2023');
  final _rentCtrl = TextEditingController(text: '50000');
  final _ibrCtrl = TextEditingController(text: '5.0');
  final _termCtrl = TextEditingController(text: '36');
  final _titleCtrl = TextEditingController(text: '');
  final _prepaidCtrl = TextEditingController(text: '0');
  final _directCostsCtrl = TextEditingController(text: '0');
  final _incentivesCtrl = TextEditingController(text: '0');
  final _restorationCtrl = TextEditingController(text: '0');
  final _carryingLiabCtrl = TextEditingController(text: '1000000');
  final _carryingRouCtrl = TextEditingController(text: '950000');

  Map<String, dynamic>? _result;
  bool _isComputing = false;
  bool _bulkMigrationMode = true;

  Future<void> _compute() async {
    setState(() => _isComputing = true);
    try {
      final rent = double.tryParse(_rentCtrl.text) ?? 50000;
      final term = int.tryParse(_termCtrl.text) ?? 36;
      final ibr = double.tryParse(_ibrCtrl.text) ?? 5.0;
      final payments = List<double>.filled(term, rent);

      final transIso = normalizeToIsoDateOrEmpty(_transDateCtrl.text.trim());
      final origIso = normalizeToIsoDateOrEmpty(_origStartCtrl.text.trim());
      final Map<String, dynamic> payload;
      if (_approach == 'FULL_RETROSPECTIVE') {
        payload = {
          'approach': 'FULL_RETROSPECTIVE',
          'originalStartDate': origIso.isNotEmpty ? origIso : _origStartCtrl.text.trim(),
          'transitionDate': transIso.isNotEmpty ? transIso : _transDateCtrl.text.trim(),
          'fullCashFlows': payments,
          'originalIBR': ibr,
        };
      } else if (_approach == 'MODIFIED_RETROSPECTIVE_C8B1') {
        payload = {
          'approach': 'MODIFIED_RETROSPECTIVE_C8B1',
          'originalStartDate': origIso.isNotEmpty ? origIso : _origStartCtrl.text.trim(),
          'transitionDate': transIso.isNotEmpty ? transIso : _transDateCtrl.text.trim(),
          'fullCashFlows': payments,
          'ibr': ibr,
        };
      } else if (_approach == 'MID_STREAM_CUTOVER') {
        payload = {
          'approach': 'MID_STREAM_CUTOVER',
          'transitionDate': transIso.isNotEmpty ? transIso : _transDateCtrl.text.trim(),
          'carryingLiability': double.tryParse(_carryingLiabCtrl.text) ?? 0,
          'carryingRou': double.tryParse(_carryingRouCtrl.text) ?? 0,
          'remainingPayments': payments,
          'originalIBR': ibr,
        };
      } else {
        payload = {
          'approach': _approach,
          'transitionDate': transIso.isNotEmpty ? transIso : _transDateCtrl.text.trim(),
          'remainingPayments': payments,
          'ibr': ibr,
          'remainingTerm': term,
          'prepaidAccrued': double.tryParse(_prepaidCtrl.text) ?? 0,
          'initialDirectCosts': double.tryParse(_directCostsCtrl.text) ?? 0,
          'leaseIncentives': double.tryParse(_incentivesCtrl.text) ?? 0,
          'restorationCosts': double.tryParse(_restorationCtrl.text) ?? 0,
        };
      }

      final uri = Uri.parse('${LeaseApiService.baseUrl}/transition');
      final headers = await LeaseApiService.authHeaders();
      final response = await http.post(
        uri,
        headers: headers,
        body: jsonEncode(payload),
      );

      if (response.statusCode == 200) {
        final body = jsonDecode(response.body) as Map<String, dynamic>;
        setState(() => _result = body['data'] as Map<String, dynamic>?);
        final meta = _pageMeta();
        final q = widget.initialApproach ?? 'c8b2';
        ref.read(notificationsProvider.notifier).notify(
          title: 'Transition Calculation Ready',
          message:
              '${meta.$1} computed as of ${_transDateCtrl.text.trim()}. Review opening journals or add to portfolio.',
          category: NotificationCategory.reports,
          severity: NotificationSeverity.success,
          actionRoute: '/transitions?approach=$q',
          actionLabel: 'View transition',
        );
        ref.read(auditServiceProvider).logEvent(
          action: 'Transition Calculated',
          module: 'Migration',
          details:
              'Computed ${meta.$1} as of ${_transDateCtrl.text.trim()} (Rent ${_rentCtrl.text}, Term ${_termCtrl.text}m, IBR ${_ibrCtrl.text}%).',
        );
      } else {
        throw Exception('Transition error: ${response.body}');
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
      if (mounted) setState(() => _isComputing = false);
    }
  }

  void _addToPortfolio() {
    if (_result == null) return;
    final titleText = _titleCtrl.text.trim().isEmpty
        ? 'Migrated Lease (${_transDateCtrl.text.trim()})'
        : _titleCtrl.text.trim();
    final r = _result!;
    final term = int.tryParse(_termCtrl.text) ?? 36;
    final rent = double.tryParse(_rentCtrl.text) ?? 50000;
    final ibr = double.tryParse(_ibrCtrl.text) ?? 5.0;
    final schedule = ((r['prospectiveSchedule'] as List?) ?? [])
        .map((e) => Map<String, dynamic>.from(e as Map))
        .toList();

    final contract = LeaseContractModel(
      title: titleText,
      termMonths: term,
      monthlyPayment: rent,
      discountRate: ibr,
      initialLiability: (r['leaseLiability'] as num).toDouble(),
      initialROU: (r['rouAsset'] as num).toDouble(),
      commencementDate: parseFlexibleDate(_transDateCtrl.text),
      status: 'ACTIVE',
      schedule: schedule,
    );

    ref.read(leaseContractsProvider.notifier).addContract(contract);

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('${contract.title} added to your Lease Portfolio'),
        backgroundColor: const Color(0xFF10B981),
      ),
    );
  }

  (String, String) _pageMeta() {
    switch (_approach) {
      case 'MID_STREAM_CUTOVER':
        return (
          'Migrate from Excel / Other Software',
          'Carry forward your last audited Lease Liability and ROU Asset balances into Fintools prospectively without redoing prior periods.',
        );
      case 'MODIFIED_RETROSPECTIVE_C8B1':
        return (
          'First-Time Adoption — Retrospective ROU (C8(b)(i))',
          'Measure ROU Asset as if Ind AS 116 / IFRS 16 always applied (using transition-date IBR) and record the opening difference to Retained Earnings.',
        );
      case 'FULL_RETROSPECTIVE':
        return (
          'Full Retrospective Adoption (Para C3)',
          'Recompute the lease from its original start date at original historical IBR and restate prior comparative financial statements.',
        );
      default:
        return (
          'First-Time Adoption — Simple (C8(b)(ii))',
          'Measure Lease Liability at PV of remaining payments using transition-date IBR and set ROU Asset equal to Liability (± prepaid/accrued rent), with zero Retained Earnings hit.',
        );
    }
  }

  @override
  Widget build(BuildContext context) {
    final meta = _pageMeta();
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
          const SizedBox(height: 18),

          // Concise plain-English guide ONLY for the selected transition method
          _approachExplainerBanner(),
          const SizedBox(height: 18),

          Wrap(
            spacing: 10,
            runSpacing: 8,
            children: [
              ChoiceChip(
                avatar: const Icon(Icons.auto_awesome_mosaic_outlined, size: 17),
                selected: _bulkMigrationMode,
                label: Text(
                  _approach == 'MID_STREAM_CUTOVER'
                      ? 'Guided Portfolio Migration (Excel / CSV + Balance Sheet Auto-Reconcile)'
                      : 'Guided Portfolio Adoption (Excel / CSV + Reliefs + C12 Bridge)',
                ),
                onSelected: (_) => setState(() => _bulkMigrationMode = true),
              ),
              ChoiceChip(
                avatar: const Icon(Icons.calculate_outlined, size: 17),
                selected: !_bulkMigrationMode,
                label: const Text('Single Lease Quick Calculator'),
                onSelected: (_) => setState(() => _bulkMigrationMode = false),
              ),
            ],
          ),
          const SizedBox(height: 18),

          if (_bulkMigrationMode)
            _approach == 'MID_STREAM_CUTOVER'
                ? const BulkMigrationPanel()
                : BulkAdoptionPanel(approach: _approach)
          else ...[
            // Input form
            _inputForm(),
            const SizedBox(height: 24),

            // Results
            if (_result != null) ...[
              _journalEntries(),
              const SizedBox(height: 24),
              _openingSchedule(),
            ],
          ],
        ],
      ),
    );
  }

  Widget _approachExplainerBanner() {
    String headline;
    String body;
    switch (_approach) {
      case 'MID_STREAM_CUTOVER':
        headline = 'When to use "Migrate from Excel / Other Software" (Mid-Stream Cutover):';
        body =
            'Upload 10–500 leases in one Excel/CSV file from your legacy spreadsheet or software. Don\'t have per-lease audited Liability or ROU numbers? Leave them blank and enter your Audited Balance Sheet Total Lease Liability & Total ROU — Fintools computes every lease internally (honouring escalations, frequency, security deposits & ARO) and reconciles the total to match your Audited Balance Sheet to ₹0.00.';
        break;
      case 'MODIFIED_RETROSPECTIVE_C8B1':
        headline = 'When to use Modified Retrospective C8(b)(i):';
        body =
            'Use when adopting Ind AS 116 for the first time and you want lower future depreciation expense (because ROU is depreciated from original lease start date), accepting an opening adjustment to Retained Earnings.';
        break;
      case 'FULL_RETROSPECTIVE':
        headline = 'When to use Full Retrospective (Para C3):';
        body =
            'Use when adopting Ind AS 116 for the first time and restating prior-year comparative financial statements using the original historical IBR from lease commencement.';
        break;
      default:
        headline = 'When to use Simple First-Time Adoption C8(b)(ii) / Ind AS 101:';
        body =
            'Best for 90% of first-time Ind AS 116 / IPO companies. Measures Lease Liability at PV of remaining rent using today\'s IBR and sets ROU Asset equal to Liability (± existing prepaid/accrued rent), with zero impact on Retained Earnings.';
    }

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: const Color(0xFFF8FAFC),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: const Color(0xFFCBD5E1)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Icon(Icons.info_outline, color: Color(0xFF4F46E5), size: 18),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  headline,
                  style: const TextStyle(
                    fontWeight: FontWeight.w700,
                    fontSize: 12.5,
                    color: Color(0xFF0F172A),
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  body,
                  style: const TextStyle(
                    fontSize: 12.5,
                    color: Color(0xFF475569),
                    height: 1.45,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _inputForm() => Container(
    padding: const EdgeInsets.all(24),
    decoration: BoxDecoration(
      color: Colors.white,
      borderRadius: BorderRadius.circular(12),
      border: Border.all(color: const Color(0xFFE2E8F0)),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          'Lease Parameters',
          style: TextStyle(
            fontSize: 15,
            fontWeight: FontWeight.w600,
            color: Color(0xFF0F172A),
          ),
        ),
        const SizedBox(height: 16),
        ResponsiveGrid(
          desktopCols: 3,
          tabletCols: 2,
          mobileCols: 1,
          children: [
            _field('Lease Title (e.g. Mumbai Office)', _titleCtrl),
            _field(
              _approach == 'MID_STREAM_CUTOVER'
                  ? 'Migration / Cutover Date (DD-MM-YYYY)'
                  : 'Transition Date (DD-MM-YYYY)',
              _transDateCtrl,
            ),
            if (_approach == 'FULL_RETROSPECTIVE' ||
                _approach == 'MODIFIED_RETROSPECTIVE_C8B1')
              _field('Original Start Date (DD-MM-YYYY)', _origStartCtrl)
            else if (_approach == 'MODIFIED_RETROSPECTIVE_C8B2')
              _field('Prepaid / Accrued Rent (± ₹)', _prepaidCtrl, isNumber: true),
            _field('Monthly Rent (₹)', _rentCtrl, isNumber: true),
            _field(
              (_approach == 'FULL_RETROSPECTIVE' ||
                      _approach == 'MODIFIED_RETROSPECTIVE_C8B1')
                  ? 'Total Original Lease Term (Months)'
                  : 'Remaining Lease Term (Months)',
              _termCtrl,
              isNumber: true,
            ),
            _field(
              _approach == 'MID_STREAM_CUTOVER'
                  ? 'Existing Historical IBR (%)'
                  : _approach == 'FULL_RETROSPECTIVE'
                  ? 'Original IBR (%)'
                  : 'Transition Date IBR (%)',
              _ibrCtrl,
              isNumber: true,
            ),
            if (_approach == 'MID_STREAM_CUTOVER') ...[
              _field(
                'Audited Opening Lease Liability (₹)',
                _carryingLiabCtrl,
                isNumber: true,
              ),
              _field(
                'Audited Opening ROU Asset (₹)',
                _carryingRouCtrl,
                isNumber: true,
              ),
            ],
            if (_approach == 'MODIFIED_RETROSPECTIVE_C8B2') ...[
              _field('Initial Direct Costs', _directCostsCtrl, isNumber: true),
              _field('Lease Incentives', _incentivesCtrl, isNumber: true),
              _field('Restoration Costs', _restorationCtrl, isNumber: true),
            ],
          ],
        ),
        const SizedBox(height: 20),
        Row(
          children: [
            ElevatedButton.icon(
              onPressed: _isComputing ? null : _compute,
              icon: _isComputing
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: Colors.white,
                      ),
                    )
                  : const Icon(Icons.calculate, size: 18),
              label: Text(_isComputing ? 'Computing...' : 'Compute Transition'),
              style: ElevatedButton.styleFrom(
                padding: const EdgeInsets.symmetric(
                  horizontal: 24,
                  vertical: 16,
                ),
              ),
            ),
            if (_result != null) ...[
              const SizedBox(width: 12),
              OutlinedButton.icon(
                onPressed: _addToPortfolio,
                icon: const Icon(Icons.add_circle_outline, size: 18),
                label: const Text('Add to Lease Portfolio'),
                style: OutlinedButton.styleFrom(
                  foregroundColor: const Color(0xFF10B981),
                  side: const BorderSide(color: Color(0xFF10B981)),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 20,
                    vertical: 16,
                  ),
                ),
              ),
            ],
          ],
        ),
      ],
    ),
  );

  Widget _journalEntries() {
    final r = _result!;
    final entries = (r['journalEntries'] as List?) ?? [];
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
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 12,
            runSpacing: 10,
            children: [
              Text(
                'Opening Journal Entry — ${r['approach'] == 'FULL_RETROSPECTIVE' ? 'Full Retrospective' : r['approach'] == 'MID_STREAM_CUTOVER' ? 'Excel / Software Migration' : 'Modified Retrospective'}',
                style: const TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w600,
                  color: Color(0xFF0F172A),
                ),
              ),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  _chip(
                    'Liability',
                    '₹${_f((r['leaseLiability'] as num).toDouble())}',
                    const Color(0xFF4F46E5),
                  ),
                  _chip(
                    'ROU',
                    '₹${_f((r['rouAsset'] as num).toDouble())}',
                    const Color(0xFF8B5CF6),
                  ),
                  _chip(
                    'RE Adj.',
                    '₹${_f((r['retainedEarningsAdjustment'] as num).toDouble())}',
                    const Color(0xFFF59E0B),
                  ),
                ],
              ),
            ],
          ),
          const SizedBox(height: 16),
          ScrollableDataTable(
            child: DataTable(
              headingRowColor: WidgetStateProperty.all(const Color(0xFFF8FAFC)),
              headingTextStyle: const TextStyle(
                fontWeight: FontWeight.w600,
                color: Color(0xFF475569),
                fontSize: 13,
              ),
              columns: const [
                DataColumn(label: Text('Account')),
                DataColumn(label: Text('Debit (₹)')),
                DataColumn(label: Text('Credit (₹)')),
              ],
              rows: entries.map((e) {
                final entry = e as Map<String, dynamic>;
                final dr = (entry['debit'] as num).toDouble();
                final cr = (entry['credit'] as num).toDouble();
                return DataRow(
                  cells: [
                    DataCell(
                      Text(
                        '${entry['account']}',
                        style: const TextStyle(fontWeight: FontWeight.w600),
                      ),
                    ),
                    DataCell(
                      Text(
                        dr > 0 ? '₹${_f(dr)}' : '—',
                        style: TextStyle(
                          color: dr > 0
                              ? const Color(0xFF10B981)
                              : const Color(0xFF94A3B8),
                        ),
                      ),
                    ),
                    DataCell(
                      Text(
                        cr > 0 ? '₹${_f(cr)}' : '—',
                        style: TextStyle(
                          color: cr > 0
                              ? const Color(0xFFEF4444)
                              : const Color(0xFF94A3B8),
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
    );
  }

  Widget _openingSchedule() {
    final schedule = (((_result!['prospectiveSchedule'] as List?) ?? []).take(
      12,
    )).toList();
    if (schedule.isEmpty) return const SizedBox();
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
              'Prospective Schedule (First 12 Periods)',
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
                fontSize: 13,
              ),
              dataTextStyle: const TextStyle(
                color: Color(0xFF334155),
                fontSize: 13,
              ),
              dataRowMinHeight: 38,
              dataRowMaxHeight: 38,
              columns: const [
                DataColumn(label: Text('Period')),
                DataColumn(label: Text('Opening Bal')),
                DataColumn(label: Text('Payment')),
                DataColumn(label: Text('Interest')),
                DataColumn(label: Text('Closing Bal')),
                DataColumn(label: Text('Opening ROU')),
                DataColumn(label: Text('Depreciation')),
                DataColumn(label: Text('Closing ROU')),
              ],
              rows: schedule.map((r) {
                final row = r as Map<String, dynamic>;
                return DataRow(
                  cells: [
                    DataCell(
                      Text(
                        '${row['period']}',
                        style: const TextStyle(fontWeight: FontWeight.w600),
                      ),
                    ),
                    DataCell(
                      Text('₹${_f((row['openingBalance'] as num).toDouble())}'),
                    ),
                    DataCell(
                      Text(
                        '₹${_f((row['payment'] as num).toDouble())}',
                        style: const TextStyle(color: Color(0xFF3B82F6)),
                      ),
                    ),
                    DataCell(
                      Text(
                        '₹${_f((row['interest'] as num).toDouble())}',
                        style: const TextStyle(color: Color(0xFFF59E0B)),
                      ),
                    ),
                    DataCell(
                      Text(
                        '₹${_f((row['closingBalance'] as num).toDouble())}',
                        style: const TextStyle(fontWeight: FontWeight.w600),
                      ),
                    ),
                    DataCell(
                      Text(
                        '₹${_f((row['openingRou'] as num).toDouble())}',
                        style: const TextStyle(color: Color(0xFF8B5CF6)),
                      ),
                    ),
                    DataCell(
                      Text(
                        '₹${_f((row['depreciation'] as num).toDouble())}',
                        style: const TextStyle(color: Color(0xFF10B981)),
                      ),
                    ),
                    DataCell(
                      Text(
                        '₹${_f((row['closingRou'] as num).toDouble())}',
                        style: const TextStyle(
                          color: Color(0xFF8B5CF6),
                          fontWeight: FontWeight.w600,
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
    );
  }

  Widget _field(
    String label,
    TextEditingController ctrl, {
    bool isNumber = false,
  }) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(
        label,
        style: const TextStyle(
          fontWeight: FontWeight.w600,
          fontSize: 12,
          color: Color(0xFF475569),
        ),
      ),
      const SizedBox(height: 6),
      TextFormField(
        controller: ctrl,
        keyboardType: isNumber
            ? const TextInputType.numberWithOptions(decimal: true)
            : TextInputType.text,
        style: const TextStyle(color: Color(0xFF0F172A), fontSize: 14),
      ),
    ],
  );

  Widget _chip(String label, String value, Color color) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
    decoration: BoxDecoration(
      color: color.withAlpha(26),
      borderRadius: BorderRadius.circular(6),
    ),
    child: Text(
      '$label: $value',
      style: TextStyle(color: color, fontSize: 12, fontWeight: FontWeight.bold),
    ),
  );

  String _f(double v) {
    if (v >= 10000000) return '${(v / 10000000).toStringAsFixed(2)} Cr';
    if (v >= 100000) return '${(v / 100000).toStringAsFixed(2)} L';
    return v.toStringAsFixed(2);
  }

  @override
  void dispose() {
    _transDateCtrl.dispose();
    _origStartCtrl.dispose();
    _rentCtrl.dispose();
    _ibrCtrl.dispose();
    _termCtrl.dispose();
    _titleCtrl.dispose();
    _prepaidCtrl.dispose();
    _directCostsCtrl.dispose();
    _incentivesCtrl.dispose();
    _restorationCtrl.dispose();
    _carryingLiabCtrl.dispose();
    _carryingRouCtrl.dispose();
    super.dispose();
  }
}
