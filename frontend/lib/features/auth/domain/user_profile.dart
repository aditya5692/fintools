import 'package:cloud_firestore/cloud_firestore.dart';

/// Standard ICFR / Ind AS 116 granular permission keys.
class PermissionKeys {
  static const String createEditLeases = 'createEditLeases';
  static const String approveAmendments = 'approveAmendments';
  static const String terminateLeases = 'terminateLeases';
  static const String lockPeriods = 'lockPeriods';
  static const String exportDisclosures = 'exportDisclosures';
  static const String manageUsers = 'manageUsers';

  static const List<({String key, String label, String description})> all = [
    (
      key: createEditLeases,
      label: 'Create & Edit Leases',
      description: 'Add contracts, upload 200+ Excel templates, propose amendments',
    ),
    (
      key: approveAmendments,
      label: 'Approve Leases & Amendments',
      description: 'Maker-Checker sign-off on contracts & Day-2 modifications',
    ),
    (
      key: terminateLeases,
      label: 'Terminate Leases Early',
      description: 'Derecognise ROU & Lease Liability under Ind AS 116.46(a)',
    ),
    (
      key: lockPeriods,
      label: 'Lock Reporting Periods (ICFR)',
      description: 'Freeze audited periods against retroactive changes',
    ),
    (
      key: exportDisclosures,
      label: 'View & Export Disclosures',
      description: 'Run Schedule III reports, Excel packs & inspect audit trail',
    ),
    (
      key: manageUsers,
      label: 'Manage Users & Access Controls',
      description: 'Invite members, assign roles, suspend seats & configure controls',
    ),
  ];
}

class AuthUserProfile {
  final String uid;
  final String email;
  final String name;
  final Role role;
  final String? tenantId; // Null for Super Admin, identifies company for others
  final String status;
  final DateTime lastActive;
  final String? department;
  final Map<String, bool> permissions;

  const AuthUserProfile({
    required this.uid,
    required this.email,
    this.name = 'Unknown User',
    required this.role,
    this.tenantId,
    this.status = 'Active',
    required this.lastActive,
    this.department,
    this.permissions = const {},
  });

  /// Effective permission map (custom overrides merged over role defaults).
  Map<String, bool> get effectivePermissions {
    final defaults = role.defaultPermissions;
    if (permissions.isEmpty) return defaults;
    return {...defaults, ...permissions};
  }

  bool hasPermission(String key) => effectivePermissions[key] == true;

  factory AuthUserProfile.fromMap(Map<String, dynamic> data, String uid) {
    final parsedRole = _parseRole(data['role']?.toString());
    final rawLast = data['lastActive'];
    DateTime parsedLastActive = DateTime.now();
    if (rawLast is Timestamp) {
      parsedLastActive = rawLast.toDate();
    } else if (rawLast is String) {
      parsedLastActive = DateTime.tryParse(rawLast) ?? DateTime.now();
    }
    final rawPerms = data['permissions'];
    final parsedPerms = <String, bool>{};
    if (rawPerms is Map) {
      rawPerms.forEach((k, v) {
        if (v is bool) parsedPerms[k.toString()] = v;
      });
    }
    return AuthUserProfile(
      uid: uid,
      email: data['email']?.toString() ?? '',
      name: data['name']?.toString() ?? 'Unknown User',
      role: parsedRole,
      tenantId: data['tenantId']?.toString(),
      status: data['status']?.toString() ?? 'Active',
      lastActive: parsedLastActive,
      department: data['department']?.toString(),
      permissions: parsedPerms,
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'email': email,
      'name': name,
      'role': role.name,
      'tenantId': tenantId,
      'status': status,
      'lastActive': Timestamp.fromDate(lastActive),
      'department': department,
      'permissions': effectivePermissions,
    };
  }

  Map<String, dynamic> toLocalJson() {
    return {
      'uid': uid,
      'email': email,
      'name': name,
      'role': role.name,
      'tenantId': tenantId,
      'status': status,
      'lastActive': lastActive.toIso8601String(),
      'department': department,
      'permissions': effectivePermissions,
    };
  }

