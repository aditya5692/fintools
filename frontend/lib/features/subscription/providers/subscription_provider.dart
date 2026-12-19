import 'dart:convert';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;
import 'package:firebase_auth/firebase_auth.dart';
import '../../../main.dart';
import '../../../core/config/api_config.dart';
import '../../../core/providers/notifications_provider.dart';
import '../../audit/data/audit_service.dart';

// ─── Plan Tier ───────────────────────────────────────────────────────────────

enum PlanTier { starter, professional, enterprise }

String planTierToKey(PlanTier tier) {
  switch (tier) {
    case PlanTier.starter:
      return 'STARTER';
    case PlanTier.professional:
      return 'PROFESSIONAL';
    case PlanTier.enterprise:
      return 'ENTERPRISE';
  }
}

PlanTier planTierFromKey(String? key) {
  switch ((key ?? '').toUpperCase()) {
    case 'PROFESSIONAL':
      return PlanTier.professional;
    case 'ENTERPRISE':
      return PlanTier.enterprise;
    default:
      return PlanTier.starter;
  }
}

// ─── Plan Definition (Single Source of Truth across Website & App) ───────────

class PlanDefinition {
  final PlanTier tier;
  final String name;
  final String audience;
  final String tagline;
  final double monthlyPrice; // INR ex-GST
  final double annualPrice; // INR/mo when billed annually (20% off)
  final int maxLeases;
  final int maxUsers;
  final bool isPopular;
  final bool hasModifications;
  final bool hasExcelExport;
  final bool hasMultiCurrency;
  final bool hasAuditLog;
  final bool hasAPIAccess;
  final bool hasPrioritySupport;
  final bool hasTransitionTools;
  final bool hasDeferredTax;
  final bool hasBulkImport;
  final bool hasAdvancedWorkbench;

  const PlanDefinition({
    required this.tier,
    required this.name,
    required this.audience,
    required this.tagline,
    required this.monthlyPrice,
    required this.annualPrice,
    required this.maxLeases,
    required this.maxUsers,
    this.isPopular = false,
    this.hasModifications = false,
    this.hasExcelExport = false,
    this.hasMultiCurrency = false,
    this.hasAuditLog = false,
    this.hasAPIAccess = false,
    this.hasPrioritySupport = false,
    this.hasTransitionTools = false,
    this.hasDeferredTax = false,
    this.hasBulkImport = false,
    this.hasAdvancedWorkbench = false,
  });

  double priceForCycle(bool isAnnual) => isAnnual ? annualPrice : monthlyPrice;

  double totalBilledAmount(bool isAnnual) =>
      isAnnual ? annualPrice * 12 : monthlyPrice;

  List<MapEntry<String, bool>> get featureList => [
    MapEntry(
      maxLeases >= 9999 ? 'Unlimited active leases' : 'Up to $maxLeases active leases',
      true,
    ),
    MapEntry('Up to $maxUsers team seats', true),
    const MapEntry('Ind AS 116 & IFRS 16 schedules', true),
    MapEntry('Formula-linked Excel working papers', hasExcelExport),
    MapEntry('Modifications & remeasurements', hasModifications),
    MapEntry('Schedule III & Ind AS 7.44A disclosures', hasDeferredTax),
    MapEntry('Ind AS 12 DTA/DTL, 109 Deposits & 37 ARO', hasDeferredTax),
    MapEntry('Transition wizard (C8(b) & Full Retro)', hasTransitionTools),
    MapEntry('Maker-Checker ICFR & period close locks', hasAuditLog),
    MapEntry('Tally / SAP / Zoho GL export (GST & TDS)', hasModifications),
    MapEntry('Subleases (B58), SLB 2024 (102A) & Lessor', hasAdvancedWorkbench),
    MapEntry('Ind AS 21 Multi-Currency FX translation', hasMultiCurrency),
    MapEntry('REST API & dedicated CA onboarding', hasAPIAccess),
  ];
}

