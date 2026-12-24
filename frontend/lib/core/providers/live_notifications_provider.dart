import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import '../../features/lease_contracts/data/lease_contract_model.dart';
import '../../features/lease_contracts/providers/lease_contracts_provider.dart';
import '../../features/onboarding/onboarding_provider.dart';
import '../../features/subscription/providers/subscription_provider.dart';
import 'notifications_provider.dart';

export 'notifications_provider.dart';

DateTime _addMonths(DateTime d, int months) {
  final y = d.year + ((d.month - 1 + months) ~/ 12);
  final m = ((d.month - 1 + months) % 12) + 1;
  final lastDay = DateTime(y, m + 1, 0).day;
  return DateTime(y, m, d.day > lastDay ? lastDay : d.day);
}

/// Computes real-time upcoming & action-required alerts directly from the live
/// lease portfolio, subscription quota/trial, and onboarding progress.
final liveUpcomingAlertsProvider = Provider<List<SystemNotification>>((ref) {
  final prefs = ref.watch(notificationPreferencesProvider);
  if (!prefs.enableUpcomingAlerts) return const [];

  final alertState = ref.watch(liveAlertStateProvider);
  final portfolio = ref.watch(leaseContractsProvider);
  final sub = ref.watch(subscriptionProvider).valueOrNull;
  final onboarding = ref.watch(onboardingStatusProvider);

  final now = DateTime.now();
  final today = DateTime(now.year, now.month, now.day);
  final horizon = today.add(Duration(days: prefs.upcomingHorizonDays));
  final fmt = DateFormat('dd-MM-yyyy');

  final alerts = <SystemNotification>[];

  void addAlert({
    required String id,
    required String title,
    required String message,
    required NotificationSeverity severity,
    required String actionRoute,
    required String actionLabel,
    String? dueBadge,
  }) {
    if (alertState.dismissedIds.contains(id)) return;
    alerts.add(
      SystemNotification(
        id: id,
        title: title,
        message: message,
        createdAt: now,
        isRead: alertState.readIds.contains(id),
        category: NotificationCategory.upcoming,
        severity: severity,
        actionRoute: actionRoute,
        actionLabel: actionLabel,
        isLiveAlert: true,
        dueBadge: dueBadge,
      ),
    );
  }

  // 1. Lease expiries, overdue terms, and upcoming rent escalations
  for (final LeaseContractModel c in portfolio) {
    if (c.status == 'DRAFT' || c.status == 'TERMINATED') continue;
    final start = c.commencementDate;
    if (start == null) continue;

    final end = _addMonths(start, c.termMonths);
    if (end.isBefore(today)) {
      addAlert(
        id: 'alert_overdue_${c.id}',
        title: 'Lease term ended: ${c.title}',
        message:
            'Original term ended on ${fmt.format(end)}. Extend, modify, or record termination to keep disclosures accurate.',
        severity: NotificationSeverity.urgent,
        actionRoute: '/contracts',
        actionLabel: 'Update contract',
        dueBadge: 'Overdue',
      );
    } else if (!end.isAfter(horizon)) {
      final daysLeft = end.difference(today).inDays;
      addAlert(
        id: 'alert_expiry_${c.id}_${end.toIso8601String().split('T').first}',
        title:
            'Lease expiring ${daysLeft == 0 ? 'today' : 'in $daysLeft days'}: ${c.title}',
        message:
            'Expires on ${fmt.format(end)}. Review renewal options or Ind AS 116 extension reassessment.',
        severity: daysLeft <= 30
            ? NotificationSeverity.urgent
            : NotificationSeverity.warning,
        actionRoute: '/contracts',
        actionLabel: 'Review contract',
        dueBadge: daysLeft == 0 ? 'Today' : 'In ${daysLeft}d',
      );
    }

    final freq = c.escalationFrequencyMonths;
    if (c.rentSlabs.length > 1) {
      for (int i = 1; i < c.rentSlabs.length; i++) {
        final slab = c.rentSlabs[i];
        final prevAmt = c.rentSlabs[i - 1].amount;
        final d = DateTime.tryParse(slab.fromDate);
        if (d == null || d.isAfter(horizon)) continue;
        if (!d.isBefore(today) && slab.amount != prevAmt) {
          final daysLeft = d.difference(today).inDays;
          final actionWord = slab.amount == 0 ? 'Rent-free period' : 'Rent slab change';
          addAlert(
            id: 'alert_slab_${c.id}_${d.toIso8601String().split('T').first}',
            title:
                '$actionWord ${daysLeft == 0 ? 'today' : 'in $daysLeft days'}',
            message:
                '${c.title} changes to ₹${NumberFormat('#,##,##0', 'en_IN').format(slab.amount)} on ${fmt.format(d)}. Update AP vendor billing.',
            severity: daysLeft <= 15
                ? NotificationSeverity.urgent
                : NotificationSeverity.warning,
            actionRoute: '/contracts',
            actionLabel: 'View lease',
            dueBadge: daysLeft == 0 ? 'Today' : 'In ${daysLeft}d',
          );
          break;
        }
      }
    } else if (c.escalationRate > 0 && freq > 0) {
      for (var k = 1; k * freq < c.termMonths; k++) {
        final d = _addMonths(start, k * freq);
        if (d.isAfter(horizon)) break;
        if (!d.isBefore(today)) {
          final daysLeft = d.difference(today).inDays;
          final rateLabel = c.escalationRate.toStringAsFixed(
            c.escalationRate % 1 == 0 ? 0 : 1,
          );
          addAlert(
            id: 'alert_escalation_${c.id}_${d.toIso8601String().split('T').first}',
            title:
                'Rent escalation +$rateLabel% ${daysLeft == 0 ? 'today' : 'in $daysLeft days'}',
            message:
                '${c.title} steps up on ${fmt.format(d)}. Update AP vendor billing and verify indexation.',
            severity: daysLeft <= 15
                ? NotificationSeverity.urgent
                : NotificationSeverity.warning,
            actionRoute: '/contracts',
            actionLabel: 'View lease',
            dueBadge: daysLeft == 0 ? 'Today' : 'In ${daysLeft}d',
          );
          break;
        }
      }
    }
  }

  // 2. Pending ICFR Maker-Checker approvals
  final pendingApprovals = portfolio
      .where(
        (c) =>
            c.status != 'DRAFT' &&
            c.status != 'TERMINATED' &&
            c.approvalStatus != 'APPROVED',
      )
      .toList();
  if (pendingApprovals.isNotEmpty) {
    final preview = pendingApprovals.take(2).map((c) => c.title).join(', ');
    final extra = pendingApprovals.length > 2
        ? ' +${pendingApprovals.length - 2} more'
        : '';
    addAlert(
      id: 'alert_pending_approval_${pendingApprovals.length}',
      title:
          '${pendingApprovals.length} lease${pendingApprovals.length == 1 ? '' : 's'} awaiting ICFR approval',
      message:
          '$preview$extra pending Maker-Checker sign-off before statutory reporting.',
      severity: NotificationSeverity.warning,
      actionRoute: '/contracts',
      actionLabel: 'Approve now',
      dueBadge: 'Action needed',
    );
  }

  // 3. Unfinished draft leases
  final drafts = portfolio.where((c) => c.status == 'DRAFT').toList();
  if (drafts.isNotEmpty) {
    addAlert(
      id: 'alert_drafts_${drafts.length}',
      title:
          '${drafts.length} draft lease${drafts.length == 1 ? '' : 's'} not yet computed',
      message:
          'Complete terms for ${drafts.first.title}${drafts.length > 1 ? ' and ${drafts.length - 1} more' : ''} to include in schedules & disclosures.',
      severity: NotificationSeverity.info,
      actionRoute: '/contracts',
      actionLabel: 'Resume draft',
      dueBadge: 'Draft',
    );
  }

  // 4. Subscription lease quota & trial ending alerts
  if (sub != null) {
    final activeCount = portfolio
        .where((c) => c.status != 'DRAFT' && c.status != 'TERMINATED')
        .length;
    if (sub.leasesLimit < 9999 &&
        activeCount > 0 &&
        activeCount >= (sub.leasesLimit * 0.8).ceil()) {
      final atLimit = activeCount >= sub.leasesLimit;
      addAlert(
        id: 'alert_quota_${sub.currentTier.name}_$activeCount',
        title: atLimit
            ? 'Lease quota reached ($activeCount/${sub.leasesLimit})'
            : 'Approaching lease quota ($activeCount/${sub.leasesLimit})',
        message:
            'Your ${sub.currentPlan.name} plan allows up to ${sub.leasesLimit} active leases. Upgrade anytime for uninterrupted filing.',
        severity: atLimit
            ? NotificationSeverity.urgent
            : NotificationSeverity.warning,
        actionRoute: '/subscription',
        actionLabel: 'View plans',
        dueBadge: atLimit ? 'Limit reached' : 'Quota',
      );
    }

    if (sub.status == 'TRIAL' && sub.trialEndsAt != null) {
      final daysLeft = sub.trialEndsAt!.difference(today).inDays;
      if (daysLeft >= 0 && daysLeft <= 14) {
        addAlert(
          id: 'alert_trial_${sub.trialEndsAt!.toIso8601String().split('T').first}',
          title:
              'Workspace trial ends ${daysLeft == 0 ? 'today' : 'in $daysLeft days'}',
          message:
              'Choose a plan to keep formula-linked Excel working papers, disclosures, and audit trails active.',
          severity: daysLeft <= 3
              ? NotificationSeverity.urgent
              : NotificationSeverity.info,
          actionRoute: '/subscription',
          actionLabel: 'Upgrade',
          dueBadge: daysLeft == 0 ? 'Today' : '${daysLeft}d left',
        );
      }
    }
  }

  // 5. Workspace onboarding reminder (synced with Setup X/5)
  if (!onboarding.allComplete) {
    final nextStep = onboarding.steps.firstWhere((s) => !s.done);
    addAlert(
      id: 'alert_onboarding_${onboarding.completedCount}_${onboarding.totalCount}',
      title:
          'Workspace setup ${onboarding.completedCount}/${onboarding.totalCount} complete',
      message: 'Next recommended step: ${nextStep.title} — ${nextStep.subtitle}',
      severity: NotificationSeverity.info,
      actionRoute: nextStep.route,
      actionLabel: 'Continue setup',
      dueBadge: 'Setup',
    );
  }

  return alerts;
});

