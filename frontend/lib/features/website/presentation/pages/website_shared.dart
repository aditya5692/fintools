import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:http/http.dart' as http;
import '../../../../core/config/api_config.dart';

String get _websiteApiBase => apiBaseUrl;

/// Responsive top navigation bar shared across Landing, Pricing, and About pages.
class WebsiteNavBar extends StatelessWidget {
  final String activeRoute;

  const WebsiteNavBar({super.key, required this.activeRoute});

  @override
  Widget build(BuildContext context) {
    final width = MediaQuery.sizeOf(context).width;
    final isCompact = width < 820;
    final hPad = width < 600 ? 18.0 : (width < 1100 ? 32.0 : 64.0);

    return Container(
      width: double.infinity,
      padding: EdgeInsets.symmetric(horizontal: hPad, vertical: 16),
      decoration: const BoxDecoration(
        color: Colors.white,
        border: Border(bottom: BorderSide(color: Color(0xFFE2E8F0))),
      ),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 1200),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              InkWell(
                onTap: () => context.go('/'),
                borderRadius: BorderRadius.circular(8),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      padding: const EdgeInsets.all(8),
                      decoration: BoxDecoration(
                        color: const Color(0xFF4F46E5),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: const Icon(
                        Icons.auto_graph,
                        color: Colors.white,
                        size: 20,
                      ),
                    ),
                    const SizedBox(width: 10),
                    const Text(
                      'Fintools',
                      style: TextStyle(
                        fontSize: 20,
                        fontWeight: FontWeight.w800,
                        color: Color(0xFF0F172A),
                        letterSpacing: -0.4,
                      ),
                    ),
                  ],
                ),
              ),
              if (!isCompact) ...[
                Row(
                  children: [
                    _navLink(context, 'Platform', '/', activeRoute == '/'),
                    const SizedBox(width: 28),
                    _navLink(
                      context,
                      'Pricing',
                      '/pricing',
                      activeRoute == '/pricing',
                    ),
                    const SizedBox(width: 28),
                    _navLink(
                      context,
                      'About & Standards',
                      '/about',
                      activeRoute == '/about',
                    ),
                  ],
                ),
                Row(
                  children: [
                    TextButton(
                      onPressed: () => context.go('/login'),
                      style: TextButton.styleFrom(
                        foregroundColor: const Color(0xFF334155),
                      ),
                      child: const Text(
                        'Sign In',
                        style: TextStyle(fontWeight: FontWeight.w600),
                      ),
                    ),
                    const SizedBox(width: 10),
                    ElevatedButton(
                      onPressed: () =>
                          showDemoRequestDialog(context, source: 'navbar'),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xFF4F46E5),
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 18,
                          vertical: 12,
                        ),
                      ),
                      child: const Text('Book Live Demo'),
                    ),
                  ],
                ),
              ] else
                Row(
                  children: [
                    ElevatedButton(
                      onPressed: () => context.go('/login'),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xFF4F46E5),
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 10,
                        ),
                      ),
                      child: const Text(
                        'Launch App',
                        style: TextStyle(fontSize: 13),
                      ),
                    ),
                    const SizedBox(width: 4),
                    PopupMenuButton<String>(
                      icon: const Icon(Icons.menu, color: Color(0xFF0F172A)),
                      onSelected: (val) {
                        if (val == 'demo') {
                          showDemoRequestDialog(context, source: 'mobile_menu');
                        } else {
                          context.go(val);
                        }
                      },
                      itemBuilder: (_) => const [
                        PopupMenuItem(value: '/', child: Text('Platform Home')),
                        PopupMenuItem(value: '/pricing', child: Text('Pricing')),
                        PopupMenuItem(
                          value: '/about',
                          child: Text('About & Standards'),
                        ),
                        PopupMenuItem(
                          value: 'demo',
                          child: Text('Book Live Demo'),
                        ),
                      ],
                    ),
                  ],
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _navLink(
    BuildContext context,
    String label,
    String route,
    bool active,
  ) {
    return InkWell(
      onTap: () => context.go(route),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 14.5,
          fontWeight: active ? FontWeight.w700 : FontWeight.w500,
          color: active ? const Color(0xFF4F46E5) : const Color(0xFF475569),
        ),
      ),
    );
  }
}

/// Responsive footer with working Privacy Policy, Terms of Service, and Contact dialogs.
class WebsiteFooter extends StatelessWidget {
  const WebsiteFooter({super.key});