const availablePlans = [
  PlanDefinition(
    tier: PlanTier.starter,
    name: 'Starter',
    audience: 'Startups & CA Firms',
    tagline: 'Audit-ready Ind AS 116 & IFRS 16 schedules for compact portfolios',
    monthlyPrice: 2999,
    annualPrice: 2499,
    maxLeases: 25,
    maxUsers: 3,
    hasModifications: false,
    hasExcelExport: true,
    hasMultiCurrency: false,
    hasAuditLog: false,
    hasAPIAccess: false,
    hasPrioritySupport: false,
    hasTransitionTools: false,
    hasDeferredTax: false,
    hasBulkImport: true,
    hasAdvancedWorkbench: false,
  ),
  PlanDefinition(
    tier: PlanTier.professional,
    name: 'Professional',
    audience: 'Mid-Market & Listed Entities',
    tagline: 'Full Schedule III disclosures, modifications, ICFR locks & GL exports',
    monthlyPrice: 9999,
    annualPrice: 7999,
    maxLeases: 150,
    maxUsers: 10,
    isPopular: true,
    hasModifications: true,
    hasExcelExport: true,
    hasMultiCurrency: false,
    hasAuditLog: true,
    hasAPIAccess: false,
    hasPrioritySupport: true,
    hasTransitionTools: true,
    hasDeferredTax: true,
    hasBulkImport: true,
    hasAdvancedWorkbench: false,
  ),
  PlanDefinition(
    tier: PlanTier.enterprise,
    name: 'Enterprise',
    audience: 'Multi-Entity Groups & Advisory',
    tagline: 'Unlimited leases, 2024 SLB (102A), Subleases, Lessor, FX & API',
    monthlyPrice: 24999,
    annualPrice: 19999,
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
    hasAdvancedWorkbench: true,
  ),
];

// ─── Invoice ─────────────────────────────────────────────────────────────────

class InvoiceRecord {
  final String id;
  final DateTime date;
  final String description;
  final double amount;
  final String status;

  InvoiceRecord({
    required this.id,
    required this.date,
    required this.description,
    required this.amount,
    required this.status,
  });

  factory InvoiceRecord.fromJson(Map<String, dynamic> json) {
    return InvoiceRecord(
      id: (json['invoiceNumber'] ?? json['id'] ?? '').toString(),
      date: DateTime.tryParse((json['createdAt'] ?? '').toString()) ?? DateTime.now(),
      description: (json['description'] ?? 'Subscription Invoice').toString(),
      amount: (json['totalAmountInr'] as num?)?.toDouble() ??
          (json['amountInr'] as num?)?.toDouble() ??
          0.0,
      status: (json['status'] ?? 'PAID').toString(),
    );
  }
}

// ─── Checkout Order Response ─────────────────────────────────────────────────

class BillingCheckoutResult {
  final bool gatewayConfigured;
  final String message;
  final String? orderId;
  final String? razorpayKeyId;
  final double? amountInr;
  final double? gstAmountInr;
  final double? totalAmountInr;

  const BillingCheckoutResult({
    required this.gatewayConfigured,
    required this.message,
    this.orderId,
    this.razorpayKeyId,
    this.amountInr,
    this.gstAmountInr,
    this.totalAmountInr,
  });
}

// ─── Subscription Data ───────────────────────────────────────────────────────

class SubscriptionData {
  final PlanTier currentTier;
  final PlanDefinition currentPlan;
  final String status; // TRIAL, ACTIVE, CANCELLED, PAST_DUE
  final bool isAnnualBilling;
  final DateTime nextRenewal;
  final DateTime? trialEndsAt;
  final bool gatewayConfigured;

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
    this.gatewayConfigured = false,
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
    bool? gatewayConfigured,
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
      gatewayConfigured: gatewayConfigured ?? this.gatewayConfigured,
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
  static String get _apiBase => apiBaseUrl;
  final Ref? _ref;

  SubscriptionNotifier([this._ref]) : super(AsyncValue.data(_buildInitialData())) {
    fetchFromBackend();
  }

