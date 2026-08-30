import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;
import '../../../lease_contracts/data/lease_contract_model.dart';
import '../../../lease_contracts/providers/lease_contracts_provider.dart';
import '../../../lease_contracts/data/lease_api_service.dart';

class ReportingPage extends ConsumerStatefulWidget {
  const ReportingPage({super.key});
  @override
  ConsumerState<ReportingPage> createState() => _ReportingPageState();
}

class _ReportingPageState extends ConsumerState<ReportingPage> {
  final _dateCtrl = TextEditingController(
    text: DateTime.now().toIso8601String().split('T')[0],
  );
  final _taxRateCtrl = TextEditingController(text: '25.0');
  final Map<String, bool> _selectedLeases = {};
  Map<String, dynamic>? _reportData;
  bool _isLoading = false;
  bool _isExporting = false;
  bool _showYearWise = false;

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

      final uri = Uri.parse('http://127.0.0.1:3000/api/leases/reporting');
      final response = await http.post(
        uri,
        headers: {'Content-Type': 'application/json'},
        body: jsonEncode({
          'reportingDate': _dateCtrl.text.trim(),
          'taxRate': double.tryParse(_taxRateCtrl.text.trim()) ?? 25.0,
          'leases': selected.map((c) => c.toApiMap()).toList(),
        }),
      );
      if (response.statusCode == 200) {
        final body = jsonDecode(response.body) as Map<String, dynamic>;
        setState(() => _reportData = body['data'] as Map<String, dynamic>?);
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
      await LeaseApiService.exportPortfolio(
        _dateCtrl.text.trim(),
        selected.map((c) => c.toApiMap()).toList(),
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
      padding: const EdgeInsets.all(32),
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
            const SizedBox(height: 24),
            if (_reportData != null) _reportSummary(),
            if (_reportData != null) const SizedBox(height: 24),
            if (_reportData != null) _disclosures(),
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
    padding: const EdgeInsets.all(20),
    decoration: BoxDecoration(
      color: Colors.white,
      borderRadius: BorderRadius.circular(12),
      border: Border.all(color: const Color(0xFFE2E8F0)),
    ),
    child: Row(
      children: [
        SizedBox(
          width: 200,
          child: TextFormField(
            controller: _dateCtrl,
            decoration: const InputDecoration(
              labelText: 'Reporting Date',
              border: OutlineInputBorder(),
              prefixIcon: Icon(Icons.calendar_today, size: 18),
              contentPadding: EdgeInsets.symmetric(
                horizontal: 12,
                vertical: 12,
              ),
            ),
          ),
        ),
        const SizedBox(width: 16),
        SizedBox(
          width: 140,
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
        const SizedBox(width: 16),
        Text(
          '$selectedCount of ${contracts.length} leases selected',
          style: const TextStyle(color: Color(0xFF64748B), fontSize: 14),
        ),
        const Spacer(),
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
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
          ),
        ),
        const SizedBox(width: 12),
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
            _isExporting ? 'Exporting...' : 'Download Excel with Workings',
          ),
          style: ElevatedButton.styleFrom(
            backgroundColor: const Color(0xFF10B981),
            foregroundColor: Colors.white,
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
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
                  }),
                  child: const Text('Select All'),
                ),
                TextButton(
                  onPressed: () => setState(() {
                    for (final c in contracts) {
                      _selectedLeases[c.id] = false;
                    }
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
              onSelected: (v) => setState(() => _selectedLeases[c.id] = v),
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
                'Report Summary — ${s['reportingDate']}',
                style: const TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w600,
                  color: Color(0xFF0F172A),
                ),
              ),
              Row(
                children: [
                  _pill(
                    'Active',
                    '${s['activeLeases']}',
                    const Color(0xFF10B981),
                  ),
                  const SizedBox(width: 8),
                  _pill(
                    'Expired',
                    '${s['expiredLeases']}',
                    const Color(0xFFF59E0B),
                  ),
                ],
              ),
            ],
          ),
          const SizedBox(height: 20),
          Row(
            children: [
              _sc(
                'Total Liability',
                '₹${_f((s['totalClosingLiability'] as num).toDouble())}',
                const Color(0xFF4F46E5),
              ),
              const SizedBox(width: 16),
              _sc(
                'Total ROU',
                '₹${_f((s['totalClosingROU'] as num).toDouble())}',
                const Color(0xFF8B5CF6),
              ),
              const SizedBox(width: 16),
              _sc(
                'Period Interest',
                '₹${_f((s['totalInterestForPeriod'] as num).toDouble())}',
                const Color(0xFFF59E0B),
              ),
              const SizedBox(width: 16),
              _sc(
                'Period Depreciation',
                '₹${_f((s['totalDepreciationForPeriod'] as num).toDouble())}',
                const Color(0xFF10B981),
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
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Column(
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
                    ],
                  ),
                ),
                const SizedBox(width: 32),
                Expanded(
                  child: Column(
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
                        s['deferredTaxAsset'] ?? 0,
                      ),
                      _discRow(
                        'Deferred Tax Liability (DTL)',
                        s['deferredTaxLiability'] ?? 0,
                      ),
                      const Divider(),
                      _discRow(
                        'Net Temporary Timing Difference',
                        s['totalTemporaryTimingDifference'] ?? 0,
                        isBold: true,
                      ),
                    ],
                  ),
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
          SizedBox(
            width: double.infinity,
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
                      Text(
                        exp ? 'Expired' : 'Active',
                        style: TextStyle(
                          color: exp
                              ? const Color(0xFFF59E0B)
                              : const Color(0xFF10B981),
                          fontSize: 12,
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

  Widget _sc(String label, String value, Color c) => Expanded(
    child: Container(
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
    if (v >= 10000000) return '${(v / 10000000).toStringAsFixed(2)} Cr';
    if (v >= 100000) return '${(v / 100000).toStringAsFixed(2)} L';
    return v.toStringAsFixed(2);
  }

  @override
  void dispose() {
    _dateCtrl.dispose();
    _taxRateCtrl.dispose();
    super.dispose();
  }
}
