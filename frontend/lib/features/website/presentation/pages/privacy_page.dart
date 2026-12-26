import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/widgets/responsive_widgets.dart';
import 'website_shared.dart';

class PrivacyPage extends StatelessWidget {
  const PrivacyPage({super.key});

  static const _sections = [
    (
      '1. Commitment & DPDP Act 2023 Alignment',
      'Fintools respects the confidentiality of your financial and personal information. This Privacy Policy explains how we collect, process, store, and safeguard personal data in alignment with India’s Digital Personal Data Protection (DPDP) Act, 2023 and global enterprise data protection principles. For workspace lease records, your organisation acts as the Data Fiduciary / Controller and Fintools acts as the Data Processor.',
    ),
    (
      '2. Information We Collect',
      'We collect only the minimum data necessary to operate your lease accounting workspace:\n'
          '• Account & Identity Data: Work email address, full name, role assignment, and organisation name.\n'
          '• Organisation & Billing Metadata: Legal entity name, CIN, GSTIN, billing address, and Razorpay order/invoice references (Fintools never stores raw credit/debit card numbers or UPI PINs).\n'
          '• Lease & Audit Data: Contract terms, schedules, modification records, approval timestamps, and immutable ICFR audit logs.\n'
          '• Technical Diagnostics: Request IDs, browser session persistence preferences, and error telemetry required for reliability and security.',
    ),
    (
      '3. Purpose Limitation',
      'We process your data exclusively to: (a) compute Ind AS 116 / IFRS 16 / Ind AS 118 schedules, disclosures, and Excel packs; (b) enforce Role-Based Access Control (RBAC), Maker-Checker approvals, and period close locks; (c) issue GST-compliant invoices; and (d) provide requested customer support or product walkthroughs. We never sell personal data or lease financials to advertisers or third-party data brokers.',
    ),
    (
      '4. Multi-Tenant Logical Isolation & Security Controls',
      'Every workspace record in PostgreSQL is strictly scoped by an immutable `tenantId` enforced at the database query layer. Production APIs enforce HTTPS/TLS encryption in transit, Firebase/JWT token verification, strict RBAC middleware on all mutations, HMAC-SHA256 webhook verification, and rate limiting behind load-balanced proxies.',
    ),
    (
      '5. Browser Session Retention & Storage',
      'When you check "Keep me signed in", your browser retains your encrypted authentication session for up to 30 days (with sliding renewal) so page refreshes do not interrupt your accounting close. When unchecked, your session is stored in tab-only `sessionStorage` and clears automatically when the tab closes. Clicking "Sign Out" immediately wipes all local session and workspace cache keys.',
    ),
    (
      '6. Data Retention, Portability & Right to Erasure',
      'You retain full control over your financial data. You may export complete Excel working papers, disclosures, and GL CSVs at any time. Upon written account closure request by your Workspace Admin, we permanently delete tenant records within 30 days, except where statutory GST invoicing records must be retained under Indian tax law.',
    ),
    (
      '7. Sub-Processors & Hosting',
      'Fintools uses vetted enterprise cloud infrastructure for managed PostgreSQL hosting, Firebase Authentication, and Razorpay payment processing. Enterprise customers may request dedicated VPC or India-region private-cloud deployment.',
    ),
    (
      '8. Data Principal Rights & Grievance Redressal',
      'Under the DPDP Act 2023, you have the right to access, correct, update, or request erasure of your personal data, or withdraw consent for marketing communications. To exercise any right or reach our Grievance Officer, please contact us via the Contact page or email privacy@fintools.in. We respond to all privacy inquiries within 5 business days.',
    ),
  ];