  static SubscriptionData _buildInitialData() {
    final starterPlan = availablePlans.firstWhere(
      (p) => p.tier == PlanTier.starter,
    );
    return SubscriptionData(
      currentTier: PlanTier.starter,
      currentPlan: starterPlan,
      status: 'TRIAL',
      isAnnualBilling: true,
      nextRenewal: DateTime.now().add(const Duration(days: 14)),
      trialEndsAt: DateTime.now().add(const Duration(days: 14)),
      gatewayConfigured: false,
      leasesUsed: 0,
      usersUsed: 1,
      apiCallsUsed: 0,
      apiCallsLimit: 1000,
      invoices: const [],
    );
  }

  Future<Map<String, String>> _authHeaders() async {
    final headers = <String, String>{'Content-Type': 'application/json'};
    if (isFirebaseConfigured) {
      try {
        final token = await FirebaseAuth.instance.currentUser?.getIdToken();
        if (token != null) headers['Authorization'] = 'Bearer $token';
      } catch (_) {}
    }
    return headers;
  }

  Future<void> fetchFromBackend() async {
    try {
      final res = await http
          .get(
            Uri.parse('$_apiBase/api/billing/subscription'),
            headers: await _authHeaders(),
          )
          .timeout(const Duration(seconds: 5));
      if (res.statusCode == 200) {
        final body = jsonDecode(res.body) as Map<String, dynamic>;
        final sub = body['subscription'] as Map<String, dynamic>?;
        final invoicesRaw = (body['invoices'] as List<dynamic>?) ?? const [];
        final gatewayReady = (body['razorpayConfigured'] as bool?) ?? false;
        final current = state.valueOrNull ?? _buildInitialData();

        if (sub != null) {
          final tier = planTierFromKey(sub['planTier']?.toString());
          final plan = availablePlans.firstWhere((p) => p.tier == tier);
          state = AsyncValue.data(
            current.copyWith(
              currentTier: tier,
              currentPlan: plan,
              status: (sub['status'] ?? 'TRIAL').toString(),
              isAnnualBilling:
                  (sub['billingCycle']?.toString().toUpperCase() ?? 'ANNUAL') ==
                      'ANNUAL',
              nextRenewal:
                  DateTime.tryParse(sub['currentPeriodEnd']?.toString() ?? '') ??
                  current.nextRenewal,
              gatewayConfigured: gatewayReady,
              invoices: invoicesRaw
                  .map((e) => InvoiceRecord.fromJson(e as Map<String, dynamic>))
                  .toList(),
            ),
          );
        }
      }
    } catch (_) {
      // Keep local state if backend is unreachable.
    }
  }

  /// Creates a real Razorpay order on the backend (with 18% GST calculation).
  /// Never silently grants a paid tier without server-side payment verification.
  Future<BillingCheckoutResult> createCheckoutOrder(
    PlanTier targetTier,
  ) async {
    final current = state.valueOrNull ?? _buildInitialData();
    try {
      final res = await http
          .post(
            Uri.parse('$_apiBase/api/billing/create-order'),
            headers: await _authHeaders(),
            body: jsonEncode({
              'planTier': planTierToKey(targetTier),
              'billingCycle': current.isAnnualBilling ? 'ANNUAL' : 'MONTHLY',
            }),
          )
          .timeout(const Duration(seconds: 8));
      final body = jsonDecode(res.body) as Map<String, dynamic>;
      if (res.statusCode == 200) {
        _ref?.read(notificationsProvider.notifier).notify(
          title: 'Plan Upgrade Checkout Created',
          message:
              'Order initiated for ${planTierToKey(targetTier)} (${current.isAnnualBilling ? 'Annual' : 'Monthly'} billing).',
          category: NotificationCategory.settings,
          severity: NotificationSeverity.info,
          actionRoute: '/subscription',
          actionLabel: 'View billing',
        );
        _ref?.read(auditServiceProvider).logEvent(
          action: 'Upgrade Initiated',
          module: 'Billing',
          details:
              'Created checkout order for ${planTierToKey(targetTier)} (${current.isAnnualBilling ? 'Annual' : 'Monthly'}).',
        );
        return BillingCheckoutResult(
          gatewayConfigured: (body['razorpayConfigured'] as bool?) ?? false,
          message: (body['message'] ?? 'Order created.').toString(),
          orderId: body['orderId']?.toString(),
          razorpayKeyId: body['keyId']?.toString(),
          amountInr: (body['baseAmountInr'] as num?)?.toDouble(),
          gstAmountInr: (body['gstAmountInr'] as num?)?.toDouble(),
          totalAmountInr: (body['totalAmountInr'] as num?)?.toDouble(),
        );
      }
      return BillingCheckoutResult(
        gatewayConfigured: false,
        message: (body['error'] ?? 'Could not initiate checkout.').toString(),
      );
    } catch (e) {
      return BillingCheckoutResult(
        gatewayConfigured: false,
        message:
            'Could not reach billing server ($e). Request a GST Purchase Order invoice via Sales.',
      );
    }
  }

