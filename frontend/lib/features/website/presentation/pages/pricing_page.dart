import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

class PricingPage extends StatelessWidget {
  const PricingPage({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.white,
      body: SingleChildScrollView(
        child: Column(
          children: [
            _buildNavBar(context),
            _buildHeader(),
            _buildPricingCards(context),
            _buildComparisonTable(),
            _buildAddOns(),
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
              style: TextStyle(
                color: Color(0xFF4F46E5),
                fontWeight: FontWeight.w600,
              ),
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

  Widget _buildHeader() {
    return const Padding(
      padding: EdgeInsets.symmetric(vertical: 64),
      child: Column(
        children: [
          Text(
            'Simple, Transparent Pricing',
            style: TextStyle(
              fontSize: 40,
              fontWeight: FontWeight.bold,
              color: Color(0xFF0F172A),
            ),
          ),
          SizedBox(height: 12),
          Text(
            'Choose the plan that scales with your organization.',
            style: TextStyle(color: Color(0xFF64748B), fontSize: 18),
          ),
        ],
      ),
    );
  }

  Widget _buildPricingCards(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 80),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _PricingCard(
            tier: 'Starter',
            price: '₹999',
            period: '/month',
            description:
                'For small businesses getting started with Ind AS 116 compliance.',
            features: const [
              'Up to 10 leases',
              '1 user',
              'Basic amortization',
              'Email support',
            ],
            ctaText: 'Start Free Trial',
            isPopular: false,
            onTap: () => context.go('/login'),
          ),
          const SizedBox(width: 24),
          _PricingCard(
            tier: 'Professional',
            price: '₹4,999',
            period: '/month',
            description:
                'For growing organizations managing a portfolio of lease assets.',
            features: const [
              'Up to 50 leases',
              '5 users',
              'Excel export with formulas',
              'Lease modifications',
              'Priority support',
            ],
            ctaText: 'Start Free Trial',
            isPopular: true,
            onTap: () => context.go('/login'),
          ),
          const SizedBox(width: 24),
          _PricingCard(
            tier: 'Enterprise',
            price: 'Custom',
            period: '',
            description:
                'For large enterprises with complex multi-entity requirements.',
            features: const [
              'Unlimited leases',
              'Unlimited users',
              'API access',
              'SSO integration',
              'Dedicated account manager',
              'Custom SLA',
            ],
            ctaText: 'Contact Sales',
            isPopular: false,
            onTap: () {},
          ),
        ],
      ),
    );
  }

  Widget _buildComparisonTable() {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 80, vertical: 80),
      child: Column(
        children: [
          const Text(
            'Feature Comparison',
            style: TextStyle(
              fontSize: 28,
              fontWeight: FontWeight.bold,
              color: Color(0xFF0F172A),
            ),
          ),
          const SizedBox(height: 32),
          Container(
            decoration: BoxDecoration(
              border: Border.all(color: const Color(0xFFE2E8F0)),
              borderRadius: BorderRadius.circular(12),
            ),
            child: SizedBox(
              width: double.infinity,
              child: DataTable(
                headingRowColor: WidgetStateProperty.all(
                  const Color(0xFFF8FAFC),
                ),
                headingTextStyle: const TextStyle(
                  fontWeight: FontWeight.w600,
                  color: Color(0xFF475569),
                  fontSize: 13,
                ),
                dataTextStyle: const TextStyle(
                  color: Color(0xFF334155),
                  fontSize: 14,
                ),
                columns: const [
                  DataColumn(label: Text('Feature')),
                  DataColumn(label: Text('Starter')),
                  DataColumn(label: Text('Professional')),
                  DataColumn(label: Text('Enterprise')),
                ],
                rows: [
                  _compRow('Lease Contracts', '10', '50', 'Unlimited'),
                  _compRow('Users', '1', '5', 'Unlimited'),
                  _compRow('PV Calculations', '✓', '✓', '✓'),
                  _compRow('Amortization Schedules', '✓', '✓', '✓'),
                  _compRow('Lease Modifications', '—', '✓', '✓'),
                  _compRow('Excel Export (with formulas)', '—', '✓', '✓'),
                  _compRow('API Access', '—', '—', '✓'),
                  _compRow('SSO / SAML', '—', '—', '✓'),
                  _compRow('Dedicated Support', '—', '—', '✓'),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  DataRow _compRow(String feature, String s, String p, String e) {
    return DataRow(
      cells: [
        DataCell(
          Text(feature, style: const TextStyle(fontWeight: FontWeight.w500)),
        ),
        DataCell(
          Text(
            s,
            style: TextStyle(
              color: s == '—'
                  ? const Color(0xFFCBD5E1)
                  : const Color(0xFF334155),
            ),
          ),
        ),
        DataCell(
          Text(
            p,
            style: TextStyle(
              color: p == '—'
                  ? const Color(0xFFCBD5E1)
                  : const Color(0xFF334155),
            ),
          ),
        ),
        DataCell(
          Text(
            e,
            style: TextStyle(
              color: e == '—'
                  ? const Color(0xFFCBD5E1)
                  : const Color(0xFF334155),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildAddOns() {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 80, vertical: 48),
      color: const Color(0xFFF8FAFC),
      child: Column(
        children: [
          const Text(
            'Usage-Based Add-Ons',
            style: TextStyle(
              fontSize: 24,
              fontWeight: FontWeight.bold,
              color: Color(0xFF0F172A),
            ),
          ),
          const SizedBox(height: 12),
          const Text(
            'Customize any plan based on your specific requirements.',
            style: TextStyle(color: Color(0xFF64748B)),
          ),
          const SizedBox(height: 32),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              _addOnCard(
                'Extra Leases',
                '₹50/lease/month',
                Icons.description_outlined,
              ),
              const SizedBox(width: 24),
              _addOnCard(
                'Extra Users',
                '₹199/user/month',
                Icons.person_add_outlined,
              ),
              const SizedBox(width: 24),
              _addOnCard('API Access', '₹2,999/month', Icons.api_outlined),
            ],
          ),
        ],
      ),
    );
  }

  Widget _addOnCard(String title, String price, IconData icon) {
    return Container(
      width: 240,
      padding: const EdgeInsets.all(24),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFFE2E8F0)),
      ),
      child: Column(
        children: [
          Icon(icon, color: const Color(0xFF4F46E5), size: 28),
          const SizedBox(height: 16),
          Text(
            title,
            style: const TextStyle(
              fontWeight: FontWeight.w600,
              color: Color(0xFF0F172A),
              fontSize: 15,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            price,
            style: const TextStyle(
              color: Color(0xFF4F46E5),
              fontWeight: FontWeight.bold,
              fontSize: 16,
            ),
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

class _PricingCard extends StatelessWidget {
  final String tier, price, period, description, ctaText;
  final List<String> features;
  final bool isPopular;
  final VoidCallback onTap;

  const _PricingCard({
    required this.tier,
    required this.price,
    required this.period,
    required this.description,
    required this.features,
    required this.ctaText,
    required this.isPopular,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: Container(
        padding: const EdgeInsets.all(32),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(
            color: isPopular
                ? const Color(0xFF4F46E5)
                : const Color(0xFFE2E8F0),
            width: isPopular ? 2 : 1,
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (isPopular)
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 4,
                ),
                margin: const EdgeInsets.only(bottom: 16),
                decoration: BoxDecoration(
                  color: const Color(0xFFEEF2FF),
                  borderRadius: BorderRadius.circular(6),
                ),
                child: const Text(
                  'Most Popular',
                  style: TextStyle(
                    color: Color(0xFF4F46E5),
                    fontSize: 12,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
            Text(
              tier,
              style: const TextStyle(
                fontSize: 20,
                fontWeight: FontWeight.bold,
                color: Color(0xFF0F172A),
              ),
            ),
            const SizedBox(height: 8),
            Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Text(
                  price,
                  style: const TextStyle(
                    fontSize: 40,
                    fontWeight: FontWeight.w800,
                    color: Color(0xFF0F172A),
                  ),
                ),
                if (period.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 6, left: 4),
                    child: Text(
                      period,
                      style: const TextStyle(
                        color: Color(0xFF94A3B8),
                        fontSize: 15,
                      ),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 12),
            Text(
              description,
              style: const TextStyle(
                color: Color(0xFF64748B),
                fontSize: 14,
                height: 1.5,
              ),
            ),
            const SizedBox(height: 24),
            const Divider(color: Color(0xFFE2E8F0)),
            const SizedBox(height: 24),
            ...features.map(
              (f) => Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: Row(
                  children: [
                    const Icon(
                      Icons.check_circle,
                      size: 18,
                      color: Color(0xFF10B981),
                    ),
                    const SizedBox(width: 12),
                    Text(
                      f,
                      style: const TextStyle(
                        color: Color(0xFF334155),
                        fontSize: 14,
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 24),
            SizedBox(
              width: double.infinity,
              child: isPopular
                  ? ElevatedButton(
                      onPressed: onTap,
                      style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xFF4F46E5),
                        foregroundColor: Colors.white,
                        elevation: 0,
                        padding: const EdgeInsets.symmetric(vertical: 16),
                      ),
                      child: Text(ctaText),
                    )
                  : OutlinedButton(
                      onPressed: onTap,
                      style: OutlinedButton.styleFrom(
                        foregroundColor: const Color(0xFF0F172A),
                        side: const BorderSide(color: Color(0xFFE2E8F0)),
                        padding: const EdgeInsets.symmetric(vertical: 16),
                      ),
                      child: Text(ctaText),
                    ),
            ),
          ],
        ),
      ),
    );
  }
}
