import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:fl_chart/fl_chart.dart';
import '../../../../core/providers/user_provider.dart';
import '../../../../core/utils/formatters.dart';
import '../../../../core/widgets/responsive_widgets.dart';
import '../../../lease_contracts/providers/lease_contracts_provider.dart';
import '../../../onboarding/getting_started_card.dart';
import 'package:intl/intl.dart';

class DashboardPage extends ConsumerStatefulWidget {
  const DashboardPage({super.key});

  @override
  ConsumerState<DashboardPage> createState() => _DashboardPageState();
}

class _DashboardPageState extends ConsumerState<DashboardPage> {
  late int _selectedFYYear;
  bool _showChart = true;

  @override
  void initState() {
    super.initState();
    final now = DateTime.now();
    final fySetting = ref.read(userProfileProvider).financialYearStart;
    final fyStartMonth = fySetting == 'April 1'
        ? 4
        : (fySetting == 'July 1' ? 7 : 1);
    _selectedFYYear = now.month >= fyStartMonth ? now.year : now.year - 1;
  }

  DateTime _getFYStart(int year, String fySetting) {
    if (fySetting == 'April 1') return DateTime(year, 4, 1);
    if (fySetting == 'July 1') return DateTime(year, 7, 1);
    return DateTime(year, 1, 1);
  }

  DateTime _getFYEnd(DateTime start, String fySetting) {
    if (fySetting == 'January 1') {
      return DateTime(start.year, 12, 31);
    }
    // Day 0 of `start.month` in `start.year + 1` yields the exact last calendar day
    // of the preceding month (e.g., March 31 for April 1 FY, June 30 for July 1 FY).
    return DateTime(start.year + 1, start.month, 0);
  }

  String _formatFY(int year, String fySetting) {
    if (fySetting == 'January 1') return 'FY $year';
    return 'FY $year-${(year + 1).toString().substring(2)}';
  }

  /// Determines how many buckets the period setting creates
  int _periodBucketCount(String period) {
    switch (period) {
      case 'Monthly':
        return 12;
      case 'Quarterly':
        return 4;
      case 'Six Monthly':
        return 2;
      case 'Yearly':
        return 1;
      default:
        return 12;
    }
  }

  /// Maps a month offset (0-11) to a bucket index based on the period setting
  int _monthToBucket(int monthOffset, String period) {
    switch (period) {
      case 'Quarterly':
        return monthOffset ~/ 3;
      case 'Six Monthly':
        return monthOffset ~/ 6;
      case 'Yearly':
        return 0;
      default:
        return monthOffset;
    }
  }

  /// Returns a label for each bucket (e.g. "Q1", "H1", "Apr", "FY Total")
  String _bucketLabel(int index, DateTime fyStart, String period) {
    switch (period) {
      case 'Quarterly':
        return 'Q${index + 1}';
      case 'Six Monthly':
        return 'H${index + 1}';
      case 'Yearly':
        return 'Total';
      default:
        final m = DateTime(fyStart.year, fyStart.month + index, 1);
        return DateFormat('MMM').format(m);
    }
  }

