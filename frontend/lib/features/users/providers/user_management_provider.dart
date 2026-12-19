import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import '../../../main.dart';
import '../../auth/domain/user_profile.dart';
import '../../auth/providers/auth_provider.dart';
import '../../audit/data/audit_service.dart';
import '../../onboarding/onboarding_provider.dart';
import '../../../core/providers/notifications_provider.dart';

/// Local sandbox invited users list when Firebase Firestore is not configured.
final _sandboxUsersProvider = StateProvider<List<AuthUserProfile>>((ref) {
  return [
    AuthUserProfile(
      uid: 'sandbox_uid_local',
      email: 'admin@yourcompany.com',
      name: 'Workspace Admin',
      role: Role.userAdmin,
      tenantId: 'default-tenant',
      status: 'Active',
      lastActive: DateTime.now(),
    ),
  ];
});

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
    // If not super admin, restrict to users in their own tenant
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
    if (currentUser == null) return;

    await _ref
        .read(auditServiceProvider)
        .logEvent(
          action: action,
          module: 'Users',
          details: details,
          userId: targetId,
          userName: targetName,
          tenantId: currentUser.tenantId ?? 'unknown',
        );
  }

  Future<void> addUser(AuthUserProfile user) async {
    state = state.copyWith(isLoading: true);

    final currentUser = _ref.read(authProfileProvider).value;
    if (currentUser == null) {
      state = state.copyWith(isLoading: false, error: 'Not authenticated');
      return;
    }

    if (!isFirebaseConfigured || _ref.read(isMockLoggedInProvider)) {
      final newUser = user.copyWith(
        uid: 'sandbox_${DateTime.now().millisecondsSinceEpoch}',
        tenantId: user.tenantId ?? currentUser.tenantId,
        status: 'Invited',
        lastActive: DateTime.now(),
      );
      final existing = _ref.read(_sandboxUsersProvider);
      _ref.read(_sandboxUsersProvider.notifier).state = [...existing, newUser];
      _ref.read(onboardingProgressProvider.notifier).markTeamInvited();
      _addLog(
        newUser.uid,
        newUser.name,
        'Invited',
        'Invited as ${newUser.role.displayName}',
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
      return;
    }

    // Use an auto-generated ID for the invited user as a placeholder until they sign up
    final docRef = FirebaseFirestore.instance.collection('users').doc();

    final newUser = user.copyWith(
      uid: docRef.id,
      tenantId:
          user.tenantId ??
          currentUser
              .tenantId, // inherit parent tenant unless super admin overrides
      status: 'Invited',
      lastActive: DateTime.now(),
    );

    try {
      await docRef.set(newUser.toMap());
      _ref.read(onboardingProgressProvider.notifier).markTeamInvited();
      _addLog(
        newUser.uid,
        newUser.name,
        'Invited',
        'Invited as ${newUser.role.displayName}',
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
    } catch (e) {
      state = state.copyWith(error: e.toString());
    } finally {
      state = state.copyWith(isLoading: false);
    }
  }

  Future<void> updateUser(String id, AuthUserProfile updatedData) async {
    state = state.copyWith(isLoading: true);

    try {
      if (!isFirebaseConfigured || _ref.read(isMockLoggedInProvider)) {
        final existing = _ref.read(_sandboxUsersProvider);
        _ref.read(_sandboxUsersProvider.notifier).state = existing
            .map((u) => u.uid == id ? updatedData : u)
            .toList();
      } else {
        final docRef = FirebaseFirestore.instance.collection('users').doc(id);
        await docRef.update(updatedData.toMap());
      }
      _addLog(id, updatedData.name, 'Updated', 'Profile updated');
      _ref.read(notificationsProvider.notifier).notify(
        title: 'Team Member Updated',
        message:
            '${updatedData.name} updated (${updatedData.role.displayName}, ${updatedData.status}).',
        category: NotificationCategory.team,
        severity: NotificationSeverity.info,
        actionRoute: '/users',
        actionLabel: 'View team',
      );
    } catch (e) {
      state = state.copyWith(error: e.toString());
    } finally {
      state = state.copyWith(isLoading: false);
    }
  }

  Future<void> removeUser(String id, {String? userName}) async {
    state = state.copyWith(isLoading: true);
    try {
      if (!isFirebaseConfigured || _ref.read(isMockLoggedInProvider)) {
        final existing = _ref.read(_sandboxUsersProvider);
        _ref.read(_sandboxUsersProvider.notifier).state = existing
            .where((u) => u.uid != id)
            .toList();
      } else {
        await FirebaseFirestore.instance.collection('users').doc(id).delete();
      }
      state = state.copyWith(
        selectedUserIds: Set.from(state.selectedUserIds)..remove(id),
      );
      if (userName != null) {
        _addLog(id, userName, 'Removed', 'User removed from system');
      }
      _ref.read(notificationsProvider.notifier).notify(
        title: 'Team Member Removed',
        message: '${userName ?? 'A team member'} was removed from the workspace.',
        category: NotificationCategory.team,
        severity: NotificationSeverity.warning,
        actionRoute: '/users',
        actionLabel: 'View team',
      );
    } catch (e) {
      state = state.copyWith(error: e.toString());
    } finally {
      state = state.copyWith(isLoading: false);
    }
  }

  Future<void> bulkUpdateRole(Role newRole) async {
    state = state.copyWith(isLoading: true);
    final ids = state.selectedUserIds;

    try {
      if (!isFirebaseConfigured || _ref.read(isMockLoggedInProvider)) {
        final existing = _ref.read(_sandboxUsersProvider);
        _ref.read(_sandboxUsersProvider.notifier).state = existing
            .map((u) => ids.contains(u.uid) ? u.copyWith(role: newRole) : u)
            .toList();
      } else {
        final batch = FirebaseFirestore.instance.batch();
        for (final id in ids) {
          final ref = FirebaseFirestore.instance.collection('users').doc(id);
          batch.update(ref, {'role': newRole.name});
        }
        await batch.commit();
      }

      state = state.copyWith(selectedUserIds: {});
      _addLog(
        'system',
        'System',
        'Bulk Role Change',
        '${ids.length} users updated to ${newRole.displayName}',
      );
      _ref.read(notificationsProvider.notifier).notify(
        title: 'Team Roles Updated',
        message: '${ids.length} user(s) changed to ${newRole.displayName}.',
        category: NotificationCategory.team,
        severity: NotificationSeverity.info,
        actionRoute: '/users',
        actionLabel: 'View team',
      );
    } catch (e) {
      state = state.copyWith(error: e.toString());
    } finally {
      state = state.copyWith(isLoading: false);
    }
  }

  Future<void> bulkSuspend() async {
    state = state.copyWith(isLoading: true);
    final ids = state.selectedUserIds;

    try {
      if (!isFirebaseConfigured || _ref.read(isMockLoggedInProvider)) {
        final existing = _ref.read(_sandboxUsersProvider);
        _ref.read(_sandboxUsersProvider.notifier).state = existing
            .map((u) => ids.contains(u.uid) ? u.copyWith(status: 'Suspended') : u)
            .toList();
      } else {
        final batch = FirebaseFirestore.instance.batch();
        for (final id in ids) {
          final ref = FirebaseFirestore.instance.collection('users').doc(id);
          batch.update(ref, {'status': 'Suspended'});
        }
        await batch.commit();
      }

      state = state.copyWith(selectedUserIds: {});
      _addLog(
        'system',
        'System',
        'Bulk Suspend',
        '${ids.length} users suspended',
      );
      _ref.read(notificationsProvider.notifier).notify(
        title: 'Team Members Suspended',
        message: '${ids.length} workspace user(s) were suspended.',
        category: NotificationCategory.team,
        severity: NotificationSeverity.warning,
        actionRoute: '/users',
        actionLabel: 'View team',
      );
    } catch (e) {
      state = state.copyWith(error: e.toString());
    } finally {
      state = state.copyWith(isLoading: false);
    }
  }

  Future<void> bulkRemove() async {
    state = state.copyWith(isLoading: true);
    final ids = state.selectedUserIds;

    try {
      if (!isFirebaseConfigured || _ref.read(isMockLoggedInProvider)) {
        final existing = _ref.read(_sandboxUsersProvider);
        _ref.read(_sandboxUsersProvider.notifier).state = existing
            .where((u) => !ids.contains(u.uid))
            .toList();
      } else {
        final batch = FirebaseFirestore.instance.batch();
        for (final id in ids) {
          final ref = FirebaseFirestore.instance.collection('users').doc(id);
          batch.delete(ref);
        }
        await batch.commit();
      }

      state = state.copyWith(selectedUserIds: {});
      _addLog('system', 'System', 'Bulk Remove', '${ids.length} users removed');
      _ref.read(notificationsProvider.notifier).notify(
        title: 'Team Members Removed',
        message: '${ids.length} user(s) removed from the workspace.',
        category: NotificationCategory.team,
        severity: NotificationSeverity.warning,
        actionRoute: '/users',
        actionLabel: 'View team',
      );
    } catch (e) {
      state = state.copyWith(error: e.toString());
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
          !u.email.toLowerCase().contains(q)) {
        return false;
      }
    }
    if (state.roleFilter != 'All' && u.role.displayName != state.roleFilter) {
      // Fallback UI mapping (UI might send 'Admin' instead of 'Workspace Admin')
      if (state.roleFilter == 'Admin' && u.role != Role.userAdmin) return false;
      if (state.roleFilter == 'Editor' && u.role != Role.userTenant) {
        return false;
      }
      if (state.roleFilter == 'Viewer' && u.role != Role.userTenant) {
        return false;
      }
    }
    if (state.statusFilter != 'All' && u.status != state.statusFilter) {
      return false;
    }
    return true;
  }).toList();
});
