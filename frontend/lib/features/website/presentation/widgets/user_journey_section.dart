import 'dart:convert';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import '../../../../core/storage/web_storage.dart';
import '../../../../core/widgets/responsive_widgets.dart';

class _JourneyStage {
  final int step;
  final String title;
  final String module;
  final String ownerRole; // 'Preparer', 'Reviewer', 'Auditor', 'Admin'
  final String standardRef;
  final String summary;
  final List<String> actions;
  final String deliverable;
  final IconData icon;
  final Color accent;

  const _JourneyStage({
    required this.step,
    required this.title,
    required this.module,
    required this.ownerRole,
    required this.standardRef,
    required this.summary,
    required this.actions,
    required this.deliverable,
    required this.icon,
    required this.accent,
  });
}

const List<_JourneyStage> _kUserJourneyStages = [
  _JourneyStage(
    step: 1,
    title: 'Workspace Setup & Governance',
    module: 'Settings & Users',
    ownerRole: 'Admin',
    standardRef: 'ICFR · DPDP Isolated',
    summary:
        'Configure legal entity CIN/GSTIN, Financial Year, Ind AS 116 / IFRS 16 default, and invite your team with strict RBAC roles.',
    actions: [
      'Sign in via Email or Google/Microsoft SSO with 30-day session retention',
      'Set entity profile, FY start month (Apr–Mar / Jan–Dec), and base currency',
      'Assign Admin, Reviewer, Preparer & read-only Statutory Auditor seats',
    ],
    deliverable: 'Tenant-isolated workspace ready for Maker-Checker close',
    icon: Icons.admin_panel_settings_outlined,
    accent: Color(0xFF4F46E5),
  ),
  _JourneyStage(
    step: 2,
    title: 'Lease Onboarding & Bulk Excel Import',
    module: 'Lease Contracts',
    ownerRole: 'Preparer',
    standardRef: 'Ind AS 116.5–28 · 109 · 37',
    summary:
        'Add single leases in 2 minutes or upload up to 500 leases in one go using our 3-sheet smart Excel template.',
    actions: [
      'Enter dates (incl. earlier possession date per B43), IBR, escalations or rent slabs',
      'Include Ind AS 109 security deposits, Ind AS 37 ARO, CAM separation, GST & TDS 194-I',
      'Flag eligible Short-Term (≤12m) & Low-Value leases for Straight-Line exemption',
    ],
    deliverable: 'Validated lease register with immutable Day-1 Liability & ROU',
    icon: Icons.upload_file_outlined,
    accent: Color(0xFF4338CA),
  ),
  _JourneyStage(
    step: 3,
    title: 'First-Time Adoption & Mid-Stream Cutover',
    module: 'Transition Tools',
    ownerRole: 'Reviewer',
    standardRef: 'Ind AS 116.C3–C12 · Ind AS 101',
    summary:
        'Adopt Ind AS 116 for the first time or migrate live leases mid-stream from legacy Excel sheets without restating closed years.',
    actions: [
      'Run Modified Retrospective C8(b)(ii), C8(b)(i), Full Retro, or Mid-Stream Cutover',
      'Generate mandatory Para C12 Operating Lease Commitments Reconciliation Bridge',
      'Commit opening carrying balances & Transition Records directly into live portfolio',
    ],
    deliverable: 'Opening RE / DTA transition journals & Para C12 audit bridge',
    icon: Icons.swap_horiz_rounded,
    accent: Color(0xFF3730A3),
  ),
  _JourneyStage(
    step: 4,
    title: 'Amortisation Schedules & Day-2 Amendments',
    module: 'Amortisation & Amendments',
    ownerRole: 'Preparer',
    standardRef: 'Ind AS 116.36–46A · Ind AS 36',
    summary:
        'Review exact compound-IBR schedules and process rent resets, extensions, partial space reductions, impairments, or early exits.',
    actions: [
      'Inspect single-lease, consolidated calendar-month, and Exempt Straight-Line views',
      'Model CPI resets (unchanged IBR) vs contract modifications (revised IBR)',
      'Record early terminations (incl. past dates & penalties) with balanced P&L gain/loss',
    ],
    deliverable: 'Event-sourced schedules with frozen historical audit periods',
    icon: Icons.table_chart_outlined,
    accent: Color(0xFF059669),
  ),
  _JourneyStage(
    step: 5,
    title: 'Maker-Checker Approval & Period Close Lock',
    module: 'Contracts & Settings',
    ownerRole: 'Reviewer',
    standardRef: 'ICFR · Segregation of Duties',
    summary:
        'Enforce four-eyes sign-off before numbers reach financial statements and lock audited quarters against retroactive changes.',
    actions: [
      'Reviewer verifies and approves pending leases (self-approval blocked on server)',
      'Every create, amendment, approval & termination writes to immutable Audit Log',
      'Admin activates ICFR Period Close Lock to freeze closed quarters (HTTP 423 guard)',
    ],
    deliverable: 'ICFR-compliant approved register & locked reporting period',
    icon: Icons.verified_user_outlined,
    accent: Color(0xFF1E293B),
  ),
  _JourneyStage(
    step: 6,
    title: 'Statutory Disclosures & Audit Excel Pack',
    module: 'Disclosures & Reports',
    ownerRole: 'Auditor',
    standardRef: 'Schedule III · Ind AS 118 / IFRS 18 · 12',
    summary:
        'Generate 3-column comparative notes, Ind AS 118 / IFRS 18 Operating vs Financing P&L mapping, and audited MPM EBITDA reconciliations with 100% Excel parity.',
    actions: [
      'Review Asset-Class ROU Roll-Forward, Liability Recon, Maturity & Gross DTA/DTL',
      'Export Ind AS 118 / IFRS 18 P&L Category Map & Pre-Ind AS 116 MPM EBITDA Bridge',
      'Download formula-linked Audit Excel Pack (auto-scales up to 5,000+ leases)',
    ],
    deliverable: 'Board-ready Schedule III Note Pack & Auditor Excel Workbook',
    icon: Icons.summarize_outlined,
    accent: Color(0xFF0F172A),
  ),
  _JourneyStage(
    step: 7,
    title: 'ERP GL Journals & Special Leases Workbench',
    module: 'Journals & Special Leases',
    ownerRole: 'Preparer',
    standardRef: 'B58 · 2024 Para 102A · 61–97',
    summary:
        'Post monthly entries straight into Tally/SAP/Zoho and handle complex subleases, Sale & Leaseback, and Lessor contracts.',
    actions: [
      'Export balanced Day-1 & Monthly GL CSV vouchers with 18% GST & TDS 194-I',
      'Compute Sublease net investment (B58) & Sale & Leaseback 2024 Para 102A gain split',
      'Classify & amortise Finance vs Operating Lessor contracts (Ind AS 116.61–97)',
    ],
    deliverable: 'ERP-ready monthly vouchers & technical accounting memos',
    icon: Icons.receipt_long_outlined,
    accent: Color(0xFF4F46E5),
  ),
];

