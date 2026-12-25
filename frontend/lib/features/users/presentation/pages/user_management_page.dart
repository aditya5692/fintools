import 'dart:convert';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../../core/storage/web_storage.dart';
import '../../providers/user_management_provider.dart';
import '../../../subscription/providers/subscription_provider.dart';
import '../../../auth/domain/user_profile.dart';
import '../../../audit/data/audit_service.dart';
import 'package:go_router/go_router.dart';

class UserManagementPage extends ConsumerStatefulWidget {
  const UserManagementPage({super.key});

  @override
  ConsumerState<UserManagementPage> createState() => _UserManagementPageState();
}

class _UserManagementPageState extends ConsumerState<UserManagementPage>
    with SingleTickerProviderStateMixin {
  bool _isSidePanelOpen = false;
  AuthUserProfile? _editingUser;
  late TabController _tabController;
  String _auditSearch = '';
  String _auditModuleFilter = 'All';

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 3, vsync: this);
  }

  @override
  void dispose() {
    _tabController.dispose();
    super.dispose();
  }

  void _openSidePanel([AuthUserProfile? user]) {
    setState(() {
      _editingUser = user;
      _isSidePanelOpen = true;
    });
  }

  void _closeSidePanel() {
    setState(() {
      _isSidePanelOpen = false;
      _editingUser = null;
    });
  }

  @override
  Widget build(BuildContext context) {
    return Stack(
      children: [
        _buildMainContent(),
        if (_isSidePanelOpen)
          Positioned(
            right: 0,
            top: 0,
            bottom: 0,
            child: _UserFormSidePanel(
              user: _editingUser,
              onClose: _closeSidePanel,
            ),
          ),
      ],
    );
  }

  Widget _buildMainContent() {
    final state = ref.watch(userManagementProvider);
    final subData = ref.watch(subscriptionProvider).valueOrNull;
    final allUsers = ref.watch(usersStreamProvider).value ?? [];

    final activeCount = allUsers.where((u) => u.status == 'Active').length;
    final invitedCount = allUsers.where((u) => u.status == 'Invited').length;
    final suspendedCount = allUsers
        .where((u) => u.status == 'Suspended')
        .length;

    final seatLimit = subData?.usersLimit ?? 9999;
    final seatsUsed = allUsers.length;
    final isAtLimit = seatsUsed >= seatLimit;
    final seatsUsedText = subData?.currentTier == PlanTier.enterprise
        ? '$seatsUsed / ∞'
        : '$seatsUsed / $seatLimit';

    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 18, 24, 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // ─── Compact Header ─────────────────────────────
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 12,
            runSpacing: 10,
            children: [
              const Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'User Management & Access Controls',
                    style: TextStyle(
                      fontSize: 22,
                      fontWeight: FontWeight.bold,
                      color: Color(0xFF0F172A),
                    ),
                  ),
                  SizedBox(height: 2),
                  Text(
                    'Manage team seats, ICFR Maker-Checker roles, granular permissions, and workspace governance.',
                    style: TextStyle(color: Color(0xFF64748B), fontSize: 13.5),
                  ),
                ],
              ),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  OutlinedButton.icon(
                    onPressed: allUsers.isEmpty
                        ? null
                        : () => _exportUsersCsv(allUsers),
                    icon: const Icon(Icons.download, size: 16),
                    label: const Text('Export Roster'),
                    style: OutlinedButton.styleFrom(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 12,
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  if (subData != null)
                    ElevatedButton.icon(
                      onPressed: isAtLimit
                          ? () => context.go('/subscription')
                          : () => _openSidePanel(),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: isAtLimit
                            ? Colors.white
                            : const Color(0xFF4F46E5),
                        foregroundColor: isAtLimit
                            ? const Color(0xFFEF4444)
                            : Colors.white,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 16,
                          vertical: 12,
                        ),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(8),
                          side: isAtLimit
                              ? const BorderSide(color: Color(0xFFFCA5A5))
                              : BorderSide.none,
                        ),
                      ),
                      icon: Icon(
                        isAtLimit ? Icons.upgrade : Icons.person_add,
                        size: 16,
                      ),
                      label: Text(
                        isAtLimit ? 'Upgrade Plan (Limit)' : 'Add Team Member',
                      ),
                    ),
                ],
              ),
            ],
          ),
          const SizedBox(height: 14),

          // ─── Compact Stat Cards ─────────────────────────
          Row(
            children: [
              _statCard(
                'Seats Used',
                seatsUsedText,
                Icons.group,
                isAtLimit ? const Color(0xFFEF4444) : const Color(0xFF4F46E5),
              ),
              const SizedBox(width: 12),
              _statCard(
                'Active',
                '$activeCount',
                Icons.check_circle,
                const Color(0xFF10B981),
              ),
              const SizedBox(width: 12),
              _statCard(
                'Invited',
                '$invitedCount',
                Icons.mail_outline,
                const Color(0xFFF59E0B),
              ),
              const SizedBox(width: 12),
              _statCard(
                'Suspended',
                '$suspendedCount',
                Icons.block,
                const Color(0xFFEF4444),
              ),
            ],
          ),
          const SizedBox(height: 14),

          // ─── Tab Bar ────────────────────────────
          Container(
            decoration: BoxDecoration(
              color: const Color(0xFFF1F5F9),
              borderRadius: BorderRadius.circular(10),
            ),
            child: TabBar(
              controller: _tabController,
              indicator: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(8),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.06),
                    blurRadius: 4,
                    offset: const Offset(0, 1),
                  ),
                ],
              ),
              indicatorPadding: const EdgeInsets.all(4),
              indicatorSize: TabBarIndicatorSize.tab,
              labelColor: const Color(0xFF0F172A),
              unselectedLabelColor: const Color(0xFF64748B),
              labelStyle: const TextStyle(
                fontWeight: FontWeight.w600,
                fontSize: 13.5,
              ),
              dividerHeight: 0,
              tabs: const [
                Tab(
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.people, size: 16),
                      SizedBox(width: 6),
                      Text('Team Members'),
                    ],
                  ),
                ),
                Tab(
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.admin_panel_settings_outlined, size: 16),
                      SizedBox(width: 6),
                      Text('Roles & Controls (ICFR)'),
                    ],
                  ),
                ),
                Tab(
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.history, size: 16),
                      SizedBox(width: 6),
                      Text('Activity Log'),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),

          // ─── Tab Content ────────────────────────
          Expanded(
            child: TabBarView(
              controller: _tabController,
              children: [
                _buildUsersTab(state, allUsers.length),
                _buildRolesAndControlsTab(),
                _buildActivityLogTab(),
              ],
            ),
          ),
        ],
      ),
    );
  }

  // ═══════════════════════════════════════════════════════════════════════════
  // USERS TAB
  // ═══════════════════════════════════════════════════════════════════════════

  Widget _buildUsersTab(UserManagementState state, int totalUsers) {
    final filteredUsers = ref.watch(filteredUsersProvider);
    final usersStream = ref.watch(usersStreamProvider);

    return Column(
      children: [
        // Search & Filter bar
        _buildSearchFilterBar(state, filteredUsers.length, totalUsers),
        const SizedBox(height: 12),

        // Bulk action bar
        if (state.selectedUserIds.isNotEmpty) _buildBulkActionBar(state),

        // Table
        Expanded(
          child: Container(
            width: double.infinity,
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: const Color(0xFFE2E8F0)),
            ),
            child: usersStream.isLoading && filteredUsers.isEmpty
                ? const Center(
                    child: CircularProgressIndicator(color: Color(0xFF4F46E5)),
                  )
                : state.error != null
                ? Center(
                    child: Text(
                      'Error: ${state.error}',
                      style: const TextStyle(color: Colors.red),
                    ),
                  )
                : Column(
                    children: [
                      if (usersStream.isLoading || state.isLoading)
                        const LinearProgressIndicator(color: Color(0xFF4F46E5)),
                      Expanded(
                        child: SingleChildScrollView(
                          child: SingleChildScrollView(
                            scrollDirection: Axis.horizontal,
                            child: DataTable(
                              headingRowColor: WidgetStateProperty.all(
                                const Color(0xFFF8FAFC),
                              ),
                              headingTextStyle: const TextStyle(
                                fontWeight: FontWeight.w600,
                                color: Color(0xFF475569),
                                fontSize: 12,
                              ),
                              dataTextStyle: const TextStyle(
                                color: Color(0xFF334155),
                                fontSize: 13,
                              ),
                              columns: [
                                DataColumn(
                                  label: Checkbox(
                                    value:
                                        state.selectedUserIds.length ==
                                            filteredUsers.length &&
                                        filteredUsers.isNotEmpty,
                                    tristate: true,
                                    onChanged: (_) {
                                      if (state.selectedUserIds.length ==
                                          filteredUsers.length) {
                                        ref
                                            .read(userManagementProvider.notifier)
                                            .deselectAll();
                                      } else {
                                        ref
                                            .read(userManagementProvider.notifier)
                                            .selectAll(filteredUsers);
                                      }
                                    },
                                    activeColor: const Color(0xFF4F46E5),
                                  ),
                                ),
                                const DataColumn(label: Text('User')),
                                const DataColumn(label: Text('Role')),
                                const DataColumn(label: Text('Permissions')),
                                const DataColumn(label: Text('Status')),
                                const DataColumn(label: Text('Department')),
                                const DataColumn(label: Text('Last Active')),
                                const DataColumn(label: Text('Controls')),
                              ],
                              rows: filteredUsers.map((user) {
                                final enabledPerms = user.effectivePermissions
                                    .values
                                    .where((v) => v)
                                    .length;
                                final totalPerms = PermissionKeys.all.length;
                                return DataRow(
                                  selected: state.selectedUserIds.contains(
                                    user.uid,
                                  ),
                                  cells: [
                                    DataCell(
                                      Checkbox(
                                        value: state.selectedUserIds.contains(
                                          user.uid,
                                        ),
                                        onChanged: (_) => ref
                                            .read(userManagementProvider.notifier)
                                            .toggleSelection(user.uid),
                                        activeColor: const Color(0xFF4F46E5),
                                      ),
                                    ),
                                    DataCell(
                                      Row(
                                        children: [
                                          _avatar(user),
                                          const SizedBox(width: 10),
                                          Column(
                                            mainAxisAlignment:
                                                MainAxisAlignment.center,
                                            crossAxisAlignment:
                                                CrossAxisAlignment.start,
                                            children: [
                                              Text(
                                                user.name,
                                                style: const TextStyle(
                                                  fontWeight: FontWeight.w600,
                                                  fontSize: 13.5,
                                                ),
                                              ),
                                              Text(
                                                user.email,
                                                style: const TextStyle(
                                                  color: Color(0xFF94A3B8),
                                                  fontSize: 11.5,
                                                ),
                                              ),
                                            ],
                                          ),
                                        ],
                                      ),
                                    ),
                                    DataCell(
                                      _buildRoleBadge(user.role),
                                    ),
                                    DataCell(
                                      Tooltip(
                                        message: PermissionKeys.all
                                            .where((p) => user.hasPermission(p.key))
                                            .map((p) => '✓ ${p.label}')
                                            .join('\n'),
                                        child: Container(
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 8,
                                            vertical: 3,
                                          ),
                                          decoration: BoxDecoration(
                                            color: const Color(0xFFF1F5F9),
                                            borderRadius: BorderRadius.circular(6),
                                          ),
                                          child: Text(
                                            '$enabledPerms / $totalPerms',
                                            style: const TextStyle(
                                              fontSize: 12,
                                              fontWeight: FontWeight.w600,
                                              color: Color(0xFF334155),
                                            ),
                                          ),
                                        ),
                                      ),
                                    ),
                                    DataCell(_buildStatusBadge(user.status)),
                                    DataCell(
                                      Text(
                                        user.department ?? '—',
                                        style: const TextStyle(fontSize: 13),
                                      ),
                                    ),
                                    DataCell(
                                      Text(
                                        user.lastActiveRelative,
                                        style: const TextStyle(
                                          color: Color(0xFF94A3B8),
                                          fontSize: 12,
                                        ),
                                      ),
                                    ),
                                    DataCell(
                                      Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          if (user.status == 'Invited')
                                            IconButton(
                                              icon: const Icon(
                                                Icons.send_outlined,
                                                color: Color(0xFF4F46E5),
                                                size: 17,
                                              ),
                                              onPressed: () {
                                                ref
                                                    .read(
                                                      userManagementProvider
                                                          .notifier,
                                                    )
                                                    .resendInvite(user);
                                                ScaffoldMessenger.of(context)
                                                    .showSnackBar(
                                                  SnackBar(
                                                    content: Text(
                                                      'Invitation resent to ${user.email}',
                                                    ),
                                                    backgroundColor:
                                                        const Color(0xFF10B981),
                                                  ),
                                                );
                                              },
                                              tooltip: 'Resend Invitation',
                                            ),
                                          IconButton(
                                            icon: Icon(
                                              user.status == 'Active'
                                                  ? Icons.pause_circle_outline
                                                  : Icons.play_circle_outline,
                                              color: user.status == 'Active'
                                                  ? const Color(0xFFD97706)
                                                  : const Color(0xFF10B981),
                                              size: 18,
                                            ),
                                            onPressed: () async {
                                              final err = await ref
                                                  .read(
                                                    userManagementProvider
                                                        .notifier,
                                                  )
                                                  .toggleUserStatus(user);
                                              if (err != null && mounted) {
                                                ScaffoldMessenger.of(context)
                                                    .showSnackBar(
                                                  SnackBar(
                                                    content: Text(err),
                                                    backgroundColor:
                                                        const Color(0xFFEF4444),
                                                  ),
                                                );
                                              }
                                            },
                                            tooltip: user.status == 'Active'
                                                ? 'Suspend User'
                                                : 'Activate User',
                                          ),
                                          IconButton(
                                            icon: const Icon(
                                              Icons.edit_outlined,
                                              color: Color(0xFF64748B),
                                              size: 18,
                                            ),
                                            onPressed: () =>
                                                _openSidePanel(user),
                                            tooltip:
                                                'Edit Role & Permissions',
                                          ),
                                          if (user.role != Role.superAdmin)
                                            IconButton(
                                              icon: const Icon(
                                                Icons.delete_outline,
                                                color: Color(0xFFEF4444),
                                                size: 18,
                                              ),
                                              onPressed: () =>
                                                  _confirmDelete(user),
                                              tooltip: 'Remove User',
                                            ),
                                        ],
                                      ),
                                    ),
                                  ],
                                );
                              }).toList(),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
          ),
        ),
      ],
    );
  }

  Widget _buildSearchFilterBar(
    UserManagementState state,
    int filteredCount,
    int totalCount,
  ) {
    return Row(
      children: [
        // Search
        SizedBox(
          width: 280,
          child: TextFormField(
            initialValue: state.searchQuery,
            decoration: InputDecoration(
              hintText: 'Search by name or email...',
              prefixIcon: const Icon(Icons.search, size: 20),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(8),
              ),
              contentPadding: const EdgeInsets.symmetric(vertical: 12),
              filled: true,
              fillColor: Colors.white,
            ),
            onChanged: (v) =>
                ref.read(userManagementProvider.notifier).setSearchQuery(v),
          ),
        ),
        const SizedBox(width: 12),

        // Role filter
        _filterDropdown(
          'Role',
          state.roleFilter,
          [
            'All',
            Role.userAdmin.displayName,
            Role.reviewer.displayName,
            Role.editor.displayName,
            Role.userTenant.displayName,
          ],
          (v) => ref.read(userManagementProvider.notifier).setRoleFilter(v),
        ),
        const SizedBox(width: 8),

        // Status filter
        _filterDropdown(
          'Status',
          state.statusFilter,
          ['All', 'Active', 'Invited', 'Suspended'],
          (v) => ref.read(userManagementProvider.notifier).setStatusFilter(v),
        ),
        const Spacer(),
        Text(
          '$filteredCount of $totalCount users',
          style: const TextStyle(color: Color(0xFF94A3B8), fontSize: 13),
        ),
      ],
    );
  }

  Widget _buildBulkActionBar(UserManagementState state) {
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      decoration: BoxDecoration(
        color: const Color(0xFFEEF2FF),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: const Color(0xFFC7D2FE)),
      ),
      child: Row(
        children: [
          Icon(Icons.check_circle, color: const Color(0xFF4F46E5), size: 18),
          const SizedBox(width: 8),
          Text(
            '${state.selectedUserIds.length} selected',
            style: const TextStyle(
              fontWeight: FontWeight.w600,
              color: Color(0xFF4F46E5),
              fontSize: 13,
            ),
          ),
          const SizedBox(width: 24),
          _bulkBtn(
            'Change Role',
            Icons.swap_horiz,
            () => _showBulkRoleDialog(),
          ),
          const SizedBox(width: 8),
          _bulkBtn('Activate', Icons.play_circle_outline, () async {
            final err = await ref
                .read(userManagementProvider.notifier)
                .bulkActivate();
            if (err != null && mounted) {
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(
                  content: Text(err),
                  backgroundColor: const Color(0xFFEF4444),
                ),
              );
            }
          }),
          const SizedBox(width: 8),
          _bulkBtn('Suspend', Icons.pause_circle_outline, () async {
            final err = await ref
                .read(userManagementProvider.notifier)
                .bulkSuspend();
            if (err != null && mounted) {
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(
                  content: Text(err),
                  backgroundColor: const Color(0xFFEF4444),
                ),
              );
            }
          }),
          const SizedBox(width: 8),
          _bulkBtn(
            'Remove',
            Icons.delete_outline,
            () => _confirmBulkDelete(),
            isDestructive: true,
          ),
          const Spacer(),
          TextButton(
            onPressed: () =>
                ref.read(userManagementProvider.notifier).deselectAll(),
            child: const Text(
              'Clear selection',
              style: TextStyle(color: Color(0xFF64748B)),
            ),
          ),
        ],
      ),
    );
  }

  void _exportUsersCsv(List<AuthUserProfile> users) {
    final buf = StringBuffer(
      'Name,Email,Role,Status,Department,Create/Edit Leases,Approve Amendments,Terminate Leases,Lock Periods,Export Disclosures,Manage Users\n',
    );
    String q(String s) => '"${s.replaceAll('"', '""')}"';
    for (final u in users) {
      final p = u.effectivePermissions;
      buf.writeln(
        '${q(u.name)},${q(u.email)},${q(u.role.displayName)},${q(u.status)},${q(u.department ?? '')},'
        '${p[PermissionKeys.createEditLeases] == true ? 'Yes' : 'No'},'
        '${p[PermissionKeys.approveAmendments] == true ? 'Yes' : 'No'},'
        '${p[PermissionKeys.terminateLeases] == true ? 'Yes' : 'No'},'
        '${p[PermissionKeys.lockPeriods] == true ? 'Yes' : 'No'},'
        '${p[PermissionKeys.exportDisclosures] == true ? 'Yes' : 'No'},'
        '${p[PermissionKeys.manageUsers] == true ? 'Yes' : 'No'}',
      );
    }
    final today = DateTime.now().toIso8601String().split('T').first;
    triggerBrowserDownload(
      Uint8List.fromList(utf8.encode(buf.toString())),
      'Fintools_Users_Access_Roster_$today.csv',
      'text/csv',
    );
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('Exported ${users.length} user(s) & permissions to CSV'),
        backgroundColor: const Color(0xFF10B981),
      ),
    );
  }

  // ═══════════════════════════════════════════════════════════════════════════
  // ROLES & ACCESS CONTROLS TAB (ICFR MAKER-CHECKER)
  // ═══════════════════════════════════════════════════════════════════════════

  Widget _buildRolesAndControlsTab() {
    final controls = ref.watch(workspaceSecurityControlsProvider);
    final notifier = ref.read(workspaceSecurityControlsProvider.notifier);
    const workspaceRoles = [
      Role.userAdmin,
      Role.reviewer,
      Role.editor,
      Role.userTenant,
    ];

    return SingleChildScrollView(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // 1. Workspace Governance & Security Controls
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(18),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: const Color(0xFFE2E8F0)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Row(
                  children: [
                    Icon(
                      Icons.verified_user_outlined,
                      size: 18,
                      color: Color(0xFF4F46E5),
                    ),
                    SizedBox(width: 8),
                    Text(
                      'Workspace Governance & ICFR Access Controls',
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.bold,
                        color: Color(0xFF0F172A),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                const Text(
                  'Configure Segregation of Duties (Maker-Checker), period-lock safeguards, and external auditor restrictions. Changes are logged in the ICFR Audit Trail.',
                  style: TextStyle(fontSize: 12.5, color: Color(0xFF64748B)),
                ),
                const SizedBox(height: 12),
                _controlSwitchTile(
                  title: 'Require Maker-Checker Approval for Leases & Amendments',
                  subtitle:
                      'Draft contracts, Day-2 modifications, and early terminations prepared by Lease Preparers require Approver / Admin sign-off.',
                  value: controls.requireMakerCheckerApproval,
                  onChanged: (v) => notifier.update(
                    controls.copyWith(requireMakerCheckerApproval: v),
                    'Maker-Checker Approval ${v ? 'enabled' : 'disabled'}',
                  ),
                ),
                const Divider(height: 1),
                _controlSwitchTile(
                  title: 'Prevent Self-Approval (Segregation of Duties)',
                  subtitle:
                      'A user who creates or amends a lease cannot approve their own entry (enforced for statutory audit compliance).',
                  value: controls.preventSelfApproval,
                  onChanged: (v) => notifier.update(
                    controls.copyWith(preventSelfApproval: v),
                    'Self-Approval Prevention ${v ? 'enabled' : 'disabled'}',
                  ),
                ),
                const Divider(height: 1),
                _controlSwitchTile(
                  title: 'Enforce ICFR Reporting Period Close Locks',
                  subtitle:
                      'Block retroactive amendments or terminations on or before the locked reporting period cutoff date.',
                  value: controls.enforcePeriodCloseLock,
                  onChanged: (v) => notifier.update(
                    controls.copyWith(enforcePeriodCloseLock: v),
                    'ICFR Period Close Lock Guard ${v ? 'enabled' : 'disabled'}',
                  ),
                ),
                const Divider(height: 1),
                _controlSwitchTile(
                  title: 'Enforce Strict Read-Only Mode for External Auditors',
                  subtitle:
                      'Auditor / Viewer seats can view all schedules, statutory disclosures, audit trails & Excel packs without mutating data.',
                  value: controls.enforceAuditorReadOnly,
                  onChanged: (v) => notifier.update(
                    controls.copyWith(enforceAuditorReadOnly: v),
                    'External Auditor Read-Only Lock ${v ? 'enabled' : 'disabled'}',
                  ),
                ),
                const Divider(height: 1),
                _controlSwitchTile(
                  title: 'Log Every Excel Export & Disclosure Download',
                  subtitle:
                      'Capture user identity, reporting date, and timestamp in the Activity Log whenever Excel working papers are exported.',
                  value: controls.logAllExcelExports,
                  onChanged: (v) => notifier.update(
                    controls.copyWith(logAllExcelExports: v),
                    'Excel Export Audit Logging ${v ? 'enabled' : 'disabled'}',
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),

          // 2. Role Permissions Matrix (ICFR)
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(18),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: const Color(0xFFE2E8F0)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Role-Based Access Control (RBAC) Matrix',
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.bold,
                    color: Color(0xFF0F172A),
                  ),
                ),
                const SizedBox(height: 4),
                const Text(
                  'Default permissions per role (individual users can also have granular overrides in the Edit Member panel).',
                  style: TextStyle(fontSize: 12.5, color: Color(0xFF64748B)),
                ),
                const SizedBox(height: 12),
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: DataTable(
                    headingRowColor: WidgetStateProperty.all(
                      const Color(0xFFF8FAFC),
                    ),
                    columns: [
                      const DataColumn(label: Text('Capability / Control')),
                      ...workspaceRoles.map(
                        (r) => DataColumn(label: _buildRoleBadge(r)),
                      ),
                    ],
                    rows: PermissionKeys.all.map((perm) {
                      return DataRow(
                        cells: [
                          DataCell(
                            Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  perm.label,
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w600,
                                    fontSize: 13,
                                  ),
                                ),
                                Text(
                                  perm.description,
                                  style: const TextStyle(
                                    fontSize: 11,
                                    color: Color(0xFF64748B),
                                  ),
                                ),
                              ],
                            ),
                          ),
                          ...workspaceRoles.map((r) {
                            final allowed =
                                r.defaultPermissions[perm.key] == true;
                            return DataCell(
                              Center(
                                child: Icon(
                                  allowed ? Icons.check_circle : Icons.remove_circle_outline,
                                  size: 18,
                                  color: allowed
                                      ? const Color(0xFF10B981)
                                      : const Color(0xFFCBD5E1),
                                ),
                              ),
                            );
                          }),
                        ],
                      );
                    }).toList(),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _controlSwitchTile({
    required String title,
    required String subtitle,
    required bool value,
    required ValueChanged<bool> onChanged,
  }) {
    return SwitchListTile(
      contentPadding: const EdgeInsets.symmetric(vertical: 4),
      activeTrackColor: const Color(0xFF4F46E5),
      title: Text(
        title,
        style: const TextStyle(
          fontSize: 13.5,
          fontWeight: FontWeight.w600,
          color: Color(0xFF0F172A),
        ),
      ),
      subtitle: Text(
        subtitle,
        style: const TextStyle(fontSize: 12, color: Color(0xFF64748B)),
      ),
      value: value,
      onChanged: onChanged,
    );
  }

  // ═══════════════════════════════════════════════════════════════════════════
  // ACTIVITY LOG / ICFR AUDIT TRAIL TAB
  // ═══════════════════════════════════════════════════════════════════════════

  void _exportAuditCsv(List<AuditLogEntry> logs) {
    final buf = StringBuffer('Timestamp,User,Module,Action,Details\n');
    String q(String s) => '"${s.replaceAll('"', '""')}"';
    for (final l in logs) {
      buf.writeln(
        '${q(l.timestamp.toIso8601String())},${q(l.userName)},${q(l.module)},${q(l.action)},${q(l.details)}',
      );
    }
    final today = DateTime.now().toIso8601String().split('T').first;
    triggerBrowserDownload(
      Uint8List.fromList(utf8.encode(buf.toString())),
      'Fintools_ICFR_Audit_Trail_$today.csv',
      'text/csv',
    );
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('Exported ${logs.length} audit trail entries to CSV'),
        backgroundColor: const Color(0xFF10B981),
      ),
    );
  }

  Widget _buildActivityLogTab() {
    final logsStream = ref.watch(auditLogsStreamProvider);

    if (logsStream.isLoading) {
      return const Center(child: CircularProgressIndicator());
    }

    final allLogs = logsStream.value ?? [];
    const modules = [
      'All',
      'Contracts',
      'Amendments',
      'Reporting',
      'Migration',
      'Special Leases',
      'Users',
      'Settings',
      'Security',
      'Billing',
    ];

    final q = _auditSearch.trim().toLowerCase();
    final filtered = allLogs.where((log) {
      if (_auditModuleFilter != 'All' && log.module != _auditModuleFilter) {
        return false;
      }
      if (q.isNotEmpty) {
        final hay =
            '${log.userName} ${log.module} ${log.action} ${log.details}'
                .toLowerCase();
        if (!hay.contains(q)) return false;
      }
      return true;
    }).toList();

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
          // Audit Trail Toolbar
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 10),
            child: Wrap(
              spacing: 12,
              runSpacing: 10,
              crossAxisAlignment: WrapCrossAlignment.center,
              alignment: WrapAlignment.spaceBetween,
              children: [
                SizedBox(
                  width: 300,
                  child: TextField(
                    onChanged: (v) => setState(() => _auditSearch = v),
                    decoration: InputDecoration(
                      hintText: 'Search audit trail (lease, user, action)...',
                      prefixIcon: const Icon(Icons.search, size: 18),
                      isDense: true,
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(8),
                      ),
                    ),
                  ),
                ),
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      '${filtered.length} of ${allLogs.length} events',
                      style: const TextStyle(
                        fontSize: 12.5,
                        color: Color(0xFF64748B),
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                    const SizedBox(width: 12),
                    OutlinedButton.icon(
                      onPressed: filtered.isEmpty
                          ? null
                          : () => _exportAuditCsv(filtered),
                      icon: const Icon(Icons.download_outlined, size: 16),
                      label: const Text('Export Audit CSV'),
                    ),
                  ],
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: modules.map((m) {
                  final selected = _auditModuleFilter == m;
                  return Padding(
                    padding: const EdgeInsets.only(right: 6),
                    child: ChoiceChip(
                      label: Text(m, style: const TextStyle(fontSize: 12)),
                      selected: selected,
                      onSelected: (_) =>
                          setState(() => _auditModuleFilter = m),
                    ),
                  );
                }).toList(),
              ),
            ),
          ),
          const Divider(height: 1, color: Color(0xFFE2E8F0)),
          Expanded(
            child: filtered.isEmpty
                ? Center(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(
                          Icons.history,
                          size: 46,
                          color: Color(0xFFCBD5E1),
                        ),
                        const SizedBox(height: 10),
                        Text(
                          allLogs.isEmpty
                              ? 'No audit events recorded yet'
                              : 'No audit events match your filter',
                          style: const TextStyle(
                            color: Color(0xFF475569),
                            fontWeight: FontWeight.w600,
                            fontSize: 15,
                          ),
                        ),
                        const SizedBox(height: 4),
                        const Text(
                          'Every lease creation, modification, termination, ICFR approval, migration, export, period lock, and settings update is logged here automatically.',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            color: Color(0xFF94A3B8),
                            fontSize: 12.5,
                          ),
                        ),
                      ],
                    ),
                  )
                : SingleChildScrollView(
                    child: SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: DataTable(
                        dataRowMinHeight: 46,
                        dataRowMaxHeight: 72,
                        headingRowColor: WidgetStateProperty.all(
                          const Color(0xFFF8FAFC),
                        ),
                        headingTextStyle: const TextStyle(
                          fontWeight: FontWeight.w600,
                          color: Color(0xFF475569),
                          fontSize: 12,
                        ),
                        dataTextStyle: const TextStyle(
                          color: Color(0xFF334155),
                          fontSize: 13,
                        ),
                        columns: const [
                          DataColumn(label: Text('Timestamp')),
                          DataColumn(label: Text('User')),
                          DataColumn(label: Text('Module')),
                          DataColumn(label: Text('Action')),
                          DataColumn(label: Text('Audit Details')),
                        ],
                        rows: filtered.map((log) {
                          return DataRow(
                            cells: [
                              DataCell(
                                Text(
                                  _formatTimestamp(log.timestamp),
                                  style: const TextStyle(
                                    color: Color(0xFF64748B),
                                    fontSize: 12,
                                  ),
                                ),
                              ),
                              DataCell(
                                Text(
                                  log.userName,
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                              DataCell(
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 8,
                                    vertical: 3,
                                  ),
                                  decoration: BoxDecoration(
                                    color: const Color(0xFFF1F5F9),
                                    borderRadius: BorderRadius.circular(6),
                                  ),
                                  child: Text(
                                    log.module,
                                    style: const TextStyle(
                                      fontSize: 11.5,
                                      fontWeight: FontWeight.w600,
                                      color: Color(0xFF475569),
                                    ),
                                  ),
                                ),
                              ),
                              DataCell(_actionBadge(log.action)),
                              DataCell(
                                SizedBox(
                                  width: 440,
                                  child: Text(
                                    log.details,
                                    maxLines: 3,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                              ),
                            ],
                          );
                        }).toList(),
                      ),
                    ),
                  ),
          ),
        ],
      ),
    );
  }

  // ═══════════════════════════════════════════════════════════════════════════
  // DIALOGS
  // ═══════════════════════════════════════════════════════════════════════════

  void _confirmDelete(AuthUserProfile user) {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: const Row(
          children: [
            Icon(Icons.warning_amber_rounded, color: Color(0xFFEF4444)),
            SizedBox(width: 8),
            Text('Confirm Removal'),
          ],
        ),
        content: RichText(
          text: TextSpan(
            style: const TextStyle(color: Color(0xFF334155), fontSize: 14),
            children: [
              const TextSpan(text: 'Are you sure you want to remove '),
              TextSpan(
                text: user.name,
                style: const TextStyle(fontWeight: FontWeight.bold),
              ),
              const TextSpan(
                text:
                    '? This action cannot be undone and will revoke all access.',
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text(
              'Cancel',
              style: TextStyle(color: Color(0xFF64748B)),
            ),
          ),
          ElevatedButton(
            onPressed: () async {
              Navigator.pop(ctx);
              final err = await ref
                  .read(userManagementProvider.notifier)
                  .removeUser(user.uid, userName: user.name);
              if (err != null && mounted) {
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(
                    content: Text(err),
                    backgroundColor: const Color(0xFFEF4444),
                  ),
                );
              }
            },
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFFEF4444),
              foregroundColor: Colors.white,
            ),
            child: const Text('Remove User'),
          ),
        ],
      ),
    );
  }

  void _confirmBulkDelete() {
    final count = ref.read(userManagementProvider).selectedUserIds.length;
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: const Row(
          children: [
            Icon(Icons.warning_amber_rounded, color: Color(0xFFEF4444)),
            SizedBox(width: 8),
            Text('Bulk Removal'),
          ],
        ),
        content: Text(
          'Remove $count selected users? Admin accounts will be preserved. This cannot be undone.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text(
              'Cancel',
              style: TextStyle(color: Color(0xFF64748B)),
            ),
          ),
          ElevatedButton(
            onPressed: () async {
              Navigator.pop(ctx);
              final err = await ref
                  .read(userManagementProvider.notifier)
                  .bulkRemove();
              if (err != null && mounted) {
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(
                    content: Text(err),
                    backgroundColor: const Color(0xFFEF4444),
                  ),
                );
              }
            },
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFFEF4444),
              foregroundColor: Colors.white,
            ),
            child: const Text('Remove All'),
          ),
        ],
      ),
    );
  }

  void _showBulkRoleDialog() {
    showDialog(
      context: context,
      builder: (ctx) {
        Role selectedRole = Role.userTenant;
        return StatefulBuilder(
          builder: (ctx, setDialogState) => AlertDialog(
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(16),
            ),
            title: const Text('Change Role for Selected Users'),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Text(
                  'Select a new role for all selected users. Admin accounts are excluded.',
                  style: TextStyle(color: Color(0xFF64748B), fontSize: 13),
                ),
                const SizedBox(height: 16),
                DropdownButtonFormField<Role>(
                  initialValue: selectedRole,
                  decoration: const InputDecoration(
                    border: OutlineInputBorder(),
                    labelText: 'New Role',
                  ),
                  items: const [
                    DropdownMenuItem(
                      value: Role.userAdmin,
                      child: Text('Workspace Admin (Full Access)'),
                    ),
                    DropdownMenuItem(
                      value: Role.reviewer,
                      child: Text('Approver / Reviewer (Maker-Checker)'),
                    ),
                    DropdownMenuItem(
                      value: Role.editor,
                      child: Text('Lease Preparer (Create & Edit)'),
                    ),
                    DropdownMenuItem(
                      value: Role.userTenant,
                      child: Text('Auditor / Viewer (Read-Only)'),
                    ),
                  ],
                  onChanged: (v) =>
                      setDialogState(() => selectedRole = v ?? Role.userTenant),
                ),
              ],
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text(
                  'Cancel',
                  style: TextStyle(color: Color(0xFF64748B)),
                ),
              ),
              ElevatedButton(
                onPressed: () async {
                  Navigator.pop(ctx);
                  final err = await ref
                      .read(userManagementProvider.notifier)
                      .bulkUpdateRole(selectedRole);
                  if (err != null && mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(
                        content: Text(err),
                        backgroundColor: const Color(0xFFEF4444),
                      ),
                    );
                  }
                },
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF4F46E5),
                  foregroundColor: Colors.white,
                ),
                child: const Text('Apply'),
              ),
            ],
          ),
        );
      },
    );
  }

  // ═══════════════════════════════════════════════════════════════════════════
  // HELPER WIDGETS
  // ═══════════════════════════════════════════════════════════════════════════

  Widget _statCard(String label, String value, IconData icon, Color color) {
    return Expanded(
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: const Color(0xFFE2E8F0)),
        ),
        child: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: color.withAlpha(26),
                borderRadius: BorderRadius.circular(8),
              ),
              child: Icon(icon, color: color, size: 17),
            ),
            const SizedBox(width: 12),
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  value,
                  style: TextStyle(
                    fontSize: 19,
                    fontWeight: FontWeight.bold,
                    color: color,
                  ),
                ),
                Text(
                  label,
                  style: const TextStyle(
                    color: Color(0xFF64748B),
                    fontSize: 11.5,
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _filterDropdown(
    String label,
    String current,
    List<String> options,
    ValueChanged<String> onChanged,
  ) {
    return PopupMenuButton<String>(
      onSelected: onChanged,
      itemBuilder: (ctx) =>
          options.map((o) => PopupMenuItem(value: o, child: Text(o))).toList(),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        decoration: BoxDecoration(
          color: Colors.white,
          border: Border.all(color: const Color(0xFFE2E8F0)),
          borderRadius: BorderRadius.circular(8),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              '$label: $current',
              style: const TextStyle(fontSize: 13, color: Color(0xFF475569)),
            ),
            const SizedBox(width: 4),
            const Icon(Icons.expand_more, size: 16, color: Color(0xFF94A3B8)),
          ],
        ),
      ),
    );
  }

  Widget _avatar(AuthUserProfile user) {
    final colors = [
      const Color(0xFF4F46E5),
      const Color(0xFF10B981),
      const Color(0xFFF59E0B),
      const Color(0xFF8B5CF6),
      const Color(0xFFEC4899),
      const Color(0xFF06B6D4),
    ];
    final color = colors[user.name.hashCode.abs() % colors.length];
    return CircleAvatar(
      radius: 18,
      backgroundColor: color.withAlpha(38),
      child: Text(
        user.name.isNotEmpty ? user.name[0].toUpperCase() : 'U',
        style: TextStyle(
          color: color,
          fontWeight: FontWeight.bold,
          fontSize: 13,
        ),
      ),
    );
  }

  Widget _bulkBtn(
    String label,
    IconData icon,
    VoidCallback onPressed, {
    bool isDestructive = false,
  }) {
    return TextButton.icon(
      onPressed: onPressed,
      icon: Icon(
        icon,
        size: 16,
        color: isDestructive
            ? const Color(0xFFEF4444)
            : const Color(0xFF4F46E5),
      ),
      label: Text(
        label,
        style: TextStyle(
          fontSize: 13,
          color: isDestructive
              ? const Color(0xFFEF4444)
              : const Color(0xFF4F46E5),
        ),
      ),
    );
  }

  Widget _buildRoleBadge(Role role) {
    Color bg, text;
    IconData icon;
    switch (role) {
      case Role.superAdmin:
      case Role.userAdmin:
        bg = const Color(0xFFF3E8FF);
        text = const Color(0xFF7E22CE);
        icon = Icons.shield_outlined;
        break;
      case Role.reviewer:
        bg = const Color(0xFFFEF3C7);
        text = const Color(0xFFB45309);
        icon = Icons.verified_outlined;
        break;
      case Role.editor:
        bg = const Color(0xFFDBEAFE);
        text = const Color(0xFF1D4ED8);
        icon = Icons.edit_note;
        break;
      case Role.userTenant:
        bg = const Color(0xFFF1F5F9);
        text = const Color(0xFF475569);
        icon = Icons.visibility_outlined;
        break;
    }

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(6),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 13, color: text),
          const SizedBox(width: 4),
          Text(
            role.displayName,
            style: TextStyle(
              color: text,
              fontSize: 11.5,
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildStatusBadge(String status) {
    Color bg, text;
    if (status == 'Active') {
      bg = const Color(0xFFD1FAE5);
      text = const Color(0xFF059669);
    } else if (status == 'Invited') {
      bg = const Color(0xFFFEF3C7);
      text = const Color(0xFFD97706);
    } else {
      bg = const Color(0xFFFEE2E2);
      text = const Color(0xFFDC2626);
    }

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(6),
      ),
      child: Text(
        status,
        style: TextStyle(
          color: text,
          fontSize: 12,
          fontWeight: FontWeight.bold,
        ),
      ),
    );
  }

  Widget _actionBadge(String action) {
    Color c;
    switch (action) {
      case 'Created':
      case 'Invited':
        c = const Color(0xFF10B981);
        break;
      case 'Updated':
      case 'Bulk Role Change':
        c = const Color(0xFF3B82F6);
        break;
      case 'Removed':
      case 'Bulk Remove':
        c = const Color(0xFFEF4444);
        break;
      case 'Suspended':
      case 'Bulk Suspend':
        c = const Color(0xFFF59E0B);
        break;
      default:
        c = const Color(0xFF64748B);
    }
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: c.withAlpha(26),
        borderRadius: BorderRadius.circular(6),
      ),
      child: Text(
        action,
        style: TextStyle(color: c, fontSize: 12, fontWeight: FontWeight.w600),
      ),
    );
  }

  String _formatTimestamp(DateTime dt) {
    final diff = DateTime.now().difference(dt);
    if (diff.inMinutes < 1) return 'Just now';
    if (diff.inMinutes < 60) return '${diff.inMinutes}m ago';
    if (diff.inHours < 24) return '${diff.inHours}h ago';
    if (diff.inDays < 7) return '${diff.inDays}d ago';
    return '${dt.day}/${dt.month}/${dt.year}';
  }
}

