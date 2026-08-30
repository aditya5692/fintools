import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../auth/providers/auth_provider.dart';
import 'package:flutter/foundation.dart';

class AuditLogEntry {
  final String id;
  final String action;
  final String details;
  final String userId;
  final String userName;
  final String tenantId;
  final DateTime timestamp;

  AuditLogEntry({
    required this.id,
    required this.action,
    required this.details,
    required this.userId,
    required this.userName,
    required this.tenantId,
    required this.timestamp,
  });

  Map<String, dynamic> toMap() {
    return {
      'action': action,
      'details': details,
      'userId': userId,
      'userName': userName,
      'tenantId': tenantId,
      'timestamp': FieldValue.serverTimestamp(),
    };
  }

  factory AuditLogEntry.fromMap(Map<String, dynamic> data, String id) {
    return AuditLogEntry(
      id: id,
      action: data['action'] ?? 'Unknown',
      details: data['details'] ?? '',
      userId: data['userId'] ?? '',
      userName: data['userName'] ?? 'Unknown User',
      tenantId: data['tenantId'] ?? '',
      timestamp: data['timestamp'] != null
          ? (data['timestamp'] as Timestamp).toDate()
          : DateTime.now(),
    );
  }
}

class AuditService {
  FirebaseFirestore get _firestore => FirebaseFirestore.instance;

  Future<void> logEvent({
    required String action,
    required String details,
    required String userId,
    required String userName,
    required String tenantId,
  }) async {
    try {
      await _firestore.collection('audit_logs').add({
        'action': action,
        'details': details,
        'userId': userId,
        'userName': userName,
        'tenantId': tenantId,
        'timestamp': FieldValue.serverTimestamp(),
      });
    } catch (e) {
      // In production, we should handle audit log failures carefully,
      // as dropping logs could be a security violation.
      debugPrint('Failed to write audit log: $e');
    }
  }
}

final auditServiceProvider = Provider<AuditService>((ref) {
  return AuditService();
});

// Provides a Realtime Stream of Audit Logs for the current Tenant Context
final auditLogsStreamProvider = StreamProvider.autoDispose<List<AuditLogEntry>>(
  (ref) {
    if (ref.watch(isMockLoggedInProvider)) {
      return Stream.value([
        AuditLogEntry(
          id: 'mock_log_1',
          action: 'Mock Event',
          details: 'Mock testing audit log bypass.',
          userId: 'mock_uid_123',
          userName: 'Mock User',
          tenantId: 'mock_tenant',
          timestamp: DateTime.now(),
        ),
      ]);
    }

    final currentUser = ref.watch(authProfileProvider).value;
    if (currentUser == null || currentUser.tenantId == null) {
      return const Stream.empty();
    }

    Query query = FirebaseFirestore.instance
        .collection('audit_logs')
        .where('tenantId', isEqualTo: currentUser.tenantId)
        .orderBy('timestamp', descending: true);

    return query.snapshots().map((snapshot) {
      return snapshot.docs
          .map(
            (doc) => AuditLogEntry.fromMap(
              doc.data() as Map<String, dynamic>,
              doc.id,
            ),
          )
          .toList();
    });
  },
);
