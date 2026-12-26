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
  int _estimatedLeases = 45;
  final _inrFmt = NumberFormat.currency(
    locale: 'en_IN',
    symbol: '₹',
    decimalDigits: 0,
  );

  PlanDefinition get _recommendedPlan {
    if (_estimatedLeases <= 25) return availablePlans[0];
    if (_estimatedLeases <= 150) return availablePlans[1];
    return availablePlans[2];
  }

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
                      const SizedBox(height: 32),

                      // Interactive Portfolio Sizing & ROI Estimator
                      _buildRoiEstimator(context, width),
                      const SizedBox(height: 36),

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

                      // Side-by-Side Feature Comparison Matrix
                      _buildComparisonMatrix(),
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
                              onPressed: () => context.go('/contact'),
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

  Widget _buildRoiEstimator(BuildContext context, double width) {
    final rec = _recommendedPlan;
    final annualExGst = rec.totalBilledAmount(true);
    final annualGst = (annualExGst * 0.18).round();
    final annualInclGst = annualExGst + annualGst;
    final hoursSavedPerQuarter = (_estimatedLeases * 0.65).clamp(8, 320).round();

    return Container(
      width: double.infinity,
      padding: EdgeInsets.all(width < 600 ? 18 : 24),
      decoration: BoxDecoration(
        color: const Color(0xFFF8FAFC),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: const Color(0xFFC7D2FE)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 12,
            runSpacing: 8,
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              const Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.tune, color: Color(0xFF4F46E5), size: 20),
                  SizedBox(width: 8),
                  Text(
                    'Interactive Portfolio Sizing & GST Cost Estimator',
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w800,
                      color: Color(0xFF0F172A),
                    ),
                  ),
                ],
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(
                  color: const Color(0xFFEEF2FF),
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Text(
                  'Recommended: ${rec.name} Plan',
                  style: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: Color(0xFF4338CA),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Active Leases in Portfolio: ${_estimatedLeases >= 500 ? '500+' : _estimatedLeases} lease(s)',
                      style: const TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w700,
                        color: Color(0xFF334155),
                      ),
                    ),
                    Slider(
                      value: _estimatedLeases.toDouble(),
                      min: 5,
                      max: 500,
                      divisions: 99,
                      activeColor: const Color(0xFF4F46E5),
                      onChanged: (v) =>
                          setState(() => _estimatedLeases = v.round()),
                    ),
                  ],
                ),
              ),
            ],
          ),
          ResponsiveGrid(
            minItemWidth: 200,
            spacing: 12,
            runSpacing: 12,
            children: [
              _roiTile(
                'Recommended Plan',
                '${rec.name} (${rec.maxLeases >= 9999 ? 'Unlimited' : 'Up to ${rec.maxLeases}'} leases)',
                const Color(0xFF4F46E5),
              ),
              _roiTile(
                'Annual Cost (Excl. GST)',
                '${_inrFmt.format(annualExGst)} / yr',
                const Color(0xFF0F172A),
              ),
              _roiTile(
                'Total Incl. 18% GST',
                '${_inrFmt.format(annualInclGst)} / yr',
                const Color(0xFF0369A1),
              ),
              _roiTile(
                'Est. Audit Hours Saved',
                '~$hoursSavedPerQuarter hrs / quarter',
                const Color(0xFF059669),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _roiTile(String label, String value, Color accent) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Colors.white,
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
              fontSize: 14.5,
              fontWeight: FontWeight.w800,
              color: accent,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildComparisonMatrix() {
    const matrixRows = [
      ('Active Lease Limit', 'Up to 25', 'Up to 150', 'Unlimited (5,000+ tested)'),
      ('Team Seats (RBAC)', '3 seats', '10 seats', '50+ seats'),
      ('3-Sheet Excel Bulk Onboarding', 'Included', 'Included (500/batch)', 'Included + Assisted Cutover'),
      ('Short-Term & Low-Value Exemptions', 'Included', 'Included', 'Included'),
      ('Day-2 Modifications & Terminations', '—', 'Included (Para 39–46A)', 'Included + Custom Scenarios'),
      ('3-Col Comparative Schedule III Notes', 'Basic Summary', 'Full 12-Section Pack', 'Multi-Entity Consolidated'),
      ('Ind AS 118 / IFRS 18 & MPM EBITDA Bridge', 'P&L Category Map', 'Full + Excel Tab (FY26–27)', 'Full + Para 65 Core Financing'),
      ('Ind AS 12 Gross DTA/DTL & 109/37', '—', 'Included', 'Included'),
      ('Maker-Checker & ICFR Period Locks', '—', 'Included', 'Included + SSO / Audit API'),
      ('Special Leases (B58, 102A, Lessor)', '—', '—', 'Included'),
      ('Ind AS 21 Multi-Currency FX', '—', '—', 'Included'),
      ('Deployment & High Availability', 'Shared Cloud', 'Shared Cloud', 'Load-Balanced Multi-Replica / VPC'),
    ];

    return Column(
      children: [
        const Text(
          'Compare Plans Side-by-Side',
          style: TextStyle(
            fontSize: 25,
            fontWeight: FontWeight.w800,
            color: Color(0xFF0F172A),
          ),
        ),
        const SizedBox(height: 8),
        const Text(
          'Every tier uses the exact same deterministic Ind AS 116 / IFRS 16 calculation kernel.',
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: 14, color: Color(0xFF64748B)),
        ),
        const SizedBox(height: 20),
        Container(
          width: double.infinity,
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: const Color(0xFFE2E8F0)),
          ),
          child: ScrollableDataTable(
            child: DataTable(
              headingRowColor: WidgetStateProperty.all(const Color(0xFF0F172A)),
              headingTextStyle: const TextStyle(
                color: Colors.white,
                fontWeight: FontWeight.bold,
                fontSize: 13,
              ),
              dataRowMinHeight: 46,
              dataRowMaxHeight: 54,
              columns: const [
                DataColumn(label: Text('Capability')),
                DataColumn(label: Text('Starter')),
                DataColumn(label: Text('Professional')),
                DataColumn(label: Text('Enterprise')),
              ],
              rows: matrixRows
                  .map(
                    (r) => DataRow(
                      cells: [
                        DataCell(
                          Text(
                            r.$1,
                            style: const TextStyle(
                              fontWeight: FontWeight.w600,
                              color: Color(0xFF0F172A),
                            ),
                          ),
                        ),
                        DataCell(Text(r.$2, style: const TextStyle(fontSize: 13))),
                        DataCell(
                          Text(
                            r.$3,
                            style: const TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                              color: Color(0xFF4338CA),
                            ),
                          ),
                        ),
                        DataCell(
                          Text(
                            r.$4,
                            style: const TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                              color: Color(0xFF047857),
                            ),
                          ),
                        ),
                      ],
                    ),
                  )
                  .toList(),
            ),
          ),
        ),
      ],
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
