import 'dart:convert';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../storage/web_storage.dart';

const String _kNotificationsStorageKey = 'fintools_notifications_v2';
const String _kNotifPrefsStorageKey = 'fintools_notif_prefs_v2';
const String _kNotifAlertStateKey = 'fintools_notif_alert_state_v2';
const int _kMaxPersistedNotifications = 100;

enum NotificationCategory { contracts, upcoming, reports, team, settings }

enum NotificationSeverity { info, success, warning, urgent }

extension NotificationCategoryMeta on NotificationCategory {
  String get label {
    switch (this) {
      case NotificationCategory.contracts:
        return 'Contracts';
      case NotificationCategory.upcoming:
        return 'Upcoming';
      case NotificationCategory.reports:
        return 'Reports & Exports';
      case NotificationCategory.team:
        return 'Team';
      case NotificationCategory.settings:
        return 'Settings';
    }
  }
}

class SystemNotification {
  final String id;
  final String title;
  final String message;
  final DateTime createdAt;
  final bool isRead;
  final NotificationCategory category;
  final NotificationSeverity severity;
  final String? actionRoute;
  final String? actionLabel;
  final bool isLiveAlert;
  final String? dueBadge;

  const SystemNotification({
    required this.id,
    required this.title,
    required this.message,
    required this.createdAt,
    this.isRead = false,
    this.category = NotificationCategory.contracts,
    this.severity = NotificationSeverity.info,
    this.actionRoute,
    this.actionLabel,
    this.isLiveAlert = false,
    this.dueBadge,
  });

  SystemNotification copyWith({
    bool? isRead,
    String? title,
    String? message,
    NotificationCategory? category,
    NotificationSeverity? severity,
    String? actionRoute,
    String? actionLabel,
    bool? isLiveAlert,
    String? dueBadge,
  }) {
    return SystemNotification(
      id: id,
      title: title ?? this.title,
      message: message ?? this.message,
      createdAt: createdAt,
      isRead: isRead ?? this.isRead,
      category: category ?? this.category,
      severity: severity ?? this.severity,
      actionRoute: actionRoute ?? this.actionRoute,
      actionLabel: actionLabel ?? this.actionLabel,
      isLiveAlert: isLiveAlert ?? this.isLiveAlert,
      dueBadge: dueBadge ?? this.dueBadge,
    );
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'title': title,
    'message': message,
    'createdAt': createdAt.toIso8601String(),
    'isRead': isRead,
    'category': category.name,
    'severity': severity.name,
    if (actionRoute != null) 'actionRoute': actionRoute,
    if (actionLabel != null) 'actionLabel': actionLabel,
  };

  factory SystemNotification.fromJson(Map<String, dynamic> json) {
    final catName = (json['category'] ?? '').toString();
    final sevName = (json['severity'] ?? '').toString();
    return SystemNotification(
      id: (json['id'] ?? '').toString(),
      title: (json['title'] ?? '').toString(),
      message: (json['message'] ?? '').toString(),
      createdAt:
          DateTime.tryParse((json['createdAt'] ?? '').toString()) ??
          DateTime.now(),
      isRead: json['isRead'] == true,
      category: NotificationCategory.values.firstWhere(
        (c) => c.name == catName,
        orElse: () => NotificationCategory.contracts,
      ),
      severity: NotificationSeverity.values.firstWhere(
        (s) => s.name == sevName,
        orElse: () => NotificationSeverity.info,
      ),
      actionRoute: json['actionRoute']?.toString(),
      actionLabel: json['actionLabel']?.toString(),
    );
  }
}

/// User-controlled notification preferences synced with Settings -> Notifications.
class NotificationPreferences {
  final bool enableContractAlerts;
  final bool enableUpcomingAlerts;
  final bool enableReportAlerts;
  final bool enableTeamAndSettingsAlerts;
  final int upcomingHorizonDays;

  const NotificationPreferences({
    this.enableContractAlerts = true,
    this.enableUpcomingAlerts = true,
    this.enableReportAlerts = true,
    this.enableTeamAndSettingsAlerts = true,
    this.upcomingHorizonDays = 180,
  });

  bool isCategoryEnabled(NotificationCategory category) {
    switch (category) {
      case NotificationCategory.contracts:
        return enableContractAlerts;
      case NotificationCategory.upcoming:
        return enableUpcomingAlerts;
      case NotificationCategory.reports:
        return enableReportAlerts;
      case NotificationCategory.team:
      case NotificationCategory.settings:
        return enableTeamAndSettingsAlerts;
    }
  }

