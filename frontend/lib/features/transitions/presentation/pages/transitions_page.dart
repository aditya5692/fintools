import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;
import '../../../lease_contracts/data/lease_contract_model.dart';
import '../../../lease_contracts/providers/lease_contracts_provider.dart';

class TransitionsPage extends ConsumerStatefulWidget {
  const TransitionsPage({super.key});
  @override
  ConsumerState<TransitionsPage> createState() => _TransitionsPageState();
}

class _TransitionsPageState extends ConsumerState<TransitionsPage> {
  String _approach = 'MODIFIED_RETROSPECTIVE';
  final _transDateCtrl = TextEditingController(text: '2026-04-01');
  final _origStartCtrl = TextEditingController(text: '2023-04-01');
  final _rentCtrl = TextEditingController(text: '50000');
  final _ibrCtrl = TextEditingController(text: '5.0');
  final _termCtrl = TextEditingController(text: '36');
  final _titleCtrl = TextEditingController(text: '');
  final _prepaidCtrl = TextEditingController(text: '0');
  final _directCostsCtrl = TextEditingController(text: '0');
  final _incentivesCtrl = TextEditingController(text: '0');
  final _restorationCtrl = TextEditingController(text: '0');

  Map<String, dynamic>? _result;
  bool _isComputing = false;