// ═══════════════════════════════════════════════════════════════════════════════
// SIDE PANEL — ENHANCED
// ═══════════════════════════════════════════════════════════════════════════════

class _UserFormSidePanel extends ConsumerStatefulWidget {
  final AuthUserProfile? user;
  final VoidCallback onClose;

  const _UserFormSidePanel({this.user, required this.onClose});

  @override
  ConsumerState<_UserFormSidePanel> createState() => _UserFormSidePanelState();
}

class _UserFormSidePanelState extends ConsumerState<_UserFormSidePanel> {
  final _formKey = GlobalKey<FormState>();
  final _nameController = TextEditingController();
  final _emailController = TextEditingController();
  Role _selectedRole = Role.editor;
  String _selectedStatus = 'Active';
  String _selectedDepartment = 'Finance';
  late Map<String, bool> _permissions;
  String? _formError;

  static const _departments = [
    'Finance',
    'Accounting',
    'Statutory Audit',
    'Internal Audit',
    'Legal',
    'Operations',
    'IT',
  ];

  @override
  void initState() {
    super.initState();
    if (widget.user != null) {
      _nameController.text = widget.user!.name;
      _emailController.text = widget.user!.email;
      _selectedRole = widget.user!.role == Role.superAdmin
          ? Role.userAdmin
          : widget.user!.role;
      _selectedStatus = widget.user!.status;
      final dept = widget.user!.department ?? 'Finance';
      _selectedDepartment = _departments.contains(dept) ? dept : 'Finance';
      _permissions = Map<String, bool>.from(widget.user!.effectivePermissions);
    } else {
      _permissions = Map<String, bool>.from(_selectedRole.defaultPermissions);
    }
  }

