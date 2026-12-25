import 'dart:convert';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import '../../../main.dart';
import '../../../core/storage/web_storage.dart';
import '../../auth/domain/user_profile.dart';
import '../../auth/providers/auth_provider.dart';
import '../../audit/data/audit_service.dart';
import '../../onboarding/onboarding_provider.dart';
import '../../../core/providers/notifications_provider.dart';

const String _kUsersStorageKey = 'fintools_workspace_users_v1';
const String _kSecurityControlsStorageKey = 'fintools_security_controls_v1';

List<AuthUserProfile> _loadInitialSandboxUsers() {
  try {
    final raw = readLocalStorage(_kUsersStorageKey);
    if (raw != null && raw.isNotEmpty) {
      final decoded = jsonDecode(raw) as List;
      final loaded = decoded
          .map((e) {
            final map = Map<String, dynamic>.from(e as Map);
            return AuthUserProfile.fromMap(
              map,
              map['uid']?.toString() ?? 'sandbox_uid',
            );
          })
          .toList();
      if (loaded.isNotEmpty) return loaded;
    }
  } catch (_) {}
  return [
    AuthUserProfile(
      uid: 'sandbox_uid_local',
      email: 'finance@yourcompany.com',
      name: 'Workspace Admin',
      role: Role.userAdmin,
      tenantId: 'default-tenant',
      status: 'Active',
      department: 'Finance',
      lastActive: DateTime.now(),
    ),
  ];
}

void _persistSandboxUsers(List<AuthUserProfile> users) {
  try {
    writeLocalStorage(
      _kUsersStorageKey,
      jsonEncode(users.map((u) => u.toLocalJson()).toList()),
    );
  } catch (_) {}
}

/// Durable sandbox/offline workspace users list persisted in localStorage.
final _sandboxUsersProvider = StateProvider<List<AuthUserProfile>>((ref) {
  return _loadInitialSandboxUsers();
});

// ─── Workspace Governance & Security Controls (ICFR) ─────────────────────────

class WorkspaceSecurityControls {
  final bool requireMakerCheckerApproval;
  final bool preventSelfApproval;
  final bool enforcePeriodCloseLock;
  final bool enforceAuditorReadOnly;
  final bool logAllExcelExports;

  const WorkspaceSecurityControls({
    this.requireMakerCheckerApproval = true,
    this.preventSelfApproval = true,
    this.enforcePeriodCloseLock = true,
    this.enforceAuditorReadOnly = true,
    this.logAllExcelExports = true,
  });

  WorkspaceSecurityControls copyWith({
    bool? requireMakerCheckerApproval,
    bool? preventSelfApproval,
    bool? enforcePeriodCloseLock,
    bool? enforceAuditorReadOnly,
    bool? logAllExcelExports,
  }) {
    return WorkspaceSecurityControls(
      requireMakerCheckerApproval:
          requireMakerCheckerApproval ?? this.requireMakerCheckerApproval,
      preventSelfApproval: preventSelfApproval ?? this.preventSelfApproval,
      enforcePeriodCloseLock:
          enforcePeriodCloseLock ?? this.enforcePeriodCloseLock,
      enforceAuditorReadOnly:
          enforceAuditorReadOnly ?? this.enforceAuditorReadOnly,
      logAllExcelExports: logAllExcelExports ?? this.logAllExcelExports,
    );
  }

  Map<String, dynamic> toJson() => {
    'requireMakerCheckerApproval': requireMakerCheckerApproval,
    'preventSelfApproval': preventSelfApproval,
    'enforcePeriodCloseLock': enforcePeriodCloseLock,
    'enforceAuditorReadOnly': enforceAuditorReadOnly,
    'logAllExcelExports': logAllExcelExports,
  };

