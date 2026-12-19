import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import '../../../../core/widgets/responsive_widgets.dart';
import '../../../subscription/providers/subscription_provider.dart';
import 'website_shared.dart';

class PricingPage extends StatefulWidget {
  const PricingPage({super.key});

  @override
  State<PricingPage> createState() => _PricingPageState();
}

class _PricingPageState extends State<PricingPage> {
  bool _isAnnual = true;
  final _inrFmt = NumberFormat.currency(
    locale: 'en_IN',
    symbol: '₹',
    decimalDigits: 0,
  );

  @override
  Widget build(BuildContext context) {
    final width = MediaQuery.sizeOf(context).width;
    final hPad = width < 600 ? 18.0 : (width < 1100 ? 32.0 : 64.0);

    return Scaffold(
      backgroundColor: Colors.white,
      body: SingleChildScrollView(
        child: Column(
          children: [
            const WebsiteNavBar(activeRoute: '/pricing'),
            Container(
              width: double.infinity,
              padding: EdgeInsets.symmetric(horizontal: hPad, vertical: 56),
              decoration: const BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [Color(0xFFF8FAFC), Colors.white],
                ),
              ),
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 1200),
                  child: Column(
                    children: [
                      const Text(
                        'TRANSPARENT B2B PRICING',
                        style: TextStyle(
                          color: Color(0xFF4F46E5),
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          letterSpacing: 1.2,
                        ),
                      ),
                      const SizedBox(height: 10),
                      Text(
                        'Audit-Grade Ind AS 116 Without Big-4 Retainer Costs',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: width < 600 ? 28 : 38,
                          fontWeight: FontWeight.w800,
                          color: const Color(0xFF0F172A),
                        ),
                      ),
                      const SizedBox(height: 12),
                      const Text(
                        'Unified pricing across web and app. Start with a 14-day free trial (no card needed) — or onboard via annual Purchase Order & GST invoice.',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: 15.5,
                          color: Color(0xFF64748B),
                        ),
                      ),
                      const SizedBox(height: 24),

                      // Annual / Monthly toggle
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
                            _togglePill(
                              'Monthly',
                              !_isAnnual,
                              () => setState(() => _isAnnual = false),
                            ),
                            _togglePill(
                              'Annual (Save ~20%)',
                              _isAnnual,
                              () => setState(() => _isAnnual = true),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 40),

                      // Unified Plans Grid (Single Source of Truth from subscription_provider.dart)
                      ResponsiveGrid(
                        minItemWidth: 300,
                        spacing: 22,
                        runSpacing: 22,
                        children: availablePlans
                            .map((plan) => _buildPlanCard(context, plan))
                            .toList(),
                      ),
                      const SizedBox(height: 48),

                      // SMB & Enterprise Procurement Assurance Strip
                      Container(
                        width: double.infinity,
                        padding: EdgeInsets.all(width < 600 ? 18 : 22),
                        decoration: BoxDecoration(
                          color: const Color(0xFFF8FAFC),
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(color: const Color(0xFFE2E8F0)),
                        ),
                        child: const Wrap(
                          spacing: 24,
                          runSpacing: 12,
                          alignment: WrapAlignment.spaceAround,
                          children: [
                            _AssuranceItem(
                              Icons.timer_outlined,
                              '14-day free trial, no credit card',
                            ),
                            _AssuranceItem(
                              Icons.receipt_long_outlined,
                              'Annual PO, NEFT/RTGS & 18% GST invoice',
                            ),
                            _AssuranceItem(
                              Icons.cloud_done_outlined,
                              'Enterprise VPC / private-cloud option',
                            ),
                            _AssuranceItem(
                              Icons.file_download_outlined,
                              'Export anytime — zero data lock-in',
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 24),

                      // CA Practice / Founding Partner Callout
                      Container(
                        width: double.infinity,
                        padding: EdgeInsets.all(width < 600 ? 20 : 28),
                        decoration: BoxDecoration(
                          color: const Color(0xFF0F172A),
                          borderRadius: BorderRadius.circular(16),
                        ),
                        child: Wrap(
                          spacing: 24,
                          runSpacing: 16,
                          alignment: WrapAlignment.spaceBetween,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            ConstrainedBox(
                              constraints: const BoxConstraints(maxWidth: 680),
                              child: const Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    'CA Firms & Founding Partner Pilot Program',
                                    style: TextStyle(
                                      color: Colors.white,
                                      fontSize: 20,
                                      fontWeight: FontWeight.bold,
                                    ),
                                  ),
                                  SizedBox(height: 6),
                                  Text(
                                    'Managing Ind AS 116 compliance for multiple audit or advisory clients? Ask about our Multi-Entity CA Practice license and Founding Partner annual pricing.',
                                    style: TextStyle(
                                      color: Color(0xFFCBD5E1),
                                      fontSize: 14,
                                      height: 1.5,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            ElevatedButton(
                              onPressed: () => showDemoRequestDialog(
                                context,
                                source: 'pricing_ca_partner',
                              ),
                              style: ElevatedButton.styleFrom(
                                backgroundColor: const Color(0xFF4F46E5),
                                foregroundColor: Colors.white,
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 22,
                                  vertical: 15,
                                ),
                              ),
                              child: const Text('Apply for CA Partner Pricing'),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 56),

                      // Practical FAQs
                      const Text(
                        'Frequently Asked Questions',
                        style: TextStyle(
                          fontSize: 26,
                          fontWeight: FontWeight.bold,
                          color: Color(0xFF0F172A),
                        ),
                      ),
                      const SizedBox(height: 24),
                      ResponsiveGrid(
                        minItemWidth: 320,
                        spacing: 18,
                        runSpacing: 18,
                        children: const [
                          _FaqCard(
                            q: 'Can we pay via annual Purchase Order & NEFT/RTGS?',
                            a: 'Yes. In addition to Razorpay online checkout, corporate finance teams and CA firms can onboard via annual Purchase Order with a compliant GST tax invoice.',
                          ),
                          _FaqCard(
                            q: 'Do auditors get formula-linked Excel working papers?',
                            a: 'Yes. Every contract exports an audit-ready Excel workbook containing live compound-IBR formulas, ROU depreciation schedules, and journal summaries.',
                          ),
                          _FaqCard(
                            q: 'Does Fintools support both Ind AS 116 and IFRS 16?',
                            a: 'Yes. You can switch your workspace default between Ind AS 116 and IFRS 16, including India-specific Schedule III disclosures, GST 18%, and TDS Section 194-I.',
                          ),
                          _FaqCard(
                            q: 'Can you help migrate our existing Excel lease tracker?',
                            a: 'Yes. Use the built-in Transition & Mid-Stream Cutover wizard, or book a live onboarding call where our team helps validate your opening ROU and liability balances.',
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ),
            const WebsiteFooter(),
          ],
        ),
      ),
    );
  }

  Widget _buildPlanCard(BuildContext context, PlanDefinition plan) {
    final price = plan.priceForCycle(_isAnnual);
    final isEnterprise = plan.tier == PlanTier.enterprise;

    return Container(
      padding: const EdgeInsets.all(26),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: plan.isPopular
              ? const Color(0xFF4F46E5)
              : const Color(0xFFE2E8F0),
          width: plan.isPopular ? 2 : 1,
        ),
        boxShadow: plan.isPopular
            ? [
                BoxShadow(
                  color: const Color(0xFF4F46E5).withAlpha(22),
                  blurRadius: 24,
                  offset: const Offset(0, 10),
                ),
              ]
            : null,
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
                  fontSize: 20,
                  fontWeight: FontWeight.bold,
                  color: Color(0xFF0F172A),
                ),
              ),
              if (plan.isPopular)
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: const Color(0xFFEEF2FF),
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: const Text(
                    'MOST POPULAR',
                    style: TextStyle(
                      color: Color(0xFF4F46E5),
                      fontSize: 10.5,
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
              color: Color(0xFF4F46E5),
              fontSize: 12.5,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 16),
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(
                _inrFmt.format(price),
                style: const TextStyle(
                  fontSize: 34,
                  fontWeight: FontWeight.w800,
                  color: Color(0xFF0F172A),
                ),
              ),
              const Padding(
                padding: EdgeInsets.only(bottom: 6, left: 4),
                child: Text(
                  '/mo + GST',
                  style: TextStyle(color: Color(0xFF64748B), fontSize: 13),
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            _isAnnual
                ? 'Billed annually (${_inrFmt.format(plan.totalBilledAmount(true))}/yr + GST)'
                : 'Billed monthly · Switch to annual to save ~20%',
            style: const TextStyle(color: Color(0xFF64748B), fontSize: 12),
          ),
          const SizedBox(height: 12),
          Text(
            plan.tagline,
            style: const TextStyle(
              color: Color(0xFF475569),
              fontSize: 13.5,
              height: 1.45,
            ),
          ),
          const Divider(height: 28),
          ...plan.featureList.map(
            (f) => Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(
                    f.value ? Icons.check_circle : Icons.remove_circle_outline,
                    size: 17,
                    color: f.value
                        ? const Color(0xFF10B981)
                        : const Color(0xFFCBD5E1),
                  ),
                  const SizedBox(width: 9),
                  Expanded(
                    child: Text(
                      f.key,
                      style: TextStyle(
                        fontSize: 13,
                        color: f.value
                            ? const Color(0xFF334155)
                            : const Color(0xFF94A3B8),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 18),
          SizedBox(
            width: double.infinity,
            child: isEnterprise
                ? OutlinedButton(
                    onPressed: () => showDemoRequestDialog(
                      context,
                      source: 'pricing_enterprise',
                    ),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: const Color(0xFF4F46E5),
                      side: const BorderSide(color: Color(0xFF4F46E5)),
                      padding: const EdgeInsets.symmetric(vertical: 14),
                    ),
                    child: const Text('Contact Sales / Book Demo'),
                  )
                : ElevatedButton(
                    onPressed: () => context.go('/login'),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: plan.isPopular
                          ? const Color(0xFF4F46E5)
                          : const Color(0xFF0F172A),
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(vertical: 14),
                    ),
                    child: Text('Start ${plan.name} Pilot'),
                  ),
          ),
        ],
      ),
    );
  }

  Widget _togglePill(String label, bool active, VoidCallback onTap) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(8),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 9),
        decoration: BoxDecoration(
          color: active ? Colors.white : Colors.transparent,
          borderRadius: BorderRadius.circular(8),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 13.5,
            fontWeight: active ? FontWeight.w700 : FontWeight.w500,
            color: active ? const Color(0xFF0F172A) : const Color(0xFF64748B),
          ),
        ),
      ),
    );
  }
}

class _AssuranceItem extends StatelessWidget {
  final IconData icon;
  final String text;
  const _AssuranceItem(this.icon, this.text);

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 17, color: const Color(0xFF4F46E5)),
        const SizedBox(width: 8),
        Text(
          text,
          style: const TextStyle(
            fontSize: 13,
            fontWeight: FontWeight.w600,
            color: Color(0xFF334155),
          ),
        ),
      ],
    );
  }
}

class _FaqCard extends StatelessWidget {
  final String q;
  final String a;
  const _FaqCard({required this.q, required this.a});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: const Color(0xFFF8FAFC),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFFE2E8F0)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            q,
            style: const TextStyle(
              fontWeight: FontWeight.bold,
              fontSize: 15,
              color: Color(0xFF0F172A),
            ),
          ),
          const SizedBox(height: 8),
          Text(
            a,
            style: const TextStyle(
              color: Color(0xFF475569),
              fontSize: 13.5,
              height: 1.5,
            ),
          ),
        ],
      ),
    );
  }
}
