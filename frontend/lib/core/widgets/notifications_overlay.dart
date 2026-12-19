import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import '../providers/live_notifications_provider.dart';

enum _NotifFilter { all, unread, upcoming, activity }

class NotificationsOverlay extends ConsumerStatefulWidget {
  const NotificationsOverlay({super.key});

  @override
  ConsumerState<NotificationsOverlay> createState() =>
      _NotificationsOverlayState();
}

class _NotificationsOverlayState extends ConsumerState<NotificationsOverlay> {
  _NotifFilter _filter = _NotifFilter.all;

  String _formatTimestamp(SystemNotification n) {
    if (n.dueBadge != null && n.dueBadge!.isNotEmpty) {
      return n.dueBadge!;
    }
    final diff = DateTime.now().difference(n.createdAt);
    if (diff.inSeconds < 45) return 'Just now';
    if (diff.inMinutes < 60) return '${diff.inMinutes}m ago';
    if (diff.inHours < 24) return '${diff.inHours}h ago';
    if (diff.inDays < 7) return '${diff.inDays}d ago';
    return DateFormat('dd MMM, HH:mm').format(n.createdAt);
  }

  IconData _categoryIcon(SystemNotification n) {
    switch (n.category) {
      case NotificationCategory.upcoming:
        return n.severity == NotificationSeverity.urgent
            ? Icons.warning_amber_rounded
            : Icons.event_note_outlined;
      case NotificationCategory.contracts:
        return Icons.description_outlined;
      case NotificationCategory.reports:
        return Icons.assessment_outlined;
      case NotificationCategory.team:
        return Icons.people_outline;
      case NotificationCategory.settings:
        return Icons.tune_outlined;
    }
  }

  (Color bg, Color fg) _severityPalette(NotificationSeverity s) {
    switch (s) {
      case NotificationSeverity.urgent:
        return (const Color(0xFFFEE2E2), const Color(0xFFDC2626));
      case NotificationSeverity.warning:
        return (const Color(0xFFFEF3C7), const Color(0xFFD97706));
      case NotificationSeverity.success:
        return (const Color(0xFFD1FAE5), const Color(0xFF059669));
      case NotificationSeverity.info:
        return (const Color(0xFFEEF2FF), const Color(0xFF4F46E5));
    }
  }