  factory WorkspaceSecurityControls.fromJson(Map<String, dynamic> j) {
    return WorkspaceSecurityControls(
      requireMakerCheckerApproval:
          j['requireMakerCheckerApproval'] as bool? ?? true,
      preventSelfApproval: j['preventSelfApproval'] as bool? ?? true,
      enforcePeriodCloseLock: j['enforcePeriodCloseLock'] as bool? ?? true,
      enforceAuditorReadOnly: j['enforceAuditorReadOnly'] as bool? ?? true,
      logAllExcelExports: j['logAllExcelExports'] as bool? ?? true,
    );
  }
}

class WorkspaceSecurityControlsNotifier
    extends StateNotifier<WorkspaceSecurityControls> {
  final Ref _ref;

  WorkspaceSecurityControlsNotifier(this._ref) : super(_loadInitial());

  static WorkspaceSecurityControls _loadInitial() {
    try {
      final raw = readLocalStorage(_kSecurityControlsStorageKey);
      if (raw != null && raw.isNotEmpty) {
        return WorkspaceSecurityControls.fromJson(
          Map<String, dynamic>.from(jsonDecode(raw) as Map),
        );
      }
    } catch (_) {}
    return const WorkspaceSecurityControls();
  }

  void update(WorkspaceSecurityControls next, String changeSummary) {
    state = next;
    try {
      writeLocalStorage(_kSecurityControlsStorageKey, jsonEncode(next.toJson()));
    } catch (_) {}
    _ref.read(auditServiceProvider).logEvent(
      action: 'Security Control Updated',
      module: 'Users',
      details: changeSummary,
    );
  }
}

final workspaceSecurityControlsProvider = StateNotifierProvider<
  WorkspaceSecurityControlsNotifier,
  WorkspaceSecurityControls
>((ref) => WorkspaceSecurityControlsNotifier(ref));

// ─── Stream Provider ─────────────────────────────────────────────────────────

final usersStreamProvider = StreamProvider.autoDispose<List<AuthUserProfile>>((
  ref,
) {
  final isMock = ref.watch(isMockLoggedInProvider);
  if (isMock || !isFirebaseConfigured) {
    final localUsers = ref.watch(_sandboxUsersProvider);
    return Stream.value(localUsers);
  }

  final currentUser = ref.watch(authProfileProvider).value;
  if (currentUser == null) return const Stream.empty();

  Query query = FirebaseFirestore.instance.collection('users');

  if (currentUser.role != Role.superAdmin) {
    if (currentUser.tenantId != null) {
      query = query.where('tenantId', isEqualTo: currentUser.tenantId);
    } else {
      return const Stream.empty();
    }
  }

  return query.snapshots().map((snapshot) {
    return snapshot.docs
        .map(
          (doc) => AuthUserProfile.fromMap(
            doc.data() as Map<String, dynamic>,
            doc.id,
          ),
        )
        .toList();
  });
});

// ─── Activity Log ────────────────────────────────────────────────────────────

class UserActivityLog {
  final String id;
  final String userId;
  final String userName;
  final String action;
  final DateTime timestamp;
  final String details;

  UserActivityLog({
    required this.id,
    required this.userId,
    required this.userName,
    required this.action,
    required this.timestamp,
    required this.details,
  });
}

// ─── State ───────────────────────────────────────────────────────────────────

class UserManagementState {
  final bool isLoading;
  final String? error;
  final String searchQuery;
  final String roleFilter;
  final String statusFilter;
  final Set<String> selectedUserIds;

  UserManagementState({
    this.isLoading = false,
    this.error,
    this.searchQuery = '',
    this.roleFilter = 'All',
    this.statusFilter = 'All',
    this.selectedUserIds = const {},
  });

  UserManagementState copyWith({
    bool? isLoading,
    String? error,
    String? searchQuery,
    String? roleFilter,
    String? statusFilter,
    Set<String>? selectedUserIds,
  }) {
    return UserManagementState(
      isLoading: isLoading ?? this.isLoading,
      error: error,
      searchQuery: searchQuery ?? this.searchQuery,
      roleFilter: roleFilter ?? this.roleFilter,
      statusFilter: statusFilter ?? this.statusFilter,
      selectedUserIds: selectedUserIds ?? this.selectedUserIds,
    );
  }
}