/// Interactive End-to-End User Journey Document embedded directly on the Homepage,
/// with role filters, full handbook modal, and 1-click printable HTML/PDF download.
class UserJourneySection extends StatefulWidget {
  const UserJourneySection({super.key});

  @override
  State<UserJourneySection> createState() => _UserJourneySectionState();
}

class _UserJourneySectionState extends State<UserJourneySection> {
  String _roleFilter = 'All Roles';

  static const _roles = ['All Roles', 'Admin', 'Preparer', 'Reviewer', 'Auditor'];

  List<_JourneyStage> get _filteredStages {
    if (_roleFilter == 'All Roles') return _kUserJourneyStages;
    return _kUserJourneyStages
        .where(
          (s) =>
              s.ownerRole == _roleFilter ||
              (_roleFilter == 'Auditor' && s.step >= 4 && s.step <= 6),
        )
        .toList();
  }

  void _downloadPrintableGuide() {
    final stagesHtml = _kUserJourneyStages.map((s) {
      final actionsHtml = s.actions.map((a) => '<li>$a</li>').join();
      return '''
      <div class="stage">
        <div class="stage-head">
          <span class="badge">Stage ${s.step}</span>
          <span class="pill">${s.ownerRole}</span>
          <span class="ref">${s.standardRef}</span>
        </div>
        <h3>${s.title} <small>(${s.module})</small></h3>
        <p>${s.summary}</p>
        <ul>$actionsHtml</ul>
        <div class="deliverable"><strong>Output / Deliverable:</strong> ${s.deliverable}</div>
      </div>''';
    }).join('\n');

    final htmlDoc = '''<!DOCTYPE html>
<html lang="en">
<head>
<meta charset="UTF-8" />
<title>Fintools — Ind AS 116 / IFRS 16 End-to-End User Journey Guide</title>
<style>
  body { font-family: -apple-system, BlinkMacSystemFont, "Segoe UI", Roboto, sans-serif; color: #0f172a; max-width: 920px; margin: 0 auto; padding: 36px 28px; line-height: 1.55; }
  .header { border-bottom: 3px solid #4f46e5; padding-bottom: 18px; margin-bottom: 26px; }
  .header h1 { margin: 0 0 6px; font-size: 26px; color: #0f172a; }
  .header p { margin: 0; color: #475569; font-size: 14px; }
  .stage { border: 1px solid #e2e8f0; border-radius: 10px; padding: 16px 20px; margin-bottom: 16px; page-break-inside: avoid; background: #ffffff; }
  .stage-head { display: flex; gap: 8px; flex-wrap: wrap; align-items: center; margin-bottom: 6px; }
  .badge { background: #4f46e5; color: #fff; font-size: 11px; font-weight: 700; padding: 3px 9px; border-radius: 12px; }
  .pill { background: #eef2ff; color: #3730a3; font-size: 11px; font-weight: 700; padding: 3px 9px; border-radius: 12px; }
  .ref { background: #f1f5f9; color: #334155; font-size: 11px; font-weight: 600; padding: 3px 9px; border-radius: 12px; }
  h3 { margin: 6px 0 6px; font-size: 17px; }
  h3 small { color: #64748b; font-weight: 500; font-size: 13px; }
  ul { margin: 8px 0 10px 20px; padding: 0; font-size: 13.5px; color: #334155; }
  li { margin-bottom: 4px; }
  .deliverable { background: #ecfdf5; border-left: 3px solid #10b981; padding: 8px 12px; font-size: 13px; color: #065f46; border-radius: 4px; }
  table { width: 100%; border-collapse: collapse; margin-top: 18px; font-size: 13px; }
  th, td { border: 1px solid #cbd5e1; padding: 9px 12px; text-align: left; }
  th { background: #0f172a; color: #fff; }
  .footer { margin-top: 28px; font-size: 12px; color: #64748b; text-align: center; }
  @media print { body { padding: 12px; } }
</style>
</head>
<body>
  <div class="header">
    <h1>Fintools — Ind AS 116 / IFRS 16 End-to-End User Journey Guide</h1>
    <p>Implementation Playbook for CFOs, Finance Controllers, CA Firms &amp; Statutory Auditors · Print this document (Ctrl+P) to save as PDF.</p>
  </div>
  $stagesHtml
  <h2>Role-Based Access Control (RBAC &amp; ICFR Matrix)</h2>
  <table>
    <thead>
      <tr><th>Role</th><th>Create / Import Leases</th><th>Modify &amp; Terminate</th><th>Approve (Maker-Checker)</th><th>ICFR Period Locks</th><th>View / Export Disclosures</th></tr>
    </thead>
    <tbody>
      <tr><td><strong>Workspace Admin</strong></td><td>Yes</td><td>Yes</td><td>Yes (non-self)</td><td>Yes</td><td>Yes + User &amp; Billing Admin</td></tr>
      <tr><td><strong>Approver / Reviewer</strong></td><td>No</td><td>Review only</td><td>Yes</td><td>Yes</td><td>Yes</td></tr>
      <tr><td><strong>Lease Preparer</strong></td><td>Yes</td><td>Draft / Submit</td><td>No (SoD)</td><td>No</td><td>Yes</td></tr>
      <tr><td><strong>Statutory Auditor</strong></td><td>Read-Only</td><td>Read-Only</td><td>Read-Only</td><td>Read-Only</td><td>Yes (Full Excel &amp; Audit Log)</td></tr>
    </tbody>
  </table>
  <div class="footer">Fintools · Ind AS 116 / IFRS 16 Lease Accounting Platform · Generated from Platform User Journey Documentation</div>
</body>
</html>''';

    triggerBrowserDownload(
      Uint8List.fromList(utf8.encode(htmlDoc)),
      'Fintools_User_Journey_Guide.html',
      'text/html',
    );
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text(
          'Downloaded Fintools_User_Journey_Guide.html — open in browser & press Ctrl+P to save as PDF.',
        ),
        backgroundColor: Color(0xFF10B981),
      ),
    );
  }

  void _openFullDocumentModal(BuildContext context) {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Row(
          children: [
            const Icon(Icons.menu_book_outlined, color: Color(0xFF4F46E5)),
            const SizedBox(width: 10),
            const Expanded(
              child: Text(
                'Fintools Complete User Journey & ICFR Playbook',
                style: TextStyle(fontSize: 17, fontWeight: FontWeight.bold),
              ),
            ),
            TextButton.icon(
              onPressed: _downloadPrintableGuide,
              icon: const Icon(Icons.download_outlined, size: 16),
              label: const Text('Download HTML / PDF'),
            ),
          ],
        ),
        content: SizedBox(
          width: 780,
          height: 540,
          child: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Use this step-by-step operational handbook to onboard your finance team, migrate existing lease trackers, run monthly Ind AS 116 closes, and hand over audit-ready Excel working papers to statutory auditors.',
                  style: TextStyle(
                    fontSize: 13.5,
                    color: Color(0xFF475569),
                    height: 1.5,
                  ),
                ),
                const SizedBox(height: 16),
                ..._kUserJourneyStages.map(
                  (s) => Container(
                    margin: const EdgeInsets.only(bottom: 12),
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: const Color(0xFFF8FAFC),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: const Color(0xFFE2E8F0)),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Wrap(
                          spacing: 8,
                          runSpacing: 6,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 8,
                                vertical: 3,
                              ),
                              decoration: BoxDecoration(
                                color: s.accent,
                                borderRadius: BorderRadius.circular(12),
                              ),
                              child: Text(
                                'Stage ${s.step}',
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 11,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                            ),
                            Text(
                              '${s.title} · ${s.module}',
                              style: const TextStyle(
                                fontWeight: FontWeight.bold,
                                fontSize: 14.5,
                                color: Color(0xFF0F172A),
                              ),
                            ),
                            Text(
                              '(${s.standardRef})',
                              style: const TextStyle(
                                fontSize: 11.5,
                                color: Color(0xFF64748B),
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 6),
                        Text(
                          s.summary,
                          style: const TextStyle(
                            fontSize: 13,
                            color: Color(0xFF334155),
                          ),
                        ),
                        const SizedBox(height: 6),
                        ...s.actions.map(
                          (a) => Padding(
                            padding: const EdgeInsets.only(bottom: 3),
                            child: Text(
                              '• $a',
                              style: const TextStyle(
                                fontSize: 12.5,
                                color: Color(0xFF475569),
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          'Deliverable: ${s.deliverable}',
                          style: const TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                            color: Color(0xFF047857),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Close'),
          ),
          ElevatedButton.icon(
            onPressed: () {
              Navigator.pop(ctx);
              context.go('/login');
            },
            icon: const Icon(Icons.rocket_launch_outlined, size: 16),
            label: const Text('Launch Workspace'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final width = MediaQuery.sizeOf(context).width;
    final hPad = width < 600 ? 18.0 : (width < 1100 ? 32.0 : 64.0);
    final stages = _filteredStages;

    return Container(
      width: double.infinity,
      color: const Color(0xFFF8FAFC),
      padding: EdgeInsets.symmetric(horizontal: hPad, vertical: 72),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 1200),
          child: Column(
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
                decoration: BoxDecoration(
                  color: const Color(0xFFEEF2FF),
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(color: const Color(0xFFC7D2FE)),
                ),
                child: const Text(
                  'PLATFORM USER JOURNEY DOCUMENT · 7-STAGE LIFECYCLE',
                  style: TextStyle(
                    color: Color(0xFF4338CA),
                    fontSize: 11.5,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 0.8,
                  ),
                ),
              ),
              const SizedBox(height: 12),
              Text(
                'End-to-End User Journey: From Lease Deed to Signed Audit Pack',
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: width < 600 ? 25 : 32,
                  fontWeight: FontWeight.w800,
                  color: const Color(0xFF0F172A),
                  letterSpacing: -0.6,
                ),
              ),
              const SizedBox(height: 10),
              const Text(
                'Filter by stakeholder role to see exact responsibilities, Ind AS 116 / IFRS 16 controls, and deliverables across all 7 stages — or download the printable User Journey Guide for your finance & audit teams.',
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 15,
                  color: Color(0xFF64748B),
                  height: 1.55,
                ),
              ),
              const SizedBox(height: 22),

              // Role Filter + Download Handbook Controls
              Wrap(
                spacing: 10,
                runSpacing: 10,
                alignment: WrapAlignment.center,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  ..._roles.map((r) {
                    final active = _roleFilter == r;
                    return ChoiceChip(
                      label: Text(
                        r,
                        style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: active ? FontWeight.w700 : FontWeight.w500,
                          color: active
                              ? const Color(0xFF3730A3)
                              : const Color(0xFF475569),
                        ),
                      ),
                      selected: active,
                      selectedColor: const Color(0xFFEEF2FF),
                      onSelected: (_) => setState(() => _roleFilter = r),
                    );
                  }),
                  const SizedBox(width: 8),
                  OutlinedButton.icon(
                    onPressed: () => _openFullDocumentModal(context),
                    icon: const Icon(Icons.menu_book_outlined, size: 16),
                    label: const Text('Read Full Document'),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: const Color(0xFF0F172A),
                      side: const BorderSide(color: Color(0xFFCBD5E1)),
                    ),
                  ),
                  ElevatedButton.icon(
                    onPressed: _downloadPrintableGuide,
                    icon: const Icon(Icons.download_outlined, size: 16),
                    label: const Text('Download User Journey Guide'),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFF4F46E5),
                      foregroundColor: Colors.white,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 32),

              // Interactive Stage Cards Grid
              ResponsiveGrid(
                minItemWidth: 340,
                spacing: 18,
                runSpacing: 18,
                children: stages.map((s) => _buildStageCard(s)).toList(),
              ),
              const SizedBox(height: 28),

              // Compact Stakeholder RBAC Summary Strip
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(20),
                decoration: BoxDecoration(
                  color: const Color(0xFF0F172A),
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Wrap(
                  spacing: 24,
                  runSpacing: 14,
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    const Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Built-in ICFR Segregation of Duties Across Every Stage',
                          style: TextStyle(
                            color: Colors.white,
                            fontSize: 16,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        SizedBox(height: 4),
                        Text(
                          'Preparers onboard & draft · Reviewers approve & lock periods · Statutory Auditors inspect & export formula-linked Excel packs.',
                          style: TextStyle(
                            color: Color(0xFFCBD5E1),
                            fontSize: 13,
                          ),
                        ),
                      ],
                    ),
                    ElevatedButton.icon(
                      onPressed: () => context.go('/login'),
                      icon: const Icon(Icons.play_arrow_rounded, size: 18),
                      label: const Text('Start Stage 1 in Sandbox'),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xFF10B981),
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 18,
                          vertical: 12,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildStageCard(_JourneyStage s) {
    return Container(
      padding: const EdgeInsets.all(22),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: const Color(0xFFE2E8F0)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                decoration: BoxDecoration(
                  color: s.accent,
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Text(
                  'STAGE ${s.step}',
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 10.5,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 0.4,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: const Color(0xFFF1F5F9),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Text(
                  s.ownerRole,
                  style: const TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    color: Color(0xFF334155),
                  ),
                ),
              ),
              const Spacer(),
              Icon(s.icon, color: s.accent, size: 20),
            ],
          ),
          const SizedBox(height: 12),
          Text(
            s.title,
            style: const TextStyle(
              fontSize: 16.5,
              fontWeight: FontWeight.w800,
              color: Color(0xFF0F172A),
            ),
          ),
          const SizedBox(height: 2),
          Text(
            '${s.module}  ·  ${s.standardRef}',
            style: TextStyle(
              fontSize: 11.5,
              fontWeight: FontWeight.w600,
              color: s.accent,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            s.summary,
            style: const TextStyle(
              fontSize: 13.2,
              color: Color(0xFF475569),
              height: 1.48,
            ),
          ),
          const Divider(height: 20),
          ...s.actions.map(
            (a) => Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(Icons.check_circle, size: 14, color: s.accent),
                  const SizedBox(width: 7),
                  Expanded(
                    child: Text(
                      a,
                      style: const TextStyle(
                        fontSize: 12.4,
                        color: Color(0xFF334155),
                        height: 1.38,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 10),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
            decoration: BoxDecoration(
              color: const Color(0xFFECFDF5),
              borderRadius: BorderRadius.circular(8),
            ),
            child: Text(
              'Deliverable: ${s.deliverable}',
              style: const TextStyle(
                fontSize: 11.8,
                fontWeight: FontWeight.w700,
                color: Color(0xFF047857),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
