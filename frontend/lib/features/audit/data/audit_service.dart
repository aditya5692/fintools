import 'dart:convert';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/providers/user_provider.dart';
import '../../../core/storage/web_storage.dart';
import '../../../main.dart';
import '../../auth/providers/auth_provider.dart';

const String _kAuditStorageKey = 'fintools_audit_trail_v2';
const int _kMaxLocalAuditEntries = 500;

class AuditLogEntry {
  final String id;
  final String action;
  final String module;
  final String details;
  final String userId;
  final String userName;
  final String tenantId;
  final DateTime timestamp;

  AuditLogEntry({
    required this.id,
    required this.action,
    this.module = 'Workspace',
    required this.details,
    required this.userId,
    required this.userName,
    required this.tenantId,
    required this.timestamp,
  });

  Map<String, dynamic> toMap() {
    return {
      'action': action,
      'module': module,
      'details': details,
      'userId': userId,
      'userName': userName,
      'tenantId': tenantId,
      'timestamp': FieldValue.serverTimestamp(),
    };
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'action': action,
      'module': module,
      'details': details,
      'userId': userId,
      'userName': userName,
      'tenantId': tenantId,
      'timestamp': timestamp.toIso8601String(),
    };
  }

  factory AuditLogEntry.fromJson(Map<String, dynamic> data) {
    return AuditLogEntry(
      id: (data['id'] ?? '').toString(),
      action: (data['action'] ?? 'Event').toString(),
      module: (data['module'] ?? 'Workspace').toString(),
      details: (data['details'] ?? '').toString(),
      userId: (data['userId'] ?? '').toString(),
      userName: (data['userName'] ?? 'Workspace Admin').toString(),
      tenantId: (data['tenantId'] ?? 'default-tenant').toString(),
      timestamp:
          DateTime.tryParse((data['timestamp'] ?? '').toString()) ??
          DateTime.now(),
    );
  }

  factory AuditLogEntry.fromMap(Map<String, dynamic> data, String id) {
    final ts = data['timestamp'];
    DateTime parsedTs = DateTime.now();
    if (ts is Timestamp) {
      parsedTs = ts.toDate();
    } else if (ts is String) {
      parsedTs = DateTime.tryParse(ts) ?? DateTime.now();
    }
    return AuditLogEntry(
      id: id,
      action: (data['action'] ?? 'Unknown').toString(),
      module: (data['module'] ?? 'Workspace').toString(),
      details: (data['details'] ?? '').toString(),
      userId: (data['userId'] ?? '').toString(),
      userName: (data['userName'] ?? 'Unknown User').toString(),
      tenantId: (data['tenantId'] ?? '').toString(),
      timestamp: parsedTs,
    );
  }
}

/// Persistent local-first audit log store so ICFR audit trail works reliably
/// both in local/sandbox mode AND alongside Firestore in production.
class AuditLogNotifier extends StateNotifier<List<AuditLogEntry>> {
  static int _seq = 0;

  AuditLogNotifier() : super(_load());

  static List<AuditLogEntry> _load() {
    try {
      final raw = readLocalStorage(_kAuditStorageKey);
      if (raw != null && raw.isNotEmpty) {
        final list = jsonDecode(raw) as List;
        return list
            .map(
              (e) =>
                  AuditLogEntry.fromJson(Map<String, dynamic>.from(e as Map)),
            )
            .toList();
      }
    } catch (_) {}
    return const [];
  }

  void _save() {
    try {
      writeLocalStorage(
        _kAuditStorageKey,
        jsonEncode(state.map((e) => e.toJson()).toList()),
      );
    } catch (_) {}
  }

  AuditLogEntry append({
    required String action,
    String module = 'Workspace',
    required String details,
    required String userId,
    required String userName,
    required String tenantId,
  }) {
    _seq++;
    final now = DateTime.now();
    final entry = AuditLogEntry(
      id: 'aud-${now.microsecondsSinceEpoch}-$_seq',
      action: action,
      module: module,
      details: details,
      userId: userId,
      userName: userName,
      tenantId: tenantId,
      timestamp: now,
    );
    final updated = [entry, ...state];
    state = updated.length > _kMaxLocalAuditEntries
        ? updated.sublist(0, _kMaxLocalAuditEntries)
        : updated;
    _save();
    return entry;
  }
}

final auditLogsProvider =
    StateNotifierProvider<AuditLogNotifier, List<AuditLogEntry>>(
      (ref) => AuditLogNotifier(),
    );

class AuditService {
  final Ref _ref;
  AuditService(this._ref);

  FirebaseFirestore get _firestore => FirebaseFirestore.instance;

  /// Records an immutable audit trail entry immediately to local persistent
  /// storage AND dual-writes to Firestore when Firebase is configured.
  Future<void> logEvent({
    required String action,
    String module = 'Workspace',
    required String details,
    String? userId,
    String? userName,
    String? tenantId,
  }) async {
    final authUser = _ref.read(authProfileProvider).value;
    final profile = _ref.read(userProfileProvider);

    final resolvedUserId =
        (userId != null && userId.isNotEmpty)
            ? userId
            : (authUser?.uid ?? 'workspace_user');
    final resolvedUserName =
        (userName != null && userName.isNotEmpty)
            ? userName
            : (profile.fullName.trim().isNotEmpty
                  ? profile.fullName.trim()
                  : (authUser?.name ?? 'Workspace Admin'));
    final resolvedTenantId =
        (tenantId != null && tenantId.isNotEmpty)
            ? tenantId
            : (authUser?.tenantId ?? 'default-tenant');

    // 1. Always record immediately in the reactive persisted audit store
    _ref.read(auditLogsProvider.notifier).append(
      action: action,
      module: module,
      details: details,
      userId: resolvedUserId,
      userName: resolvedUserName,
      tenantId: resolvedTenantId,
    );

    // 2. Dual-write to Firestore when live Firebase is configured
    if (!isFirebaseConfigured) return;
    try {
      await _firestore.collection('audit_logs').add({
        'action': action,
        'module': module,
        'details': details,
        'userId': resolvedUserId,
        'userName': resolvedUserName,
        'tenantId': resolvedTenantId,
        'timestamp': FieldValue.serverTimestamp(),
      });
    } catch (e) {
      debugPrint('Failed to write Firestore audit log: $e');
    }
  }
}

final auditServiceProvider = Provider<AuditService>((ref) {
  return AuditService(ref);
});

/// Realtime stream of Audit Logs for the current workspace/tenant.
/// Works seamlessly in both local/sandbox mode and Firebase production mode.
final auditLogsStreamProvider = StreamProvider.autoDispose<List<AuditLogEntry>>(
  (ref) {
    final localLogs = ref.watch(auditLogsProvider);
    final isMock = ref.watch(isMockLoggedInProvider);

    if (isMock || !isFirebaseConfigured) {
      return Stream.value(localLogs);
    }

    final currentUser = ref.watch(authProfileProvider).value;
    if (currentUser == null || currentUser.tenantId == null) {
      return Stream.value(localLogs);
    }

    final Query query = FirebaseFirestore.instance
        .collection('audit_logs')
        .where('tenantId', isEqualTo: currentUser.tenantId)
        .orderBy('timestamp', descending: true);

    return query.snapshots().map((snapshot) {
      final remote = snapshot.docs
          .map(
            (doc) => AuditLogEntry.fromMap(
              doc.data() as Map<String, dynamic>,
              doc.id,
            ),
          )
          .toList();
      if (remote.isEmpty) return localLogs;
      return remote;
    });
  },
);