// ─── Notifier ────────────────────────────────────────────────────────────────

class UserManagementNotifier extends StateNotifier<UserManagementState> {
  final Ref _ref;

  UserManagementNotifier(this._ref) : super(UserManagementState());

  void setSearchQuery(String q) => state = state.copyWith(searchQuery: q);
  void setRoleFilter(String r) => state = state.copyWith(roleFilter: r);
  void setStatusFilter(String s) => state = state.copyWith(statusFilter: s);
  void clearError() => state = state.copyWith(error: null);

  void toggleSelection(String id) {
    final current = Set<String>.from(state.selectedUserIds);
    if (current.contains(id)) {
      current.remove(id);
    } else {
      current.add(id);
    }
    state = state.copyWith(selectedUserIds: current);
  }

  void selectAll(List<AuthUserProfile> visible) {
    state = state.copyWith(selectedUserIds: visible.map((u) => u.uid).toSet());
  }

  void deselectAll() => state = state.copyWith(selectedUserIds: {});

  void _addLog(
    String targetId,
    String targetName,
    String action,
    String details,
  ) async {
    final currentUser = _ref.read(authProfileProvider).value;
    await _ref
        .read(auditServiceProvider)
        .logEvent(
          action: action,
          module: 'Users',
          details: details,
          userId: targetId,
          userName: targetName,
          tenantId: currentUser?.tenantId ?? 'default-tenant',
        );
  }

  bool _isLastActiveAdmin(List<AuthUserProfile> users, Set<String> targetIds) {
    final activeAdmins = users
        .where(
          (u) =>
              (u.role == Role.userAdmin || u.role == Role.superAdmin) &&
              u.status == 'Active',
        )
        .toList();
    if (activeAdmins.isEmpty) return false;
    final remaining = activeAdmins
        .where((a) => !targetIds.contains(a.uid))
        .length;
    return remaining == 0;
  }

  Future<String?> addUser(AuthUserProfile user) async {
    state = state.copyWith(isLoading: true, error: null);

    final currentUsers = _ref.read(usersStreamProvider).value ?? [];
    final normalizedEmail = user.email.trim().toLowerCase();
    if (currentUsers.any((u) => u.email.trim().toLowerCase() == normalizedEmail)) {
      state = state.copyWith(isLoading: false);
      return 'A team member with email "${user.email.trim()}" already exists.';
    }

    final currentUser = _ref.read(authProfileProvider).value;

    if (!isFirebaseConfigured || _ref.read(isMockLoggedInProvider)) {
      final newUser = user.copyWith(
        uid: 'sandbox_${DateTime.now().millisecondsSinceEpoch}',
        email: normalizedEmail,
        tenantId: user.tenantId ?? currentUser?.tenantId ?? 'default-tenant',
        status: 'Invited',
        lastActive: DateTime.now(),
        permissions: user.effectivePermissions,
      );
      final existing = _ref.read(_sandboxUsersProvider);
      final updated = [...existing, newUser];
      _ref.read(_sandboxUsersProvider.notifier).state = updated;
      _persistSandboxUsers(updated);
      _ref.read(onboardingProgressProvider.notifier).markTeamInvited();
      _addLog(
        newUser.uid,
        newUser.name,
        'Invited',
        'Invited ${newUser.email} as ${newUser.role.displayName} (${newUser.department ?? 'Finance'})',
      );
      _ref.read(notificationsProvider.notifier).notify(
        title: 'Team Member Invited',
        message:
            '${newUser.name} (${newUser.email}) invited as ${newUser.role.displayName}.',
        category: NotificationCategory.team,
        severity: NotificationSeverity.success,
        actionRoute: '/users',
        actionLabel: 'Manage team',
      );
      state = state.copyWith(isLoading: false);
      return null;
    }

    if (currentUser == null) {
      state = state.copyWith(isLoading: false, error: 'Not authenticated');
      return 'Not authenticated';
    }

    final docRef = FirebaseFirestore.instance.collection('users').doc();
    final newUser = user.copyWith(
      uid: docRef.id,
      email: normalizedEmail,
      tenantId: user.tenantId ?? currentUser.tenantId,
      status: 'Invited',
      lastActive: DateTime.now(),
      permissions: user.effectivePermissions,
    );

    try {
      await docRef.set(newUser.toMap());
      _ref.read(onboardingProgressProvider.notifier).markTeamInvited();
      _addLog(
        newUser.uid,
        newUser.name,
        'Invited',
        'Invited ${newUser.email} as ${newUser.role.displayName}',
      );
      _ref.read(notificationsProvider.notifier).notify(
        title: 'Team Member Invited',
        message:
            '${newUser.name} (${newUser.email}) invited as ${newUser.role.displayName}.',
        category: NotificationCategory.team,
        severity: NotificationSeverity.success,
        actionRoute: '/users',
        actionLabel: 'Manage team',
      );
      return null;
    } catch (e) {
      state = state.copyWith(error: e.toString());
      return e.toString();
    } finally {
      state = state.copyWith(isLoading: false);
    }
  }

