import 'dart:convert';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/providers/user_provider.dart';
import '../../core/storage/web_storage.dart';
import '../lease_contracts/providers/lease_contracts_provider.dart';
import 'sample_portfolio.dart';

const String _kOnboardingStateKey = 'fintools_onboarding_state_v2';

/// Persisted milestone flags for actions that are not directly derivable
/// from entity state alone (such as viewing a schedule or generating a report).
class OnboardingFlags {
  final bool scheduleReviewed;
  final bool disclosuresGenerated;
  final bool teamInvited;
  final bool teamSkipped;
  final bool dismissed;
  final bool completionAcknowledged;

  const OnboardingFlags({
    this.scheduleReviewed = false,
    this.disclosuresGenerated = false,
    this.teamInvited = false,
    this.teamSkipped = false,
    this.dismissed = false,
    this.completionAcknowledged = false,
  });

  OnboardingFlags copyWith({
    bool? scheduleReviewed,
    bool? disclosuresGenerated,
    bool? teamInvited,
    bool? teamSkipped,
    bool? dismissed,
    bool? completionAcknowledged,
  }) {
    return OnboardingFlags(
      scheduleReviewed: scheduleReviewed ?? this.scheduleReviewed,
      disclosuresGenerated: disclosuresGenerated ?? this.disclosuresGenerated,
      teamInvited: teamInvited ?? this.teamInvited,
      teamSkipped: teamSkipped ?? this.teamSkipped,
      dismissed: dismissed ?? this.dismissed,
      completionAcknowledged:
          completionAcknowledged ?? this.completionAcknowledged,
    );
  }

  Map<String, dynamic> toJson() => {
    'scheduleReviewed': scheduleReviewed,
    'disclosuresGenerated': disclosuresGenerated,
    'teamInvited': teamInvited,
    'teamSkipped': teamSkipped,
    'dismissed': dismissed,
    'completionAcknowledged': completionAcknowledged,
  };

  factory OnboardingFlags.fromJson(Map<String, dynamic> json) {
    return OnboardingFlags(
      scheduleReviewed: json['scheduleReviewed'] == true,
      disclosuresGenerated: json['disclosuresGenerated'] == true,
      teamInvited: json['teamInvited'] == true,
      teamSkipped: json['teamSkipped'] == true,
      dismissed: json['dismissed'] == true,
      completionAcknowledged: json['completionAcknowledged'] == true,
    );
  }
}

class OnboardingProgressNotifier extends StateNotifier<OnboardingFlags> {
  OnboardingProgressNotifier() : super(_load());

  static OnboardingFlags _load() {
    try {
      final raw = readLocalStorage(_kOnboardingStateKey);
      if (raw != null && raw.isNotEmpty) {
        return OnboardingFlags.fromJson(
          jsonDecode(raw) as Map<String, dynamic>,
        );
      }
    } catch (_) {}
    return const OnboardingFlags();
  }

  void _save() {
    try {
      writeLocalStorage(_kOnboardingStateKey, jsonEncode(state.toJson()));
    } catch (_) {}
  }

  void markScheduleReviewed() {
    if (state.scheduleReviewed) return;
    state = state.copyWith(scheduleReviewed: true);
    _save();
  }

  void markDisclosuresGenerated() {
    if (state.disclosuresGenerated) return;
    state = state.copyWith(disclosuresGenerated: true);
    _save();
  }

  void markTeamInvited() {
    if (state.teamInvited) return;
    state = state.copyWith(teamInvited: true);
    _save();
  }

  void markTeamSkipped() {
    if (state.teamSkipped) return;
    state = state.copyWith(teamSkipped: true);
    _save();
  }

  void dismiss() {
    state = state.copyWith(dismissed: true);
    _save();
  }

  void reopen() {
    state = state.copyWith(dismissed: false, completionAcknowledged: false);
    _save();
  }

  void acknowledgeCompletion() {
    state = state.copyWith(completionAcknowledged: true, dismissed: true);
    _save();
  }
}

