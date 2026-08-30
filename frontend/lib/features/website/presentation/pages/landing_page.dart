import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

class LandingPage extends StatelessWidget {
  const LandingPage({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.white,
      body: SingleChildScrollView(
        child: Column(
          children: [
            _buildNavBar(context),
            _buildHeroSection(context),
            _buildFeaturesSection(),
            _buildStatsSection(),
            _buildCTASection(context),
            _buildFooter(),
          ],
        ),
      ),
    );
  }

  Widget _buildNavBar(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 80, vertical: 20),
      decoration: const BoxDecoration(
        border: Border(bottom: BorderSide(color: Color(0xFFF1F5F9))),
      ),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(6),
            decoration: BoxDecoration(
              color: const Color(0xFF4F46E5),
              borderRadius: BorderRadius.circular(6),
            ),
            child: const Icon(Icons.auto_graph, color: Colors.white, size: 18),
          ),
          const SizedBox(width: 10),
          const Text(
            'Fintools',
            style: TextStyle(
              fontSize: 20,
              fontWeight: FontWeight.bold,
              color: Color(0xFF0F172A),
            ),
          ),
          const Spacer(),
          TextButton(
            onPressed: () => context.go('/'),
            child: const Text(
              'Home',
              style: TextStyle(color: Color(0xFF475569)),
            ),
          ),
          TextButton(
            onPressed: () => context.go('/pricing'),
            child: const Text(
              'Pricing',
              style: TextStyle(color: Color(0xFF475569)),
            ),
          ),
          TextButton(
            onPressed: () => context.go('/about'),
            child: const Text(
              'About',
              style: TextStyle(color: Color(0xFF475569)),
            ),
          ),
          const SizedBox(width: 16),
          OutlinedButton(
            onPressed: () => context.go('/login'),
            style: OutlinedButton.styleFrom(
              foregroundColor: const Color(0xFF4F46E5),
              side: const BorderSide(color: Color(0xFFE2E8F0)),
            ),
            child: const Text('Log In'),
          ),
          const SizedBox(width: 8),
          ElevatedButton(
            onPressed: () => context.go('/login'),
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFF4F46E5),
              foregroundColor: Colors.white,
              elevation: 0,
            ),
            child: const Text('Start Free Trial'),
          ),
        ],
      ),
    );
  }

  Widget _buildHeroSection(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 80, vertical: 96),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 6,
                  ),
                  decoration: BoxDecoration(
                    color: const Color(0xFFEEF2FF),
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: const Text(
                    'IFRS 16 / Ind AS 116 Compliant',
                    style: TextStyle(
                      color: Color(0xFF4F46E5),
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                const SizedBox(height: 24),
                const Text(
                  'Automate your\nLease Accounting.',
                  style: TextStyle(
                    fontSize: 56,
                    fontWeight: FontWeight.w800,
                    color: Color(0xFF0F172A),
                    height: 1.1,
                  ),
                ),
                const SizedBox(height: 24),
                const Text(
                  'The complete platform for calculating present values, generating amortization schedules, managing modifications, and exporting audit-ready Excel workbooks — all in one place.',
                  style: TextStyle(
                    fontSize: 18,
                    color: Color(0xFF64748B),
                    height: 1.6,
                  ),
                ),
                const SizedBox(height: 40),
                Row(
                  children: [
                    ElevatedButton(
                      onPressed: () => context.go('/login'),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xFF4F46E5),
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 32,
                          vertical: 20,
                        ),
                        elevation: 0,
                        textStyle: const TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      child: const Text('Start Free Trial →'),
                    ),
                    const SizedBox(width: 16),
                    OutlinedButton(
                      onPressed: () => context.go('/pricing'),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: const Color(0xFF0F172A),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 32,
                          vertical: 20,
                        ),
                        side: const BorderSide(color: Color(0xFFE2E8F0)),
                        textStyle: const TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      child: const Text('View Pricing'),
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(width: 80),
          // Dashboard Preview Card
          Expanded(
            child: Container(
              padding: const EdgeInsets.all(24),
              decoration: BoxDecoration(
                color: const Color(0xFFF8FAFC),
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: const Color(0xFFE2E8F0)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Sample Amortization',
                    style: TextStyle(
                      fontWeight: FontWeight.w600,
                      color: Color(0xFF0F172A),
                      fontSize: 16,
                    ),
                  ),
                  const SizedBox(height: 16),
                  _previewRow(
                    'Period',
                    'Opening',
                    'Payment',
                    'Interest',
                    'Closing',
                    isHeader: true,
                  ),
                  const Divider(color: Color(0xFFE2E8F0)),
                  _previewRow(
                    '1',
                    '₹42,00,000',
                    '₹1,25,000',
                    '₹16,800',
                    '₹40,91,800',
                  ),
                  _previewRow(
                    '2',
                    '₹40,91,800',
                    '₹1,25,000',
                    '₹16,367',
                    '₹39,83,167',
                  ),
                  _previewRow(
                    '3',
                    '₹39,83,167',
                    '₹1,25,000',
                    '₹15,933',
                    '₹38,74,100',
                  ),
                  _previewRow('...', '...', '...', '...', '...'),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _previewRow(
    String p,
    String o,
    String pay,
    String i,
    String c, {
    bool isHeader = false,
  }) {
    final style = TextStyle(
      fontSize: 13,
      color: isHeader ? const Color(0xFF64748B) : const Color(0xFF334155),
      fontWeight: isHeader ? FontWeight.w600 : FontWeight.w400,
    );
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        children: [
          SizedBox(width: 60, child: Text(p, style: style)),
          Expanded(child: Text(o, style: style)),
          Expanded(child: Text(pay, style: style)),
          Expanded(child: Text(i, style: style)),
          Expanded(child: Text(c, style: style)),
        ],
      ),
    );
  }

  Widget _buildFeaturesSection() {
    final features = [
      {
        'icon': Icons.calculate_outlined,
        'title': 'PV Calculations',
        'desc':
            'Accurate present value computations using your Incremental Borrowing Rate.',
      },
      {
        'icon': Icons.table_chart_outlined,
        'title': 'Amortization Schedules',
        'desc':
            'Full EIR-based liability amortization with fractional rounding correction.',
      },
      {
        'icon': Icons.edit_note,
        'title': 'Lease Modifications',
        'desc':
            'Mid-term remeasurement with frozen historicals per Ind AS 116 §45.',
      },
      {
        'icon': Icons.download_outlined,
        'title': 'Excel Export',
        'desc':
            'Download workbooks with live Excel formulas for independent auditor verification.',
      },
      {
        'icon': Icons.security_outlined,
        'title': 'Multi-Tenant Security',
        'desc':
            'Row-Level Security ensures complete data isolation between organizations.',
      },
      {
        'icon': Icons.receipt_long_outlined,
        'title': 'Journal Entries',
        'desc':
            'Auto-generate Debit/Credit entries for initial recognition and periodic unwinding.',
      },
    ];

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 80, vertical: 80),
      color: const Color(0xFFF8FAFC),
      child: Column(
        children: [
          const Text(
            'Built for Compliance',
            style: TextStyle(
              fontSize: 32,
              fontWeight: FontWeight.bold,
              color: Color(0xFF0F172A),
            ),
          ),
          const SizedBox(height: 12),
          const Text(
            'Everything you need to manage lease accounting end-to-end.',
            style: TextStyle(color: Color(0xFF64748B), fontSize: 16),
          ),
          const SizedBox(height: 48),
          Wrap(
            spacing: 24,
            runSpacing: 24,
            children: features
                .map(
                  (f) => SizedBox(
                    width: 360,
                    child: Container(
                      padding: const EdgeInsets.all(24),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: const Color(0xFFE2E8F0)),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Icon(
                            f['icon'] as IconData,
                            color: const Color(0xFF4F46E5),
                            size: 28,
                          ),
                          const SizedBox(height: 16),
                          Text(
                            f['title'] as String,
                            style: const TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.w600,
                              color: Color(0xFF0F172A),
                            ),
                          ),
                          const SizedBox(height: 8),
                          Text(
                            f['desc'] as String,
                            style: const TextStyle(
                              color: Color(0xFF64748B),
                              fontSize: 14,
                              height: 1.5,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                )
                .toList(),
          ),
        ],
      ),
    );
  }

  Widget _buildStatsSection() {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 80, vertical: 64),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceAround,
        children: [
          _stat('500+', 'Leases Processed'),
          _stat('₹200 Cr+', 'ROU Assets Managed'),
          _stat('99.9%', 'Uptime SLA'),
          _stat('< 2s', 'Schedule Generation'),
        ],
      ),
    );
  }

  Widget _stat(String value, String label) {
    return Column(
      children: [
        Text(
          value,
          style: const TextStyle(
            fontSize: 36,
            fontWeight: FontWeight.bold,
            color: Color(0xFF4F46E5),
          ),
        ),
        const SizedBox(height: 8),
        Text(
          label,
          style: const TextStyle(color: Color(0xFF64748B), fontSize: 14),
        ),
      ],
    );
  }

  Widget _buildCTASection(BuildContext context) {
    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 80, vertical: 40),
      padding: const EdgeInsets.symmetric(horizontal: 64, vertical: 56),
      decoration: BoxDecoration(
        color: const Color(0xFF0F172A),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Row(
        children: [
          const Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Ready to automate lease compliance?',
                  style: TextStyle(
                    fontSize: 28,
                    fontWeight: FontWeight.bold,
                    color: Colors.white,
                  ),
                ),
                SizedBox(height: 12),
                Text(
                  'Start your 14-day free trial. No credit card required.',
                  style: TextStyle(color: Color(0xFF94A3B8), fontSize: 16),
                ),
              ],
            ),
          ),
          ElevatedButton(
            onPressed: () => context.go('/login'),
            style: ElevatedButton.styleFrom(
              backgroundColor: Colors.white,
              foregroundColor: const Color(0xFF0F172A),
              padding: const EdgeInsets.symmetric(horizontal: 32, vertical: 20),
              elevation: 0,
            ),
            child: const Text('Get Started Free'),
          ),
        ],
      ),
    );
  }

  Widget _buildFooter() {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 80, vertical: 40),
      decoration: const BoxDecoration(
        border: Border(top: BorderSide(color: Color(0xFFF1F5F9))),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          const Text(
            '© 2026 Fintools. All rights reserved.',
            style: TextStyle(color: Color(0xFF94A3B8), fontSize: 13),
          ),
          Row(
            children: [
              TextButton(
                onPressed: () {},
                child: const Text(
                  'Privacy',
                  style: TextStyle(color: Color(0xFF94A3B8), fontSize: 13),
                ),
              ),
              TextButton(
                onPressed: () {},
                child: const Text(
                  'Terms',
                  style: TextStyle(color: Color(0xFF94A3B8), fontSize: 13),
                ),
              ),
              TextButton(
                onPressed: () {},
                child: const Text(
                  'Contact',
                  style: TextStyle(color: Color(0xFF94A3B8), fontSize: 13),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
