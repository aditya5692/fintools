import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import '../../../../core/widgets/responsive_widgets.dart';
import 'website_shared.dart';

class AboutPage extends StatelessWidget {
  const AboutPage({super.key});

  @override
  Widget build(BuildContext context) {
    final width = MediaQuery.sizeOf(context).width;
    final hPad = width < 600 ? 18.0 : (width < 1100 ? 32.0 : 64.0);

    return Scaffold(
      backgroundColor: Colors.white,
      body: SingleChildScrollView(
        child: Column(
          children: [
            const WebsiteNavBar(activeRoute: '/about'),

            // Hero
            Container(
              width: double.infinity,
              padding: EdgeInsets.symmetric(horizontal: hPad, vertical: 60),
              decoration: const BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [Color(0xFFF8FAFC), Colors.white],
                ),
              ),
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 900),
                  child: Column(
                    children: [
                      const Text(
                        'ABOUT FINTOOLS',
                        style: TextStyle(
                          color: Color(0xFF4F46E5),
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
                          color: const Color(0xFF0F172A),
                          height: 1.15,
                        ),
                      ),
                      const SizedBox(height: 16),
                      const Text(
                        'Lease accounting under Ind AS 116 and IFRS 16 breaks down in spreadsheets the moment rent escalates, a store expands, a security deposit unwinds, or an auditor asks for Schedule III roll-forwards. Fintools replaces fragile workbooks with a deterministic, event-sourced financial engine.',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: 16,
                          color: Color(0xFF475569),
                          height: 1.6,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),

            // Standards Coverage Matrix (Accurate & Up-to-Date)
            Container(
              width: double.infinity,
              padding: EdgeInsets.symmetric(horizontal: hPad, vertical: 56),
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
                          fontWeight: FontWeight.bold,
                          color: Color(0xFF0F172A),
                        ),
                      ),
                      const SizedBox(height: 8),
                      const Text(
                        'Every capability listed below is implemented and unit-tested in the Fintools calculation engine today.',
                        style: TextStyle(
                          color: Color(0xFF64748B),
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
                              'Exact compound monthly IBR & Para 26 advance payment handling',
                              'Short-term & low-value lease exemptions (Para 5–8)',
                              'Rent-free periods, step-up escalations & useful-life overrides (Para 32)',
                              'Separate lease, index remeasurement, scope reduction & impairment modifications',
                              'Full retrospective, C8(b)(i), C8(b)(ii) & mid-stream cutover transitions',
                            ],
                          ),
                          _CoverageCard(
                            title: 'Statutory Disclosures & Related Ind AS',
                            items: [
                              'Schedule III Asset-Class ROU Roll-Forward (Gross, Dep, Impairment, Net)',
                              'Ind AS 7.44A Lease Liability Reconciliation & Cash Flow disclosures',
                              'Ind AS 12 Gross DTA / DTL & Net Deferred Tax (2023 Amendment aligned)',
                              'Ind AS 109 Refundable Security Deposit PV & Interest Unwinding',
                              'Ind AS 37 Restoration Provision (ARO) & Ind AS 21 Multi-Currency FX',
                            ],
                          ),
                          _CoverageCard(
                            title: 'Advanced Workbench, Indian Tax & ICFR',
                            items: [
                              'Subleases (Ind AS 116.B58) Finance vs Operating classification & net investment',
                              'Sale & Leaseback including 2024 Amendment (Para 102A variable payments)',
                              'Lessor Finance & Operating lease schedules & journal vouchers',
                              'Tally, SAP & Zoho GL exports with 18% GST & TDS Section 194-I',
                              'Maker-Checker approvals, Period Close Locks & formula-linked Excel exports',
                            ],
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
              color: const Color(0xFFF8FAFC),
              padding: EdgeInsets.symmetric(horizontal: hPad, vertical: 56),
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
                          fontWeight: FontWeight.bold,
                          color: Color(0xFF0F172A),
                        ),
                      ),
                      const SizedBox(height: 12),
                      const Text(
                        'Open the live workspace or schedule a walkthrough with our team.',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          color: Color(0xFF64748B),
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
                              backgroundColor: const Color(0xFF4F46E5),
                              foregroundColor: Colors.white,
                              padding: const EdgeInsets.symmetric(
                                horizontal: 24,
                                vertical: 15,
                              ),
                            ),
                            child: const Text('Open Workspace'),
                          ),
                          OutlinedButton(
                            onPressed: () => showDemoRequestDialog(
                              context,
                              source: 'about_page',
                            ),
                            style: OutlinedButton.styleFrom(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 24,
                                vertical: 15,
                              ),
                            ),
                            child: const Text('Book Live Demo'),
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
        color: const Color(0xFFF8FAFC),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: const Color(0xFFE2E8F0)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: const TextStyle(
              fontSize: 17,
              fontWeight: FontWeight.bold,
              color: Color(0xFF0F172A),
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
                    color: Color(0xFF10B981),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      i,
                      style: const TextStyle(
                        fontSize: 13.5,
                        color: Color(0xFF334155),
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
