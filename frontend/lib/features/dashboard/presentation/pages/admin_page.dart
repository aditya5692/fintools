import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;
import 'package:firebase_auth/firebase_auth.dart';
import '../../../../main.dart';
import '../../../../core/config/api_config.dart';
import '../../../../core/widgets/responsive_widgets.dart';
import '../../../auth/domain/user_profile.dart';
import '../../../auth/providers/auth_provider.dart';

class AdminPage extends ConsumerStatefulWidget {
  const AdminPage({super.key});

  @override
  ConsumerState<AdminPage> createState() => _AdminPageState();
}

class _AdminPageState extends ConsumerState<AdminPage> {
  static String get _apiBase => apiBaseUrl;

  bool _loading = true;
  String? _error;
  Map<String, dynamic>? _overview;

  @override
  void initState() {
    super.initState();
    _loadOverview();
  }

  Future<void> _loadOverview() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final headers = <String, String>{'Content-Type': 'application/json'};
      if (isFirebaseConfigured) {
        final token = await FirebaseAuth.instance.currentUser?.getIdToken();
        if (token != null) headers['Authorization'] = 'Bearer $token';
      }
      final res = await http
          .get(Uri.parse('$_apiBase/api/admin/overview'), headers: headers)
          .timeout(const Duration(seconds: 6));
      if (res.statusCode == 200) {
        setState(() {
          _overview = jsonDecode(res.body) as Map<String, dynamic>;
          _loading = false;
        });
      } else {
        setState(() {
          _error = 'Admin API returned HTTP ${res.statusCode}: ${res.body}';
          _loading = false;
        });
      }
    } catch (e) {
      setState(() {
        _error = 'Could not reach backend admin API ($e)';
        _loading = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final profile = ref.watch(authProfileProvider).valueOrNull;
    final isAdmin =
        profile?.role == Role.superAdmin || profile?.role == Role.userAdmin;

    if (!isAdmin) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: const [
              Icon(Icons.lock_outline, size: 48, color: Color(0xFF94A3B8)),
              SizedBox(height: 12),
              Text(
                'Administrator Access Required',
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
              ),
              SizedBox(height: 6),
              Text(
                'You do not have permission to view platform tenant telemetry.',
                style: TextStyle(color: Color(0xFF64748B)),
              ),
            ],
          ),
        ),
      );
    }

    final metrics = (_overview?['metrics'] as Map<String, dynamic>?) ?? {};
    final tenants = (_overview?['tenants'] as List<dynamic>?) ?? const [];
    final leads = (_overview?['recentLeads'] as List<dynamic>?) ?? const [];

    return SingleChildScrollView(
      padding: responsivePagePadding(context),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 16,
            runSpacing: 12,
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              const Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Platform Admin & Pilot Leads',
                    style: TextStyle(
                      fontSize: 26,
                      fontWeight: FontWeight.bold,
                      color: Color(0xFF0F172A),
                    ),
                  ),
                  SizedBox(height: 4),
                  Text(
                    'Live database metrics for workspaces, active leases, subscriptions, and inbound demo requests.',
                    style: TextStyle(color: Color(0xFF64748B), fontSize: 14),
                  ),
                ],
              ),
              OutlinedButton.icon(
                onPressed: _loadOverview,
                icon: const Icon(Icons.refresh, size: 16),
                label: const Text('Refresh'),
              ),
            ],
          ),
          const SizedBox(height: 24),
          if (_loading)
            const Center(
              child: Padding(
                padding: EdgeInsets.all(40),
                child: CircularProgressIndicator(),
              ),
            )
          else if (_error != null)
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(20),
              decoration: BoxDecoration(
                color: const Color(0xFFFEF2F2),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: const Color(0xFFFECACA)),
              ),
              child: Text(
                _error!,
                style: const TextStyle(color: Color(0xFF991B1B)),
              ),
            )
          else ...[
            ResponsiveGrid(
              minItemWidth: 200,
              spacing: 16,
              runSpacing: 16,
              children: [
                _AdminKPI(
                  title: 'Registered Tenants',
                  value: '${metrics['totalTenants'] ?? 0}',
                  color: const Color(0xFF4F46E5),
                ),
                _AdminKPI(
                  title: 'Active Leases in DB',
                  value: '${metrics['totalLeases'] ?? 0}',
                  color: const Color(0xFF10B981),
                ),
                _AdminKPI(
                  title: 'Paid Subscriptions',
                  value: '${metrics['activeSubscriptions'] ?? 0}',
                  color: const Color(0xFF0EA5E9),
                ),
                _AdminKPI(
                  title: 'Inbound Demo Leads',
                  value: '${metrics['totalLeads'] ?? 0}',
                  color: const Color(0xFFF59E0B),
                ),
              ],
            ),
            const SizedBox(height: 28),
            _sectionCard(
              title: 'Tenant Workspaces (Live Database)',
              child: tenants.isEmpty
                  ? const Padding(
                      padding: EdgeInsets.all(20),
                      child: Text(
                        'No tenant records in database yet.',
                        style: TextStyle(color: Color(0xFF64748B)),
                      ),
                    )
                  : ScrollableDataTable(
                      child: DataTable(
                        headingRowColor: WidgetStateProperty.all(
                          const Color(0xFFF8FAFC),
                        ),
                        columns: const [
                          DataColumn(label: Text('Tenant Name')),
                          DataColumn(label: Text('Standard')),
                          DataColumn(label: Text('Plan')),
                          DataColumn(label: Text('Leases')),
                        ],
                        rows: tenants.map((t) {
                          final row = t as Map<String, dynamic>;
                          return DataRow(
                            cells: [
                              DataCell(Text('${row['name'] ?? 'Unnamed'}')),
                              DataCell(
                                Text('${row['accountingStandard'] ?? 'Ind AS 116'}'),
                              ),
                              DataCell(Text('${row['planTier'] ?? 'STARTER'}')),
                              DataCell(Text('${row['leaseCount'] ?? 0}')),
                            ],
                          );
                        }).toList(),
                      ),
                    ),
            ),
            const SizedBox(height: 24),
            _sectionCard(
              title: 'Recent Demo & Pilot Requests',
              child: leads.isEmpty
                  ? const Padding(
                      padding: EdgeInsets.all(20),
                      child: Text(
                        'No demo requests submitted yet. Requests from the Homepage and Pricing page appear here automatically.',
                        style: TextStyle(color: Color(0xFF64748B)),
                      ),
                    )
                  : ScrollableDataTable(
                      child: DataTable(
                        headingRowColor: WidgetStateProperty.all(
                          const Color(0xFFF8FAFC),
                        ),
                        columns: const [
                          DataColumn(label: Text('Name')),
                          DataColumn(label: Text('Work Email')),
                          DataColumn(label: Text('Company')),
                          DataColumn(label: Text('Portfolio Size')),
                          DataColumn(label: Text('Source')),
                        ],
                        rows: leads.map((l) {
                          final row = l as Map<String, dynamic>;
                          return DataRow(
                            cells: [
                              DataCell(Text('${row['name'] ?? ''}')),
                              DataCell(Text('${row['email'] ?? ''}')),
                              DataCell(Text('${row['company'] ?? ''}')),
                              DataCell(Text('${row['leaseCountBand'] ?? '-'}')),
                              DataCell(Text('${row['source'] ?? 'website'}')),
                            ],
                          );
                        }).toList(),
                      ),
                    ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _sectionCard({required String title, required Widget child}) {
    return Container(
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
            padding: const EdgeInsets.all(20),
            child: Text(
              title,
              style: const TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w600,
                color: Color(0xFF0F172A),
              ),
            ),
          ),
          const Divider(color: Color(0xFFE2E8F0), height: 1),
          child,
        ],
      ),
    );
  }
}

class _AdminKPI extends StatelessWidget {
  final String title;
  final String value;
  final Color color;

  const _AdminKPI({
    required this.title,
    required this.value,
    required this.color,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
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
          const SizedBox(height: 8),
          Text(
            value,
            style: TextStyle(
              fontSize: 28,
              fontWeight: FontWeight.bold,
              color: color,
            ),
          ),
        ],
      ),
    );
  }
}