  @override
  Widget build(BuildContext context) {
    final width = MediaQuery.sizeOf(context).width;
    final hPad = width < 600 ? 18.0 : (width < 1100 ? 32.0 : 64.0);

    return Scaffold(
      backgroundColor: BrandColors.white,
      body: SingleChildScrollView(
        child: Column(
          children: [
            const WebsiteNavBar(activeRoute: '/privacy'),
            Container(
              width: double.infinity,
              padding: EdgeInsets.symmetric(horizontal: hPad, vertical: 52),
              decoration: const BoxDecoration(
                gradient: BrandColors.subtleHeroBg,
                border: Border(bottom: BorderSide(color: BrandColors.border)),
              ),
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 880),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 4,
                        ),
                        decoration: BoxDecoration(
                          color: BrandColors.emeraldTint,
                          borderRadius: BorderRadius.circular(20),
                        ),
                        child: const Text(
                          'DPDP ACT 2023 ALIGNED · ZERO DATA LOCK-IN',
                          style: TextStyle(
                            color: BrandColors.emerald,
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                            letterSpacing: 0.6,
                          ),
                        ),
                      ),
                      const SizedBox(height: 12),
                      Text(
                        'Privacy Policy',
                        style: TextStyle(
                          fontSize: width < 600 ? 28 : 38,
                          fontWeight: FontWeight.w800,
                          color: BrandColors.textPrimary,
                          letterSpacing: -0.6,
                        ),
                      ),
                      const SizedBox(height: 8),
                      const Text(
                        'Last Updated: December 2026  ·  How Fintools protects your organisation’s lease and identity data',
                        style: TextStyle(
                          color: BrandColors.textMuted,
                          fontSize: 14,
                        ),
                      ),
                      const SizedBox(height: 22),
                      ResponsiveGrid(
                        minItemWidth: 220,
                        spacing: 12,
                        runSpacing: 12,
                        children: const [
                          _PrivacyPill(
                            Icons.lock_outline,
                            'Strict Tenant Isolation',
                          ),
                          _PrivacyPill(
                            Icons.block_outlined,
                            'Zero Data Selling or AI Training',
                          ),
                          _PrivacyPill(
                            Icons.file_download_outlined,
                            '1-Click Full Data Export',
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ),
            Container(
              width: double.infinity,
              padding: EdgeInsets.symmetric(horizontal: hPad, vertical: 48),
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 880),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      ..._sections.map(
                        (s) => Padding(
                          padding: const EdgeInsets.only(bottom: 28),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                s.$1,
                                style: const TextStyle(
                                  fontSize: 18,
                                  fontWeight: FontWeight.w700,
                                  color: BrandColors.textPrimary,
                                ),
                              ),
                              const SizedBox(height: 8),
                              Text(
                                s.$2,
                                style: const TextStyle(
                                  fontSize: 14.5,
                                  color: BrandColors.textBody,
                                  height: 1.65,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.all(22),
                        decoration: BoxDecoration(
                          color: BrandColors.surface,
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(color: BrandColors.border),
                        ),
                        child: Wrap(
                          spacing: 16,
                          runSpacing: 12,
                          alignment: WrapAlignment.spaceBetween,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            const Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'Questions about Data Security or DPDP Compliance?',
                                  style: TextStyle(
                                    fontWeight: FontWeight.w700,
                                    fontSize: 15,
                                    color: BrandColors.textPrimary,
                                  ),
                                ),
                                SizedBox(height: 4),
                                Text(
                                  'Reach our Data Protection & Grievance Officer directly.',
                                  style: TextStyle(
                                    color: BrandColors.textMuted,
                                    fontSize: 13.5,
                                  ),
                                ),
                              ],
                            ),
                            ElevatedButton(
                              onPressed: () => context.go('/contact'),
                              child: const Text('Contact Privacy Team'),
                            ),
                          ],
                        ),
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

class _PrivacyPill extends StatelessWidget {
  final IconData icon;
  final String label;
  const _PrivacyPill(this.icon, this.label);

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: BrandColors.white,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: BrandColors.border),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 17, color: BrandColors.indigo),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              label,
              style: const TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: BrandColors.textPrimary,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
