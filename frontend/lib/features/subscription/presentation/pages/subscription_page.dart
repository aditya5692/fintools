import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../providers/subscription_provider.dart';

class SubscriptionPage extends ConsumerWidget {
  const SubscriptionPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final subState = ref.watch(subscriptionProvider);
    return subState.when(
      data: (data) => _SubscriptionContent(data: data),
      loading: () => const Center(
        child: Padding(
          padding: EdgeInsets.all(48.0),
          child: CircularProgressIndicator(color: Color(0xFF4F46E5)),
        ),
      ),
      error: (e, st) => Center(
        child: Text(
          'Error loading subscription data: $e',
          style: const TextStyle(color: Colors.red),
        ),
      ),
    );
  }
}

class _SubscriptionContent extends ConsumerWidget {
  final SubscriptionData data;
  const _SubscriptionContent({required this.data});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return SingleChildScrollView(
      padding: const EdgeInsets.all(32.0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // ─── Header ────────────────────────
          const Text(
            'Subscription & Billing',
            style: TextStyle(
              fontSize: 28,
              fontWeight: FontWeight.bold,
              color: Color(0xFF0F172A),
            ),
          ),
          const SizedBox(height: 4),
          const Text(
            'Manage your plan, track usage, and scale as your team grows.',
            style: TextStyle(color: Color(0xFF64748B), fontSize: 15),
          ),
          const SizedBox(height: 32),

          // ─── Current Plan Banner ───────────
          _buildCurrentPlanBanner(context, ref),
          const SizedBox(height: 32),

          // ─── Usage Metrics ─────────────────
          Row(
            children: [
              _UsageCard(
                title: 'Leases Used',
                current: data.leasesUsed.toString(),
                limit: data.leasesLimit >= 9999
                    ? 'Unlimited'
                    : data.leasesLimit.toString(),
                percent: data.leasesLimit >= 9999
                    ? 0.1
                    : data.leasesUsed / data.leasesLimit,
                color: const Color(0xFF4F46E5),
                isWarning: data.isAtLeaseLimit,
              ),
              const SizedBox(width: 16),
              _UsageCard(
                title: 'Team Seats',
                current: data.usersUsed.toString(),
                limit: data.usersLimit.toString(),
                percent: data.usersUsed / data.usersLimit,
                color: const Color(0xFF3B82F6),
                isWarning: data.isAtUserLimit,
              ),
              const SizedBox(width: 16),
              _UsageCard(
                title: 'API Calls (Monthly)',
                current: _fmtNum(data.apiCallsUsed),
                limit: _fmtNum(data.apiCallsLimit),
                percent: data.apiCallsUsed / data.apiCallsLimit,
                color: const Color(0xFF10B981),
                isWarning: false,
              ),
            ],
          ),
          const SizedBox(height: 40),

          // ─── Plan Comparison ───────────────
          _buildPlanComparisonSection(context, ref),
          const SizedBox(height: 40),

          // ─── Billing History ───────────────
          _buildBillingHistory(),
        ],
      ),
    );
  }

  // ═══════════════════════════════════════════════════════════════════════════
  // CURRENT PLAN BANNER
  // ═══════════════════════════════════════════════════════════════════════════

  Widget _buildCurrentPlanBanner(BuildContext context, WidgetRef ref) {
    final planName = data.currentPlan.name;
    final price = data.currentPrice;
    final cycle = data.isAnnualBilling ? 'year' : 'month';
    final statusColor = data.status == 'ACTIVE'
        ? const Color(0xFF10B981)
        : data.status == 'TRIAL'
        ? const Color(0xFFF59E0B)
        : const Color(0xFFEF4444);

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(28),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          colors: [Color(0xFF4F46E5), Color(0xFF7C3AED)],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Text(
                      '$planName Plan',
                      style: const TextStyle(
                        fontSize: 24,
                        fontWeight: FontWeight.bold,
                        color: Colors.white,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: statusColor.withAlpha(51),
                        borderRadius: BorderRadius.circular(6),
                        border: Border.all(color: statusColor.withAlpha(128)),
                      ),
                      child: Text(
                        data.status,
                        style: TextStyle(
                          color: statusColor,
                          fontSize: 12,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Text(
                  '₹${_fmtNum(price.toInt())}/$cycle  •  '
                  'Billed ${data.isAnnualBilling ? "annually" : "monthly"}  •  '
                  'Next renewal: ${_fmtDate(data.nextRenewal)}',
                  style: const TextStyle(color: Colors.white70, fontSize: 14),
                ),
              ],
            ),
          ),
          Column(
            children: [
              if (data.currentTier != PlanTier.enterprise)
                ElevatedButton(
                  onPressed: () =>
                      ref.read(subscriptionProvider.notifier).upgradePlan(),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: Colors.white,
                    foregroundColor: const Color(0xFF4F46E5),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 20,
                      vertical: 14,
                    ),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10),
                    ),
                  ),
                  child: const Text('Upgrade Plan'),
                ),
              const SizedBox(height: 8),
              if (data.status == 'ACTIVE')
                TextButton(
                  onPressed: () => _showCancelDialog(context, ref),
                  child: const Text(
                    'Cancel Subscription',
                    style: TextStyle(color: Colors.white54, fontSize: 12),
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }

  void _showCancelDialog(BuildContext context, WidgetRef ref) {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: const Row(
          children: [
            Icon(Icons.warning_amber_rounded, color: Color(0xFFEF4444)),
            SizedBox(width: 8),
            Text('Cancel Subscription'),
          ],
        ),
        content: const Text(
          'Are you sure you want to cancel? Your team will lose access to all features at the end of the current billing period.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text(
              'Keep Plan',
              style: TextStyle(color: Color(0xFF4F46E5)),
            ),
          ),
          ElevatedButton(
            onPressed: () {
              Navigator.pop(ctx);
              ref.read(subscriptionProvider.notifier).cancelSubscription();
            },
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFFEF4444),
              foregroundColor: Colors.white,
            ),
            child: const Text('Cancel Subscription'),
          ),
        ],
      ),
    );
  }

  // ═══════════════════════════════════════════════════════════════════════════
  // PLAN COMPARISON
  // ═══════════════════════════════════════════════════════════════════════════

  Widget _buildPlanComparisonSection(BuildContext context, WidgetRef ref) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            const Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Choose Your Plan',
                  style: TextStyle(
                    fontSize: 20,
                    fontWeight: FontWeight.bold,
                    color: Color(0xFF0F172A),
                  ),
                ),
                SizedBox(height: 4),
                Text(
                  'Select the plan that fits your team\'s needs.',
                  style: TextStyle(color: Color(0xFF64748B), fontSize: 14),
                ),
              ],
            ),
            // Annual / Monthly Toggle
            Container(
              padding: const EdgeInsets.all(4),
              decoration: BoxDecoration(
                color: const Color(0xFFF1F5F9),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Row(
                children: [
                  _billingToggleChip(
                    'Monthly',
                    !data.isAnnualBilling,
                    () => ref
                        .read(subscriptionProvider.notifier)
                        .toggleBillingCycle(),
                  ),
                  _billingToggleChip(
                    'Annual',
                    data.isAnnualBilling,
                    () => ref
                        .read(subscriptionProvider.notifier)
                        .toggleBillingCycle(),
                    badge: 'Save 20%',
                  ),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: 24),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: availablePlans.map((plan) {
            final isCurrent = plan.tier == data.currentTier;
            final isPopular = plan.tier == PlanTier.professional;
            return Expanded(
              child: _PlanCard(
                plan: plan,
                isAnnual: data.isAnnualBilling,
                isCurrent: isCurrent,
                isPopular: isPopular,
                currentTier: data.currentTier,
                onSelect: isCurrent
                    ? null
                    : () => ref
                          .read(subscriptionProvider.notifier)
                          .changePlan(plan.tier),
              ),
            );
          }).toList(),
        ),
      ],
    );
  }

  Widget _billingToggleChip(
    String label,
    bool isActive,
    VoidCallback onTap, {
    String? badge,
  }) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        decoration: BoxDecoration(
          color: isActive ? Colors.white : Colors.transparent,
          borderRadius: BorderRadius.circular(8),
          boxShadow: isActive
              ? [
                  BoxShadow(
                    color: Colors.black.withAlpha(13),
                    blurRadius: 4,
                    offset: const Offset(0, 1),
                  ),
                ]
              : null,
        ),
        child: Row(
          children: [
            Text(
              label,
              style: TextStyle(
                fontWeight: isActive ? FontWeight.w600 : FontWeight.w500,
                color: isActive
                    ? const Color(0xFF0F172A)
                    : const Color(0xFF64748B),
                fontSize: 13,
              ),
            ),
            if (badge != null) ...[
              const SizedBox(width: 6),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                decoration: BoxDecoration(
                  color: const Color(0xFF10B981).withAlpha(26),
                  borderRadius: BorderRadius.circular(4),
                ),
                child: Text(
                  badge,
                  style: const TextStyle(
                    color: Color(0xFF10B981),
                    fontSize: 10,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  // ═══════════════════════════════════════════════════════════════════════════
  // BILLING HISTORY
  // ═══════════════════════════════════════════════════════════════════════════

  Widget _buildBillingHistory() {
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
              children: [
                const Icon(
                  Icons.receipt_long,
                  color: Color(0xFF64748B),
                  size: 20,
                ),
                const SizedBox(width: 8),
                const Text(
                  'Billing History',
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w600,
                    color: Color(0xFF0F172A),
                  ),
                ),
                const Spacer(),
                TextButton.icon(
                  onPressed: () {},
                  icon: const Icon(Icons.download, size: 16),
                  label: const Text(
                    'Export All',
                    style: TextStyle(fontSize: 13),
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
                fontSize: 14,
              ),
              columns: const [
                DataColumn(label: Text('Invoice')),
                DataColumn(label: Text('Date')),
                DataColumn(label: Text('Description')),
                DataColumn(label: Text('Amount')),
                DataColumn(label: Text('Status')),
                DataColumn(label: Text('')),
              ],
              rows: data.invoices.map((inv) {
                return _invoiceRow(inv);
              }).toList(),
            ),
          ),
        ],
      ),
    );
  }

  DataRow _invoiceRow(InvoiceRecord inv) {
    final statusColor = inv.status == 'Paid'
        ? const Color(0xFF10B981)
        : inv.status == 'Pending'
        ? const Color(0xFFF59E0B)
        : const Color(0xFFEF4444);

    return DataRow(
      cells: [
        DataCell(
          Text(
            inv.id,
            style: const TextStyle(
              fontWeight: FontWeight.w600,
              color: Color(0xFF4F46E5),
            ),
          ),
        ),
        DataCell(Text(_fmtDate(inv.date))),
        DataCell(Text(inv.description)),
        DataCell(
          Text(
            '₹${_fmtNum(inv.amount.toInt())}',
            style: const TextStyle(fontWeight: FontWeight.w600),
          ),
        ),
        DataCell(
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
            decoration: BoxDecoration(
              color: statusColor.withAlpha(26),
              borderRadius: BorderRadius.circular(6),
            ),
            child: Text(
              inv.status,
              style: TextStyle(
                color: statusColor,
                fontWeight: FontWeight.w600,
                fontSize: 12,
              ),
            ),
          ),
        ),
        DataCell(
          TextButton.icon(
            onPressed: () {},
            icon: const Icon(Icons.download, size: 14),
            label: const Text(
              'PDF',
              style: TextStyle(color: Color(0xFF4F46E5), fontSize: 13),
            ),
          ),
        ),
      ],
    );
  }

  // ═══ Helpers ═══════════════════════════════════════════════════════════════

  static String _fmtNum(int n) {
    return n.toString().replaceAllMapped(
      RegExp(r'(\d{1,3})(?=(\d{3})+(?!\d))'),
      (Match m) => '${m[1]},',
    );
  }

  static String _fmtDate(DateTime date) {
    const months = [
      'Jan',
      'Feb',
      'Mar',
      'Apr',
      'May',
      'Jun',
      'Jul',
      'Aug',
      'Sep',
      'Oct',
      'Nov',
      'Dec',
    ];
    return '${months[date.month - 1]} ${date.day}, ${date.year}';
  }
}

