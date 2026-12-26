import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import '../../../../core/theme/app_theme.dart';
import 'website_shared.dart';

class TermsPage extends StatelessWidget {
  const TermsPage({super.key});

  static const _sections = [
    (
      '1. Scope of Platform & Licence Grant',
      'Fintools Technologies ("Fintools", "we", "us") provides a cloud-hosted software-as-a-service platform for lease accounting, amortisation modelling, Schedule III / Ind AS 116 / IFRS 16 / Ind AS 118 / IFRS 18 disclosures, and ERP journal generation. Subject to your active subscription or trial, we grant your organisation a non-exclusive, non-transferable right for authorised users within your tenant workspace to access and use the Platform for internal financial reporting or authorised client advisory engagements.',
    ),
    (
      '2. Accounting Judgment & Statutory Audit Disclaimer',
      'Fintools delivers deterministic calculation schedules, disclosure summaries, and formula-linked Excel working papers aligned with Ind AS 116, IFRS 16, Ind AS 118, IFRS 18, Ind AS 12, Ind AS 109, Ind AS 37, and Schedule III. Management and statutory auditors remain solely responsible for accounting policy elections, incremental borrowing rate (IBR) determination, lease term / extension assessments, impairment assumptions, tax rate selection, and final financial statement sign-off. Use of Fintools does not constitute a statutory audit opinion or formal legal/tax advice.',
    ),
    (
      '3. Workspace Accounts, Roles & ICFR Controls',
      'You are responsible for assigning appropriate Role-Based Access Control (RBAC) seats (Workspace Admin, Approver/Reviewer, Lease Preparer, Statutory Auditor), safeguarding credentials, and reviewing Maker-Checker approvals and ICFR Period Close Locks. You must promptly notify us of any unauthorised access or suspected credential compromise.',
    ),
    (
      '4. Subscriptions, Pricing, GST & Billing',
      'Paid subscriptions are billed monthly or annually in Indian Rupees (INR) plus applicable Goods & Services Tax (18% GST) via Razorpay or approved corporate Purchase Order / NEFT / RTGS invoicing. Annual subscriptions renew unless cancelled prior to the renewal date. Plan upgrades take effect immediately upon payment verification with pro-rated seat and lease quota increases. Fees paid are non-refundable except where required by applicable law or in the event of a verified duplicate charge.',
    ),
    (
      '5. Customer Data Ownership & Zero Vendor Lock-In',
      'All lease agreements, rent slabs, amortisation schedules, modification logs, disclosures, and journal entries uploaded to or generated within your workspace remain the exclusive property of your legal entity ("Customer Data"). We do not sell Customer Data or use it to train third-party models. You may export all schedules, disclosures, and working papers in Excel or CSV format at any time.',
    ),
    (
      '6. Service Availability & Acceptable Use',
      'We design our production infrastructure for high availability using stateless load-balanced replicas, automated health checks, and regular PostgreSQL backups. You agree not to reverse-engineer the platform, attempt cross-tenant access, bypass plan limits or rate limits, or upload malicious payloads.',
    ),
    (
      '7. Confidentiality & Intellectual Property',
      'Each party shall maintain the confidentiality of non-public business, financial, and technical information received from the other party. Fintools retains all right, title, and interest in the platform software, calculation engines, templates, UI design, and documentation.',
    ),
    (
      '8. Limitation of Liability',
      'To the maximum extent permitted by law, neither party shall be liable for indirect, incidental, consequential, or punitive damages, or loss of profits. Fintools’ aggregate cumulative liability arising out of or relating to these Terms shall not exceed the total subscription fees paid by your organisation to Fintools in the twelve (12) months immediately preceding the claim.',
    ),
    (
      '9. Termination & Data Deletion',
      'Either party may terminate a subscription for uncured material breach upon 30 days’ written notice. Upon termination, your organisation will have 30 days to export all Customer Data in Excel/CSV format, after which workspace records will be permanently purged in accordance with our Privacy Policy.',
    ),
    (
      '10. Governing Law & Dispute Resolution',
      'These Terms are governed by and construed in accordance with the laws of India. Any dispute arising out of or relating to these Terms shall be subject to the exclusive jurisdiction of the competent courts in Mumbai / Bengaluru, India, following good-faith executive consultation.',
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
            const WebsiteNavBar(activeRoute: '/terms'),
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
                          color: BrandColors.indigoTint,
                          borderRadius: BorderRadius.circular(20),
                        ),
                        child: const Text(
                          'LEGAL & COMPLIANCE',
                          style: TextStyle(
                            color: BrandColors.indigoDark,
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                            letterSpacing: 0.8,
                          ),
                        ),
                      ),
                      const SizedBox(height: 12),
                      Text(
                        'Terms of Service',
                        style: TextStyle(
                          fontSize: width < 600 ? 28 : 38,
                          fontWeight: FontWeight.w800,
                          color: BrandColors.textPrimary,
                          letterSpacing: -0.6,
                        ),
                      ),
                      const SizedBox(height: 8),
                      const Text(
                        'Effective Date: December 2026  ·  Applies to Fintools Ind AS 116 / IFRS 16 / Ind AS 118 SaaS Platform',
                        style: TextStyle(
                          color: BrandColors.textMuted,
                          fontSize: 14,
                        ),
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
                                  'Need an Enterprise MSA or Custom Data Processing Agreement?',
                                  style: TextStyle(
                                    fontWeight: FontWeight.w700,
                                    fontSize: 15,
                                    color: BrandColors.textPrimary,
                                  ),
                                ),
                                SizedBox(height: 4),
                                Text(
                                  'Our legal and finance onboarding teams support custom corporate POs & DPAs.',
                                  style: TextStyle(
                                    color: BrandColors.textMuted,
                                    fontSize: 13.5,
                                  ),
                                ),
                              ],
                            ),
                            ElevatedButton(
                              onPressed: () => context.go('/contact'),
                              child: const Text('Contact Legal & Sales'),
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