/// Unified notification feed combining live upcoming/action alerts and
/// real-time persisted workspace activity notifications (respecting user preferences).
final allNotificationsProvider = Provider<List<SystemNotification>>((ref) {
  final prefs = ref.watch(notificationPreferencesProvider);
  final liveAlerts = ref.watch(liveUpcomingAlertsProvider);
  final events = ref
      .watch(notificationsProvider)
      .where((n) => prefs.isCategoryEnabled(n.category))
      .toList();

  // Order: unread urgent/warning alerts first, then newest activity & read alerts.
  int priority(SystemNotification n) {
    if (!n.isRead && n.isLiveAlert && n.severity == NotificationSeverity.urgent) {
      return 0;
    }
    if (!n.isRead && !n.isLiveAlert) return 1;
    if (!n.isRead && n.isLiveAlert) return 2;
    if (!n.isLiveAlert) return 3;
    return 4;
  }

  final merged = <SystemNotification>[...liveAlerts, ...events];
  merged.sort((a, b) {
    final p = priority(a).compareTo(priority(b));
    if (p != 0) return p;
    return b.createdAt.compareTo(a.createdAt);
  });
  return merged;
});

final unreadNotificationCountProvider = Provider<int>((ref) {
  return ref.watch(allNotificationsProvider).where((n) => !n.isRead).length;
});