  NotificationPreferences copyWith({
    bool? enableContractAlerts,
    bool? enableUpcomingAlerts,
    bool? enableReportAlerts,
    bool? enableTeamAndSettingsAlerts,
    int? upcomingHorizonDays,
  }) {
    return NotificationPreferences(
      enableContractAlerts: enableContractAlerts ?? this.enableContractAlerts,
      enableUpcomingAlerts: enableUpcomingAlerts ?? this.enableUpcomingAlerts,
      enableReportAlerts: enableReportAlerts ?? this.enableReportAlerts,
      enableTeamAndSettingsAlerts:
          enableTeamAndSettingsAlerts ?? this.enableTeamAndSettingsAlerts,
      upcomingHorizonDays: upcomingHorizonDays ?? this.upcomingHorizonDays,
    );
  }

  Map<String, dynamic> toJson() => {
    'enableContractAlerts': enableContractAlerts,
    'enableUpcomingAlerts': enableUpcomingAlerts,
    'enableReportAlerts': enableReportAlerts,
    'enableTeamAndSettingsAlerts': enableTeamAndSettingsAlerts,
    'upcomingHorizonDays': upcomingHorizonDays,
  };

  factory NotificationPreferences.fromJson(Map<String, dynamic> json) {
    return NotificationPreferences(
      enableContractAlerts: json['enableContractAlerts'] != false,
      enableUpcomingAlerts: json['enableUpcomingAlerts'] != false,
      enableReportAlerts: json['enableReportAlerts'] != false,
      enableTeamAndSettingsAlerts: json['enableTeamAndSettingsAlerts'] != false,
      upcomingHorizonDays:
          (json['upcomingHorizonDays'] as num?)?.toInt() ?? 180,
    );
  }
}

class NotificationPreferencesNotifier
    extends StateNotifier<NotificationPreferences> {
  NotificationPreferencesNotifier() : super(_load());

  static NotificationPreferences _load() {
    try {
      final raw = readLocalStorage(_kNotifPrefsStorageKey);
      if (raw != null && raw.isNotEmpty) {
        return NotificationPreferences.fromJson(
          jsonDecode(raw) as Map<String, dynamic>,
        );
      }
    } catch (_) {}
    return const NotificationPreferences();
  }

  void _save() {
    try {
      writeLocalStorage(_kNotifPrefsStorageKey, jsonEncode(state.toJson()));
    } catch (_) {}
  }

  void update({
    bool? enableContractAlerts,
    bool? enableUpcomingAlerts,
    bool? enableReportAlerts,
    bool? enableTeamAndSettingsAlerts,
    int? upcomingHorizonDays,
  }) {
    state = state.copyWith(
      enableContractAlerts: enableContractAlerts,
      enableUpcomingAlerts: enableUpcomingAlerts,
      enableReportAlerts: enableReportAlerts,
      enableTeamAndSettingsAlerts: enableTeamAndSettingsAlerts,
      upcomingHorizonDays: upcomingHorizonDays,
    );
    _save();
  }
}

final notificationPreferencesProvider =
    StateNotifierProvider<
      NotificationPreferencesNotifier,
      NotificationPreferences
    >((ref) => NotificationPreferencesNotifier());

/// Persists read & dismissed states for auto-computed live alerts (expiries,
/// escalations, pending approvals, quota, setup progress).
class LiveAlertState {
  final Set<String> readIds;
  final Set<String> dismissedIds;

  const LiveAlertState({
    this.readIds = const {},
    this.dismissedIds = const {},
  });

  LiveAlertState copyWith({Set<String>? readIds, Set<String>? dismissedIds}) {
    return LiveAlertState(
      readIds: readIds ?? this.readIds,
      dismissedIds: dismissedIds ?? this.dismissedIds,
    );
  }
}

class LiveAlertStateNotifier extends StateNotifier<LiveAlertState> {
  LiveAlertStateNotifier() : super(_load());

  static LiveAlertState _load() {
    try {
      final raw = readLocalStorage(_kNotifAlertStateKey);
      if (raw != null && raw.isNotEmpty) {
        final map = jsonDecode(raw) as Map<String, dynamic>;
        return LiveAlertState(
          readIds: ((map['readIds'] as List?) ?? const [])
              .map((e) => e.toString())
              .toSet(),
          dismissedIds: ((map['dismissedIds'] as List?) ?? const [])
              .map((e) => e.toString())
              .toSet(),
        );
      }
    } catch (_) {}
    return const LiveAlertState();
  }