final onboardingProgressProvider =
    StateNotifierProvider<OnboardingProgressNotifier, OnboardingFlags>(
      (ref) => OnboardingProgressNotifier(),
    );

class OnboardingStepItem {
  final String id;
  final String title;
  final String subtitle;
  final String route;
  final bool done;
  final String? statusHint;

  const OnboardingStepItem({
    required this.id,
    required this.title,
    required this.subtitle,
    required this.route,
    required this.done,
    this.statusHint,
  });
}

class OnboardingStatus {
  final List<OnboardingStepItem> steps;
  final bool dismissed;
  final bool completionAcknowledged;
  final bool hasSamples;

  const OnboardingStatus({
    required this.steps,
    required this.dismissed,
    required this.completionAcknowledged,
    required this.hasSamples,
  });

  int get completedCount => steps.where((s) => s.done).length;
  int get totalCount => steps.length;
  bool get allComplete => completedCount == totalCount;
  double get progress => totalCount == 0 ? 0 : completedCount / totalCount;
}

/// Reactive single source of truth for onboarding completion.
/// Automatically updates whenever the user completes work from ANY screen
/// (Settings, Lease Contracts, Amortisation, Disclosures, or Users).
final onboardingStatusProvider = Provider<OnboardingStatus>((ref) {
  final user = ref.watch(userProfileProvider);
  final portfolio = ref.watch(leaseContractsProvider);
  final flags = ref.watch(onboardingProgressProvider);

  final hasSamples = portfolio.any(isSampleLease);
  final realActiveLeases = portfolio
      .where((c) => !isSampleLease(c) && c.status != 'DRAFT')
      .toList();
  final hasRealLease = realActiveLeases.isNotEmpty;
  final hasApprovedLease = portfolio.any((c) => c.approvalStatus == 'APPROVED');

  final companyDone =
      (user.companyName.trim().isNotEmpty &&
          user.companyName.trim() != 'My Organisation') ||
      user.cinNumber.trim().isNotEmpty ||
      user.gstin.trim().isNotEmpty;

  final reviewStepDone =
      hasApprovedLease || flags.teamInvited || flags.teamSkipped;

  final steps = <OnboardingStepItem>[
    OnboardingStepItem(
      id: 'company',
      title: 'Set up your company',
      subtitle: 'Legal name, GSTIN, financial year and reporting standard.',
      route: '/settings',
      done: companyDone,
      statusHint: companyDone ? user.companyName : null,
    ),
    OnboardingStepItem(
      id: 'lease',
      title: 'Add your first lease',
      subtitle: 'Only 5 fields needed — or import many at once via CSV.',
      route: '/contracts',
      done: hasRealLease,
      statusHint: hasRealLease
          ? '${realActiveLeases.length} lease(s) active'
          : (hasSamples ? 'Sample data loaded — add 1 real lease' : null),
    ),
    OnboardingStepItem(
      id: 'schedule',
      title: 'Review an amortisation schedule',
      subtitle:
          'Inspect liability, interest, ROU and depreciation — or export Excel.',
      route: '/amortisation',
      done: flags.scheduleReviewed,
    ),
    OnboardingStepItem(
      id: 'disclosures',
      title: 'Generate statutory disclosures',
      subtitle:
          'Run Schedule III roll-forward, maturity analysis & deferred tax.',
      route: '/reporting',
      done: flags.disclosuresGenerated,
    ),
    OnboardingStepItem(
      id: 'icfr',
      title: 'Approve a lease or invite a reviewer',
      subtitle:
          'Enable maker-checker governance — or approve your first contract.',
      route: hasRealLease && !hasApprovedLease ? '/contracts' : '/users',
      done: reviewStepDone,
      statusHint: hasApprovedLease
          ? 'Approved'
          : (flags.teamInvited
                ? 'Teammate invited'
                : (flags.teamSkipped ? 'Solo workspace' : null)),
    ),
  ];

  return OnboardingStatus(
    steps: steps,
    dismissed: flags.dismissed,
    completionAcknowledged: flags.completionAcknowledged,
    hasSamples: hasSamples,
  );
});