  Future<String?> updateUser(String id, AuthUserProfile updatedData) async {
    state = state.copyWith(isLoading: true, error: null);
    final currentUsers = _ref.read(usersStreamProvider).value ?? [];
    final isDemotingOrSuspendingAdmin =
        (updatedData.role != Role.userAdmin &&
            updatedData.role != Role.superAdmin) ||
        updatedData.status != 'Active';
    if (isDemotingOrSuspendingAdmin && _isLastActiveAdmin(currentUsers, {id})) {
      state = state.copyWith(isLoading: false);
      return 'Cannot demote or suspend the last active Workspace Admin.';
    }

    try {
      if (!isFirebaseConfigured || _ref.read(isMockLoggedInProvider)) {
        final existing = _ref.read(_sandboxUsersProvider);
        final updated = existing
            .map((u) => u.uid == id ? updatedData : u)
            .toList();
        _ref.read(_sandboxUsersProvider.notifier).state = updated;
        _persistSandboxUsers(updated);
      } else {
        final docRef = FirebaseFirestore.instance.collection('users').doc(id);
        await docRef.update(updatedData.toMap());
      }
      _addLog(
        id,
        updatedData.name,
        'Updated',
        'Role: ${updatedData.role.displayName}, Status: ${updatedData.status}, Dept: ${updatedData.department ?? '—'}',
      );
      _ref.read(notificationsProvider.notifier).notify(
        title: 'Team Member Updated',
        message:
            '${updatedData.name} updated (${updatedData.role.displayName}, ${updatedData.status}).',
        category: NotificationCategory.team,
        severity: NotificationSeverity.info,
        actionRoute: '/users',
        actionLabel: 'View team',
      );
      return null;
    } catch (e) {
      state = state.copyWith(error: e.toString());
      return e.toString();
    } finally {
      state = state.copyWith(isLoading: false);
    }
  }

  Future<String?> toggleUserStatus(AuthUserProfile user) async {
    final nextStatus = user.status == 'Active' ? 'Suspended' : 'Active';
    return updateUser(user.uid, user.copyWith(status: nextStatus));
  }

  Future<void> resendInvite(AuthUserProfile user) async {
    _addLog(
      user.uid,
      user.name,
      'Invite Resent',
      'Re-sent workspace invitation to ${user.email} (${user.role.displayName})',
    );
    _ref.read(notificationsProvider.notifier).notify(
      title: 'Invitation Resent',
      message: 'Workspace invite resent to ${user.email}.',
      category: NotificationCategory.team,
      severity: NotificationSeverity.info,
      actionRoute: '/users',
      actionLabel: 'View team',
    );
  }