  AuthUserProfile copyWith({
    String? uid,
    String? name,
    String? email,
    Role? role,
    String? status,
    DateTime? lastActive,
    String? department,
    String? tenantId,
    Map<String, bool>? permissions,
  }) {
    return AuthUserProfile(
      uid: uid ?? this.uid,
      email: email ?? this.email,
      name: name ?? this.name,
      role: role ?? this.role,
      tenantId: tenantId ?? this.tenantId,
      status: status ?? this.status,
      lastActive: lastActive ?? this.lastActive,
      department: department ?? this.department,
      permissions: permissions ?? this.permissions,
    );
  }

  String get lastActiveRelative {
    final diff = DateTime.now().difference(lastActive);
    if (diff.inMinutes < 1) return 'Just now';
    if (diff.inMinutes < 60) return '${diff.inMinutes}m ago';
    if (diff.inHours < 24) return '${diff.inHours}h ago';
    if (diff.inDays < 7) return '${diff.inDays}d ago';
    if (diff.inDays < 30) return '${(diff.inDays / 7).floor()}w ago';
    return '${(diff.inDays / 30).floor()}mo ago';
  }

  static Role _parseRole(String? roleStr) {
    switch (roleStr) {
      case 'SUPER_ADMIN':
      case 'SUPERADMIN':
      case 'superAdmin':
        return Role.superAdmin;
      case 'USER_ADMIN':
      case 'ADMIN':
      case 'userAdmin':
        return Role.userAdmin;
      case 'REVIEWER':
      case 'APPROVER':
      case 'reviewer':
        return Role.reviewer;
      case 'EDITOR':
      case 'PREPARER':
      case 'editor':
        return Role.editor;
      case 'USER_TENANT':
      case 'VIEWER':
      case 'AUDITOR':
      case 'userTenant':
        return Role.userTenant;
      default:
        return Role.userTenant; // Default to lowest privilege (read-only)
    }
  }
}

enum Role {
  superAdmin,
  userAdmin,
  reviewer,
  editor,
  userTenant;

  String get displayName {
    switch (this) {
      case Role.superAdmin:
        return 'Super Administrator';
      case Role.userAdmin:
        return 'Workspace Admin';
      case Role.reviewer:
        return 'Approver / Reviewer';
      case Role.editor:
        return 'Lease Preparer';
      case Role.userTenant:
        return 'Auditor / Viewer';
    }
  }

  String get shortSummary {
    switch (this) {
      case Role.superAdmin:
        return 'Platform-wide administrator across all workspaces.';
      case Role.userAdmin:
        return 'Full workspace control: leases, approvals, ICFR period locks, billing & user management.';
      case Role.reviewer:
        return 'Maker-Checker approver: signs off leases, Day-2 modifications & terminations; views all reports.';
      case Role.editor:
        return 'Preparer: creates/edits leases, uploads 200+ Excel sheets & drafts amendments (cannot self-approve or lock periods).';
      case Role.userTenant:
        return 'Strictly read-only access for external statutory auditors & management reviewers.';
    }
  }

  Map<String, bool> get defaultPermissions {
    switch (this) {
      case Role.superAdmin:
      case Role.userAdmin:
        return const {
          PermissionKeys.createEditLeases: true,
          PermissionKeys.approveAmendments: true,
          PermissionKeys.terminateLeases: true,
          PermissionKeys.lockPeriods: true,
          PermissionKeys.exportDisclosures: true,
          PermissionKeys.manageUsers: true,
        };
      case Role.reviewer:
        return const {
          PermissionKeys.createEditLeases: false,
          PermissionKeys.approveAmendments: true,
          PermissionKeys.terminateLeases: true,
          PermissionKeys.lockPeriods: true,
          PermissionKeys.exportDisclosures: true,
          PermissionKeys.manageUsers: false,
        };
      case Role.editor:
        return const {
          PermissionKeys.createEditLeases: true,
          PermissionKeys.approveAmendments: false,
          PermissionKeys.terminateLeases: false,
          PermissionKeys.lockPeriods: false,
          PermissionKeys.exportDisclosures: true,
          PermissionKeys.manageUsers: false,
        };
      case Role.userTenant:
        return const {
          PermissionKeys.createEditLeases: false,
          PermissionKeys.approveAmendments: false,
          PermissionKeys.terminateLeases: false,
          PermissionKeys.lockPeriods: false,
          PermissionKeys.exportDisclosures: true,
          PermissionKeys.manageUsers: false,
        };
    }
  }
}