  @override
  Widget build(BuildContext context) {
    final width = MediaQuery.sizeOf(context).width;
    final hPad = width < 600 ? 18.0 : (width < 1100 ? 32.0 : 64.0);

    return Container(
      width: double.infinity,
      color: const Color(0xFF0F172A),
      padding: EdgeInsets.symmetric(horizontal: hPad, vertical: 36),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 1200),
          child: Wrap(
            spacing: 24,
            runSpacing: 16,
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    padding: const EdgeInsets.all(6),
                    decoration: BoxDecoration(
                      color: const Color(0xFF4F46E5),
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: const Icon(
                      Icons.auto_graph,
                      color: Colors.white,
                      size: 16,
                    ),
                  ),
                  const SizedBox(width: 10),
                  const Text(
                    'Fintools · Ind AS 116 & IFRS 16 Lease Accounting Engine',
                    style: TextStyle(
                      color: Color(0xFFCBD5E1),
                      fontSize: 13.5,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ],
              ),
              Wrap(
                spacing: 20,
                runSpacing: 8,
                children: [
                  _footerBtn(
                    'Privacy Policy (DPDP)',
                    () => _showLegalDialog(
                      context,
                      'Privacy Policy (India DPDP Act 2023 Aligned)',
                      '1. Data Ownership: All lease agreements, schedules, financial disclosures, and journal entries entered into Fintools belong exclusively to your legal entity.\n\n'
                          '2. Tenant Isolation: Each organisation workspace is logically scoped by tenantId across all database queries and exports.\n\n'
                          '3. Purpose Limitation: We process work email, organisation metadata, and lease financial parameters solely to deliver Ind AS 116 / IFRS 16 calculations, audit logs, and GST billing.\n\n'
                          '4. Retention & Deletion: Customers may export all schedules/working papers in Excel/CSV format at any time and request full workspace deletion upon termination.',
                    ),
                  ),
                  _footerBtn(
                    'Terms of Service',
                    () => _showLegalDialog(
                      context,
                      'Terms of Service & Accounting Disclaimer',
                      '1. Software Tooling: Fintools provides automated calculation schedules, disclosure summaries, and journal templates aligned with Ind AS 116 and IFRS 16.\n\n'
                          '2. Professional Judgment: Management and statutory auditors remain responsible for lease classification judgments, IBR determination, renewal probability assessments, and final financial statement sign-off.\n\n'
                          '3. Billing & GST: Paid plans are billed monthly or annually in INR plus applicable 18% GST. Annual Purchase Orders and CA firm multi-entity licenses are supported.\n\n'
                          '4. Availability & Support: Production workspaces include scheduled backups and priority email/call support during Indian statutory audit quarters.',
                    ),
                  ),
                  _footerBtn(
                    'Contact / Request Pilot',
                    () => showDemoRequestDialog(context, source: 'footer'),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _footerBtn(String label, VoidCallback onTap) {
    return InkWell(
      onTap: onTap,
      child: Text(
        label,
        style: const TextStyle(color: Color(0xFF94A3B8), fontSize: 13),
      ),
    );
  }
}

void _showLegalDialog(BuildContext context, String title, String body) {
  showDialog(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(title, style: const TextStyle(fontSize: 18)),
      content: SizedBox(
        width: 520,
        child: SingleChildScrollView(
          child: Text(
            body,
            style: const TextStyle(
              fontSize: 14,
              color: Color(0xFF334155),
              height: 1.6,
            ),
          ),
        ),
      ),
      actions: [
        ElevatedButton(
          onPressed: () => Navigator.pop(ctx),
          child: const Text('Close'),
        ),
      ],
    ),
  );
}

/// Interactive Lead Capture / Book Demo Modal wired to `POST /api/leads`.
void showDemoRequestDialog(BuildContext context, {String source = 'website'}) {
  final nameCtrl = TextEditingController();
  final emailCtrl = TextEditingController();
  final companyCtrl = TextEditingController();
  final phoneCtrl = TextEditingController();
  final notesCtrl = TextEditingController();
  String leaseBand = '10 - 50 leases';
  bool submitting = false;
  String? errorMsg;

  showDialog(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setDialogState) => AlertDialog(
        title: const Row(
          children: [
            Icon(Icons.calendar_month_outlined, color: Color(0xFF4F46E5)),
            SizedBox(width: 10),
            Expanded(
              child: Text(
                'Book a 15-Min Ind AS 116 Walkthrough',
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
              ),
            ),
          ],
        ),
        content: SizedBox(
          width: 460,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Share your details for a live demo using one of your actual lease agreements or to request Founding Partner pilot access.',
                  style: TextStyle(
                    fontSize: 13,
                    color: Color(0xFF64748B),
                    height: 1.45,
                  ),
                ),
                const SizedBox(height: 16),
                if (errorMsg != null)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: Text(
                      errorMsg!,
                      style: const TextStyle(
                        color: Color(0xFFDC2626),
                        fontSize: 12.5,
                      ),
                    ),
                  ),
                TextField(
                  controller: nameCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Full Name *',
                    hintText: 'e.g. CA Rohan Mehta',
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: emailCtrl,
                  keyboardType: TextInputType.emailAddress,
                  decoration: const InputDecoration(
                    labelText: 'Work Email *',
                    hintText: 'rohan@company.com',
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: companyCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Company / CA Firm Name *',
                    hintText: 'e.g. Mehta & Associates LLP',
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: phoneCtrl,
                  keyboardType: TextInputType.phone,
                  decoration: const InputDecoration(
                    labelText: 'Phone / WhatsApp (Optional)',
                    hintText: '+91 98XXX XXXXX',
                  ),
                ),
                const SizedBox(height: 12),
                DropdownButtonFormField<String>(
                  initialValue: leaseBand,
                  decoration: const InputDecoration(
                    labelText: 'Active Lease Portfolio Size',
                  ),
                  items: const [
                    DropdownMenuItem(
                      value: '1 - 10 leases',
                      child: Text('1 - 10 leases'),
                    ),
                    DropdownMenuItem(
                      value: '10 - 50 leases',
                      child: Text('10 - 50 leases'),
                    ),
                    DropdownMenuItem(
                      value: '50 - 150 leases',
                      child: Text('50 - 150 leases'),
                    ),
                    DropdownMenuItem(
                      value: '150+ leases / Multi-Entity',
                      child: Text('150+ leases / Multi-Entity'),
                    ),
                    DropdownMenuItem(
                      value: 'CA Firm (Multiple Clients)',
                      child: Text('CA Firm (Multiple Clients)'),
                    ),
                  ],
                  onChanged: (v) {
                    if (v != null) setDialogState(() => leaseBand = v);
                  },
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: notesCtrl,
                  maxLines: 2,
                  decoration: const InputDecoration(
                    labelText: 'What are you trying to solve? (Optional)',
                    hintText:
                        'e.g. FY26 audit disclosures, Tally journals, SLB 102A, rent escalations',
                  ),
                ),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: submitting ? null : () => Navigator.pop(ctx),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            onPressed: submitting
                ? null
                : () async {
                    final name = nameCtrl.text.trim();
                    final email = emailCtrl.text.trim();
                    final company = companyCtrl.text.trim();
                    if (name.isEmpty ||
                        !email.contains('@') ||
                        company.isEmpty) {
                      setDialogState(
                        () => errorMsg =
                            'Please fill Name, valid Work Email, and Company.',
                      );
                      return;
                    }
                    setDialogState(() {
                      submitting = true;
                      errorMsg = null;
                    });
                    bool savedToDb = false;
                    try {
                      final res = await http
                          .post(
                            Uri.parse('$_websiteApiBase/api/leads'),
                            headers: {'Content-Type': 'application/json'},
                            body: jsonEncode({
                              'name': name,
                              'email': email,
                              'company': company,
                              'phone': phoneCtrl.text.trim(),
                              'leaseCountBand': leaseBand,
                              'notes': notesCtrl.text.trim(),
                              'source': source,
                            }),
                          )
                          .timeout(const Duration(seconds: 6));
                      savedToDb =
                          res.statusCode == 200 || res.statusCode == 201;
                    } catch (_) {
                      savedToDb = false;
                    }
                    if (ctx.mounted) Navigator.pop(ctx);
                    if (context.mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(
                          content: Text(
                            savedToDb
                                ? 'Demo request received! We will reach out to $email within 1 business day.'
                                : 'Request noted for $email. You can also explore the interactive sandbox immediately via Sign In.',
                          ),
                          backgroundColor: const Color(0xFF10B981),
                        ),
                      );
                    }
                  },
            child: Text(submitting ? 'Submitting...' : 'Request Demo'),
          ),
        ],
      ),
    ),
  );
}