  @override
  Widget build(BuildContext context) {
    final allNotifications = ref.watch(allNotificationsProvider);
    final liveAlerts = ref.watch(liveUpcomingAlertsProvider);
    final eventHistory = ref.watch(notificationsProvider);
    final alertState = ref.watch(liveAlertStateProvider);

    final unreadCount = allNotifications.where((n) => !n.isRead).length;
    final upcomingCount = allNotifications.where((n) => n.isLiveAlert).length;
    final activityCount = allNotifications.where((n) => !n.isLiveAlert).length;

    final visible = allNotifications.where((n) {
      switch (_filter) {
        case _NotifFilter.unread:
          return !n.isRead;
        case _NotifFilter.upcoming:
          return n.isLiveAlert;
        case _NotifFilter.activity:
          return !n.isLiveAlert;
        case _NotifFilter.all:
          return true;
      }
    }).toList();

    final screen = MediaQuery.sizeOf(context);
    final panelWidth = (screen.width - 32).clamp(280.0, 440.0);
    final panelHeight = (screen.height - 96).clamp(320.0, 560.0);

    return Dialog(
      backgroundColor: Colors.transparent,
      alignment: Alignment.topRight,
      insetPadding: EdgeInsets.only(
        top: 62,
        right: screen.width < 600 ? 16 : 28,
        left: 16,
        bottom: 24,
      ),
      child: Container(
        width: panelWidth,
        height: panelHeight,
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(14),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.12),
              blurRadius: 24,
              offset: const Offset(0, 8),
            ),
          ],
          border: Border.all(color: const Color(0xFFE2E8F0)),
        ),
        child: Column(
          children: [
            // Header
            Container(
              padding: const EdgeInsets.fromLTRB(18, 14, 12, 12),
              decoration: const BoxDecoration(
                border: Border(bottom: BorderSide(color: Color(0xFFF1F5F9))),
              ),
              child: Row(
                children: [
                  const Text(
                    'Notifications',
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w700,
                      color: Color(0xFF0F172A),
                    ),
                  ),
                  if (unreadCount > 0) ...[
                    const SizedBox(width: 8),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 2,
                      ),
                      decoration: BoxDecoration(
                        color: const Color(0xFFEEF2FF),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Text(
                        '$unreadCount unread',
                        style: const TextStyle(
                          color: Color(0xFF4F46E5),
                          fontSize: 11.5,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ],
                  const Spacer(),
                  if (unreadCount > 0)
                    TextButton(
                      onPressed: () {
                        ref
                            .read(notificationsProvider.notifier)
                            .markAllAsRead(liveAlerts.map((a) => a.id));
                      },
                      style: TextButton.styleFrom(
                        padding: const EdgeInsets.symmetric(horizontal: 8),
                        minimumSize: Size.zero,
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      ),
                      child: const Text(
                        'Mark all read',
                        style: TextStyle(
                          color: Color(0xFF4F46E5),
                          fontSize: 12.5,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  IconButton(
                    tooltip: 'Notification settings',
                    icon: const Icon(
                      Icons.settings_outlined,
                      size: 19,
                      color: Color(0xFF64748B),
                    ),
                    visualDensity: VisualDensity.compact,
                    onPressed: () {
                      Navigator.of(context).pop();
                      context.go('/settings?tab=notifications');
                    },
                  ),
                ],
              ),
            ),

            // Filter Pills
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              decoration: const BoxDecoration(
                color: Color(0xFFF8FAFC),
                border: Border(bottom: BorderSide(color: Color(0xFFE2E8F0))),
              ),
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: [
                    _filterChip(_NotifFilter.all, 'All', allNotifications.length),
                    const SizedBox(width: 6),
                    _filterChip(_NotifFilter.unread, 'Unread', unreadCount),
                    const SizedBox(width: 6),
                    _filterChip(_NotifFilter.upcoming, 'Upcoming', upcomingCount),
                    const SizedBox(width: 6),
                    _filterChip(_NotifFilter.activity, 'Activity', activityCount),
                  ],
                ),
              ),
            ),

            // List
            Expanded(
              child: visible.isEmpty
                  ? Center(
                      child: Padding(
                        padding: const EdgeInsets.all(24),
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Icon(
                              Icons.notifications_none_rounded,
                              size: 44,
                              color: const Color(
                                0xFF94A3B8,
                              ).withValues(alpha: 0.6),
                            ),
                            const SizedBox(height: 12),
                            Text(
                              _filter == _NotifFilter.unread
                                  ? 'All caught up!'
                                  : _filter == _NotifFilter.upcoming
                                  ? 'No upcoming deadlines or pending actions'
                                  : _filter == _NotifFilter.activity
                                  ? 'No recent changes logged yet'
                                  : 'No notifications yet',
                              style: const TextStyle(
                                color: Color(0xFF334155),
                                fontWeight: FontWeight.w600,
                                fontSize: 14,
                              ),
                            ),
                            const SizedBox(height: 4),
                            const Text(
                              'Lease additions, amendments, approvals, exports, team updates, and upcoming expiries will sync here automatically.',
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                color: Color(0xFF64748B),
                                fontSize: 12.5,
                              ),
                            ),
                          ],
                        ),
                      ),
                    )
                  : ListView.separated(
                      padding: EdgeInsets.zero,
                      itemCount: visible.length,
                      separatorBuilder: (_, _) =>
                          const Divider(height: 1, color: Color(0xFFF1F5F9)),
                      itemBuilder: (context, index) {
                        final notif = visible[index];
                        final palette = _severityPalette(notif.severity);
                        return InkWell(
                          onTap: () {
                            if (!notif.isRead) {
                              ref
                                  .read(notificationsProvider.notifier)
                                  .markAsRead(notif.id);
                            }
                            if (notif.actionRoute != null &&
                                notif.actionRoute!.isNotEmpty) {
                              Navigator.of(context).pop();
                              context.go(notif.actionRoute!);
                            }
                          },
                          child: Container(
                            color: notif.isRead
                                ? Colors.white
                                : const Color(0xFFF8FAFF),
                            padding: const EdgeInsets.fromLTRB(14, 12, 10, 12),
                            child: Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Container(
                                  width: 34,
                                  height: 34,
                                  margin: const EdgeInsets.only(top: 2),
                                  decoration: BoxDecoration(
                                    color: palette.$1,
                                    borderRadius: BorderRadius.circular(9),
                                  ),
                                  child: Icon(
                                    _categoryIcon(notif),
                                    size: 18,
                                    color: palette.$2,
                                  ),
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Row(
                                        children: [
                                          if (!notif.isRead)
                                            Container(
                                              width: 7,
                                              height: 7,
                                              margin: const EdgeInsets.only(
                                                right: 6,
                                              ),
                                              decoration: BoxDecoration(
                                                shape: BoxShape.circle,
                                                color: palette.$2,
                                              ),
                                            ),
                                          Expanded(
                                            child: Text(
                                              notif.title,
                                              style: TextStyle(
                                                fontWeight: notif.isRead
                                                    ? FontWeight.w500
                                                    : FontWeight.w700,
                                                color: notif.isRead
                                                    ? const Color(0xFF334155)
                                                    : const Color(0xFF0F172A),
                                                fontSize: 13.5,
                                              ),
                                            ),
                                          ),
                                        ],
                                      ),
                                      const SizedBox(height: 3),
                                      Text(
                                        notif.message,
                                        style: const TextStyle(
                                          color: Color(0xFF64748B),
                                          fontSize: 12.5,
                                          height: 1.4,
                                        ),
                                      ),
                                      const SizedBox(height: 7),
                                      Wrap(
                                        spacing: 8,
                                        runSpacing: 4,
                                        crossAxisAlignment:
                                            WrapCrossAlignment.center,
                                        children: [
                                          Container(
                                            padding: const EdgeInsets.symmetric(
                                              horizontal: 7,
                                              vertical: 2,
                                            ),
                                            decoration: BoxDecoration(
                                              color: notif.isLiveAlert
                                                  ? palette.$1
                                                  : const Color(0xFFF1F5F9),
                                              borderRadius:
                                                  BorderRadius.circular(6),
                                            ),
                                            child: Text(
                                              _formatTimestamp(notif),
                                              style: TextStyle(
                                                color: notif.isLiveAlert
                                                    ? palette.$2
                                                    : const Color(0xFF64748B),
                                                fontSize: 11,
                                                fontWeight: FontWeight.w600,
                                              ),
                                            ),
                                          ),
                                          Text(
                                            notif.category.label,
                                            style: const TextStyle(
                                              color: Color(0xFF94A3B8),
                                              fontSize: 11,
                                            ),
                                          ),
                                          if (notif.actionLabel != null &&
                                              notif.actionRoute != null)
                                            Text(
                                              '${notif.actionLabel} →',
                                              style: const TextStyle(
                                                color: Color(0xFF4F46E5),
                                                fontSize: 11.5,
                                                fontWeight: FontWeight.w600,
                                              ),
                                            ),
                                        ],
                                      ),
                                    ],
                                  ),
                                ),
                                IconButton(
                                  tooltip: 'Dismiss',
                                  onPressed: () {
                                    ref
                                        .read(notificationsProvider.notifier)
                                        .dismiss(notif.id);
                                  },
                                  icon: const Icon(
                                    Icons.close,
                                    size: 15,
                                    color: Color(0xFF94A3B8),
                                  ),
                                  visualDensity: VisualDensity.compact,
                                  padding: EdgeInsets.zero,
                                  constraints: const BoxConstraints(
                                    minWidth: 26,
                                    minHeight: 26,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        );
                      },
                    ),
            ),

            // Footer
            if (eventHistory.isNotEmpty || alertState.dismissedIds.isNotEmpty)
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 10,
                ),
                decoration: const BoxDecoration(
                  color: Color(0xFFF8FAFC),
                  border: Border(top: BorderSide(color: Color(0xFFE2E8F0))),
                  borderRadius: BorderRadius.vertical(
                    bottom: Radius.circular(14),
                  ),
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    if (alertState.dismissedIds.isNotEmpty)
                      TextButton.icon(
                        onPressed: () {
                          ref
                              .read(liveAlertStateProvider.notifier)
                              .restoreAll();
                        },
                        style: TextButton.styleFrom(
                          padding: const EdgeInsets.symmetric(horizontal: 6),
                          minimumSize: Size.zero,
                          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        ),
                        icon: const Icon(Icons.restore, size: 15),
                        label: const Text(
                          'Restore alerts',
                          style: TextStyle(fontSize: 12),
                        ),
                      )
                    else
                      const SizedBox.shrink(),
                    if (eventHistory.isNotEmpty)
                      TextButton.icon(
                        onPressed: () {
                          ref
                              .read(notificationsProvider.notifier)
                              .clearHistory();
                        },
                        style: TextButton.styleFrom(
                          foregroundColor: const Color(0xFF64748B),
                          padding: const EdgeInsets.symmetric(horizontal: 6),
                          minimumSize: Size.zero,
                          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        ),
                        icon: const Icon(Icons.delete_sweep_outlined, size: 15),
                        label: const Text(
                          'Clear activity',
                          style: TextStyle(fontSize: 12),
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

  Widget _filterChip(_NotifFilter value, String label, int count) {
    final selected = _filter == value;
    return InkWell(
      borderRadius: BorderRadius.circular(16),
      onTap: () => setState(() => _filter = value),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
        decoration: BoxDecoration(
          color: selected ? const Color(0xFF4F46E5) : Colors.white,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(
            color: selected ? const Color(0xFF4F46E5) : const Color(0xFFE2E8F0),
          ),
        ),
        child: Text(
          '$label ($count)',
          style: TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w600,
            color: selected ? Colors.white : const Color(0xFF475569),
          ),
        ),
      ),
    );
  }
}
