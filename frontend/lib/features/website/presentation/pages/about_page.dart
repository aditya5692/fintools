import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/widgets/responsive_widgets.dart';
import 'website_shared.dart';

class AboutPage extends StatelessWidget {
  const AboutPage({super.key});

  @override
  Widget build(BuildContext context) {
    final width = MediaQuery.sizeOf(context).width;
    final hPad = width < 600 ? 18.0 : (width < 1100 ? 32.0 : 64.0);

    return Scaffold(
      backgroundColor: BrandColors.white,
      body: SingleChildScrollView(
        child: Column(
          children: [
            const WebsiteNavBar(activeRoute: '/about'),

            // Hero
            Container(
              width: double.infinity,
              padding: EdgeInsets.symmetric(horizontal: hPad, vertical: 60),
              decoration: const BoxDecoration(
                gradient: BrandColors.subtleHeroBg,
                border: Border(bottom: BorderSide(color: BrandColors.border)),
              ),
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 900),
                  child: Column(
                    children: [
                      const Text(
                        'ABOUT FINTOOLS & ACCOUNTING STANDARDS',
                        style: TextStyle(
                          color: BrandColors.indigo,
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          letterSpacing: 1.2,
                        ),
                      ),
                      const SizedBox(height: 12),
                      Text(
                        'Built With Chartered Accountants For Audit-Grade Lease Compliance',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: width < 600 ? 28 : 40,
                          fontWeight: FontWeight.w800,
                          color: BrandColors.textPrimary,
                          height: 1.15,
                          letterSpacing: -0.6,
                        ),
                      ),
                      const SizedBox(height: 16),
                      const Text(
                        'Lease accounting under Ind AS 116, IFRS 16, and the upcoming Ind AS 118 / IFRS 18 breaks down in spreadsheets the moment rent escalates, a lease is modified, or an auditor asks for 3-column Schedule III roll-forwards. Fintools replaces fragile workbooks with a deterministic, event-sourced financial engine.',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: 16,
                          color: BrandColors.textSecondary,
                          height: 1.6,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),

            // Standards Coverage Matrix (Ind AS 116 + Ind AS 118 / IFRS 18 + Related Standards)
            Container(
              width: double.infinity,
              padding: EdgeInsets.symmetric(horizontal: hPad, vertical: 60),
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 1200),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'Live Standards & Statutory Coverage',
                        style: TextStyle(
                          fontSize: 28,
                          fontWeight: FontWeight.w800,
                          color: BrandColors.textPrimary,
                        ),
                      ),
                      const SizedBox(height: 8),
                      const Text(
                        'Every capability below is implemented and covered by our automated 25-suite statutory verification harness.',
                        style: TextStyle(
                          color: BrandColors.textMuted,
                          fontSize: 15,
                        ),
                      ),
                      const SizedBox(height: 28),
                      ResponsiveGrid(
                        minItemWidth: 320,
                        spacing: 20,
                        runSpacing: 20,
                        children: const [
                          _CoverageCard(
                            title: 'Ind AS 116 / IFRS 16 Lessee Engine',
                            items: [
                              'Exact compound monthly IBR & Para 26 Day-0 advance handling',
                              'Short-term & low-value straight-line exemptions (Para 5–8)',
                              'Multi-slab escalations, rent-free holidays & useful-life overrides (Para 32)',
                              'Separate lease, CPI reset, partial scope reduction & early termination',
                              'Full retrospective, C8(b)(i), C8(b)(ii) & mid-stream cutover transitions',
                            ],
                          ),
                          _CoverageCard(
                            title: 'Ind AS 118 / IFRS 18 & Schedule III Disclosures',
                            items: [
                              'Operating vs. Financing P&L category mapping (FY 2026–27 comparatives)',
                              'Audited MPM Pre-Ind AS 116 EBITDA Bridge with Para 123(c) tax effects',
                              'Amended Ind AS 7 / IAS 7 Cash Flow alignment (Operating Profit start)',
                              '3-Column Comparative Schedule III ROU Roll-Forward & Ind AS 7.44A Recon',
                              'Ind AS 12 Gross DTA / DTL, Ind AS 109 Deposits, Ind AS 37 ARO & Ind AS 21 FX',
                            ],
                          ),
                          _CoverageCard(
                            title: 'Special Leases, Indian Tax & ICFR',
                            items: [
                              'Subleases (Ind AS 116.B58) with Ind AS 118 intermediate lessor alerts',
                              'Sale & Leaseback including 2024 Amendment (Para 102A variable payments)',
                              'Lessor Finance & Operating lease schedules & journal vouchers',
                              'Tally, SAP & Zoho GL exports with 18% GST & TDS Section 194-I',
                              'Maker-Checker approvals, Period Close Locks & 100%-linked Excel packs',
                            ],
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ),

            // Security, High Availability & Governance Strip
            Container(
              width: double.infinity,
              color: BrandColors.surface,
              padding: EdgeInsets.symmetric(horizontal: hPad, vertical: 56),
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 1200),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'Enterprise Security, High Availability & Governance',
                        style: TextStyle(
                          fontSize: 24,
                          fontWeight: FontWeight.w800,
                          color: BrandColors.textPrimary,
                        ),
                      ),
                      const SizedBox(height: 20),
                      ResponsiveGrid(
                        minItemWidth: 260,
                        spacing: 18,
                        runSpacing: 18,
                        children: const [
                          _TrustBox(
                            Icons.lock_outline,
                            'Tenant-Isolated PostgreSQL',
                            'Every query is strictly scoped by tenantId with indexed B-tree & composite keys.',
                          ),
                          _TrustBox(
                            Icons.dns_outlined,
                            'Load-Balanced Stateless API',
                            'Horizontally scalable replicas with /api/ready probes & zero-downtime draining.',
                          ),
                          _TrustBox(
                            Icons.verified_user_outlined,
                            'ICFR Segregation of Duties',
                            'Role-based access (Admin, Reviewer, Preparer, Auditor) with self-approval blocks.',
                          ),
                          _TrustBox(
                            Icons.gavel_outlined,
                            'DPDP Act 2023 Aligned',
                            'Zero data lock-in — full Excel/CSV export & clear Privacy and Terms commitments.',
                          ),
                        ],
                      ),
                      const SizedBox(height: 24),
                      Wrap(
                        spacing: 14,
                        runSpacing: 10,
                        children: [
                          TextButton(
                            onPressed: () => context.go('/privacy'),
                            child: const Text('Read Privacy Policy →'),
                          ),
                          TextButton(
                            onPressed: () => context.go('/terms'),
                            child: const Text('Read Terms of Service →'),
                          ),
                          TextButton(
                            onPressed: () => context.go('/contact'),
                            child: const Text('Contact Our Team →'),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ),

            // CTA
            Container(
              width: double.infinity,
              padding: EdgeInsets.symmetric(horizontal: hPad, vertical: 56),
              decoration: const BoxDecoration(
                gradient: BrandColors.ctaGradient,
              ),
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 760),
                  child: Column(
                    children: [
                      const Text(
                        'Want to audit the engine on your own numbers?',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: 26,
                          fontWeight: FontWeight.w800,
                          color: BrandColors.white,
                        ),
                      ),
                      const SizedBox(height: 12),
                      const Text(
                        'Open the live workspace or schedule a walkthrough with our team.',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          color: Color(0xFFE0E7FF),
                          fontSize: 15,
                        ),
                      ),
                      const SizedBox(height: 24),
                      Wrap(
                        spacing: 12,
                        runSpacing: 12,
                        alignment: WrapAlignment.center,
                        children: [
                          ElevatedButton(
                            onPressed: () => context.go('/login'),
                            style: ElevatedButton.styleFrom(
                              backgroundColor: BrandColors.white,
                              foregroundColor: BrandColors.indigoDark,
                            ),
                            child: const Text('Open Workspace'),
                          ),
                          OutlinedButton(
                            onPressed: () => context.go('/contact'),
                            style: OutlinedButton.styleFrom(
                              foregroundColor: BrandColors.white,
                              side: const BorderSide(color: Colors.white70),
                            ),
                            child: const Text('Contact Sales / Book Demo'),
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
}

class _CoverageCard extends StatelessWidget {
  final String title;
  final List<String> items;

  const _CoverageCard({required this.title, required this.items});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(24),
      decoration: BoxDecoration(
        color: BrandColors.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: BrandColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: const TextStyle(
              fontSize: 17,
              fontWeight: FontWeight.w700,
              color: BrandColors.textPrimary,
            ),
          ),
          const SizedBox(height: 14),
          ...items.map(
            (i) => Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Icon(
                    Icons.check_circle_outline,
                    size: 16,
                    color: BrandColors.emeraldBright,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      i,
                      style: const TextStyle(
                        fontSize: 13.5,
                        color: BrandColors.textBody,
                        height: 1.45,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _TrustBox extends StatelessWidget {
  final IconData icon;
  final String title;
  final String body;
  const _TrustBox(this.icon, this.title, this.body);

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: BrandColors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: BrandColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, color: BrandColors.indigo, size: 22),
          const SizedBox(height: 10),
          Text(
            title,
            style: const TextStyle(
              fontWeight: FontWeight.w700,
              fontSize: 14.5,
              color: BrandColors.textPrimary,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            body,
            style: const TextStyle(
              fontSize: 13,
              color: BrandColors.textSecondary,
              height: 1.45,
            ),
          ),
        ],
      ),
    );
  }
}
