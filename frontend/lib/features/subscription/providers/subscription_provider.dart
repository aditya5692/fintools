import 'package:flutter_riverpod/flutter_riverpod.dart';

// ─── Plan Tier ───────────────────────────────────────────────────────────────

enum PlanTier { starter, professional, enterprise }

// ─── Plan Definition ─────────────────────────────────────────────────────────

class PlanDefinition {
  final PlanTier tier;
  final String name;
  final String tagline;
  final double monthlyPrice;
  final double annualPrice; // per month when billed annually
  final int maxLeases;
  final int maxUsers;
  final bool hasModifications;
  final bool hasExcelExport;
  final bool hasMultiCurrency;
  final bool hasAuditLog;
  final bool hasAPIAccess;
  final bool hasPrioritySupport;
  final bool hasTransitionTools;
  final bool hasDeferredTax;
  final bool hasBulkImport;
  final bool hasCustomBranding;

  const PlanDefinition({
    required this.tier,
    required this.name,
    required this.tagline,
    required this.monthlyPrice,
    required this.annualPrice,
    required this.maxLeases,
    required this.maxUsers,
    this.hasModifications = false,
    this.hasExcelExport = false,
    this.hasMultiCurrency = false,
    this.hasAuditLog = false,
    this.hasAPIAccess = false,
    this.hasPrioritySupport = false,
    this.hasTransitionTools = false,
    this.hasDeferredTax = false,
    this.hasBulkImport = false,
    this.hasCustomBranding = false,
  });

  double priceForCycle(bool isAnnual) => isAnnual ? annualPrice : monthlyPrice;

  List<MapEntry<String, bool>> get featureList => [
    MapEntry('Lease Contracts', true),
    MapEntry('Amortisation Schedules', true),
    MapEntry('Basic Reporting', true),
    MapEntry('Up to $maxLeases leases', true),
    MapEntry('Up to $maxUsers users', true),
    MapEntry('Lease Modifications', hasModifications),
    MapEntry('Excel/PDF Export', hasExcelExport),
    MapEntry('Bulk CSV Import', hasBulkImport),
    MapEntry('Ind AS / IFRS Transitions', hasTransitionTools),
    MapEntry('Deferred Tax Computation', hasDeferredTax),
    MapEntry('Multi-Currency Support', hasMultiCurrency),
    MapEntry('Activity Audit Log', hasAuditLog),
    MapEntry('REST API Access', hasAPIAccess),
    MapEntry('Custom Branding', hasCustomBranding),
    MapEntry('Priority Support', hasPrioritySupport),
  ];
}

// ─── Available Plans ─────────────────────────────────────────────────────────

const availablePlans = [
  PlanDefinition(
    tier: PlanTier.starter,
    name: 'Starter',
    tagline: 'For small firms getting started with IFRS 16',
    monthlyPrice: 1999,
    annualPrice: 1599,
    maxLeases: 15,
    maxUsers: 2,
    hasModifications: false,
    hasExcelExport: false,
    hasMultiCurrency: false,
    hasAuditLog: false,
    hasAPIAccess: false,
    hasPrioritySupport: false,
    hasTransitionTools: false,
    hasDeferredTax: false,
    hasBulkImport: false,
    hasCustomBranding: false,
  ),
  PlanDefinition(
    tier: PlanTier.professional,
    name: 'Professional',
    tagline: 'For growing teams with complex lease portfolios',
    monthlyPrice: 4999,
    annualPrice: 3999,
    maxLeases: 50,
    maxUsers: 5,
    hasModifications: true,
    hasExcelExport: true,
    hasMultiCurrency: false,
    hasAuditLog: true,
    hasAPIAccess: false,
    hasPrioritySupport: false,
    hasTransitionTools: true,
    hasDeferredTax: true,
    hasBulkImport: true,
    hasCustomBranding: false,
  ),
  PlanDefinition(
    tier: PlanTier.enterprise,
    name: 'Enterprise',
    tagline: 'For large corporates with unlimited scale',
    monthlyPrice: 14999,
    annualPrice: 11999,
    maxLeases: 9999,
    maxUsers: 50,
    hasModifications: true,
    hasExcelExport: true,
    hasMultiCurrency: true,
    hasAuditLog: true,
    hasAPIAccess: true,
    hasPrioritySupport: true,
    hasTransitionTools: true,
    hasDeferredTax: true,
    hasBulkImport: true,
    hasCustomBranding: true,
  ),
];

// ─── Invoice ─────────────────────────────────────────────────────────────────

class InvoiceRecord {
  final String id;
  final DateTime date;
  final String description;
  final double amount;
  final String status; // Paid, Pending, Failed

  InvoiceRecord({
    required this.id,
    required this.date,
    required this.description,
    required this.amount,
    required this.status,
  });
}

// ─── Subscription Data ───────────────────────────────────────────────────────

class SubscriptionData {
  final PlanTier currentTier;
  final PlanDefinition currentPlan;
  final String status; // ACTIVE, TRIAL, CANCELLED, PAST_DUE
  final bool isAnnualBilling;
  final DateTime nextRenewal;
  final DateTime? trialEndsAt;

  final int leasesUsed;
  final int usersUsed;
  final int apiCallsUsed;
  final int apiCallsLimit;

  final List<InvoiceRecord> invoices;