  Future<String?> removeUser(String id, {String? userName}) async {
    final currentUsers = _ref.read(usersStreamProvider).value ?? [];
    if (_isLastActiveAdmin(currentUsers, {id})) {
      return 'Cannot remove the last active Workspace Admin.';
    }

    state = state.copyWith(isLoading: true, error: null);
    try {
      if (!isFirebaseConfigured || _ref.read(isMockLoggedInProvider)) {
        final existing = _ref.read(_sandboxUsersProvider);
        final updated = existing.where((u) => u.uid != id).toList();
        _ref.read(_sandboxUsersProvider.notifier).state = updated;
        _persistSandboxUsers(updated);
      } else {
        await FirebaseFirestore.instance.collection('users').doc(id).delete();
      }
      state = state.copyWith(
        selectedUserIds: Set.from(state.selectedUserIds)..remove(id),
      );
      if (userName != null) {
        _addLog(id, userName, 'Removed', 'User removed from workspace');
      }
      _ref.read(notificationsProvider.notifier).notify(
        title: 'Team Member Removed',
        message:
            '${userName ?? 'A team member'} was removed from the workspace.',
        category: NotificationCategory.team,
        severity: NotificationSeverity.warning,
        actionRoute: '/users',
        actionLabel: 'View team',
      );
      return null;
    } catch (e) {
      state = state.copyWith(error: e.toString());
      return e.toString();
    } finally {
      state = state.copyWith(isLoading: false);
    }
  }

  Future<String?> bulkUpdateRole(Role newRole) async {
    final ids = state.selectedUserIds;
    final currentUsers = _ref.read(usersStreamProvider).value ?? [];
    if (newRole != Role.userAdmin &&
        newRole != Role.superAdmin &&
        _isLastActiveAdmin(currentUsers, ids)) {
      return 'Selection includes the last active Workspace Admin. Deselect them first.';
    }

    state = state.copyWith(isLoading: true, error: null);
    try {
      if (!isFirebaseConfigured || _ref.read(isMockLoggedInProvider)) {
        final existing = _ref.read(_sandboxUsersProvider);
        final updated = existing
            .map(
              (u) => ids.contains(u.uid)
                  ? u.copyWith(
                      role: newRole,
                      permissions: newRole.defaultPermissions,
                    )
                  : u,
            )
            .toList();
        _ref.read(_sandboxUsersProvider.notifier).state = updated;
        _persistSandboxUsers(updated);
      } else {
        final batch = FirebaseFirestore.instance.batch();
        for (final id in ids) {
          final ref = FirebaseFirestore.instance.collection('users').doc(id);
          batch.update(ref, {
            'role': newRole.name,
            'permissions': newRole.defaultPermissions,
          });
        }
        await batch.commit();
      }

      state = state.copyWith(selectedUserIds: {});
      _addLog(
        'system',
        'System',
        'Bulk Role Change',
        '${ids.length} user(s) updated to ${newRole.displayName}',
      );
      _ref.read(notificationsProvider.notifier).notify(
        title: 'Team Roles Updated',
        message: '${ids.length} user(s) changed to ${newRole.displayName}.',
        category: NotificationCategory.team,
        severity: NotificationSeverity.info,
        actionRoute: '/users',
        actionLabel: 'View team',
      );
      return null;
    } catch (e) {
      state = state.copyWith(error: e.toString());
      return e.toString();
    } finally {
      state = state.copyWith(isLoading: false);
    }
  }