  @override
  Widget build(BuildContext context) {
    final portfolio = ref.watch(leaseContractsProvider);
    final user = ref.watch(userProfileProvider);

    final activeContracts = portfolio
        .where((l) => l.status != 'DRAFT')
        .toList();
    final recentLeases = activeContracts.reversed.take(5).toList();

    final fyStart = _getFYStart(_selectedFYYear, user.financialYearStart);
    final fyEnd = _getFYEnd(fyStart, user.financialYearStart);

    double totalLeasePayments = 0;
    double totalInterestCost = 0;
    double totalDepreciation = 0;

    // Monthly aggregates (always 12 months internally)
    final List<double> monthlyPayments = List.filled(12, 0.0);
    final List<double> monthlyInterest = List.filled(12, 0.0);
    final List<double> monthlyDepreciation = List.filled(12, 0.0);

    for (var contract in activeContracts) {
      for (var row in contract.schedule) {
        if (row['date'] == null) continue;
        final date = DateTime.tryParse(row['date']);
        if (date == null) continue;

        if ((date.isAfter(fyStart) || date.isAtSameMomentAs(fyStart)) &&
            (date.isBefore(fyEnd) || date.isAtSameMomentAs(fyEnd))) {
          // FIX: Backend returns 'payment', not 'paymentAmount'
          final payment = (row['payment'] as num?)?.toDouble() ?? 0.0;
          final interest = (row['interest'] as num?)?.toDouble() ?? 0.0;
          final dep = (row['depreciation'] as num?)?.toDouble() ?? 0.0;

          totalLeasePayments += payment;
          totalInterestCost += interest;
          totalDepreciation += dep;

          int monthOffset =
              (date.year - fyStart.year) * 12 + date.month - fyStart.month;
          if (monthOffset >= 0 && monthOffset < 12) {
            monthlyPayments[monthOffset] += payment;
            monthlyInterest[monthOffset] += interest;
            monthlyDepreciation[monthOffset] += dep;
          }
        }
      }
    }

    final double totalLeaseExpense = totalInterestCost + totalDepreciation;

    // Aggregate into period buckets
    final bucketCount = _periodBucketCount(user.leaseOutputPeriod);
    final List<double> bucketPayments = List.filled(bucketCount, 0.0);
    final List<double> bucketExpenses = List.filled(bucketCount, 0.0);
    final List<double> bucketInterest = List.filled(bucketCount, 0.0);
    final List<double> bucketDepreciation = List.filled(bucketCount, 0.0);

    for (int i = 0; i < 12; i++) {
      final bi = _monthToBucket(i, user.leaseOutputPeriod);
      bucketPayments[bi] += monthlyPayments[i];
      bucketExpenses[bi] += monthlyInterest[i] + monthlyDepreciation[i];
      bucketInterest[bi] += monthlyInterest[i];
      bucketDepreciation[bi] += monthlyDepreciation[i];
    }

    final curSymbol = user.currency == 'INR'
        ? '₹'
        : (user.currency == 'USD'
              ? '\$'
              : (user.currency == 'EUR' ? '€' : '${user.currency} '));

    String formatAmt(num amt) {
      final sign = amt < 0 ? '-' : '';
      final a = amt.abs().toDouble();
      if (user.currency == 'INR') {
        if (a >= 10000000) {
          return '$sign$curSymbol${(a / 10000000).toStringAsFixed(2)} Cr';
        }
        if (a >= 100000) {
          return '$sign$curSymbol${(a / 100000).toStringAsFixed(2)} L';
        }
        return '$sign$curSymbol${formatInr(a, decimals: 0)}';
      }
      return '$sign$curSymbol${NumberFormat.decimalPattern().format(a.round())}';
    }

    // Dynamically expand Financial Year options to cover the entire lease portfolio
    final nowYear = DateTime.now().year;
    int minYr = nowYear - 2;
    int maxYr = nowYear + 1;
    final fyStartMo = user.financialYearStart == 'April 1'
        ? 4
        : (user.financialYearStart == 'July 1' ? 7 : 1);
    for (final c in activeContracts) {
      for (final r in c.schedule) {
        final d = r['date'] != null ? DateTime.tryParse(r['date'].toString()) : null;
        if (d != null) {
          final fyY = d.month >= fyStartMo ? d.year : d.year - 1;
          if (fyY < minYr) minYr = fyY;
          if (fyY > maxYr) maxYr = fyY;
        }
      }
    }
    final List<int> yearOptions = [
      for (int y = minYr; y <= maxYr; y++) y,
    ];
    if (!yearOptions.contains(_selectedFYYear)) {
      _selectedFYYear = yearOptions.last;
    }

    return SingleChildScrollView(
      padding: responsivePagePadding(context),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Header
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 16,
            runSpacing: 16,
            children: [
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Financial Dashboard',
                    style: TextStyle(
                      fontSize: 26,
                      fontWeight: FontWeight.bold,
                      color: Color(0xFF0F172A),
                    ),
                  ),
                  const SizedBox(height: 4),
                  Wrap(
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      const Text(
                        'Metrics aggregated for ',
                        style: TextStyle(
                          color: Color(0xFF64748B),
                          fontSize: 15,
                        ),
                      ),
                      const SizedBox(width: 4),
                      DropdownButtonHideUnderline(
                        child: DropdownButton<int>(
                          value: _selectedFYYear,
                          isDense: true,
                          style: const TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w600,
                            color: Color(0xFF4F46E5),
                          ),
                          icon: const Icon(
                            Icons.keyboard_arrow_down,
                            size: 18,
                            color: Color(0xFF4F46E5),
                          ),
                          items: yearOptions.map((y) {
                            return DropdownMenuItem(
                              value: y,
                              child: Text(
                                _formatFY(y, user.financialYearStart),
                              ),
                            );
                          }).toList(),
                          onChanged: (val) {
                            if (val != null) {
                              setState(() => _selectedFYYear = val);
                            }
                          },
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(
                        Icons.schedule,
                        size: 14,
                        color: Color(0xFF94A3B8),
                      ),
                      const SizedBox(width: 4),
                      Text(
                        'Period: ${user.leaseOutputPeriod}',
                        style: const TextStyle(
                          color: Color(0xFF94A3B8),
                          fontSize: 13,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
              Wrap(
                spacing: 12,
                runSpacing: 8,
                children: [
                  OutlinedButton.icon(
                    onPressed: () => context.go('/settings'),
                    icon: const Icon(Icons.tune, size: 16),
                    label: const Text('Period Settings'),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: const Color(0xFF475569),
                      side: const BorderSide(color: Color(0xFFE2E8F0)),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 12,
                      ),
                    ),
                  ),
                  ElevatedButton.icon(
                    onPressed: () => context.go('/contracts'),
                    icon: const Icon(Icons.add, size: 18),
                    label: const Text('Manage Leases'),
                  ),
                ],
              ),
            ],
          ),

          const SizedBox(height: 24),

          const GettingStartedCard(),
          const UpcomingLeaseEventsCard(),

          // Responsive KPI Cards (4 -> 2 -> 1 cols)
          ResponsiveGrid(
            desktopCols: 4,
            tabletCols: 2,
            mobileCols: 1,
            children: [
              _KPICard(
                title: 'Total Lease Expense (P&L)',
                value: formatAmt(totalLeaseExpense),
                subtitle: 'Total P&L Hit',
                icon: Icons.account_balance_wallet_outlined,
                color: const Color(0xFF0F172A),
              ),
              _KPICard(
                title: 'Total Lease Payments',
                value: formatAmt(totalLeasePayments),
                subtitle: 'Cash Outflow',
                icon: Icons.payment_outlined,
                color: const Color(0xFF4F46E5),
              ),
              _KPICard(
                title: 'Interest Cost',
                value: formatAmt(totalInterestCost),
                subtitle: 'Finance Cost',
                icon: Icons.percent_outlined,
                color: const Color(0xFFF59E0B),
              ),
              _KPICard(
                title: 'Depreciation',
                value: formatAmt(totalDepreciation),
                subtitle: 'Amortisation of ROU',
                icon: Icons.trending_down_outlined,
                color: const Color(0xFF10B981),
              ),
            ],
          ),

          const SizedBox(height: 32),

          // Chart / Table toggle section
          _SectionCard(
            title:
                '${_formatFY(_selectedFYYear, user.financialYearStart)} Variance: Lease Payments vs Lease Expenses',
            trailing: Container(
              decoration: BoxDecoration(
                color: const Color(0xFFF1F5F9),
                borderRadius: BorderRadius.circular(8),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  _buildToggleButton(
                    icon: Icons.show_chart_rounded,
                    label: 'Chart',
                    isActive: _showChart,
                    onTap: () => setState(() => _showChart = true),
                  ),
                  _buildToggleButton(
                    icon: Icons.table_chart_outlined,
                    label: 'Table',
                    isActive: !_showChart,
                    onTap: () => setState(() => _showChart = false),
                  ),
                ],
              ),
            ),
            child: _showChart
                ? SizedBox(
                    height: 320,
                    child: _buildLineChart(
                      bucketPayments,
                      bucketExpenses,
                      bucketInterest,
                      bucketDepreciation,
                      fyStart,
                      user.leaseOutputPeriod,
                    ),
                  )
                : _buildDataTable(
                    bucketPayments,
                    bucketExpenses,
                    bucketInterest,
                    bucketDepreciation,
                    fyStart,
                    user.currency,
                    user.leaseOutputPeriod,
                  ),
          ),

          const SizedBox(height: 32),

          // Contracts Table
          _SectionCard(
            title: 'Recently Active Contracts',
            child: ScrollableDataTable(
              child: DataTable(
                headingRowColor: WidgetStateProperty.all(
                  const Color(0xFFF8FAFC),
                ),
                headingTextStyle: const TextStyle(
                  fontWeight: FontWeight.w600,
                  color: Color(0xFF475569),
                  fontSize: 13,
                ),
                dataTextStyle: const TextStyle(
                  color: Color(0xFF334155),
                  fontSize: 14,
                ),
                columnSpacing: 48,
                columns: const [
                  DataColumn(label: Text('Contract Ref')),
                  DataColumn(label: Text('Entity / Lessee')),
                  DataColumn(label: Text('Initial Liability')),
                  DataColumn(label: Text('IBR')),
                  DataColumn(label: Text('Status')),
                  DataColumn(label: Text('')),
                ],
                rows: recentLeases.map((l) {
                  return _contractRow(
                    context,
                    l.id,
                    l.title,
                    l.lessee ?? user.companyName,
                    formatAmt(l.initialLiability),
                    '${l.discountRate}%',
                    l.status,
                    _getStatusColor(l.status),
                  );
                }).toList(),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Color _getStatusColor(String status) {
    if (status == 'ACTIVE') return const Color(0xFF10B981);
    if (status == 'MODIFIED') return const Color(0xFF3B82F6);
    if (status == 'TERMINATED') return const Color(0xFFEF4444);
    return const Color(0xFF64748B);
  }

  // ─── Line Chart with 4 series ──────────────────────────────
  Widget _buildLineChart(
    List<double> payments,
    List<double> expenses,
    List<double> interest,
    List<double> depreciation,
    DateTime fyStart,
    String period,
  ) {
    final bucketCount = payments.length;
    if (bucketCount == 0) return const Center(child: Text("No Data"));

    double maxY = 0;
    for (int i = 0; i < bucketCount; i++) {
      for (final v in [
        payments[i],
        expenses[i],
        interest[i],
        depreciation[i],
      ]) {
        if (v > maxY) maxY = v;
      }
    }
    if (maxY == 0) maxY = 10000;
    maxY = maxY * 1.25;

    LineChartBarData makeLine(
      List<double> data,
      Color color, {
      bool dashed = false,
    }) {
      return LineChartBarData(
        spots: List.generate(bucketCount, (i) => FlSpot(i.toDouble(), data[i])),
        isCurved: true,
        curveSmoothness: 0.3,
        color: color,
        barWidth: 2.5,
        isStrokeCapRound: true,
        dotData: FlDotData(
          show: true,
          getDotPainter: (spot, percent, bar, index) => FlDotCirclePainter(
            radius: 3.5,
            color: Colors.white,
            strokeWidth: 2,
            strokeColor: color,
          ),
        ),
        belowBarData: BarAreaData(show: false),
        dashArray: dashed ? [6, 4] : null,
      );
    }

    return Padding(
      padding: const EdgeInsets.only(top: 16.0),
      child: Column(
        children: [
          Wrap(
            alignment: WrapAlignment.end,
            spacing: 16,
            runSpacing: 8,
            children: [
              _buildLegendItem(const Color(0xFF4F46E5), 'Lease Payments'),
              _buildLegendItem(const Color(0xFF0F172A), 'Lease Expenses'),
              _buildLegendItem(const Color(0xFFF59E0B), 'Interest Cost'),
              _buildLegendItem(const Color(0xFF10B981), 'Depreciation'),
            ],
          ),
          const SizedBox(height: 16),
          Expanded(
            child: LineChart(
              LineChartData(
                maxY: maxY,
                minY: 0,
                lineTouchData: LineTouchData(
                  touchTooltipData: LineTouchTooltipData(
                    getTooltipColor: (_) => const Color(0xFF1E293B),
                    getTooltipItems: (spots) {
                      return spots.map((s) {
                        final labels = [
                          'Payments',
                          'Expenses',
                          'Interest',
                          'Depreciation',
                        ];
                        final colors = [
                          const Color(0xFF4F46E5),
                          const Color(0xFF0F172A),
                          const Color(0xFFF59E0B),
                          const Color(0xFF10B981),
                        ];
                        final compactVal = s.y >= 10000000
                            ? '₹${(s.y / 10000000).toStringAsFixed(2)} Cr'
                            : s.y >= 100000
                            ? '₹${(s.y / 100000).toStringAsFixed(2)} L'
                            : '₹${formatInr(s.y, decimals: 0)}';
                        return LineTooltipItem(
                          '${labels[s.barIndex]}: $compactVal',
                          TextStyle(
                            color: colors[s.barIndex],
                            fontWeight: FontWeight.bold,
                            fontSize: 12,
                          ),
                        );
                      }).toList();
                    },
                  ),
                ),
                titlesData: FlTitlesData(
                  show: true,
                  rightTitles: const AxisTitles(
                    sideTitles: SideTitles(showTitles: false),
                  ),
                  topTitles: const AxisTitles(
                    sideTitles: SideTitles(showTitles: false),
                  ),
                  bottomTitles: AxisTitles(
                    sideTitles: SideTitles(
                      showTitles: true,
                      interval: 1,
                      getTitlesWidget: (double value, TitleMeta meta) {
                        int idx = value.toInt();
                        if (idx < 0 || idx >= bucketCount) {
                          return const SizedBox();
                        }
                        return Padding(
                          padding: const EdgeInsets.only(top: 8.0),
                          child: Text(
                            _bucketLabel(idx, fyStart, period),
                            style: const TextStyle(
                              color: Color(0xFF64748B),
                              fontSize: 12,
                            ),
                          ),
                        );
                      },
                      reservedSize: 28,
                    ),
                  ),
                  leftTitles: AxisTitles(
                    sideTitles: SideTitles(
                      showTitles: true,
                      reservedSize: 56,
                      getTitlesWidget: (value, meta) {
                        if (value == maxY || value == 0) {
                          return const SizedBox();
                        }
                        final axisLabel = value >= 10000000
                            ? '${(value / 10000000).toStringAsFixed(1)}Cr'
                            : value >= 100000
                            ? '${(value / 100000).toStringAsFixed(1)}L'
                            : formatInr(value, decimals: 0);
                        return Text(
                          axisLabel,
                          style: const TextStyle(
                            color: Color(0xFF94A3B8),
                            fontSize: 11,
                          ),
                        );
                      },
                    ),
                  ),
                ),
                borderData: FlBorderData(show: false),
                gridData: FlGridData(
                  show: true,
                  drawVerticalLine: false,
                  getDrawingHorizontalLine: (value) =>
                      const FlLine(color: Color(0xFFF1F5F9), strokeWidth: 1),
                ),
                lineBarsData: [
                  makeLine(payments, const Color(0xFF4F46E5)),
                  makeLine(expenses, const Color(0xFF0F172A)),
                  makeLine(interest, const Color(0xFFF59E0B), dashed: true),
                  makeLine(depreciation, const Color(0xFF10B981), dashed: true),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildLegendItem(Color color, String text) {
    return Row(
      children: [
        Container(
          width: 12,
          height: 3,
          decoration: BoxDecoration(
            color: color,
            borderRadius: BorderRadius.circular(2),
          ),
        ),
        const SizedBox(width: 6),
        Text(
          text,
          style: const TextStyle(
            color: Color(0xFF475569),
            fontSize: 13,
            fontWeight: FontWeight.w500,
          ),
        ),
      ],
    );
  }

  Widget _buildToggleButton({
    required IconData icon,
    required String label,
    required bool isActive,
    required VoidCallback onTap,
  }) {
    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 200),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
        decoration: BoxDecoration(
          color: isActive ? Colors.white : Colors.transparent,
          borderRadius: BorderRadius.circular(6),
          boxShadow: isActive
              ? [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.06),
                    blurRadius: 4,
                    offset: const Offset(0, 1),
                  ),
                ]
              : [],
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              icon,
              size: 16,
              color: isActive
                  ? const Color(0xFF4F46E5)
                  : const Color(0xFF94A3B8),
            ),
            const SizedBox(width: 6),
            Text(
              label,
              style: TextStyle(
                fontSize: 13,
                fontWeight: isActive ? FontWeight.w600 : FontWeight.w500,
                color: isActive
                    ? const Color(0xFF0F172A)
                    : const Color(0xFF94A3B8),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildDataTable(
    List<double> payments,
    List<double> expenses,
    List<double> interest,
    List<double> depreciation,
    DateTime fyStart,
    String currency,
    String period,
  ) {
    final bucketCount = payments.length;
    final prefix = currency == 'INR'
        ? '₹'
        : (currency == 'USD' ? '\$' : (currency == 'EUR' ? '€' : '$currency '));
    String fmtCell(double v) => currency == 'INR'
        ? '$prefix${formatInr(v, decimals: 0)}'
        : '$prefix${NumberFormat.decimalPattern().format(v.round())}';

    return ScrollableDataTable(
      child: DataTable(
        headingRowColor: WidgetStateProperty.all(const Color(0xFFF8FAFC)),
        headingTextStyle: const TextStyle(
          fontWeight: FontWeight.w600,
          color: Color(0xFF475569),
          fontSize: 13,
        ),
        dataTextStyle: const TextStyle(color: Color(0xFF334155), fontSize: 13),
        columnSpacing: 24,
        columns: const [
          DataColumn(label: Text('Period')),
          DataColumn(label: Text('Lease Payments'), numeric: true),
          DataColumn(label: Text('Lease Expenses'), numeric: true),
          DataColumn(label: Text('Interest Cost'), numeric: true),
          DataColumn(label: Text('Depreciation'), numeric: true),
        ],
        rows: List.generate(bucketCount, (i) {
          return DataRow(
            cells: [
              DataCell(Text(_bucketLabel(i, fyStart, period))),
              DataCell(Text(fmtCell(payments[i]))),
              DataCell(Text(fmtCell(expenses[i]))),
              DataCell(Text(fmtCell(interest[i]))),
              DataCell(Text(fmtCell(depreciation[i]))),
            ],
          );
        }),
      ),
    );
  }

  DataRow _contractRow(
    BuildContext context,
    String leaseId,
    String ref,
    String entity,
    String liability,
    String rate,
    String status,
    Color statusColor,
  ) {
    return DataRow(
      cells: [
        DataCell(
          Text(ref, style: const TextStyle(fontWeight: FontWeight.w600)),
        ),
        DataCell(Text(entity)),
        DataCell(Text(liability)),
        DataCell(Text(rate)),
        DataCell(
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
            decoration: BoxDecoration(
              color: statusColor.withValues(alpha: 0.1),
              borderRadius: BorderRadius.circular(6),
            ),
            child: Text(
              status,
              style: TextStyle(
                color: statusColor,
                fontWeight: FontWeight.w600,
                fontSize: 12,
              ),
            ),
          ),
        ),
        DataCell(
          TextButton(
            onPressed: () {
              context.go('/contracts?leaseId=${Uri.encodeComponent(leaseId)}');
            },
            child: const Text(
              'View Details',
              style: TextStyle(color: Color(0xFF4F46E5), fontSize: 13),
            ),
          ),
        ),
      ],
    );
  }
}

class _KPICard extends StatelessWidget {
  final String title, value, subtitle;
  final IconData icon;
  final Color color;
  const _KPICard({
    required this.title,
    required this.value,
    required this.subtitle,
    required this.icon,
    required this.color,
  });

  @override
  Widget build(BuildContext context) {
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
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: Color(0xFF64748B),
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                Icon(icon, color: color.withValues(alpha: 0.5), size: 20),
              ],
            ),
            const SizedBox(height: 12),
            Text(
              value,
              style: TextStyle(
                fontSize: 24,
                fontWeight: FontWeight.bold,
                color: color,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              subtitle,
              style: const TextStyle(
                color: Color(0xFF94A3B8),
                fontSize: 12,
                fontWeight: FontWeight.w500,
              ),
            ),
          ],
        ),
      );
  }
}

class _SectionCard extends StatelessWidget {
  final String title;
  final Widget child;
  final Widget? trailing;
  const _SectionCard({required this.title, required this.child, this.trailing});

  @override
  Widget build(BuildContext context) {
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
            padding: const EdgeInsets.all(20.0),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Expanded(
                  child: Text(
                    title,
                    style: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w600,
                      color: Color(0xFF0F172A),
                    ),
                  ),
                ),
                ?trailing,
              ],
            ),
          ),
          const Divider(color: Color(0xFFE2E8F0), height: 1),
          Padding(padding: const EdgeInsets.all(20.0), child: child),
        ],
      ),
    );
  }
}
