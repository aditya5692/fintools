import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../../core/providers/user_provider.dart';
import 'package:go_router/go_router.dart';

class SettingsPage extends ConsumerStatefulWidget {
  const SettingsPage({super.key});

  @override
  ConsumerState<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends ConsumerState<SettingsPage> {
  int _selectedIndex = 0;

  final List<String> _tabs = [
    'My Profile',
    'Company Details',
    'Preferences',
    'Security',
    'Billing',
  ];

  @override
  Widget build(BuildContext context) {
    final user = ref.watch(userProfileProvider);

    return SingleChildScrollView(
      padding: const EdgeInsets.all(32),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Header
          const Text(
            'Settings',
            style: TextStyle(
              fontSize: 28,
              fontWeight: FontWeight.bold,
              color: Color(0xFF0F172A),
            ),
          ),
          const SizedBox(height: 4),
          const Text(
            'Manage your account settings and preferences.',
            style: TextStyle(color: Color(0xFF64748B), fontSize: 15),
          ),
          const SizedBox(height: 32),

          // Main Layout: Left Sidebar + Right Content Panels
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Left Nav
              SizedBox(
                width: 240,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: List.generate(_tabs.length, (index) {
                    final isSelected = _selectedIndex == index;
                    return InkWell(
                      onTap: () => setState(() => _selectedIndex = index),
                      borderRadius: BorderRadius.circular(8),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 16,
                          vertical: 12,
                        ),
                        decoration: BoxDecoration(
                          color: isSelected
                              ? const Color(0xFFF1F5F9)
                              : Colors.transparent,
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Text(
                          _tabs[index],
                          style: TextStyle(
                            fontSize: 14,
                            fontWeight: isSelected
                                ? FontWeight.w600
                                : FontWeight.w500,
                            color: isSelected
                                ? const Color(0xFF0F172A)
                                : const Color(0xFF475569),
                          ),
                        ),
                      ),
                    );
                  }),
                ),
              ),

              const SizedBox(width: 48),

              // Right Content
              Expanded(
                child: Container(
                  constraints: const BoxConstraints(maxWidth: 800),
                  child: _buildSelectedContent(user, ref),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildSelectedContent(UserProfileData user, WidgetRef ref) {
    switch (_selectedIndex) {
      case 0:
        return _buildProfileSettings(user, ref);
      case 1:
        return _buildCompanySettings(user, ref);
      case 2:
        return _buildPreferences(user, ref);
      case 3:
        return _buildSecuritySettings();
      case 4:
        return _buildBillingSettings(user, ref);
      default:
        return const SizedBox();
    }
  }

  // 1. Profile Settings
  Widget _buildProfileSettings(UserProfileData user, WidgetRef ref) {
    final initials = user.fullName.isNotEmpty
        ? user.fullName.substring(0, 1)
        : 'U';
    final parts = user.fullName.split(' ');
    final fName = parts.isNotEmpty ? parts[0] : '';
    final lName = parts.length > 1 ? parts.sublist(1).join(' ') : '';

    return _SettingsCard(
      title: 'Profile Information',
      description: 'Update your personal information and profile photo.',
      child: Column(
        children: [
          Row(
            children: [
              CircleAvatar(
                radius: 36,
                backgroundColor: const Color(0xFFE2E8F0),
                child: Text(
                  initials,
                  style: const TextStyle(
                    fontSize: 24,
                    color: Color(0xFF64748B),
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
              const SizedBox(width: 24),
              OutlinedButton(
                onPressed: () {},
                style: OutlinedButton.styleFrom(
                  foregroundColor: const Color(0xFF475569),
                  side: const BorderSide(color: Color(0xFFE2E8F0)),
                ),
                child: const Text('Change Avatar'),
              ),
            ],
          ),
          const SizedBox(height: 32),
          Row(
            children: [
              Expanded(child: _buildTextField('First Name', fName)),
              const SizedBox(width: 16),
              Expanded(child: _buildTextField('Last Name', lName)),
            ],
          ),
          const SizedBox(height: 20),
          _buildTextField('Email Address', user.email),
          const SizedBox(height: 32),
          Align(
            alignment: Alignment.centerRight,
            child: ElevatedButton(
              onPressed: () {},
              child: const Text('Save Changes'),
            ),
          ),
        ],
      ),
    );
  }

  // 2. Company Details
  Widget _buildCompanySettings(UserProfileData user, WidgetRef ref) {
    return _SettingsCard(
      title: 'Company Settings',
      description: 'Manage details for your corporate legal entity.',
      child: Column(
        children: [
          _buildTextField('Company Name', user.companyName),
          const SizedBox(height: 20),
          Row(
            children: [
              Expanded(
                child: _buildTextField(
                  'Registration Number (CIN/LLPIN)',
                  user.cinNumber,
                ),
              ),
              const SizedBox(width: 16),
              Expanded(
                child: _buildTextField('Tax ID (PAN/GSTIN)', user.gstin),
              ),
            ],
          ),
          const SizedBox(height: 20),
          _buildDropdown(
            'Industry',
            user.industry,
            [
              'Manufacturing',
              'Technology',
              'Healthcare',
              'Retail',
              'Real Estate',
              'Other',
            ],
            (val) => ref
                .read(userProfileProvider.notifier)
                .updateProfile(industry: val),
          ),
          const SizedBox(height: 20),
          Row(
            children: [
              Expanded(
                child: _buildDropdown(
                  'Company Size',
                  user.companySize,
                  [
                    '1 - 50 Employees',
                    '51 - 250 Employees',
                    '251 - 1,000 Employees',
                    '1,001 - 5,000 Employees',
                    '5,000+ Employees',
                  ],
                  (val) => ref
                      .read(userProfileProvider.notifier)
                      .updateProfile(companySize: val),
                ),
              ),
              const SizedBox(width: 16),
              Expanded(
                child: _buildDropdown(
                  'Country Headquarters',
                  user.country,
                  [
                    'India',
                    'United States',
                    'United Kingdom',
                    'Singapore',
                    'UAE',
                  ],
                  (val) => ref
                      .read(userProfileProvider.notifier)
                      .updateProfile(country: val),
                ),
              ),
            ],
          ),
          const SizedBox(height: 20),
          _buildTextField(
            'Registered Address',
            'Level 4, Corporate Park, Bandra Kurla Complex, Mumbai',
          ),
          const SizedBox(height: 32),
          Align(
            alignment: Alignment.centerRight,
            child: ElevatedButton(
              onPressed: () {},
              child: const Text('Save Changes'),
            ),
          ),
        ],
      ),
    );
  }

  // 3. Preferences
  Widget _buildPreferences(UserProfileData user, WidgetRef ref) {
    return _SettingsCard(
      title: 'System Preferences',
      description: 'Configure how platform data is formatted and displayed.',
      child: Column(
        children: [
          _buildDropdown(
            'Reporting Currency',
            user.currency == 'INR' ? 'Indian Rupee (INR)' : user.currency,
            ['Indian Rupee (INR)', 'US Dollar (USD)', 'Euro (EUR)'],
            (val) {
              final cur = val!.contains('INR')
                  ? 'INR'
                  : val.contains('USD')
                  ? 'USD'
                  : 'EUR';
              ref
                  .read(userProfileProvider.notifier)
                  .updateProfile(currency: cur);
            },
          ),
          const SizedBox(height: 20),
          _buildDropdown(
            'Primary Accounting Standard',
            user.accountingStandard,
            ['Ind AS 116', 'IFRS 16', 'ASC 842'],
            (val) => ref
                .read(userProfileProvider.notifier)
                .updateProfile(accountingStandard: val),
          ),
          const SizedBox(height: 20),
          _buildDropdown('Date Format', 'DD/MM/YYYY', [
            'DD/MM/YYYY',
            'MM/DD/YYYY',
            'YYYY-MM-DD',
          ], (v) {}),
          const SizedBox(height: 20),
          _buildDropdown(
            'Financial Year Start',
            user.financialYearStart,
            ['April 1', 'January 1', 'July 1'],
            (val) => ref
                .read(userProfileProvider.notifier)
                .updateProfile(financialYearStart: val),
          ),
          const SizedBox(height: 20),
          _buildDropdown(
            'Lease Output Period',
            user.leaseOutputPeriod,
            ['Monthly', 'Quarterly', 'Six Monthly', 'Yearly'],
            (val) => ref
                .read(userProfileProvider.notifier)
                .updateProfile(leaseOutputPeriod: val),
          ),
          const SizedBox(height: 32),
          Align(
            alignment: Alignment.centerRight,
            child: ElevatedButton(
              onPressed: () {},
              child: const Text('Save Changes'),
            ),
          ),
        ],
      ),
    );
  }

  // 4. Security Settings
  Widget _buildSecuritySettings() {
    return _SettingsCard(
      title: 'Security',
      description: 'Update your password and secure your account.',
      child: Column(
        children: [
          _buildTextField('Current Password', '••••••••••', obscureText: true),
          const SizedBox(height: 20),
          _buildTextField('New Password', '', obscureText: true),
          const SizedBox(height: 20),
          _buildTextField('Confirm New Password', '', obscureText: true),
          const SizedBox(height: 32),
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              border: Border.all(color: const Color(0xFFE2E8F0)),
              borderRadius: BorderRadius.circular(8),
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                const Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Two-Factor Authentication (2FA)',
                      style: TextStyle(
                        fontWeight: FontWeight.w600,
                        color: Color(0xFF0F172A),
                      ),
                    ),
                    SizedBox(height: 4),
                    Text(
                      'Add an extra layer of security to your account.',
                      style: TextStyle(fontSize: 13, color: Color(0xFF64748B)),
                    ),
                  ],
                ),
                Switch(value: false, onChanged: (v) {}),
              ],
            ),
          ),
          const SizedBox(height: 32),
          Align(
            alignment: Alignment.centerRight,
            child: ElevatedButton(
              onPressed: () {},
              child: const Text('Update Password'),
            ),
          ),
        ],
      ),
    );
  }