// ═══════════════════════════════════════════════════════════════════════════════
// USAGE CARD
// ═══════════════════════════════════════════════════════════════════════════════

class _UsageCard extends StatelessWidget {
  final String title, current, limit;
  final double percent;
  final Color color;
  final bool isWarning;

  const _UsageCard({
    required this.title,
    required this.current,
    required this.limit,
    required this.percent,
    required this.color,
    required this.isWarning,
  });

  @override
  Widget build(BuildContext context) {
    final barColor = isWarning ? const Color(0xFFEF4444) : color;

    return Expanded(
      child: Container(
        padding: const EdgeInsets.all(20),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: isWarning
                ? const Color(0xFFFCA5A5)
                : const Color(0xFFE2E8F0),
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Text(
                  title,
                  style: const TextStyle(
                    color: Color(0xFF64748B),
                    fontSize: 13,
                    fontWeight: FontWeight.w500,
                  ),
                ),
                if (isWarning) ...[
                  const SizedBox(width: 8),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 6,
                      vertical: 2,
                    ),
                    decoration: BoxDecoration(
                      color: const Color(0xFFFEE2E2),
                      borderRadius: BorderRadius.circular(4),
                    ),
                    child: const Text(
                      'LIMIT',
                      style: TextStyle(
                        color: Color(0xFFEF4444),
                        fontSize: 9,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                ],
              ],
            ),
            const SizedBox(height: 12),
            RichText(
              text: TextSpan(
                children: [
                  TextSpan(
                    text: current,
                    style: TextStyle(
                      fontSize: 28,
                      fontWeight: FontWeight.bold,
                      color: barColor,
                    ),
                  ),
                  TextSpan(
                    text: ' / $limit',
                    style: const TextStyle(
                      fontSize: 16,
                      color: Color(0xFF94A3B8),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),
            ClipRRect(
              borderRadius: BorderRadius.circular(4),
              child: LinearProgressIndicator(
                value: percent.clamp(0, 1),
                backgroundColor: const Color(0xFFF1F5F9),
                color: barColor,
                minHeight: 6,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// ═══════════════════════════════════════════════════════════════════════════════
// PLAN CARD
// ═══════════════════════════════════════════════════════════════════════════════

class _PlanCard extends StatelessWidget {
  final PlanDefinition plan;
  final bool isAnnual;
  final bool isCurrent;
  final bool isPopular;
  final PlanTier currentTier;
  final VoidCallback? onSelect;

  const _PlanCard({
    required this.plan,
    required this.isAnnual,
    required this.isCurrent,
    required this.isPopular,
    required this.currentTier,
    this.onSelect,
  });

  @override
  Widget build(BuildContext context) {
    final price = plan.priceForCycle(isAnnual);
    final isUpgrade = plan.tier.index > currentTier.index;
    final isDowngrade = plan.tier.index < currentTier.index;

    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 8),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: isCurrent
              ? const Color(0xFF4F46E5)
              : isPopular
              ? const Color(0xFFC7D2FE)
              : const Color(0xFFE2E8F0),
          width: isCurrent || isPopular ? 2 : 1,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Header
          Container(
            width: double.infinity,
            padding: const EdgeInsets.fromLTRB(24, 24, 24, 16),
            decoration: BoxDecoration(
              color: isCurrent
                  ? const Color(0xFFEEF2FF)
                  : isPopular
                  ? const Color(0xFFFAF5FF)
                  : null,
              borderRadius: const BorderRadius.vertical(
                top: Radius.circular(15),
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Text(
                      plan.name,
                      style: const TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.bold,
                        color: Color(0xFF0F172A),
                      ),
                    ),
                    const Spacer(),
                    if (isCurrent)
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 3,
                        ),
                        decoration: BoxDecoration(
                          color: const Color(0xFF4F46E5),
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: const Text(
                          'CURRENT',
                          style: TextStyle(
                            color: Colors.white,
                            fontSize: 10,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                    if (isPopular && !isCurrent)
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 3,
                        ),
                        decoration: BoxDecoration(
                          color: const Color(0xFF7C3AED),
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: const Text(
                          'POPULAR',
                          style: TextStyle(
                            color: Colors.white,
                            fontSize: 10,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 4),
                Text(
                  plan.tagline,
                  style: const TextStyle(
                    color: Color(0xFF64748B),
                    fontSize: 12,
                  ),
                ),
                const SizedBox(height: 16),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Text(
                      '₹${_fmt(price.toInt())}',
                      style: const TextStyle(
                        fontSize: 32,
                        fontWeight: FontWeight.bold,
                        color: Color(0xFF0F172A),
                      ),
                    ),
                    const SizedBox(width: 4),
                    Padding(
                      padding: const EdgeInsets.only(bottom: 4),
                      child: Text(
                        '/${isAnnual ? "mo, billed annually" : "month"}',
                        style: const TextStyle(
                          color: Color(0xFF94A3B8),
                          fontSize: 13,
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),

          // Features
          Padding(
            padding: const EdgeInsets.fromLTRB(24, 16, 24, 24),
            child: Column(
              children: [
                ...plan.featureList.map((f) => _featureRow(f.key, f.value)),
                const SizedBox(height: 20),
                // CTA
                SizedBox(
                  width: double.infinity,
                  child: isCurrent
                      ? OutlinedButton(
                          onPressed: null,
                          style: OutlinedButton.styleFrom(
                            padding: const EdgeInsets.symmetric(vertical: 14),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(10),
                            ),
                          ),
                          child: const Text('Current Plan'),
                        )
                      : ElevatedButton(
                          onPressed: onSelect,
                          style: ElevatedButton.styleFrom(
                            backgroundColor: isUpgrade
                                ? const Color(0xFF4F46E5)
                                : const Color(0xFFF1F5F9),
                            foregroundColor: isUpgrade
                                ? Colors.white
                                : const Color(0xFF475569),
                            padding: const EdgeInsets.symmetric(vertical: 14),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(10),
                            ),
                          ),
                          child: Text(
                            isUpgrade
                                ? 'Upgrade to ${plan.name}'
                                : isDowngrade
                                ? 'Downgrade to ${plan.name}'
                                : 'Select ${plan.name}',
                          ),
                        ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _featureRow(String label, bool enabled) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          Icon(
            enabled ? Icons.check_circle : Icons.cancel,
            size: 16,
            color: enabled ? const Color(0xFF10B981) : const Color(0xFFCBD5E1),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              label,
              style: TextStyle(
                fontSize: 13,
                color: enabled
                    ? const Color(0xFF334155)
                    : const Color(0xFFCBD5E1),
                decoration: enabled ? null : TextDecoration.lineThrough,
              ),
            ),
          ),
        ],
      ),
    );
  }

  static String _fmt(int n) {
    return n.toString().replaceAllMapped(
      RegExp(r'(\d{1,3})(?=(\d{3})+(?!\d))'),
      (Match m) => '${m[1]},',
    );
  }
}
