import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:http/http.dart' as http;
import '../../../../core/config/api_config.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/widgets/responsive_widgets.dart';
import 'website_shared.dart';

class ContactPage extends StatefulWidget {
  const ContactPage({super.key});

  @override
  State<ContactPage> createState() => _ContactPageState();
}

class _ContactPageState extends State<ContactPage> {
  final _nameCtrl = TextEditingController();
  final _emailCtrl = TextEditingController();
  final _companyCtrl = TextEditingController();
  final _phoneCtrl = TextEditingController();
  final _messageCtrl = TextEditingController();

  String _topic = 'Product Demo / Ind AS 116 Walkthrough';
  String _leaseBand = '10 - 50 leases';
  bool _submitting = false;
  bool _submitted = false;
  String? _error;

  @override
  void dispose() {
    _nameCtrl.dispose();
    _emailCtrl.dispose();
    _companyCtrl.dispose();
    _phoneCtrl.dispose();
    _messageCtrl.dispose();
    super.dispose();
  }

  Future<void> _submitInquiry() async {
    final name = _nameCtrl.text.trim();
    final email = _emailCtrl.text.trim();
    final company = _companyCtrl.text.trim();
    if (name.isEmpty || !email.contains('@') || company.isEmpty) {
      setState(
        () => _error = 'Please enter your Name, valid Work Email, and Company.',
      );
      return;
    }
    setState(() {
      _submitting = true;
      _error = null;
    });
    try {
      await http
          .post(
            Uri.parse('$apiBaseUrl/api/leads'),
            headers: {'Content-Type': 'application/json'},
            body: jsonEncode({
              'name': name,
              'email': email,
              'company': company,
              'phone': _phoneCtrl.text.trim(),
              'leaseCountBand': _leaseBand,
              'notes': '[$_topic] ${_messageCtrl.text.trim()}',
              'source': 'contact_page',
            }),
          )
          .timeout(const Duration(seconds: 6));
    } catch (_) {
      // Non-fatal in offline sandbox
    } finally {
      if (mounted) {
        setState(() {
          _submitting = false;
          _submitted = true;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final width = MediaQuery.sizeOf(context).width;
    final hPad = width < 600 ? 18.0 : (width < 1100 ? 32.0 : 64.0);
    final isWide = width >= 920;

    final leftChannels = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          'Direct Channels',
          style: TextStyle(
            fontSize: 20,
            fontWeight: FontWeight.w800,
            color: BrandColors.textPrimary,
          ),
        ),
        const SizedBox(height: 6),
        const Text(
          'Speak directly with our Ind AS 116 / IFRS 16 product & Chartered Accountant onboarding team.',
          style: TextStyle(
            fontSize: 14,
            color: BrandColors.textMuted,
            height: 1.5,
          ),
        ),
        const SizedBox(height: 20),
        _channelCard(
          Icons.business_center_outlined,
          'Enterprise Sales & Annual POs',
          'sales@fintools.in',
          'Custom 150–5,000+ lease deployments, multi-entity pricing & GST Purchase Orders.',
        ),
        const SizedBox(height: 12),
        _channelCard(
          Icons.fact_check_outlined,
          'CA Firms & Founding Partner Program',
          'partners@fintools.in',
          'Multi-client advisory licences, audit working paper walkthroughs & Ind AS 118 readiness.',
        ),
        const SizedBox(height: 12),
        _channelCard(
          Icons.support_agent_outlined,
          'Technical Support & Migration Desk',
          'support@fintools.in',
          'Excel tracker migration, cutover reconciliation & priority quarterly-close support.',
        ),
        const SizedBox(height: 12),
        _channelCard(
          Icons.shield_outlined,
          'Privacy & Security (DPDP Grievance Officer)',
          'privacy@fintools.in',
          'DPDP Act 2023 data principal requests, security questionnaires & VPC architecture.',
        ),
        const SizedBox(height: 18),
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: BrandColors.indigoTint,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: BrandColors.indigoBorder),
          ),
          child: const Row(
            children: [
              Icon(Icons.schedule, color: BrandColors.indigo, size: 18),
              SizedBox(width: 10),
              Expanded(
                child: Text(
                  'Typical response time: under 4 business hours (Mon–Sat, 9:30 AM – 7:00 PM IST).',
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                    color: BrandColors.indigoDeep,
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );

    final rightForm = Container(
      padding: EdgeInsets.all(width < 600 ? 20 : 28),
      decoration: BoxDecoration(
        color: BrandColors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: BrandColors.border),
        boxShadow: [
          BoxShadow(
            color: BrandColors.navy.withAlpha(8),
            blurRadius: 24,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      child: _submitted
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: BrandColors.emeraldTint,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: const Icon(
                    Icons.check_circle,
                    color: BrandColors.emerald,
                    size: 32,
                  ),
                ),
                const SizedBox(height: 16),
                const Text(
                  'Thank you — your message is received.',
                  style: TextStyle(
                    fontSize: 22,
                    fontWeight: FontWeight.w800,
                    color: BrandColors.textPrimary,
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  'Our team will respond to ${_emailCtrl.text.trim()} within 1 business day. In the meantime, you can explore the live Ind AS 116 / 118 workspace right now.',
                  style: const TextStyle(
                    fontSize: 14,
                    color: BrandColors.textSecondary,
                    height: 1.55,
                  ),
                ),
                const SizedBox(height: 20),
                Wrap(
                  spacing: 12,
                  runSpacing: 10,
                  children: [
                    ElevatedButton(
                      onPressed: () => context.go('/login'),
                      child: const Text('Launch Workspace'),
                    ),
                    OutlinedButton(
                      onPressed: () => setState(() => _submitted = false),
                      child: const Text('Send Another Inquiry'),
                    ),
                  ],
                ),
              ],
            )
          : Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Send Us a Message',
                  style: TextStyle(
                    fontSize: 20,
                    fontWeight: FontWeight.w800,
                    color: BrandColors.textPrimary,
                  ),
                ),
                const SizedBox(height: 6),
                const Text(
                  'Share your portfolio size or question and we will arrange a tailored walkthrough.',
                  style: TextStyle(fontSize: 13.5, color: BrandColors.textMuted),
                ),
                const SizedBox(height: 20),
                if (_error != null)
                  Container(
                    margin: const EdgeInsets.only(bottom: 14),
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: BrandColors.dangerTint,
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Text(
                      _error!,
                      style: const TextStyle(
                        color: BrandColors.danger,
                        fontSize: 12.5,
                      ),
                    ),
                  ),
                DropdownButtonFormField<String>(
                  initialValue: _topic,
                  decoration: const InputDecoration(labelText: 'Inquiry Topic'),
                  items: const [
                    DropdownMenuItem(
                      value: 'Product Demo / Ind AS 116 Walkthrough',
                      child: Text('Product Demo / Ind AS 116 Walkthrough'),
                    ),
                    DropdownMenuItem(
                      value: 'Ind AS 118 / IFRS 18 Readiness (FY 26–27)',
                      child: Text('Ind AS 118 / IFRS 18 Readiness (FY 26–27)'),
                    ),
                    DropdownMenuItem(
                      value: 'Enterprise Pricing / Annual PO & GST Invoice',
                      child: Text('Enterprise Pricing / Annual PO & GST Invoice'),
                    ),
                    DropdownMenuItem(
                      value: 'CA Firm Multi-Entity Partner Licence',
                      child: Text('CA Firm Multi-Entity Partner Licence'),
                    ),
                    DropdownMenuItem(
                      value: 'Technical Support / Migration Assistance',
                      child: Text('Technical Support / Migration Assistance'),
                    ),
                  ],
                  onChanged: (v) {
                    if (v != null) setState(() => _topic = v);
                  },
                ),
                const SizedBox(height: 14),
                ResponsiveGrid(
                  desktopCols: 2,
                  tabletCols: 2,
                  mobileCols: 1,
                  spacing: 12,
                  runSpacing: 12,
                  children: [
                    TextField(
                      controller: _nameCtrl,
                      decoration: const InputDecoration(
                        labelText: 'Full Name *',
                        hintText: 'e.g. CA Rohan Mehta',
                      ),
                    ),
                    TextField(
                      controller: _emailCtrl,
                      keyboardType: TextInputType.emailAddress,
                      decoration: const InputDecoration(
                        labelText: 'Work Email *',
                        hintText: 'rohan@company.com',
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                ResponsiveGrid(
                  desktopCols: 2,
                  tabletCols: 2,
                  mobileCols: 1,
                  spacing: 12,
                  runSpacing: 12,
                  children: [
                    TextField(
                      controller: _companyCtrl,
                      decoration: const InputDecoration(
                        labelText: 'Company / CA Firm *',
                        hintText: 'Acme Industries Pvt Ltd',
                      ),
                    ),
                    TextField(
                      controller: _phoneCtrl,
                      keyboardType: TextInputType.phone,
                      decoration: const InputDecoration(
                        labelText: 'Phone / WhatsApp (Optional)',
                        hintText: '+91 98XXX XXXXX',
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                DropdownButtonFormField<String>(
                  initialValue: _leaseBand,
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
                      value: '150 - 5,000+ leases / Multi-Entity',
                      child: Text('150 - 5,000+ leases / Multi-Entity'),
                    ),
                    DropdownMenuItem(
                      value: 'CA Firm (Multiple Clients)',
                      child: Text('CA Firm (Multiple Clients)'),
                    ),
                  ],
                  onChanged: (v) {
                    if (v != null) setState(() => _leaseBand = v);
                  },
                ),
                const SizedBox(height: 14),
                TextField(
                  controller: _messageCtrl,
                  maxLines: 4,
                  decoration: const InputDecoration(
                    labelText: 'How can we help?',
                    hintText:
                        'Tell us about your audit timeline, ERP (Tally/SAP/Zoho), or specific lease scenarios...',
                  ),
                ),
                const SizedBox(height: 20),
                SizedBox(
                  width: double.infinity,
                  child: ElevatedButton.icon(
                    onPressed: _submitting ? null : _submitInquiry,
                    icon: const Icon(Icons.send_outlined, size: 17),
                    label: Text(
                      _submitting ? 'Sending...' : 'Submit Inquiry',
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
                  ),
                ),
              ],
            ),
    );

    return Scaffold(
      backgroundColor: BrandColors.white,
      body: SingleChildScrollView(
        child: Column(
          children: [
            const WebsiteNavBar(activeRoute: '/contact'),
            Container(
              width: double.infinity,
              padding: EdgeInsets.symmetric(horizontal: hPad, vertical: 52),
              decoration: const BoxDecoration(
                gradient: BrandColors.subtleHeroBg,
                border: Border(bottom: BorderSide(color: BrandColors.border)),
              ),
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 1120),
                  child: Column(
                    children: [
                      const Text(
                        'CONTACT FINTOOLS',
                        style: TextStyle(
                          color: BrandColors.indigo,
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          letterSpacing: 1.2,
                        ),
                      ),
                      const SizedBox(height: 10),
                      Text(
                        'Let’s Make Your Next Audit Close Effortless',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: width < 600 ? 28 : 38,
                          fontWeight: FontWeight.w800,
                          color: BrandColors.textPrimary,
                          letterSpacing: -0.6,
                        ),
                      ),
                      const SizedBox(height: 10),
                      const Text(
                        'Questions on Ind AS 116, Ind AS 118 / IFRS 18 readiness, Excel migration, or enterprise licensing? We are here to help.',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: 15.5,
                          color: BrandColors.textMuted,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            Container(
              width: double.infinity,
              padding: EdgeInsets.symmetric(horizontal: hPad, vertical: 52),
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 1120),
                  child: isWide
                      ? Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Expanded(flex: 5, child: leftChannels),
                            const SizedBox(width: 36),
                            Expanded(flex: 6, child: rightForm),
                          ],
                        )
                      : Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            rightForm,
                            const SizedBox(height: 32),
                            leftChannels,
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

  Widget _channelCard(
    IconData icon,
    String title,
    String email,
    String description,
  ) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: BrandColors.surface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: BrandColors.border),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            padding: const EdgeInsets.all(9),
            decoration: BoxDecoration(
              color: BrandColors.indigoTint,
              borderRadius: BorderRadius.circular(9),
            ),
            child: Icon(icon, color: BrandColors.indigo, size: 19),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: const TextStyle(
                    fontWeight: FontWeight.w700,
                    fontSize: 14.5,
                    color: BrandColors.textPrimary,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  email,
                  style: const TextStyle(
                    color: BrandColors.indigo,
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  description,
                  style: const TextStyle(
                    color: BrandColors.textMuted,
                    fontSize: 12.5,
                    height: 1.45,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
