import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:go_router/go_router.dart';
import '../../../../main.dart';
import '../../../../core/providers/user_provider.dart';
import '../../../../core/providers/notifications_provider.dart';
import '../../../../core/widgets/responsive_widgets.dart';
import '../../../audit/data/audit_service.dart';
import '../../../subscription/providers/subscription_provider.dart';

class SettingsPage extends ConsumerStatefulWidget {
  final String? initialTab;
  const SettingsPage({super.key, this.initialTab});

  @override
  ConsumerState<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends ConsumerState<SettingsPage> {
  int _selectedIndex = 0;
  bool _saving = false;

  final List<String> _tabs = [
    'My Profile',
    'Company Details',
    'Preferences',
    'Notifications',
    'Security',
    'Billing',
  ];

  static int _tabIndexFromQuery(String? tab) {
    switch (tab?.toLowerCase()) {
      case 'company':
        return 1;
      case 'preferences':
        return 2;
      case 'notifications':
        return 3;
      case 'security':
        return 4;
      case 'billing':
        return 5;
      default:
        return 0;
    }
  }

  // Controlled inputs
  late final TextEditingController _firstNameCtrl;
  late final TextEditingController _lastNameCtrl;
  late final TextEditingController _emailCtrl;
  late final TextEditingController _companyCtrl;
  late final TextEditingController _cinCtrl;
  late final TextEditingController _gstinCtrl;
  late final TextEditingController _addressCtrl;

  // Security inputs
  final _currentPwdCtrl = TextEditingController();
  final _newPwdCtrl = TextEditingController();
  final _confirmPwdCtrl = TextEditingController();

  @override
  void initState() {
    super.initState();
    _selectedIndex = _tabIndexFromQuery(widget.initialTab);
    final user = ref.read(userProfileProvider);
    final parts = user.fullName.trim().split(RegExp(r'\s+'));
    _firstNameCtrl = TextEditingController(
      text: parts.isNotEmpty ? parts.first : '',
    );
    _lastNameCtrl = TextEditingController(
      text: parts.length > 1 ? parts.sublist(1).join(' ') : '',
    );
    _emailCtrl = TextEditingController(text: user.email);
    _companyCtrl = TextEditingController(text: user.companyName);
    _cinCtrl = TextEditingController(text: user.cinNumber);
    _gstinCtrl = TextEditingController(text: user.gstin);
    _addressCtrl = TextEditingController(text: user.registeredAddress);
  }

  @override
  void didUpdateWidget(covariant SettingsPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.initialTab != oldWidget.initialTab &&
        widget.initialTab != null) {
      setState(() => _selectedIndex = _tabIndexFromQuery(widget.initialTab));
    }
  }

  @override
  void dispose() {
    _firstNameCtrl.dispose();
    _lastNameCtrl.dispose();
    _emailCtrl.dispose();
    _companyCtrl.dispose();
    _cinCtrl.dispose();
    _gstinCtrl.dispose();
    _addressCtrl.dispose();
    _currentPwdCtrl.dispose();
    _newPwdCtrl.dispose();
    _confirmPwdCtrl.dispose();
    super.dispose();
  }