  void _save() {
    try {
      writeLocalStorage(
        _kNotifAlertStateKey,
        jsonEncode({
          'readIds': state.readIds.toList(),
          'dismissedIds': state.dismissedIds.toList(),
        }),
      );
    } catch (_) {}
  }

  void markRead(String id) {
    if (state.readIds.contains(id)) return;
    state = state.copyWith(readIds: {...state.readIds, id});
    _save();
  }

  void markManyRead(Iterable<String> ids) {
    final next = {...state.readIds, ...ids};
    if (next.length == state.readIds.length) return;
    state = state.copyWith(readIds: next);
    _save();
  }

  void dismiss(String id) {
    if (state.dismissedIds.contains(id)) return;
    state = state.copyWith(
      readIds: {...state.readIds, id},
      dismissedIds: {...state.dismissedIds, id},
    );
    _save();
  }

  void restoreAll() {
    state = const LiveAlertState();
    _save();
  }
}

final liveAlertStateProvider =
    StateNotifierProvider<LiveAlertStateNotifier, LiveAlertState>(
      (ref) => LiveAlertStateNotifier(),
    );

/// Stores real, persisted workspace activity notifications (lease additions,
/// edits, modifications, terminations, deletions, approvals, reports, exports,
/// period locks, team changes, and settings/security updates).
class NotificationsNotifier extends StateNotifier<List<SystemNotification>> {
  static int _seq = 0;
  final Ref? _ref;

  NotificationsNotifier([this._ref]) : super(_load());

  static List<SystemNotification> _load() {
    try {
      final raw = readLocalStorage(_kNotificationsStorageKey);
      if (raw != null && raw.isNotEmpty) {
        final decoded = jsonDecode(raw) as List;
        return decoded
            .map(
              (e) => SystemNotification.fromJson(
                Map<String, dynamic>.from(e as Map),
              ),
            )
            .toList();
      }
    } catch (_) {}
    return const [];
  }

  void _save() {
    try {
      writeLocalStorage(
        _kNotificationsStorageKey,
        jsonEncode(state.map((n) => n.toJson()).toList()),
      );
    } catch (_) {}
  }

  void notify({
    required String title,
    required String message,
    NotificationCategory category = NotificationCategory.contracts,
    NotificationSeverity severity = NotificationSeverity.info,
    String? actionRoute,
    String? actionLabel,
    bool bypassPreferences = false,
  }) {
    if (!bypassPreferences && _ref != null) {
      final prefs = _ref.read(notificationPreferencesProvider);
      if (!prefs.isCategoryEnabled(category)) return;
    }

    _seq++;
    final now = DateTime.now();
    final notif = SystemNotification(
      id: 'evt-${now.microsecondsSinceEpoch}-$_seq',
      title: title,
      message: message,
      createdAt: now,
      category: category,
      severity: severity,
      actionRoute: actionRoute,
      actionLabel: actionLabel,
    );
    final updated = [notif, ...state];
    state = updated.length > _kMaxPersistedNotifications
        ? updated.sublist(0, _kMaxPersistedNotifications)
        : updated;
    _save();
  }

  /// Backwards-compatible helper.
  void addNotification(String title, String message) {
    notify(title: title, message: message);
  }

  void markAsRead(String id) {
    if (id.startsWith('alert_')) {
      _ref?.read(liveAlertStateProvider.notifier).markRead(id);
      return;
    }
    state = state.map((n) => n.id == id ? n.copyWith(isRead: true) : n).toList();
    _save();
  }

  void markAllAsRead([Iterable<String> liveAlertIds = const []]) {
    if (liveAlertIds.isNotEmpty) {
      _ref?.read(liveAlertStateProvider.notifier).markManyRead(liveAlertIds);
    }
    state = state.map((n) => n.copyWith(isRead: true)).toList();
    _save();
  }

  void dismiss(String id) {
    if (id.startsWith('alert_')) {
      _ref?.read(liveAlertStateProvider.notifier).dismiss(id);
      return;
    }
    state = state.where((n) => n.id != id).toList();
    _save();
  }

  void clearHistory() {
    state = const [];
    _save();
  }
}

final notificationsProvider =
    StateNotifierProvider<NotificationsNotifier, List<SystemNotification>>((
      ref,
    ) {
      return NotificationsNotifier(ref);
    });
