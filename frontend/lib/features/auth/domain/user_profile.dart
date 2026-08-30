import 'package:cloud_firestore/cloud_firestore.dart';

class AuthUserProfile {
  final String uid;
  final String email;
  final String name;
  final Role role;
  final String? tenantId; // Null for Super Admin, identifies company for others
  final String status;
  final DateTime lastActive;
  final String? department;

  const AuthUserProfile({
    required this.uid,
    required this.email,
    this.name = 'Unknown User',
    required this.role,
    this.tenantId,
    this.status = 'Active',
    required this.lastActive,
    this.department,
  });

  factory AuthUserProfile.fromMap(Map<String, dynamic> data, String uid) {
    return AuthUserProfile(
      uid: uid,
      email: data['email'] ?? '',
      name: data['name'] ?? 'Unknown User',
      role: _parseRole(data['role']),
      tenantId: data['tenantId'],
      status: data['status'] ?? 'Active',
      lastActive: data['lastActive'] != null
          ? (data['lastActive'] as Timestamp).toDate()
          : DateTime.now(),
      department: data['department'],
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
      case 'superAdmin':
        return Role.superAdmin;
      case 'USER_ADMIN':
      case 'userAdmin':
        return Role.userAdmin;
      case 'USER_TENANT':
      case 'userTenant':
        return Role.userTenant;
      default:
        return Role.userTenant; // Default to lowest privilege
    }
  }
}

enum Role {
  superAdmin,
  userAdmin,
  userTenant;

  String get displayName {
    switch (this) {
      case Role.superAdmin:
        return "Super Administrator";
      case Role.userAdmin:
        return "Workspace Admin";
      case Role.userTenant:
        return "Workspace User";
    }
  }
}