  // 5. Billing Settings
  Widget _buildBillingSettings(UserProfileData user, WidgetRef ref) {
    return Column(
      children: [
        _SettingsCard(
          title: 'Current Plan',
          description: 'You are currently on the ${user.planType} Plan.',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    '${user.planType} Edition',
                    style: const TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.bold,
                      color: Color(0xFF0F172A),
                    ),
                  ),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 4,
                    ),
                    decoration: BoxDecoration(
                      color: const Color(0xFF10B981).withAlpha(26),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: const Text(
                      'Active',
                      style: TextStyle(
                        color: Color(0xFF10B981),
                        fontWeight: FontWeight.w600,
                        fontSize: 13,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              const Text(
                'Your next billing cycle is on Dec 1, 2026.',
                style: TextStyle(color: Color(0xFF475569)),
              ),
              const SizedBox(height: 24),
              OutlinedButton(
                onPressed: () => context.go('/subscription'),
                style: OutlinedButton.styleFrom(
                  foregroundColor: const Color(0xFF4F46E5),
                  side: const BorderSide(color: Color(0xFF4F46E5)),
                ),
                child: const Text('Manage Subscription'),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildTextField(
    String label,
    String initialValue, {
    bool obscureText = false,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: const TextStyle(
            fontWeight: FontWeight.w600,
            fontSize: 13,
            color: Color(0xFF475569),
          ),
        ),
        const SizedBox(height: 6),
        TextFormField(
          initialValue: initialValue,
          obscureText: obscureText,
          style: const TextStyle(color: Color(0xFF0F172A), fontSize: 14),
          decoration: const InputDecoration(),
        ),
      ],
    );
  }

  Widget _buildDropdown(
    String label,
    String value,
    List<String> options,
    Function(String?) onChanged,
  ) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: const TextStyle(
            fontWeight: FontWeight.w600,
            fontSize: 13,
            color: Color(0xFF475569),
          ),
        ),
        const SizedBox(height: 6),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          decoration: BoxDecoration(
            border: Border.all(color: const Color(0xFFE2E8F0)),
            borderRadius: BorderRadius.circular(8),
          ),
          child: DropdownButtonHideUnderline(
            child: DropdownButton<String>(
              isExpanded: true,
              value: value,
              items: options
                  .map((e) => DropdownMenuItem(value: e, child: Text(e)))
                  .toList(),
              onChanged: onChanged,
            ),
          ),
        ),
      ],
    );
  }
}

// ───── Reusable Card ─────
class _SettingsCard extends StatelessWidget {
  final String title;
  final String description;
  final Widget child;

  const _SettingsCard({
    required this.title,
    required this.description,
    required this.child,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(32),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: const Color(0xFFE2E8F0)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: const TextStyle(
              fontSize: 18,
              fontWeight: FontWeight.bold,
              color: Color(0xFF0F172A),
            ),
          ),
          const SizedBox(height: 4),
          Text(
            description,
            style: const TextStyle(color: Color(0xFF64748B), fontSize: 14),
          ),
          const SizedBox(height: 32),
          child,
        ],
      ),
    );
  }
}
