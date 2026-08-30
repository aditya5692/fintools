import 'package:flutter/material.dart';

class AdminPage extends StatelessWidget {
  const AdminPage({super.key});

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      padding: const EdgeInsets.all(32.0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Tenants & Revenue',
            style: TextStyle(
              fontSize: 28,
              fontWeight: FontWeight.bold,
              color: Color(0xFF0F172A),
            ),
          ),
          const SizedBox(height: 4),
          const Text(
            'Manage platform tenants and track monthly recurring revenue.',
            style: TextStyle(color: Color(0xFF64748B), fontSize: 15),
          ),

          const SizedBox(height: 32),

          // MRR Cards
          Row(
            children: [
              _AdminKPI(
                title: 'Monthly MRR',
                value: '₹4,25,000',
                color: const Color(0xFF10B981),
              ),
              const SizedBox(width: 16),
              _AdminKPI(
                title: 'Active Tenants',
                value: '14',
                color: const Color(0xFF3B82F6),
              ),
              const SizedBox(width: 16),
              _AdminKPI(
                title: 'Pending Verification',
                value: '2',
                color: const Color(0xFFF59E0B),
              ),
            ],
          ),

          const SizedBox(height: 32),

          // Tenant Table
          Container(
            width: double.infinity,
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: const Color(0xFFE2E8F0)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.all(20.0),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Text(
                        'Tenant Directory',
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w600,
                          color: Color(0xFF0F172A),
                        ),
                      ),
                      OutlinedButton.icon(
                        onPressed: () {},
                        icon: const Icon(Icons.add, size: 16),
                        label: const Text('Add Tenant'),
                        style: OutlinedButton.styleFrom(
                          foregroundColor: const Color(0xFF4F46E5),
                          side: const BorderSide(color: Color(0xFFE2E8F0)),
                        ),
                      ),
                    ],
                  ),
                ),
                const Divider(color: Color(0xFFE2E8F0), height: 1),
                SizedBox(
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
                    columnSpacing: 48,
                    columns: const [
                      DataColumn(label: Text('Tenant')),
                      DataColumn(label: Text('Plan')),
                      DataColumn(label: Text('MRR')),
                      DataColumn(label: Text('Lease Limit')),
                      DataColumn(label: Text('Status')),
                      DataColumn(label: Text('')),
                    ],
                    rows: [
                      _tenantRow(
                        'MegaCorp Global',
                        'Enterprise',
                        '₹85,000',
                        'Unlimited',
                        'Active',
                        const Color(0xFF10B981),
                      ),
                      _tenantRow(
                        'StartUp Retail',
                        'Professional',
                        '₹4,999',
                        '50',
                        'Active',
                        const Color(0xFF10B981),
                      ),
                      _tenantRow(
                        'Logistics Prime',
                        'Professional',
                        '₹4,999',
                        '50',
                        'Active',
                        const Color(0xFF10B981),
                      ),
                      _tenantRow(
                        'NewCo Finance',
                        'Starter',
                        '₹999',
                        '10',
                        'Trial',
                        const Color(0xFFF59E0B),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  DataRow _tenantRow(
    String name,
    String plan,
    String mrr,
    String limit,
    String status,
    Color statusColor,
  ) {
    return DataRow(
      cells: [
        DataCell(
          Text(name, style: const TextStyle(fontWeight: FontWeight.w600)),
        ),
        DataCell(
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
            decoration: BoxDecoration(
              color: const Color(0xFFF1F5F9),
              borderRadius: BorderRadius.circular(6),
            ),
            child: Text(
              plan,
              style: const TextStyle(
                color: Color(0xFF475569),
                fontWeight: FontWeight.w500,
                fontSize: 12,
              ),
            ),
          ),
        ),
        DataCell(Text(mrr)),
        DataCell(Text(limit)),
        DataCell(
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
            decoration: BoxDecoration(
              color: statusColor.withValues(alpha: 0.1),
              borderRadius: BorderRadius.circular(6),
            ),
            child: Text(
              status,
              style: TextStyle(
                color: statusColor,
                fontWeight: FontWeight.w600,
                fontSize: 12,
              ),
            ),
          ),
        ),
        DataCell(
          TextButton(
            onPressed: () {},
            child: const Text(
              'Manage',
              style: TextStyle(color: Color(0xFF4F46E5), fontSize: 13),
            ),
          ),
        ),
      ],
    );
  }
}

class _AdminKPI extends StatelessWidget {
  final String title, value;
  final Color color;
  const _AdminKPI({
    required this.title,
    required this.value,
    required this.color,
  });

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: Container(
        padding: const EdgeInsets.all(20),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: const Color(0xFFE2E8F0)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              title,
              style: const TextStyle(
                color: Color(0xFF64748B),
                fontSize: 13,
                fontWeight: FontWeight.w500,
              ),
            ),
            const SizedBox(height: 12),
            Text(
              value,
              style: TextStyle(
                fontSize: 32,
                fontWeight: FontWeight.bold,
                color: color,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