  void _showToast(String msg, {bool isError = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(msg),
        backgroundColor: isError
            ? const Color(0xFFDC2626)
            : const Color(0xFF10B981),
      ),
    );
  }

  Future<void> _saveProfile() async {
    final fullName =
        '${_firstNameCtrl.text.trim()} ${_lastNameCtrl.text.trim()}'.trim();
    if (fullName.isEmpty) {
      _showToast('Please enter your name.', isError: true);
      return;
    }
    setState(() => _saving = true);
    final synced = await ref
        .read(userProfileProvider.notifier)
        .updateProfile(fullName: fullName, email: _emailCtrl.text.trim());
    ref.read(notificationsProvider.notifier).notify(
      title: 'Profile Updated',
      message: 'Your display name ($fullName) and contact profile were saved.',
      category: NotificationCategory.settings,
      severity: NotificationSeverity.success,
      actionRoute: '/settings',
      actionLabel: 'View profile',
    );
    ref.read(auditServiceProvider).logEvent(
      action: 'Profile Updated',
      module: 'Settings',
      details: 'Updated display name to "$fullName" (${_emailCtrl.text.trim()}).',
    );
    if (mounted) {
      setState(() => _saving = false);
      _showToast(
        synced
            ? 'Profile saved and synced to server.'
            : 'Profile saved locally (will sync when backend DB is connected).',
      );
    }
  }

  Future<void> _saveCompanyDetails() async {
    if (_companyCtrl.text.trim().isEmpty) {
      _showToast('Company Name cannot be empty.', isError: true);
      return;
    }
    setState(() => _saving = true);
    final synced = await ref
        .read(userProfileProvider.notifier)
        .updateProfile(
          companyName: _companyCtrl.text.trim(),
          cinNumber: _cinCtrl.text.trim().toUpperCase(),
          gstin: _gstinCtrl.text.trim().toUpperCase(),
          registeredAddress: _addressCtrl.text.trim(),
        );
    ref.read(notificationsProvider.notifier).notify(
      title: 'Company Legal Details Saved',
      message:
          '${_companyCtrl.text.trim()} entity profile updated for Schedule III disclosures.',
      category: NotificationCategory.settings,
      severity: NotificationSeverity.success,
      actionRoute: '/settings?tab=company',
      actionLabel: 'View entity',
    );
    ref.read(auditServiceProvider).logEvent(
      action: 'Company Updated',
      module: 'Settings',
      details:
          'Updated legal entity "${_companyCtrl.text.trim()}" (CIN: ${_cinCtrl.text.trim().toUpperCase()}, GSTIN: ${_gstinCtrl.text.trim().toUpperCase()}).',
    );
    if (mounted) {
      setState(() => _saving = false);
      _showToast(
        synced
            ? 'Company legal details saved and synced.'
            : 'Company details saved locally.',
      );
    }
  }

  Future<void> _savePreferences() async {
    setState(() => _saving = true);
    final user = ref.read(userProfileProvider);
    final synced = await ref
        .read(userProfileProvider.notifier)
        .updateProfile(
          currency: user.currency,
          accountingStandard: user.accountingStandard,
          dateFormat: user.dateFormat,
          financialYearStart: user.financialYearStart,
          leaseOutputPeriod: user.leaseOutputPeriod,
        );
    ref.read(notificationsProvider.notifier).notify(
      title: 'Accounting Preferences Saved',
      message:
          '${user.accountingStandard} • ${user.currency} • FY ${user.financialYearStart} • ${user.leaseOutputPeriod} schedules.',
      category: NotificationCategory.settings,
      severity: NotificationSeverity.info,
      actionRoute: '/settings?tab=preferences',
      actionLabel: 'Review settings',
    );
    ref.read(auditServiceProvider).logEvent(
      action: 'Preferences Updated',
      module: 'Settings',
      details:
          'Updated accounting preferences: ${user.accountingStandard}, ${user.currency}, FY ${user.financialYearStart}, ${user.leaseOutputPeriod}.',
    );
    if (mounted) {
      setState(() => _saving = false);
      _showToast(
        synced
            ? 'Accounting preferences saved and synced.'
            : 'Accounting preferences saved locally.',
      );
    }
  }

  Future<void> _updatePassword() async {
    if (_newPwdCtrl.text.length < 8) {
      _showToast('New password must be at least 8 characters.', isError: true);
      return;
    }
    if (_newPwdCtrl.text != _confirmPwdCtrl.text) {
      _showToast('New password and confirmation do not match.', isError: true);
      return;
    }
    if (!isFirebaseConfigured) {
      _currentPwdCtrl.clear();
      _newPwdCtrl.clear();
      _confirmPwdCtrl.clear();
      _showToast(
        'Sandbox mode active — live password updates activate automatically once Firebase Auth is configured.',
      );
      return;
    }
    try {
      await FirebaseAuth.instance.currentUser?.updatePassword(_newPwdCtrl.text);
      _currentPwdCtrl.clear();
      _newPwdCtrl.clear();
      _confirmPwdCtrl.clear();
      ref.read(notificationsProvider.notifier).notify(
        title: 'Account Password Changed',
        message: 'Your workspace login password was successfully updated.',
        category: NotificationCategory.settings,
        severity: NotificationSeverity.success,
        actionRoute: '/settings?tab=security',
        actionLabel: 'Security',
      );
      ref.read(auditServiceProvider).logEvent(
        action: 'Password Changed',
        module: 'Security',
        details: 'Account login password updated.',
      );
      _showToast('Password updated successfully.');
    } catch (e) {
      _showToast('Could not update password: $e', isError: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final user = ref.watch(userProfileProvider);
    final isWide = MediaQuery.sizeOf(context).width >= 860;

    return SingleChildScrollView(
      padding: responsivePagePadding(context),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Settings',
            style: TextStyle(
              fontSize: 26,
              fontWeight: FontWeight.bold,
              color: Color(0xFF0F172A),
            ),
          ),
          const SizedBox(height: 4),
          const Text(
            'Manage your legal entity details, Ind AS 116 / IFRS 16 reporting preferences, and workspace security.',
            style: TextStyle(color: Color(0xFF64748B), fontSize: 15),
          ),
          const SizedBox(height: 24),
          if (!isWide) ...[
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: List.generate(_tabs.length, (index) {
                return ChoiceChip(
                  label: Text(_tabs[index]),
                  selected: _selectedIndex == index,
                  onSelected: (_) => setState(() => _selectedIndex = index),
                );
              }),
            ),
            const SizedBox(height: 20),
            _buildSelectedContent(user),
          ] else
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(
                  width: 220,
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
                const SizedBox(width: 36),
                Expanded(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 800),
                    child: _buildSelectedContent(user),
                  ),
                ),
              ],
            ),
        ],
      ),
    );
  }

  Widget _buildSelectedContent(UserProfileData user) {
    switch (_selectedIndex) {
      case 0:
        return _buildProfileSettings(user);
      case 1:
        return _buildCompanySettings(user);
      case 2:
        return _buildPreferences(user);
      case 3:
        return _buildNotificationSettings();
      case 4:
        return _buildSecuritySettings(user);
      case 5:
        return _buildBillingSettings();
      default:
        return const SizedBox();
    }
  }

  // 1. Profile Settings
  Widget _buildProfileSettings(UserProfileData user) {
    final initials = user.fullName.trim().isNotEmpty
        ? user.fullName.trim().substring(0, 1).toUpperCase()
        : 'W';

    return _SettingsCard(
      title: 'Profile Information',
      description: 'Update your display name and contact email for audit logs.',
      child: Column(
        children: [
          Row(
            children: [
              CircleAvatar(
                radius: 32,
                backgroundColor: const Color(0xFFEEF2FF),
                child: Text(
                  initials,
                  style: const TextStyle(
                    fontSize: 22,
                    color: Color(0xFF4F46E5),
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      user.fullName,
                      style: const TextStyle(
                        fontWeight: FontWeight.bold,
                        fontSize: 15,
                        color: Color(0xFF0F172A),
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      user.email.isEmpty ? 'No email set yet' : user.email,
                      style: const TextStyle(
                        fontSize: 13,
                        color: Color(0xFF64748B),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 24),
          ResponsiveGrid(
            minItemWidth: 220,
            spacing: 16,
            runSpacing: 16,
            children: [
              _buildControlledField('First Name', _firstNameCtrl),
              _buildControlledField('Last Name', _lastNameCtrl),
            ],
          ),
          const SizedBox(height: 16),
          _buildControlledField('Work Email Address', _emailCtrl),
          const SizedBox(height: 24),
          Align(
            alignment: Alignment.centerRight,
            child: ElevatedButton(
              onPressed: _saving ? null : _saveProfile,
              child: Text(_saving ? 'Saving...' : 'Save Changes'),
            ),
          ),
        ],
      ),
    );
  }

  // 2. Company Details
  Widget _buildCompanySettings(UserProfileData user) {
    return _SettingsCard(
      title: 'Company Legal Entity',
      description:
          'Used on Schedule III disclosure exports, GST invoices, and audit working papers.',
      child: Column(
        children: [
          _buildControlledField(
            'Legal Entity / Company Name',
            _companyCtrl,
            hint: 'e.g. Acme Manufacturing Pvt. Ltd.',
          ),
          const SizedBox(height: 16),
          ResponsiveGrid(
            minItemWidth: 220,
            spacing: 16,
            runSpacing: 16,
            children: [
              _buildControlledField(
                'Registration Number (CIN / LLPIN)',
                _cinCtrl,
                hint: 'e.g. U74999MH2020PTC123456',
              ),
              _buildControlledField(
                'Tax ID (GSTIN / PAN)',
                _gstinCtrl,
                hint: 'e.g. 27AABCA1234F1Z5',
              ),
            ],
          ),
          const SizedBox(height: 16),
          _buildDropdown(
            'Industry',
            user.industry,
            [
              'Technology',
              'Manufacturing',
              'Retail & Logistics',
              'Healthcare',
              'Real Estate',
              'Financial Services',
              'CA Practice / Advisory',
              'Other',
            ],
            (val) => ref
                .read(userProfileProvider.notifier)
                .updateProfile(industry: val),
          ),
          const SizedBox(height: 16),
          ResponsiveGrid(
            minItemWidth: 220,
            spacing: 16,
            runSpacing: 16,
            children: [
              _buildDropdown(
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
              _buildDropdown(
                'Country Headquarters',
                user.country,
                ['India', 'United Kingdom', 'Singapore', 'UAE', 'Other'],
                (val) => ref
                    .read(userProfileProvider.notifier)
                    .updateProfile(country: val),
              ),
            ],
          ),
          const SizedBox(height: 16),
          _buildControlledField(
            'Registered Office Address',
            _addressCtrl,
            hint: 'Street, City, State, PIN',
          ),
          const SizedBox(height: 24),
          Align(
            alignment: Alignment.centerRight,
            child: ElevatedButton(
              onPressed: _saving ? null : _saveCompanyDetails,
              child: Text(_saving ? 'Saving...' : 'Save Company Details'),
            ),
          ),
        ],
      ),
    );
  }

  // 3. Preferences
  Widget _buildPreferences(UserProfileData user) {
    final currencyLabel = user.currency == 'INR'
        ? 'Indian Rupee (INR)'
        : user.currency == 'USD'
        ? 'US Dollar (USD)'
        : 'Euro (EUR)';

    return _SettingsCard(
      title: 'Accounting & Reporting Preferences',
      description: 'Configure default currency, standard, and financial year.',
      child: Column(
        children: [
          _buildDropdown(
            'Reporting Currency',
            currencyLabel,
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
          const SizedBox(height: 16),
          _buildDropdown(
            'Primary Accounting Standard',
            ['Ind AS 116', 'IFRS 16'].contains(user.accountingStandard)
                ? user.accountingStandard
                : 'Ind AS 116',
            ['Ind AS 116', 'IFRS 16'],
            (val) => ref
                .read(userProfileProvider.notifier)
                .updateProfile(accountingStandard: val),
          ),
          const SizedBox(height: 16),
          _buildDropdown(
            'Date Format',
            ['DD/MM/YYYY', 'MM/DD/YYYY', 'YYYY-MM-DD'].contains(user.dateFormat)
                ? user.dateFormat
                : 'DD/MM/YYYY',
            ['DD/MM/YYYY', 'MM/DD/YYYY', 'YYYY-MM-DD'],
            (val) => ref
                .read(userProfileProvider.notifier)
                .updateProfile(dateFormat: val),
          ),
          const SizedBox(height: 16),
          _buildDropdown(
            'Financial Year Start',
            ['April 1', 'January 1', 'July 1'].contains(user.financialYearStart)
                ? user.financialYearStart
                : 'April 1',
            ['April 1', 'January 1', 'July 1'],
            (val) => ref
                .read(userProfileProvider.notifier)
                .updateProfile(financialYearStart: val),
          ),
          const SizedBox(height: 16),
          _buildDropdown(
            'Default Schedule Output Period',
            ['Monthly', 'Quarterly', 'Six Monthly', 'Yearly'].contains(
                  user.leaseOutputPeriod,
                )
                ? user.leaseOutputPeriod
                : 'Monthly',
            ['Monthly', 'Quarterly', 'Six Monthly', 'Yearly'],
            (val) => ref
                .read(userProfileProvider.notifier)
                .updateProfile(leaseOutputPeriod: val),
          ),
          const SizedBox(height: 24),
          Align(
            alignment: Alignment.centerRight,
            child: ElevatedButton(
              onPressed: _saving ? null : _savePreferences,
              child: Text(_saving ? 'Saving...' : 'Save Preferences'),
            ),
          ),
        ],
      ),
    );
  }

  // 4. Notification Preferences
  Widget _buildNotificationSettings() {
    final prefs = ref.watch(notificationPreferencesProvider);
    final prefsNotifier = ref.read(notificationPreferencesProvider.notifier);
    final alertState = ref.watch(liveAlertStateProvider);

    final horizonLabel = '${prefs.upcomingHorizonDays} days';
    const horizonOptions = ['30 days', '60 days', '90 days', '180 days'];

    return _SettingsCard(
      title: 'Notification & Alert Preferences',
      description:
          'Control which real-time changes, approvals, exports, and upcoming lease deadlines sync to your Notification Center.',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _buildNotifToggle(
            icon: Icons.description_outlined,
            title: 'Lease Contract Changes & Lifecycle',
            subtitle:
                'Additions, edits, bulk imports, modifications/remeasurements, early terminations, deletions, and ICFR approvals.',
            value: prefs.enableContractAlerts,
            onChanged: (v) => prefsNotifier.update(enableContractAlerts: v),
          ),
          const SizedBox(height: 12),
          _buildNotifToggle(
            icon: Icons.event_available_outlined,
            title: 'Upcoming Deadlines & Action-Required Alerts',
            subtitle:
                'Expiring leases, upcoming rent escalations, pending Maker-Checker approvals, unfinished drafts, plan quota & trial alerts.',
            value: prefs.enableUpcomingAlerts,
            onChanged: (v) => prefsNotifier.update(enableUpcomingAlerts: v),
          ),
          const SizedBox(height: 12),
          _buildNotifToggle(
            icon: Icons.assessment_outlined,
            title: 'Disclosures, Exports & Period Close Locks',
            subtitle:
                'Statutory report generation, Excel/CSV working paper downloads, transitions, and ICFR period close locks.',
            value: prefs.enableReportAlerts,
            onChanged: (v) => prefsNotifier.update(enableReportAlerts: v),
          ),
          const SizedBox(height: 12),
          _buildNotifToggle(
            icon: Icons.people_outline,
            title: 'Team, Settings & Billing Updates',
            subtitle:
                'User invites, role changes, suspensions/removals, company/accounting config edits, 2FA/security, and subscription updates.',
            value: prefs.enableTeamAndSettingsAlerts,
            onChanged: (v) =>
                prefsNotifier.update(enableTeamAndSettingsAlerts: v),
          ),
          const SizedBox(height: 20),
          _buildDropdown(
            'Upcoming Expiry & Rent Escalation Reminder Window',
            horizonOptions.contains(horizonLabel) ? horizonLabel : '180 days',
            horizonOptions,
            (val) {
              if (val == null) return;
              final days = int.tryParse(val.split(' ').first) ?? 180;
              prefsNotifier.update(upcomingHorizonDays: days);
              _showToast(
                'Upcoming alert window updated to next $days days (synced with Dashboard & Notification Center).',
              );
            },
          ),
          const SizedBox(height: 20),
          Wrap(
            spacing: 12,
            runSpacing: 10,
            children: [
              OutlinedButton.icon(
                onPressed: () {
                  ref.read(notificationsProvider.notifier).notify(
                    title: 'Notifications Sync Verified',
                    message:
                        'Your Notification Center is active and synced across contracts, schedules, disclosures, team, and settings.',
                    category: NotificationCategory.settings,
                    severity: NotificationSeverity.success,
                    actionRoute: '/dashboard',
                    actionLabel: 'Go to dashboard',
                    bypassPreferences: true,
                  );
                  _showToast(
                    'Test notification sent — check the bell icon in the top bar!',
                  );
                },
                icon: const Icon(Icons.notifications_active_outlined, size: 17),
                label: const Text('Send test notification'),
              ),
              if (alertState.dismissedIds.isNotEmpty)
                OutlinedButton.icon(
                  onPressed: () {
                    ref.read(liveAlertStateProvider.notifier).restoreAll();
                    _showToast('All dismissed upcoming alerts restored.');
                  },
                  icon: const Icon(Icons.restore, size: 17),
                  label: Text(
                    'Restore ${alertState.dismissedIds.length} dismissed alert(s)',
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildNotifToggle({
    required IconData icon,
    required String title,
    required String subtitle,
    required bool value,
    required ValueChanged<bool> onChanged,
  }) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: const Color(0xFFF8FAFC),
        border: Border.all(color: const Color(0xFFE2E8F0)),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              color: const Color(0xFFEEF2FF),
              borderRadius: BorderRadius.circular(8),
            ),
            child: Icon(icon, size: 18, color: const Color(0xFF4F46E5)),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: const TextStyle(
                    fontWeight: FontWeight.w600,
                    fontSize: 14,
                    color: Color(0xFF0F172A),
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  subtitle,
                  style: const TextStyle(
                    fontSize: 12.5,
                    color: Color(0xFF64748B),
                    height: 1.4,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 10),
          Switch(value: value, onChanged: onChanged),
        ],
      ),
    );
  }

  // 5. Security Settings
  Widget _buildSecuritySettings(UserProfileData user) {
    return _SettingsCard(
      title: 'Account Security',
      description: 'Update your password and manage two-factor authentication.',
      child: Column(
        children: [
          _buildControlledField(
            'Current Password',
            _currentPwdCtrl,
            obscureText: true,
          ),
          const SizedBox(height: 16),
          _buildControlledField(
            'New Password (min 8 characters)',
            _newPwdCtrl,
            obscureText: true,
          ),
          const SizedBox(height: 16),
          _buildControlledField(
            'Confirm New Password',
            _confirmPwdCtrl,
            obscureText: true,
          ),
          const SizedBox(height: 24),
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              border: Border.all(color: const Color(0xFFE2E8F0)),
              borderRadius: BorderRadius.circular(8),
            ),
            child: Row(
              children: [
                const Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Enforce Two-Factor Authentication (2FA)',
                        style: TextStyle(
                          fontWeight: FontWeight.w600,
                          color: Color(0xFF0F172A),
                        ),
                      ),
                      SizedBox(height: 4),
                      Text(
                        'Require multi-factor verification for Maker-Checker approvals and period locks.',
                        style: TextStyle(
                          fontSize: 13,
                          color: Color(0xFF64748B),
                        ),
                      ),
                    ],
                  ),
                ),
                Switch(
                  value: user.twoFactorEnabled,
                  onChanged: (v) async {
                    await ref
                        .read(userProfileProvider.notifier)
                        .updateProfile(twoFactorEnabled: v);
                    ref.read(notificationsProvider.notifier).notify(
                      title: v
                          ? 'Two-Factor Authentication Enabled'
                          : 'Two-Factor Authentication Disabled',
                      message: v
                          ? '2FA is now required for Maker-Checker approvals and ICFR period locks.'
                          : '2FA enforcement has been turned off for this workspace.',
                      category: NotificationCategory.settings,
                      severity: v
                          ? NotificationSeverity.success
                          : NotificationSeverity.warning,
                      actionRoute: '/settings?tab=security',
                      actionLabel: 'Security',
                    );
                    ref.read(auditServiceProvider).logEvent(
                      action: v ? '2FA Enabled' : '2FA Disabled',
                      module: 'Security',
                      details: v
                          ? 'Enabled Two-Factor Authentication requirement for workspace controls.'
                          : 'Disabled Two-Factor Authentication requirement.',
                    );
                    _showToast(
                      v
                          ? '2FA requirement enabled for this workspace.'
                          : '2FA requirement disabled.',
                    );
                  },
                ),
              ],
            ),
          ),
          const SizedBox(height: 24),
          Align(
            alignment: Alignment.centerRight,
            child: ElevatedButton(
              onPressed: _updatePassword,
              child: const Text('Update Password'),
            ),
          ),
        ],
      ),
    );
  }

  // 5. Billing Settings
  Widget _buildBillingSettings() {
    final subAsync = ref.watch(subscriptionProvider);
    final sub = subAsync.valueOrNull;
    final planName = sub?.currentPlan.name ?? 'Starter';
    final status = sub?.status ?? 'TRIAL';

    return _SettingsCard(
      title: 'Current Subscription',
      description: 'Manage your plan tier, lease quota, and GST invoices.',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 12,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(
                '$planName Plan',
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
                child: Text(
                  status,
                  style: const TextStyle(
                    color: Color(0xFF10B981),
                    fontWeight: FontWeight.w600,
                    fontSize: 12,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Text(
            sub != null
                ? 'Active Leases: ${sub.leasesUsed} / ${sub.leasesLimit >= 9999 ? 'Unlimited' : sub.leasesLimit}'
                : 'Manage plans and Razorpay checkout on the Billing page.',
            style: const TextStyle(color: Color(0xFF475569)),
          ),
          const SizedBox(height: 20),
          OutlinedButton.icon(
            onPressed: () => context.go('/subscription'),
            icon: const Icon(Icons.credit_card, size: 16),
            label: const Text('Manage Subscription & Invoices'),
            style: OutlinedButton.styleFrom(
              foregroundColor: const Color(0xFF4F46E5),
              side: const BorderSide(color: Color(0xFF4F46E5)),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildControlledField(
    String label,
    TextEditingController controller, {
    bool obscureText = false,
    String? hint,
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
          controller: controller,
          obscureText: obscureText,
          style: const TextStyle(color: Color(0xFF0F172A), fontSize: 14),
          decoration: InputDecoration(hintText: hint),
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
    final safeValue = options.contains(value) ? value : options.first;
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
          padding: const EdgeInsets.symmetric(horizontal: 14),
          decoration: BoxDecoration(
            border: Border.all(color: const Color(0xFFE2E8F0)),
            borderRadius: BorderRadius.circular(8),
          ),
          child: DropdownButtonHideUnderline(
            child: DropdownButton<String>(
              isExpanded: true,
              value: safeValue,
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
    final pad = MediaQuery.sizeOf(context).width < 600 ? 18.0 : 28.0;
    return Container(
      width: double.infinity,
      padding: EdgeInsets.all(pad),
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
          const SizedBox(height: 24),
          child,
        ],
      ),
    );
  }
}