  void toggleBillingCycle() {
    state = state.whenData(
      (current) => current.copyWith(isAnnualBilling: !current.isAnnualBilling),
    );
    final isAnnual = state.valueOrNull?.isAnnualBilling ?? true;
    _ref?.read(notificationsProvider.notifier).notify(
      title: 'Billing Cycle Updated',
      message:
          'Subscription billing switched to ${isAnnual ? 'Annual (20% savings)' : 'Monthly'}.',
      category: NotificationCategory.settings,
      severity: NotificationSeverity.info,
      actionRoute: '/subscription',
      actionLabel: 'Manage billing',
    );
    _ref?.read(auditServiceProvider).logEvent(
      action: 'Billing Updated',
      module: 'Billing',
      details: 'Switched subscription cycle to ${isAnnual ? 'Annual' : 'Monthly'}.',
    );
  }

  Future<bool> cancelSubscription() async {
    try {
      final res = await http
          .post(
            Uri.parse('$_apiBase/api/billing/cancel'),
            headers: await _authHeaders(),
          )
          .timeout(const Duration(seconds: 6));
      if (res.statusCode == 200) {
        state = state.whenData(
          (current) => current.copyWith(status: 'CANCELLED'),
        );
        _ref?.read(notificationsProvider.notifier).notify(
          title: 'Subscription Cancelled',
          message:
              'Your workspace subscription has been cancelled. Access remains until the current billing period ends.',
          category: NotificationCategory.settings,
          severity: NotificationSeverity.warning,
          actionRoute: '/subscription',
          actionLabel: 'Review plan',
        );
        _ref?.read(auditServiceProvider).logEvent(
          action: 'Subscription Cancelled',
          module: 'Billing',
          details: 'Workspace subscription cancelled.',
        );
        return true;
      }
    } catch (_) {}
    state = state.whenData((current) => current.copyWith(status: 'CANCELLED'));
    _ref?.read(notificationsProvider.notifier).notify(
      title: 'Subscription Cancelled',
      message: 'Subscription status marked cancelled in your workspace.',
      category: NotificationCategory.settings,
      severity: NotificationSeverity.warning,
      actionRoute: '/subscription',
      actionLabel: 'Review plan',
    );
    _ref?.read(auditServiceProvider).logEvent(
      action: 'Subscription Cancelled',
      module: 'Billing',
      details: 'Workspace subscription marked cancelled.',
    );
    return false;
  }

  void updateUsage({int? leasesUsed, int? usersUsed, int? apiCallsUsed}) {
    state = state.whenData(
      (current) => current.copyWith(
        leasesUsed: leasesUsed ?? current.leasesUsed,
        usersUsed: usersUsed ?? current.usersUsed,
        apiCallsUsed: apiCallsUsed ?? current.apiCallsUsed,
      ),
    );
  }
}

final subscriptionProvider =
    StateNotifierProvider<SubscriptionNotifier, AsyncValue<SubscriptionData>>((
      ref,
    ) {
      return SubscriptionNotifier(ref);
    });