  Future<void> _compute() async {
    setState(() => _isComputing = true);
    try {
      final rent = double.tryParse(_rentCtrl.text) ?? 50000;
      final term = int.tryParse(_termCtrl.text) ?? 36;
      final ibr = double.tryParse(_ibrCtrl.text) ?? 5.0;
      final payments = List<double>.filled(term, rent);

      final Map<String, dynamic> payload;
      if (_approach == 'FULL_RETROSPECTIVE') {
        payload = {
          'approach': 'FULL_RETROSPECTIVE',
          'originalStartDate': _origStartCtrl.text.trim(),
          'transitionDate': _transDateCtrl.text.trim(),
          'fullCashFlows': payments,
          'originalIBR': ibr,
        };
      } else {
        payload = {
          'approach': 'MODIFIED_RETROSPECTIVE',
          'transitionDate': _transDateCtrl.text.trim(),
          'remainingPayments': payments,
          'ibr': ibr,
          'remainingTerm': term,
          'prepaidAccrued': double.tryParse(_prepaidCtrl.text) ?? 0,
          'initialDirectCosts': double.tryParse(_directCostsCtrl.text) ?? 0,
          'leaseIncentives': double.tryParse(_incentivesCtrl.text) ?? 0,
          'restorationCosts': double.tryParse(_restorationCtrl.text) ?? 0,
        };
      }

      final uri = Uri.parse('http://127.0.0.1:3000/api/leases/transition');
      final response = await http.post(
        uri,
        headers: {'Content-Type': 'application/json'},
        body: jsonEncode(payload),
      );

      if (response.statusCode == 200) {
        final body = jsonDecode(response.body) as Map<String, dynamic>;
        setState(() => _result = body['data'] as Map<String, dynamic>?);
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
    if (_result == null || _titleCtrl.text.trim().isEmpty) return;
    final r = _result!;
    final term = int.tryParse(_termCtrl.text) ?? 36;
    final rent = double.tryParse(_rentCtrl.text) ?? 50000;
    final ibr = double.tryParse(_ibrCtrl.text) ?? 5.0;
    final schedule = ((r['prospectiveSchedule'] as List?) ?? [])
        .map((e) => Map<String, dynamic>.from(e as Map))
        .toList();

    final contract = LeaseContractModel(
      title: _titleCtrl.text.trim(),
      termMonths: term,
      monthlyPayment: rent,
      discountRate: ibr,
      initialLiability: (r['leaseLiability'] as num).toDouble(),
      initialROU: (r['rouAsset'] as num).toDouble(),
      commencementDate: DateTime.tryParse(_transDateCtrl.text),
      status: 'ACTIVE',
      schedule: schedule,
    );

    ref.read(leaseContractsProvider.notifier).addContract(contract);

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('${contract.title} added to portfolio'),
        backgroundColor: const Color(0xFF10B981),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      padding: const EdgeInsets.all(32),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Ind AS 116 / IFRS 16 Transitions',
            style: TextStyle(
              fontSize: 28,
              fontWeight: FontWeight.bold,
              color: Color(0xFF0F172A),
            ),
          ),
          const SizedBox(height: 4),
          const Text(
            'Compute first-time adoption entries under Modified or Full Retrospective approach.',
            style: TextStyle(color: Color(0xFF64748B), fontSize: 15),
          ),
          const SizedBox(height: 24),

          // Approach selector
          _approachSelector(),
          const SizedBox(height: 24),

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
      ),
    );
  }

  Widget _approachSelector() => Container(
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
          'Transition Approach',
          style: TextStyle(
            fontSize: 15,
            fontWeight: FontWeight.w600,
            color: Color(0xFF0F172A),
          ),
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            _approachCard(
              'MODIFIED_RETROSPECTIVE',
              'Modified Retrospective',
              'Ind AS 116.C8 — Measure liability at PV of remaining payments at transition IBR. ROU = Liability ± adjustments.',
              Icons.auto_fix_high,
            ),
            const SizedBox(width: 16),
            _approachCard(
              'FULL_RETROSPECTIVE',
              'Full Retrospective',
              'Ind AS 116.C3 — Recompute as if standard applied from lease inception. Adjust retained earnings.',
              Icons.history,
            ),
          ],
        ),
      ],
    ),
  );

  Widget _approachCard(String value, String title, String desc, IconData icon) {
    final selected = _approach == value;
    return Expanded(
      child: InkWell(
        onTap: () => setState(() => _approach = value),
        borderRadius: BorderRadius.circular(12),
        child: Container(
          padding: const EdgeInsets.all(20),
          decoration: BoxDecoration(
            color: selected ? const Color(0xFFEEF2FF) : Colors.white,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: selected
                  ? const Color(0xFF4F46E5)
                  : const Color(0xFFE2E8F0),
              width: selected ? 2 : 1,
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(
                    icon,
                    color: selected
                        ? const Color(0xFF4F46E5)
                        : const Color(0xFF94A3B8),
                    size: 24,
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      title,
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
                        color: selected
                            ? const Color(0xFF4F46E5)
                            : const Color(0xFF0F172A),
                      ),
                    ),
                  ),
                  if (selected)
                    const Icon(
                      Icons.check_circle,
                      color: Color(0xFF4F46E5),
                      size: 20,
                    ),
                ],
              ),
              const SizedBox(height: 8),
              Text(
                desc,
                style: const TextStyle(fontSize: 12, color: Color(0xFF94A3B8)),
              ),
            ],
          ),
        ),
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
        Row(
          children: [
            Expanded(child: _field('Lease Title', _titleCtrl)),
            const SizedBox(width: 16),
            Expanded(child: _field('Transition Date', _transDateCtrl)),
            const SizedBox(width: 16),
            if (_approach == 'FULL_RETROSPECTIVE')
              Expanded(child: _field('Original Start Date', _origStartCtrl))
            else
              Expanded(
                child: _field(
                  'Prepaid/Accrued (±)',
                  _prepaidCtrl,
                  isNumber: true,
                ),
              ),
          ],
        ),
        const SizedBox(height: 16),
        Row(
          children: [
            Expanded(
              child: _field('Monthly Rent (₹)', _rentCtrl, isNumber: true),
            ),
            const SizedBox(width: 16),
            Expanded(
              child: _field(
                'Remaining Term (Months)',
                _termCtrl,
                isNumber: true,
              ),
            ),
            const SizedBox(width: 16),
            Expanded(child: _field('IBR (%)', _ibrCtrl, isNumber: true)),
          ],
        ),
        if (_approach == 'MODIFIED_RETROSPECTIVE') ...[
          const SizedBox(height: 16),
          Row(
            children: [
              Expanded(
                child: _field(
                  'Initial Direct Costs',
                  _directCostsCtrl,
                  isNumber: true,
                ),
              ),
              const SizedBox(width: 16),
              Expanded(
                child: _field(
                  'Lease Incentives',
                  _incentivesCtrl,
                  isNumber: true,
                ),
              ),
              const SizedBox(width: 16),
              Expanded(
                child: _field(
                  'Restoration Costs',
                  _restorationCtrl,
                  isNumber: true,
                ),
              ),
            ],
          ),
        ],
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
                onPressed: _titleCtrl.text.trim().isEmpty
                    ? null
                    : _addToPortfolio,
                icon: const Icon(Icons.add_circle_outline, size: 18),
                label: const Text('Add to Portfolio'),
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
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                'Transition Journal Entry — ${r['approach'] == 'FULL_RETROSPECTIVE' ? 'Full Retrospective' : 'Modified Retrospective'}',
                style: const TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w600,
                  color: Color(0xFF0F172A),
                ),
              ),
              Row(
                children: [
                  _chip(
                    'Liability',
                    '₹${_f((r['leaseLiability'] as num).toDouble())}',
                    const Color(0xFF4F46E5),
                  ),
                  const SizedBox(width: 8),
                  _chip(
                    'ROU',
                    '₹${_f((r['rouAsset'] as num).toDouble())}',
                    const Color(0xFF8B5CF6),
                  ),
                  const SizedBox(width: 8),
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
          SizedBox(
            width: double.infinity,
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
          SizedBox(
            width: double.infinity,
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
    super.dispose();
  }
}
