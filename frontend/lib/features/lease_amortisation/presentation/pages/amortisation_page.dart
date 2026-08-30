import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../lease_contracts/data/lease_contract_model.dart';
import '../../../lease_contracts/providers/lease_contracts_provider.dart';

class AmortisationPage extends ConsumerStatefulWidget {
  const AmortisationPage({super.key});

  @override
  ConsumerState<AmortisationPage> createState() => _AmortisationPageState();
}

class _AmortisationPageState extends ConsumerState<AmortisationPage> {
  final Map<String, bool> _selectedLeases = {};
  String _filterScope = 'ALL';
  bool _showROU = true;

  @override
  Widget build(BuildContext context) {
    final contracts = ref.watch(leaseContractsProvider);

    // Auto-select new contracts if not explicitly deselected
    for (final c in contracts) {
      if (!_selectedLeases.containsKey(c.id)) {
        _selectedLeases[c.id] = false;
      }
    }

    final filteredContracts = contracts.where((c) {
      if (_filterScope != 'ALL' && c.scope != _filterScope) return false;
      return true;
    }).toList();

    final selectedContracts = filteredContracts
        .where((c) => _selectedLeases[c.id] == true)
        .toList();

    return SingleChildScrollView(
      padding: const EdgeInsets.all(32),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // ─── Header ─────────────────────────
          const Text(
            'Lease Amortisation',
            style: TextStyle(
              fontSize: 28,
              fontWeight: FontWeight.bold,
              color: Color(0xFF0F172A),
            ),
          ),
          const SizedBox(height: 4),
          const Text(
            'View liability amortisation and ROU asset depreciation schedules.',
            style: TextStyle(color: Color(0xFF64748B), fontSize: 15),
          ),

          const SizedBox(height: 24),

          // ─── Controls ───────────────────────
          Row(
            children: [
              // Scope Filter
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 4,
                ),
                decoration: BoxDecoration(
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
              const SizedBox(width: 16),
              // Option to select all filtered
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
              const Spacer(),
              // Toggle ROU view
              FilterChip(
                selected: _showROU,
                label: const Text('Show ROU Depreciation'),
                onSelected: (v) => setState(() => _showROU = v),
                selectedColor: const Color(0xFFEEF2FF),
                checkmarkColor: const Color(0xFF4F46E5),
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

    for (var c in selectedContracts) {
      totalInitialLiability += c.initialLiability;
      totalInitialROU += c.initialROU;
      totalInterest += c.schedule.fold<double>(
        0,
        (s, r) => s + ((r['interest'] as num?) ?? 0).toDouble(),
      );
    }

    return Row(
      children: [
        _kpi(
          'Total Opening Liability',
          '₹${_fmt(totalInitialLiability)}',
          Icons.account_balance,
          const Color(0xFF4F46E5),
        ),
        const SizedBox(width: 16),
        _kpi(
          'Total Interest Exp',
          '₹${_fmt(totalInterest)}',
          Icons.show_chart,
          const Color(0xFFF59E0B),
        ),
        const SizedBox(width: 16),
        _kpi(
          'Total Initial ROU',
          '₹${_fmt(totalInitialROU)}',
          Icons.real_estate_agent,
          const Color(0xFF8B5CF6),
        ),
        const SizedBox(width: 16),
        _kpi(
          'Total Depreciation',
          '₹${_fmt(totalInitialROU)}',
          Icons.trending_down,
          const Color(0xFF10B981),
        ),
      ],
    );
  }

  Widget _kpi(String title, String value, IconData icon, Color color) {
    return Expanded(
      child: Container(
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
                Text(
                  title,
                  style: const TextStyle(
                    color: Color(0xFF64748B),
                    fontSize: 13,
                    fontWeight: FontWeight.w500,
                  ),
                ),
                Icon(icon, color: color.withAlpha(128), size: 20),
              ],
            ),
            const SizedBox(height: 12),
            Text(
              value,
              style: const TextStyle(
                fontSize: 24,
                fontWeight: FontWeight.bold,
                color: Color(0xFF0F172A),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildScheduleTable(LeaseContractModel c) {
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
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  'Amortisation: ${c.title}',
                  style: const TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w600,
                    color: Color(0xFF0F172A),
                  ),
                ),
                Text(
                  '${c.schedule.length} payments  •  ${c.paymentFrequency}  •  IBR ${c.discountRate}%',
                  style: const TextStyle(
                    color: Color(0xFF94A3B8),
                    fontSize: 13,
                  ),
                ),
              ],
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
              dataRowMinHeight: 40,
              dataRowMaxHeight: 40,
              columns: [
                const DataColumn(label: Text('Date / Period')),
                const DataColumn(label: Text('Opening')),
                const DataColumn(label: Text('Payment')),
                const DataColumn(label: Text('Interest')),
                const DataColumn(label: Text('Principal')),
                const DataColumn(label: Text('Closing Liab')),
                if (_showROU) ...[
                  const DataColumn(label: Text('Opening ROU')),
                  const DataColumn(label: Text('Depreciation')),
                  const DataColumn(label: Text('Closing ROU')),
                ],
              ],
              rows: c.schedule.asMap().entries.map((entry) {
                final idx = entry.key;
                final row = entry.value;
                final opening = ((row['openingBalance'] as num?) ?? 0)
                    .toDouble();
                final payment = ((row['payment'] as num?) ?? 0).toDouble();
                final interest = ((row['interest'] as num?) ?? 0).toDouble();
                final closing = ((row['closingBalance'] as num?) ?? 0)
                    .toDouble();
                final principal = payment - interest;

                final openingRou = ((row['openingRou'] as num?) ?? 0)
                    .toDouble();
                final closingRou = ((row['closingRou'] as num?) ?? 0)
                    .toDouble();
                final depreciation = ((row['depreciation'] as num?) ?? 0)
                    .toDouble();

                final dateLabel = row['date'] != null
                    ? '${row['date']} (P${row['period'] ?? idx + 1})'
                    : 'Period ${row['period'] ?? idx + 1}';

                return DataRow(
                  cells: [
                    DataCell(
                      Text(
                        dateLabel,
                        style: const TextStyle(fontWeight: FontWeight.w600),
                      ),
                    ),
                    DataCell(Text('₹${_fmt(opening)}')),
                    DataCell(
                      Text(
                        '₹${_fmt(payment)}',
                        style: const TextStyle(color: Color(0xFF3B82F6)),
                      ),
                    ),
                    DataCell(
                      Text(
                        '₹${_fmt(interest)}',
                        style: const TextStyle(color: Color(0xFFF59E0B)),
                      ),
                    ),
                    DataCell(Text('₹${_fmt(principal)}')),
                    DataCell(
                      Text(
                        '₹${_fmt(closing)}',
                        style: const TextStyle(fontWeight: FontWeight.w600),
                      ),
                    ),
                    if (_showROU) ...[
                      DataCell(
                        Text(
                          '₹${_fmt(openingRou.clamp(0, double.infinity))}',
                          style: const TextStyle(color: Color(0xFF8B5CF6)),
                        ),
                      ),
                      DataCell(
                        Text(
                          '₹${_fmt(depreciation)}',
                          style: const TextStyle(color: Color(0xFF10B981)),
                        ),
                      ),
                      DataCell(
                        Text(
                          '₹${_fmt(closingRou.clamp(0, double.infinity))}',
                          style: const TextStyle(
                            color: Color(0xFF8B5CF6),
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

  Widget _buildAggregatedScheduleTable(List<LeaseContractModel> contracts) {
    // Aggregate data by period index
    final Map<int, Map<String, double>> agg = {};
    int maxPeriods = 0;

    for (final c in contracts) {
      if (c.schedule.length > maxPeriods) maxPeriods = c.schedule.length;
      for (int i = 0; i < c.schedule.length; i++) {
        final row = c.schedule[i];
        final period = i + 1;
        if (!agg.containsKey(period)) {
          agg[period] = {
            'openingBalance': 0.0,
            'payment': 0.0,
            'interest': 0.0,
            'closingBalance': 0.0,
            'openingRou': 0.0,
            'depreciation': 0.0,
            'closingRou': 0.0,
          };
        }
        final periodData = agg[period]!;
        periodData['openingBalance'] =
            periodData['openingBalance']! +
            ((row['openingBalance'] as num?) ?? 0).toDouble();
        periodData['payment'] =
            periodData['payment']! + ((row['payment'] as num?) ?? 0).toDouble();
        periodData['interest'] =
            periodData['interest']! +
            ((row['interest'] as num?) ?? 0).toDouble();
        periodData['closingBalance'] =
            periodData['closingBalance']! +
            ((row['closingBalance'] as num?) ?? 0).toDouble();
        periodData['openingRou'] =
            periodData['openingRou']! +
            ((row['openingRou'] as num?) ?? 0).toDouble();
        periodData['depreciation'] =
            periodData['depreciation']! +
            ((row['depreciation'] as num?) ?? 0).toDouble();
        periodData['closingRou'] =
            periodData['closingRou']! +
            ((row['closingRou'] as num?) ?? 0).toDouble();
      }
    }

    final aggregatedRows = List.generate(maxPeriods, (i) {
      final period = i + 1;
      return agg[period] ??
          {
            'openingBalance': 0.0,
            'payment': 0.0,
            'interest': 0.0,
            'closingBalance': 0.0,
            'openingRou': 0.0,
            'depreciation': 0.0,
            'closingRou': 0.0,
          };
    });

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
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                const Text(
                  'Aggregated Portfolio Schedule',
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w600,
                    color: Color(0xFF0F172A),
                  ),
                ),
                Text(
                  '${contracts.length} Leases Selected',
                  style: const TextStyle(
                    color: Color(0xFF94A3B8),
                    fontSize: 13,
                  ),
                ),
              ],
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
              dataRowMinHeight: 40,
              dataRowMaxHeight: 40,
              columns: [
                const DataColumn(label: Text('Period')),
                const DataColumn(label: Text('Total Opening')),
                const DataColumn(label: Text('Total Payment')),
                const DataColumn(label: Text('Total Interest')),
                const DataColumn(label: Text('Total Principal')),
                const DataColumn(label: Text('Total Closing')),
                if (_showROU) ...[
                  const DataColumn(label: Text('Total ROU Opening')),
                  const DataColumn(label: Text('Total Depreciation')),
                  const DataColumn(label: Text('Total ROU Closing')),
                ],
              ],
              rows: aggregatedRows.asMap().entries.map((entry) {
                final idx = entry.key;
                final row = entry.value;

                final payment = row['payment']!;
                final interest = row['interest']!;
                final principal = payment - interest;

                return DataRow(
                  cells: [
                    DataCell(
                      Text(
                        'Period ${idx + 1}',
                        style: const TextStyle(fontWeight: FontWeight.w600),
                      ),
                    ),
                    DataCell(Text('₹${_fmt(row['openingBalance']!)}')),
                    DataCell(
                      Text(
                        '₹${_fmt(payment)}',
                        style: const TextStyle(color: Color(0xFF3B82F6)),
                      ),
                    ),
                    DataCell(
                      Text(
                        '₹${_fmt(interest)}',
                        style: const TextStyle(color: Color(0xFFF59E0B)),
                      ),
                    ),
                    DataCell(Text('₹${_fmt(principal)}')),
                    DataCell(
                      Text(
                        '₹${_fmt(row['closingBalance']!)}',
                        style: const TextStyle(fontWeight: FontWeight.w600),
                      ),
                    ),
                    if (_showROU) ...[
                      DataCell(
                        Text(
                          '₹${_fmt(row['openingRou']!.clamp(0, double.infinity))}',
                          style: const TextStyle(color: Color(0xFF8B5CF6)),
                        ),
                      ),
                      DataCell(
                        Text(
                          '₹${_fmt(row['depreciation']!)}',
                          style: const TextStyle(color: Color(0xFF10B981)),
                        ),
                      ),
                      DataCell(
                        Text(
                          '₹${_fmt(row['closingRou']!.clamp(0, double.infinity))}',
                          style: const TextStyle(
                            color: Color(0xFF8B5CF6),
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
    if (v >= 10000000) return '${(v / 10000000).toStringAsFixed(2)} Cr';
    if (v >= 100000) return '${(v / 100000).toStringAsFixed(2)} L';
    return v.toStringAsFixed(2);
  }
}