  @override
  void dispose() {
    _nameController.dispose();
    _emailController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 440,
      decoration: BoxDecoration(
        color: Colors.white,
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.12),
            blurRadius: 24,
            offset: const Offset(-8, 0),
          ),
        ],
      ),
      child: Form(
        key: _formKey,
        child: Column(
          children: [
            // ─── Header ───
            Container(
              padding: const EdgeInsets.all(24),
              decoration: const BoxDecoration(
                color: Color(0xFFF8FAFC),
                border: Border(bottom: BorderSide(color: Color(0xFFE2E8F0))),
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        widget.user == null ? 'Add Team Member' : 'Edit Member',
                        style: const TextStyle(
                          fontSize: 20,
                          fontWeight: FontWeight.bold,
                          color: Color(0xFF0F172A),
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        widget.user == null
                            ? 'Send an invitation to join your team'
                            : 'Update profile, role, and permissions',
                        style: const TextStyle(
                          color: Color(0xFF94A3B8),
                          fontSize: 13,
                        ),
                      ),
                    ],
                  ),
                  IconButton(
                    icon: const Icon(Icons.close, color: Color(0xFF64748B)),
                    onPressed: widget.onClose,
                  ),
                ],
              ),
            ),

            // ─── Form Content ───
            Expanded(
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(24),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // Name
                    _formLabel('Full Name'),
                    const SizedBox(height: 6),
                    TextFormField(
                      controller: _nameController,
                      validator: (v) => (v == null || v.trim().isEmpty)
                          ? 'Name is required'
                          : null,
                      decoration: _inputDec(Icons.person_outline, 'John Doe'),
                    ),
                    const SizedBox(height: 20),

                    // Email
                    _formLabel('Email Address'),
                    const SizedBox(height: 6),
                    TextFormField(
                      controller: _emailController,
                      validator: (v) {
                        if (v == null || v.trim().isEmpty) {
                          return 'Email is required';
                        }
                        if (!RegExp(r'^[^@]+@[^@]+\.[^@]+$').hasMatch(v)) {
                          return 'Enter a valid email';
                        }
                        return null;
                      },
                      decoration: _inputDec(
                        Icons.email_outlined,
                        'user@company.com',
                      ),
                      enabled: widget.user == null, // Dont allow editing email
                    ),
                    const SizedBox(height: 20),

                    if (_formError != null) ...[
                      Container(
                        width: double.infinity,
                        margin: const EdgeInsets.only(bottom: 16),
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: const Color(0xFFFEF2F2),
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(color: const Color(0xFFFCA5A5)),
                        ),
                        child: Text(
                          _formError!,
                          style: const TextStyle(
                            color: Color(0xFF991B1B),
                            fontSize: 12.5,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ),
                    ],
                    // Role & Department
                    Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              _formLabel('Role'),
                              const SizedBox(height: 6),
                              DropdownButtonFormField<Role>(
                                initialValue: _selectedRole,
                                isExpanded: true,
                                decoration: const InputDecoration(
                                  border: OutlineInputBorder(),
                                  contentPadding: EdgeInsets.symmetric(
                                    horizontal: 12,
                                  ),
                                ),
                                items: const [
                                  DropdownMenuItem(
                                    value: Role.userAdmin,
                                    child: Text('Workspace Admin'),
                                  ),
                                  DropdownMenuItem(
                                    value: Role.reviewer,
                                    child: Text('Approver / Reviewer'),
                                  ),
                                  DropdownMenuItem(
                                    value: Role.editor,
                                    child: Text('Lease Preparer'),
                                  ),
                                  DropdownMenuItem(
                                    value: Role.userTenant,
                                    child: Text('Auditor / Viewer'),
                                  ),
                                ],
                                onChanged: (val) {
                                  if (val == null) return;
                                  setState(() {
                                    _selectedRole = val;
                                    _permissions = Map<String, bool>.from(
                                      val.defaultPermissions,
                                    );
                                  });
                                },
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              _formLabel('Department'),
                              const SizedBox(height: 6),
                              DropdownButtonFormField<String>(
                                initialValue: _selectedDepartment,
                                isExpanded: true,
                                decoration: const InputDecoration(
                                  border: OutlineInputBorder(),
                                  contentPadding: EdgeInsets.symmetric(
                                    horizontal: 12,
                                  ),
                                ),
                                items: _departments
                                    .map(
                                      (r) => DropdownMenuItem(
                                        value: r,
                                        child: Text(r),
                                      ),
                                    )
                                    .toList(),
                                onChanged: (val) =>
                                    setState(() => _selectedDepartment = val!),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: const Color(0xFFF8FAFC),
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(color: const Color(0xFFE2E8F0)),
                      ),
                      child: Text(
                        _selectedRole.shortSummary,
                        style: const TextStyle(
                          fontSize: 12,
                          color: Color(0xFF475569),
                        ),
                      ),
                    ),

                    // Granular Permission Controls
                    const SizedBox(height: 18),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        _formLabel('Granular Permissions (ICFR)'),
                        TextButton(
                          onPressed: () => setState(() {
                            _permissions = Map<String, bool>.from(
                              _selectedRole.defaultPermissions,
                            );
                          }),
                          style: TextButton.styleFrom(
                            padding: const EdgeInsets.symmetric(horizontal: 8),
                            minimumSize: Size.zero,
                            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                          ),
                          child: const Text(
                            'Reset Defaults',
                            style: TextStyle(fontSize: 11.5),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Container(
                      decoration: BoxDecoration(
                        border: Border.all(color: const Color(0xFFE2E8F0)),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Column(
                        children: PermissionKeys.all.map((p) {
                          return SwitchListTile(
                            dense: true,
                            contentPadding: const EdgeInsets.symmetric(
                              horizontal: 12,
                            ),
                            activeTrackColor: const Color(0xFF4F46E5),
                            title: Text(
                              p.label,
                              style: const TextStyle(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            subtitle: Text(
                              p.description,
                              style: const TextStyle(
                                fontSize: 11,
                                color: Color(0xFF64748B),
                              ),
                            ),
                            value: _permissions[p.key] == true,
                            onChanged: (v) =>
                                setState(() => _permissions[p.key] = v),
                          );
                        }).toList(),
                      ),
                    ),

                    if (widget.user != null) ...[
                      const SizedBox(height: 20),
                      _formLabel('Status'),
                      const SizedBox(height: 6),
                      DropdownButtonFormField<String>(
                        initialValue: _selectedStatus,
                        decoration: const InputDecoration(
                          border: OutlineInputBorder(),
                          contentPadding: EdgeInsets.symmetric(horizontal: 16),
                        ),
                        items: ['Active', 'Invited', 'Suspended']
                            .map(
                              (r) => DropdownMenuItem(value: r, child: Text(r)),
                            )
                            .toList(),
                        onChanged: (val) =>
                            setState(() => _selectedStatus = val!),
                      ),
                    ],

                    // ─── Activity for existing user ───
                    if (widget.user != null) ...[
                      const SizedBox(height: 28),
                      const Text(
                        'Recent Activity',
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.bold,
                          color: Color(0xFF0F172A),
                        ),
                      ),
                      const SizedBox(height: 12),
                      _buildUserActivityTimeline(),
                    ],
                  ],
                ),
              ),
            ),

            // ─── Footer ───
            Container(
              padding: const EdgeInsets.all(24),
              decoration: const BoxDecoration(
                border: Border(top: BorderSide(color: Color(0xFFE2E8F0))),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      onPressed: widget.onClose,
                      style: OutlinedButton.styleFrom(
                        padding: const EdgeInsets.symmetric(vertical: 16),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(8),
                        ),
                      ),
                      child: const Text('Cancel'),
                    ),
                  ),
                  const SizedBox(width: 16),
                  Expanded(
                    child: ElevatedButton(
                      onPressed: _submit,
                      style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xFF4F46E5),
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(vertical: 16),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(8),
                        ),
                      ),
                      child: Text(
                        widget.user == null
                            ? 'Send Invitation'
                            : 'Save Changes',
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _submit() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() => _formError = null);

    final newUser = AuthUserProfile(
      uid: widget.user?.uid ?? '',
      name: _nameController.text.trim(),
      email: _emailController.text.trim(),
      role: _selectedRole,
      status: _selectedStatus,
      lastActive: widget.user?.lastActive ?? DateTime.now(),
      department: _selectedDepartment,
      tenantId: widget.user?.tenantId,
      permissions: Map<String, bool>.from(_permissions),
    );

    if (widget.user == null) {
      final subData = ref.read(subscriptionProvider).valueOrNull;
      final limit = subData?.usersLimit ?? 9999;
      final currentUsers = ref.read(usersStreamProvider).value?.length ?? 0;

      if (currentUsers >= limit) {
        setState(
          () => _formError =
              'Seat limit reached ($currentUsers/$limit). Upgrade your plan to add more users.',
        );
        return;
      }

      final err = await ref
          .read(userManagementProvider.notifier)
          .addUser(newUser);
      if (err != null) {
        if (mounted) setState(() => _formError = err);
        return;
      }
    } else {
      final err = await ref
          .read(userManagementProvider.notifier)
          .updateUser(newUser.uid, newUser);
      if (err != null) {
        if (mounted) setState(() => _formError = err);
        return;
      }
    }

    widget.onClose();
  }

  Widget _buildUserActivityTimeline() {
    final allLogs = ref.watch(auditLogsStreamProvider).value ?? [];
    final logs = allLogs
        .where((l) => l.userId == widget.user!.uid)
        .take(5)
        .toList();

    if (logs.isEmpty) {
      return Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: const Color(0xFFF8FAFC),
          borderRadius: BorderRadius.circular(8),
        ),
        child: const Center(
          child: Text(
            'No recent activity for this user',
            style: TextStyle(color: Color(0xFF94A3B8), fontSize: 13),
          ),
        ),
      );
    }

    return Column(
      children: logs.map((log) {
        return Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: Row(
            children: [
              Container(
                width: 8,
                height: 8,
                decoration: BoxDecoration(
                  color: const Color(0xFF4F46E5),
                  borderRadius: BorderRadius.circular(4),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      log.action,
                      style: const TextStyle(
                        fontWeight: FontWeight.w600,
                        fontSize: 13,
                      ),
                    ),
                    Text(
                      log.details,
                      style: const TextStyle(
                        color: Color(0xFF94A3B8),
                        fontSize: 12,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        );
      }).toList(),
    );
  }

  Widget _formLabel(String text) => Text(
    text,
    style: const TextStyle(
      fontWeight: FontWeight.w600,
      color: Color(0xFF334155),
      fontSize: 13,
    ),
  );

  InputDecoration _inputDec(IconData icon, String hint) => InputDecoration(
    prefixIcon: Icon(icon, size: 18, color: const Color(0xFF94A3B8)),
    hintText: hint,
    hintStyle: const TextStyle(color: Color(0xFFCBD5E1)),
    border: const OutlineInputBorder(),
    contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
  );
}
