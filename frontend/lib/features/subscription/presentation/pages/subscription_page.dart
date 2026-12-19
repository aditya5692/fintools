import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import '../../../../core/widgets/responsive_widgets.dart';
import '../../../lease_contracts/providers/lease_contracts_provider.dart';
import '../../providers/subscription_provider.dart';

class SubscriptionPage extends ConsumerStatefulWidget {
  const SubscriptionPage({super.key});

  @override
  ConsumerState<SubscriptionPage> createState() => _SubscriptionPageState();
}

class _SubscriptionPageState extends ConsumerState<SubscriptionPage> {
  final _inrFmt = NumberFormat.currency(
    locale: 'en_IN',
    symbol: '₹',
    decimalDigits: 0,
  );
  bool _checkingOut = false;

  Future<void> _initiateUpgrade(PlanDefinition plan) async {
    setState(() => _checkingOut = true);
    final result = await ref
        .read(subscriptionProvider.notifier)
        .createCheckoutOrder(plan.tier);
    if (!mounted) return;
    setState(() => _checkingOut = false);

    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Row(
          children: [
            Icon(
              result.gatewayConfigured
                  ? Icons.verified_user_outlined
                  : Icons.receipt_long_outlined,
              color: const Color(0xFF4F46E5),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                result.gatewayConfigured
                    ? 'Razorpay Checkout Ready'
                    : 'GST Invoice / Gateway Setup Required',
                style: const TextStyle(fontSize: 18),
              ),
            ),
          ],
        ),
        content: SizedBox(
          width: 460,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                result.message,
                style: const TextStyle(
                  fontSize: 14,
                  color: Color(0xFF334155),
                  height: 1.5,
                ),
              ),
              if (result.totalAmountInr != null) ...[
                const SizedBox(height: 16),
                Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: const Color(0xFFF8FAFC),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: const Color(0xFFE2E8F0)),
                  ),
                  child: Column(
                    children: [
                      _summaryRow(
                        'Selected Plan',
                        plan.name,
                      ),
                      const SizedBox(height: 6),
                      _summaryRow(
                        'Base Amount',
                        _inrFmt.format(result.amountInr ?? 0),
                      ),
                      const SizedBox(height: 6),
                      _summaryRow(
                        'GST (18% IGST/CGST+SGST)',
                        _inrFmt.format(result.gstAmountInr ?? 0),
                      ),
                      const Divider(height: 18),
                      _summaryRow(
                        'Total Payable',
                        _inrFmt.format(result.totalAmountInr ?? 0),
                        isBold: true,
                      ),
                      if (result.orderId != null) ...[
                        const SizedBox(height: 8),
                        _summaryRow('Order Reference', result.orderId!),
                      ],
                    ],
                  ),
                ),
              ],
              if (!result.gatewayConfigured) ...[
                const SizedBox(height: 14),
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: const Color(0xFFFEF3C7),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: const Color(0xFFFDE68A)),
                  ),
                  child: const Text(
                    'Security protection: Paid tiers are never activated client-side without a verified Razorpay HMAC signature or admin-approved GST Purchase Order. Add RAZORPAY_KEY_ID and RAZORPAY_KEY_SECRET to backend/.env to enable instant self-serve checkout.',
                    style: TextStyle(
                      fontSize: 12,
                      color: Color(0xFF92400E),
                      height: 1.4,
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Close'),
          ),
        ],
      ),
    );
  }

  Widget _summaryRow(String label, String value, {bool isBold = false}) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Text(
          label,
          style: TextStyle(
            fontSize: 13,
            color: const Color(0xFF475569),
            fontWeight: isBold ? FontWeight.bold : FontWeight.normal,
          ),
        ),
        Text(
          value,
          style: TextStyle(
            fontSize: 13,
            color: const Color(0xFF0F172A),
            fontWeight: isBold ? FontWeight.bold : FontWeight.w600,
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final subAsync = ref.watch(subscriptionProvider);
    final actualLeaseCount = ref.watch(leaseContractsProvider).length;

    return SingleChildScrollView(
      padding: responsivePagePadding(context),
      child: subAsync.when(
        loading: () => const Center(
          child: Padding(
            padding: EdgeInsets.all(48),
            child: CircularProgressIndicator(),
          ),
        ),
        error: (err, _) => Center(child: Text('Error loading billing: $err')),
        data: (sub) {
          final leasesUsed = actualLeaseCount;
          final leasePct = sub.leasesLimit >= 9999
              ? 0.05
              : (leasesUsed / sub.leasesLimit).clamp(0.0, 1.0);
          final userPct = (sub.usersUsed / sub.usersLimit).clamp(0.0, 1.0);

          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Wrap(
                spacing: 16,
                runSpacing: 12,
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  const Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Subscription & Billing',
                        style: TextStyle(
                          fontSize: 26,
                          fontWeight: FontWeight.bold,
                          color: Color(0xFF0F172A),
                        ),
                      ),
                      SizedBox(height: 4),
                      Text(
                        'Manage plan tier, active lease capacity, Razorpay checkout, and GST tax invoices.',
                        style: TextStyle(
                          color: Color(0xFF64748B),
                          fontSize: 14,
                        ),
                      ),
                    ],
                  ),
                  // Billing cycle toggle
                  Container(
                    padding: const EdgeInsets.all(4),
                    decoration: BoxDecoration(
                      color: const Color(0xFFF1F5F9),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: const Color(0xFFE2E8F0)),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        _cyclePill(
                          'Monthly',
                          !sub.isAnnualBilling,
                          () {
                            if (sub.isAnnualBilling) {
                              ref
                                  .read(subscriptionProvider.notifier)
                                  .toggleBillingCycle();
                            }
                          },
                        ),
                        _cyclePill(
                          'Annual (Save ~20%)',
                          sub.isAnnualBilling,
                          () {
                            if (!sub.isAnnualBilling) {
                              ref
                                  .read(subscriptionProvider.notifier)
                                  .toggleBillingCycle();
                            }
                          },
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 24),

              // Current Plan & Usage Summary
              ResponsiveGrid(
                minItemWidth: 280,
                spacing: 16,
                runSpacing: 16,
                children: [
                  Container(
                    padding: const EdgeInsets.all(22),
                    decoration: BoxDecoration(
                      color: const Color(0xFF0F172A),
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            const Text(
                              'CURRENT PLAN',
                              style: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.bold,
                                letterSpacing: 1,
                                color: Color(0xFF94A3B8),
                              ),
                            ),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 3,
                              ),
                              decoration: BoxDecoration(
                                color: const Color(0xFF10B981).withAlpha(40),
                                borderRadius: BorderRadius.circular(20),
                              ),
                              child: Text(
                                sub.status,
                                style: const TextStyle(
                                  color: Color(0xFF34D399),
                                  fontSize: 11,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 10),
                        Text(
                          sub.currentPlan.name,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 24,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          '${_inrFmt.format(sub.currentPrice)}/mo + 18% GST · ${sub.isAnnualBilling ? 'Billed Annually' : 'Billed Monthly'}',
                          style: const TextStyle(
                            color: Color(0xFFCBD5E1),
                            fontSize: 13,
                          ),
                        ),
                        const SizedBox(height: 14),
                        Text(
                          'Period ends: ${DateFormat('dd MMM yyyy').format(sub.nextRenewal)}',
                          style: const TextStyle(
                            color: Color(0xFF94A3B8),
                            fontSize: 12,
                          ),
                        ),
                      ],
                    ),
                  ),
                  _usageCard(
                    title: 'Active Lease Contracts',
                    value:
                        '$leasesUsed / ${sub.leasesLimit >= 9999 ? 'Unlimited' : sub.leasesLimit}',
                    pct: leasePct,
                    color: const Color(0xFF4F46E5),
                  ),
                  _usageCard(
                    title: 'Team Seats',
                    value: '${sub.usersUsed} / ${sub.usersLimit}',
                    pct: userPct,
                    color: const Color(0xFF0EA5E9),
                  ),
                ],
              ),
              const SizedBox(height: 28),

              const Text(
                'Available Plans (Unified Pricing — All Prices + 18% GST)',
                style: TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.bold,
                  color: Color(0xFF0F172A),
                ),
              ),
              const SizedBox(height: 16),

              ResponsiveGrid(
                minItemWidth: 280,
                spacing: 18,
                runSpacing: 18,
                children: availablePlans.map((plan) {
                  final isCurrent = plan.tier == sub.currentTier;
                  return Container(
                    padding: const EdgeInsets.all(22),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(
                        color: plan.isPopular
                            ? const Color(0xFF4F46E5)
                            : const Color(0xFFE2E8F0),
                        width: plan.isPopular ? 2 : 1,
                      ),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Text(
                              plan.name,
                              style: const TextStyle(
                                fontSize: 18,
                                fontWeight: FontWeight.bold,
                                color: Color(0xFF0F172A),
                              ),
                            ),
                            if (plan.isPopular)
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 8,
                                  vertical: 3,
                                ),
                                decoration: BoxDecoration(
                                  color: const Color(0xFFEEF2FF),
                                  borderRadius: BorderRadius.circular(20),
                                ),
                                child: const Text(
                                  'MOST POPULAR',
                                  style: TextStyle(
                                    color: Color(0xFF4F46E5),
                                    fontSize: 10,
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                              ),
                          ],
                        ),
                        const SizedBox(height: 4),
                        Text(
                          plan.audience,
                          style: const TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            color: Color(0xFF4F46E5),
                          ),
                        ),
                        const SizedBox(height: 12),
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.end,
                          children: [
                            Text(
                              _inrFmt.format(
                                plan.priceForCycle(sub.isAnnualBilling),
                              ),
                              style: const TextStyle(
                                fontSize: 28,
                                fontWeight: FontWeight.w800,
                                color: Color(0xFF0F172A),
                              ),
                            ),
                            const Padding(
                              padding: EdgeInsets.only(bottom: 4, left: 4),
                              child: Text(
                                '/mo',
                                style: TextStyle(
                                  color: Color(0xFF64748B),
                                  fontSize: 13,
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 6),
                        Text(
                          plan.tagline,
                          style: const TextStyle(
                            color: Color(0xFF64748B),
                            fontSize: 13,
                            height: 1.4,
                          ),
                        ),
                        const Divider(height: 24),
                        ...plan.featureList.take(9).map(
                          (feat) => Padding(
                            padding: const EdgeInsets.only(bottom: 8),
                            child: Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Icon(
                                  feat.value
                                      ? Icons.check_circle_outline
                                      : Icons.remove_circle_outline,
                                  size: 16,
                                  color: feat.value
                                      ? const Color(0xFF10B981)
                                      : const Color(0xFFCBD5E1),
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Text(
                                    feat.key,
                                    style: TextStyle(
                                      fontSize: 12.5,
                                      color: feat.value
                                          ? const Color(0xFF334155)
                                          : const Color(0xFF94A3B8),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                        const SizedBox(height: 16),
                        SizedBox(
                          width: double.infinity,
                          child: isCurrent
                              ? OutlinedButton(
                                  onPressed: null,
                                  child: const Text('Current Plan'),
                                )
                              : ElevatedButton(
                                  onPressed: _checkingOut
                                      ? null
                                      : () => _initiateUpgrade(plan),
                                  child: Text(
                                    _checkingOut
                                        ? 'Creating Order...'
                                        : 'Upgrade to ${plan.name}',
                                  ),
                                ),
                        ),
                      ],
                    ),
                  );
                }).toList(),
              ),
              const SizedBox(height: 28),

              // Invoices Table
              Container(
                width: double.infinity,
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: const Color(0xFFE2E8F0)),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Padding(
                      padding: EdgeInsets.all(20),
                      child: Text(
                        'GST Tax Invoices & Payment History',
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.bold,
                          color: Color(0xFF0F172A),
                        ),
                      ),
                    ),
                    const Divider(height: 1, color: Color(0xFFE2E8F0)),
                    if (sub.invoices.isEmpty)
                      const Padding(
                        padding: EdgeInsets.all(24),
                        child: Text(
                          'No paid invoices yet. Completed Razorpay payments and approved GST Purchase Orders will appear here automatically.',
                          style: TextStyle(
                            color: Color(0xFF64748B),
                            fontSize: 13.5,
                          ),
                        ),
                      )
                    else
                      ScrollableDataTable(
                        child: DataTable(
                          columns: const [
                            DataColumn(label: Text('Invoice #')),
                            DataColumn(label: Text('Date')),
                            DataColumn(label: Text('Description')),
                            DataColumn(label: Text('Total (Incl. GST)')),
                            DataColumn(label: Text('Status')),
                          ],
                          rows: sub.invoices
                              .map(
                                (inv) => DataRow(
                                  cells: [
                                    DataCell(Text(inv.id)),
                                    DataCell(
                                      Text(
                                        DateFormat('dd MMM yyyy')
                                            .format(inv.date),
                                      ),
                                    ),
                                    DataCell(Text(inv.description)),
                                    DataCell(
                                      Text(_inrFmt.format(inv.amount)),
                                    ),
                                    DataCell(Text(inv.status)),
                                  ],
                                ),
                              )
                              .toList(),
                        ),
                      ),
                  ],
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _cyclePill(String label, bool active, VoidCallback onTap) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(8),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
        decoration: BoxDecoration(
          color: active ? Colors.white : Colors.transparent,
          borderRadius: BorderRadius.circular(8),
          boxShadow: active
              ? [
                  BoxShadow(
                    color: Colors.black.withAlpha(12),
                    blurRadius: 4,
                  ),
                ]
              : null,
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 13,
            fontWeight: active ? FontWeight.w600 : FontWeight.w500,
            color: active ? const Color(0xFF0F172A) : const Color(0xFF64748B),
          ),
        ),
      ),
    );
  }

  Widget _usageCard({
    required String title,
    required String value,
    required double pct,
    required Color color,
  }) {
    return Container(
      padding: const EdgeInsets.all(22),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: const Color(0xFFE2E8F0)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Text(
            title,
            style: const TextStyle(
              color: Color(0xFF64748B),
              fontSize: 13,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            value,
            style: const TextStyle(
              color: Color(0xFF0F172A),
              fontSize: 22,
              fontWeight: FontWeight.bold,
            ),
          ),
          const SizedBox(height: 12),
          ClipRRect(
            borderRadius: BorderRadius.circular(6),
            child: LinearProgressIndicator(
              value: pct,
              minHeight: 8,
              backgroundColor: const Color(0xFFF1F5F9),
              color: color,
            ),
          ),
        ],
      ),
    );
  }
}