  SubscriptionData({
    required this.currentTier,
    required this.currentPlan,
    required this.status,
    required this.isAnnualBilling,
    required this.nextRenewal,
    this.trialEndsAt,
    required this.leasesUsed,
    required this.usersUsed,
    required this.apiCallsUsed,
    required this.apiCallsLimit,
    required this.invoices,
  });

  int get leasesLimit => currentPlan.maxLeases;
  int get usersLimit => currentPlan.maxUsers;

  double get currentPrice => currentPlan.priceForCycle(isAnnualBilling);

  bool get isAtLeaseLimit => leasesUsed >= leasesLimit;
  bool get isAtUserLimit => usersUsed >= usersLimit;

  bool get canModifyLeases => currentPlan.hasModifications;
  bool get canExport => currentPlan.hasExcelExport;
  bool get canBulkImport => currentPlan.hasBulkImport;
  bool get canUseTransitions => currentPlan.hasTransitionTools;
  bool get canUseDeferredTax => currentPlan.hasDeferredTax;

  SubscriptionData copyWith({
    PlanTier? currentTier,
    PlanDefinition? currentPlan,
    String? status,
    bool? isAnnualBilling,
    DateTime? nextRenewal,
    DateTime? trialEndsAt,
    int? leasesUsed,
    int? usersUsed,
    int? apiCallsUsed,
    int? apiCallsLimit,
    List<InvoiceRecord>? invoices,
  }) {
    return SubscriptionData(
      currentTier: currentTier ?? this.currentTier,
      currentPlan: currentPlan ?? this.currentPlan,
      status: status ?? this.status,
      isAnnualBilling: isAnnualBilling ?? this.isAnnualBilling,
      nextRenewal: nextRenewal ?? this.nextRenewal,
      trialEndsAt: trialEndsAt ?? this.trialEndsAt,
      leasesUsed: leasesUsed ?? this.leasesUsed,
      usersUsed: usersUsed ?? this.usersUsed,
      apiCallsUsed: apiCallsUsed ?? this.apiCallsUsed,
      apiCallsLimit: apiCallsLimit ?? this.apiCallsLimit,
      invoices: invoices ?? this.invoices,
    );
  }
}

// ─── Notifier ────────────────────────────────────────────────────────────────

class SubscriptionNotifier extends StateNotifier<AsyncValue<SubscriptionData>> {
  SubscriptionNotifier() : super(const AsyncValue.loading()) {
    _fetchSubscriptionInfo();
  }

  Future<void> _fetchSubscriptionInfo() async {
    try {
      await Future.delayed(const Duration(milliseconds: 600));

      final proPlan = availablePlans.firstWhere(
        (p) => p.tier == PlanTier.professional,
      );

      final data = SubscriptionData(
        currentTier: PlanTier.professional,
        currentPlan: proPlan,
        status: 'ACTIVE',
        isAnnualBilling: false,
        nextRenewal: DateTime.now().add(const Duration(days: 28)),
        leasesUsed: 23,
        usersUsed: 3,
        apiCallsUsed: 1240,
        apiCallsLimit: 5000,
        invoices: [
          InvoiceRecord(
            id: 'INV-001',
            date: DateTime.now().subtract(const Duration(days: 2)),
            description: 'Professional Plan — Monthly',
            amount: 4999.0,
            status: 'Paid',
          ),
          InvoiceRecord(
            id: 'INV-002',
            date: DateTime.now().subtract(const Duration(days: 32)),
            description: 'Professional Plan — Monthly',
            amount: 4999.0,
            status: 'Paid',
          ),
          InvoiceRecord(
            id: 'INV-003',
            date: DateTime.now().subtract(const Duration(days: 63)),
            description: 'Professional Plan — Monthly',
            amount: 4999.0,
            status: 'Paid',
          ),
        ],
      );

      state = AsyncValue.data(data);
    } catch (e, st) {
      state = AsyncValue.error(e, st);
    }
  }

  Future<void> changePlan(PlanTier newTier) async {
    final current = state.valueOrNull;
    if (current == null) return;

    state = const AsyncValue.loading();
    await Future.delayed(const Duration(seconds: 1));

    final newPlan = availablePlans.firstWhere((p) => p.tier == newTier);
    state = AsyncValue.data(
      current.copyWith(
        currentTier: newTier,
        currentPlan: newPlan,
        apiCallsLimit: newTier == PlanTier.enterprise
            ? 50000
            : newTier == PlanTier.professional
            ? 5000
            : 1000,
      ),
    );
  }

  void toggleBillingCycle() {
    state = state.whenData(
      (current) => current.copyWith(isAnnualBilling: !current.isAnnualBilling),
    );
  }

  Future<void> cancelSubscription() async {
    state = state.whenData((current) => current.copyWith(status: 'CANCELLED'));
  }

  // Called by other providers to sync usage counts
  void updateUsage({int? leasesUsed, int? usersUsed, int? apiCallsUsed}) {
    state = state.whenData(
      (current) => current.copyWith(
        leasesUsed: leasesUsed ?? current.leasesUsed,
        usersUsed: usersUsed ?? current.usersUsed,
        apiCallsUsed: apiCallsUsed ?? current.apiCallsUsed,
      ),
    );
  }

  // Legacy upgrade method
  Future<void> upgradePlan() async => changePlan(PlanTier.enterprise);
}

final subscriptionProvider =
    StateNotifierProvider<SubscriptionNotifier, AsyncValue<SubscriptionData>>((
      ref,
    ) {
      return SubscriptionNotifier();
    });
