import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

class AboutPage extends StatelessWidget {
  const AboutPage({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.white,
      body: SingleChildScrollView(
        child: Column(
          children: [
            _buildNavBar(context),
            _buildHero(),
            _buildValues(),
            _buildCompliance(),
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
              style: TextStyle(
                color: Color(0xFF4F46E5),
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          const SizedBox(width: 16),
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

  Widget _buildHero() {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 80, vertical: 80),
      child: Column(
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
            decoration: BoxDecoration(
              color: const Color(0xFFEEF2FF),
              borderRadius: BorderRadius.circular(20),
            ),
            child: const Text(
              'About Fintools',
              style: TextStyle(
                color: Color(0xFF4F46E5),
                fontSize: 13,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          const SizedBox(height: 24),
          const Text(
            'Bringing Precision to\nLease Accounting',
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 48,
              fontWeight: FontWeight.w800,
              color: Color(0xFF0F172A),
              height: 1.1,
            ),
          ),
          const SizedBox(height: 24),
          const SizedBox(
            width: 700,
            child: Text(
              'Fintools was built by Chartered Accountants and engineers who believe that IFRS 16 / Ind AS 116 compliance should not require manual spreadsheets, error-prone formulas, or expensive legacy ERPs. We are building the most precise, transparent, and accessible lease accounting engine available.',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 18,
                color: Color(0xFF64748B),
                height: 1.6,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildValues() {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 80, vertical: 64),
      color: const Color(0xFFF8FAFC),
      child: Column(
        children: [
          const Text(
            'Why Fintools?',
            style: TextStyle(
              fontSize: 32,
              fontWeight: FontWeight.bold,
              color: Color(0xFF0F172A),
            ),
          ),
          const SizedBox(height: 48),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _valueCard(
                Icons.verified_outlined,
                'Audit-Ready Output',
                'Every schedule can be exported as an Excel workbook with fully linked formulas, enabling auditors to independently verify every calculation without relying on the software.',
              ),
              const SizedBox(width: 24),
              _valueCard(
                Icons.speed_outlined,
                'Enterprise Performance',
                'Generate full amortization schedules for portfolios of 500+ leases in under 2 seconds. Built on Fastify for minimal resource consumption.',
              ),
              const SizedBox(width: 24),
              _valueCard(
                Icons.lock_outline,
                'Zero Trust',
                'PostgreSQL Row-Level Security enforces complete tenant data isolation at the database layer. Your data is never accessible by other organizations.',
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _valueCard(IconData icon, String title, String desc) {
    return Expanded(
      child: Container(
        padding: const EdgeInsets.all(32),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: const Color(0xFFE2E8F0)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(icon, color: const Color(0xFF4F46E5), size: 32),
            const SizedBox(height: 20),
            Text(
              title,
              style: const TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.bold,
                color: Color(0xFF0F172A),
              ),
            ),
            const SizedBox(height: 12),
            Text(
              desc,
              style: const TextStyle(
                color: Color(0xFF64748B),
                fontSize: 14,
                height: 1.6,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildCompliance() {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 80, vertical: 64),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Standards We Comply With',
                  style: TextStyle(
                    fontSize: 28,
                    fontWeight: FontWeight.bold,
                    color: Color(0xFF0F172A),
                  ),
                ),
                const SizedBox(height: 24),
                _complianceItem('IFRS 16 — Leases (International)'),
                _complianceItem('Ind AS 116 — Leases (India)'),
                _complianceItem('ASC 842 — Leases (US GAAP) — Roadmap'),
              ],
            ),
          ),
          const SizedBox(width: 80),
          Expanded(
            child: Container(
              padding: const EdgeInsets.all(32),
              decoration: BoxDecoration(
                color: const Color(0xFFF8FAFC),
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: const Color(0xFFE2E8F0)),
              ),
              child: const Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Our Engine Covers:',
                    style: TextStyle(
                      fontWeight: FontWeight.w600,
                      color: Color(0xFF0F172A),
                      fontSize: 16,
                    ),
                  ),
                  SizedBox(height: 16),
                  Text(
                    '• Initial recognition (PV of lease payments)\n• Subsequent measurement (EIR unwinding)\n• Lease modifications (Ind AS 116 §§39-46)\n• Termination and impairment\n• Disclosure note preparation (roadmap)',
                    style: TextStyle(
                      color: Color(0xFF475569),
                      height: 1.8,
                      fontSize: 14,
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

  Widget _complianceItem(String text) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: Row(
        children: [
          const Icon(Icons.check_circle, color: Color(0xFF10B981), size: 20),
          const SizedBox(width: 12),
          Text(
            text,
            style: const TextStyle(color: Color(0xFF334155), fontSize: 16),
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
      child: const Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(
            '© 2026 Fintools. All rights reserved.',
            style: TextStyle(color: Color(0xFF94A3B8), fontSize: 13),
          ),
        ],
      ),
    );
  }
}
