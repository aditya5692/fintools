import 'package:flutter_riverpod/flutter_riverpod.dart';

class SystemNotification {
  final String id;
  final String title;
  final String message;
  final DateTime createdAt;
  final bool isRead;

  SystemNotification({
    required this.id,
    required this.title,
    required this.message,
    required this.createdAt,
    this.isRead = false,
  });

  SystemNotification copyWith({bool? isRead}) {
    return SystemNotification(
      id: id,
      title: title,
      message: message,
      createdAt: createdAt,
      isRead: isRead ?? this.isRead,
    );
  }
}

class NotificationsNotifier extends StateNotifier<List<SystemNotification>> {
  NotificationsNotifier() : super([]) {
    // Initial dummy data to show it's working
    state = [
      SystemNotification(
        id: 'mock-1',
        title: 'Report Generated Successfully',
        message: 'Your Q3 maturity analysis report is ready for download.',
        createdAt: DateTime.now().subtract(const Duration(minutes: 5)),
      ),
      SystemNotification(
        id: 'mock-2',
        title: 'New Lease Contract Uploaded',
        message: 'A new lease (REF-8492) was processed by the engine.',
        createdAt: DateTime.now().subtract(const Duration(hours: 2)),
      ),
      SystemNotification(
        id: 'mock-3',
        title: 'System Update',
        message: 'IFRS 16 advanced modifications module is now active.',
        createdAt: DateTime.now().subtract(const Duration(days: 1)),
        isRead: true, // Already read
      ),
    ];
  }

  void addNotification(String title, String message) {
    final notif = SystemNotification(
      id: DateTime.now().millisecondsSinceEpoch.toString(),
      title: title,
      message: message,
      createdAt: DateTime.now(),
    );
    state = [notif, ...state];
  }

  void markAsRead(String id) {
    state = state.map((n) {
      if (n.id == id) {
        return n.copyWith(isRead: true);
      }
      return n;
    }).toList();
  }

  void markAllAsRead() {
    state = state.map((n) => n.copyWith(isRead: true)).toList();
  }
}

final notificationsProvider =
    StateNotifierProvider<NotificationsNotifier, List<SystemNotification>>((
      ref,
    ) {
      return NotificationsNotifier();
    });