  Future<String?> bulkSetStatus(String newStatus) async {
    final ids = state.selectedUserIds;
    final currentUsers = _ref.read(usersStreamProvider).value ?? [];
    if (newStatus != 'Active' && _isLastActiveAdmin(currentUsers, ids)) {
      return 'Cannot suspend the last active Workspace Admin.';
    }

    state = state.copyWith(isLoading: true, error: null);
    try {
      if (!isFirebaseConfigured || _ref.read(isMockLoggedInProvider)) {
        final existing = _ref.read(_sandboxUsersProvider);
        final updated = existing
            .map((u) => ids.contains(u.uid) ? u.copyWith(status: newStatus) : u)
            .toList();
        _ref.read(_sandboxUsersProvider.notifier).state = updated;
        _persistSandboxUsers(updated);
      } else {
        final batch = FirebaseFirestore.instance.batch();
        for (final id in ids) {
          final ref = FirebaseFirestore.instance.collection('users').doc(id);
          batch.update(ref, {'status': newStatus});
        }
        await batch.commit();
      }

      state = state.copyWith(selectedUserIds: {});
      _addLog(
        'system',
        'System',
        newStatus == 'Active' ? 'Bulk Activate' : 'Bulk Suspend',
        '${ids.length} user(s) set to $newStatus',
      );
      _ref.read(notificationsProvider.notifier).notify(
        title: newStatus == 'Active'
            ? 'Team Members Activated'
            : 'Team Members Suspended',
        message: '${ids.length} workspace user(s) set to $newStatus.',
        category: NotificationCategory.team,
        severity: newStatus == 'Active'
            ? NotificationSeverity.success
            : NotificationSeverity.warning,
        actionRoute: '/users',
        actionLabel: 'View team',
      );
      return null;
    } catch (e) {
      state = state.copyWith(error: e.toString());
      return e.toString();
    } finally {
      state = state.copyWith(isLoading: false);
    }
  }

  Future<String?> bulkSuspend() => bulkSetStatus('Suspended');
  Future<String?> bulkActivate() => bulkSetStatus('Active');

  Future<String?> bulkRemove() async {
    final ids = state.selectedUserIds;
    final currentUsers = _ref.read(usersStreamProvider).value ?? [];
    if (_isLastActiveAdmin(currentUsers, ids)) {
      return 'Cannot remove the last active Workspace Admin.';
    }

    state = state.copyWith(isLoading: true, error: null);
    try {
      if (!isFirebaseConfigured || _ref.read(isMockLoggedInProvider)) {
        final existing = _ref.read(_sandboxUsersProvider);
        final updated = existing.where((u) => !ids.contains(u.uid)).toList();
        _ref.read(_sandboxUsersProvider.notifier).state = updated;
        _persistSandboxUsers(updated);
      } else {
        final batch = FirebaseFirestore.instance.batch();
        for (final id in ids) {
          final ref = FirebaseFirestore.instance.collection('users').doc(id);
          batch.delete(ref);
        }
        await batch.commit();
      }

      state = state.copyWith(selectedUserIds: {});
      _addLog('system', 'System', 'Bulk Remove', '${ids.length} user(s) removed');
      _ref.read(notificationsProvider.notifier).notify(
        title: 'Team Members Removed',
        message: '${ids.length} user(s) removed from the workspace.',
        category: NotificationCategory.team,
        severity: NotificationSeverity.warning,
        actionRoute: '/users',
        actionLabel: 'View team',
      );
      return null;
    } catch (e) {
      state = state.copyWith(error: e.toString());
      return e.toString();
    } finally {
      state = state.copyWith(isLoading: false);
    }
  }
}

final userManagementProvider =
    StateNotifierProvider<UserManagementNotifier, UserManagementState>((ref) {
      return UserManagementNotifier(ref);
    });

final filteredUsersProvider = Provider.autoDispose<List<AuthUserProfile>>((
  ref,
) {
  final allUsers = ref.watch(usersStreamProvider).value ?? [];
  final state = ref.watch(userManagementProvider);

  return allUsers.where((u) {
    if (state.searchQuery.isNotEmpty) {
      final q = state.searchQuery.toLowerCase();
      if (!u.name.toLowerCase().contains(q) &&
          !u.email.toLowerCase().contains(q) &&
          !(u.department ?? '').toLowerCase().contains(q)) {
        return false;
      }
    }
    if (state.roleFilter != 'All' && u.role.displayName != state.roleFilter) {
      return false;
    }
    if (state.statusFilter != 'All' && u.status != state.statusFilter) {
      return false;
    }
    return true;
  }).toList();
});
