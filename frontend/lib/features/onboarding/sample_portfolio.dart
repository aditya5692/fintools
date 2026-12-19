import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../lease_contracts/data/lease_api_service.dart';
import '../lease_contracts/data/lease_contract_model.dart';
import '../lease_contracts/providers/lease_contracts_provider.dart';
import '../subscription/providers/subscription_provider.dart';

/// Prefix used to tag demo leases so they can be removed in one click.
const String kSampleLeasePrefix = '[Sample] ';

bool isSampleLease(LeaseContractModel c) => c.title.startsWith(kSampleLeasePrefix);

/// Three realistic Indian lease profiles that exercise the engine end-to-end:
/// advance rent + escalation + Ind AS 109 deposit, quarterly warehouse with
/// Ind AS 37 restoration, and a short vehicle fleet lease.
List<LeaseFormData> _samplePortfolioInputs() {
  return [
    LeaseFormData(
      title: '${kSampleLeasePrefix}Mumbai Corporate Office (BKC)',
      contractReference: 'SAMPLE-OFF-001',
      vendor: 'Sample Realty LLP',
      scope: 'PROPERTY',
      leaseTermMonths: 60,
      monthlyPayment: 350000,
      initialDiscountRate: 9.5,
      commencementDate: DateTime(2025, 4, 1),
      paymentFrequency: 'MONTHLY',
      paymentTiming: 'BEGINNING',
      rentFreePeriods: 2,
      escalationRate: 5,
      escalationFrequencyMonths: 12,
      securityDeposit: 2100000,
      securityDepositRate: 7.5,
      recoverableGstRate: 18,
      tdsRate194I: 10,
    ),
    LeaseFormData(
      title: '${kSampleLeasePrefix}Bhiwandi Warehouse',
      contractReference: 'SAMPLE-WH-002',
      vendor: 'Sample Logistics Parks Pvt Ltd',
      scope: 'PROPERTY',
      leaseTermMonths: 108,
      monthlyPayment: 600000,
      initialDiscountRate: 10,
      commencementDate: DateTime(2024, 10, 1),
      paymentFrequency: 'QUARTERLY',
      paymentTiming: 'END',
      escalationRate: 15,
      escalationFrequencyMonths: 36,
      restorationCosts: 500000,
      restorationDiscountRate: 8,
      recoverableGstRate: 18,
      tdsRate194I: 10,
    ),
    LeaseFormData(
      title: '${kSampleLeasePrefix}Delivery EV Fleet (12 vehicles)',
      contractReference: 'SAMPLE-VEH-003',
      vendor: 'Sample Fleet Leasing Ltd',
      scope: 'VEHICLE',
      leaseTermMonths: 36,
      monthlyPayment: 120000,
      initialDiscountRate: 11,
      commencementDate: DateTime(2025, 7, 1),
      paymentFrequency: 'MONTHLY',
      paymentTiming: 'END',
      recoverableGstRate: 18,
      tdsRate194I: 2,
    ),
  ];
}

List<Map<String, dynamic>> _rows(dynamic raw) => ((raw as List?) ?? const [])
    .map((e) => Map<String, dynamic>.from(e as Map))
    .toList();

LeaseContractModel _toContract(
  LeaseFormData d,
  Map<String, dynamic> result,
  int index,
) {
  final summary = Map<String, dynamic>.from(result['summary'] as Map);
  return LeaseContractModel(
    id: 'SAMPLE-${d.contractReference}-${index + 1}',
    title: d.title,
    contractReference: d.contractReference,
    vendor: d.vendor,
    scope: d.scope,
    termMonths:
        (summary['effectiveTermMonths'] as num?)?.toInt() ?? d.leaseTermMonths,
    monthlyPayment: d.monthlyPayment,
    discountRate: d.initialDiscountRate,
    initialLiability: (summary['initialLiability'] as num).toDouble(),
    initialROU: (summary['initialROU'] as num).toDouble(),
    commencementDate: d.commencementDate,
    paymentFrequency: d.paymentFrequency,
    paymentTiming: d.paymentTiming,
    rentFreePeriods: d.rentFreePeriods,
    escalationRate: d.escalationRate,
    escalationFrequencyMonths: d.escalationFrequencyMonths,
    securityDeposit: d.securityDeposit,
    securityDepositRate: d.securityDepositRate,
    restorationCosts: d.restorationCosts,
    restorationDiscountRate: d.restorationDiscountRate,
    recoverableGstRate: d.recoverableGstRate,
    tdsRate194I: d.tdsRate194I,
    isExempt: summary['isExempt'] == true,
    exemptionType: summary['exemptionType']?.toString() ?? 'NONE',
    schedule: _rows(result['schedule']),
    securityDepositSchedule: _rows(result['securityDepositSchedule']),
    restorationSchedule: _rows(result['restorationSchedule']),
    journals: result['journals'] is Map
        ? Map<String, dynamic>.from(result['journals'] as Map)
        : null,
    status: 'ACTIVE',
    approvalStatus: 'PENDING_REVIEW',
  );
}

/// Computes the sample leases through the real engine and adds them to the portfolio.
/// Returns a user-facing message.
Future<String> loadSamplePortfolio(WidgetRef ref) async {
  final existing = ref.read(leaseContractsProvider);
  if (existing.any(isSampleLease)) {
    return 'Sample portfolio is already loaded.';
  }
  final inputs = _samplePortfolioInputs();
  final maxLeases =
      ref.read(subscriptionProvider).valueOrNull?.currentPlan.maxLeases ?? 25;
  if (existing.length + inputs.length > maxLeases) {
    return 'Your plan limit ($maxLeases leases) does not leave room for the 3 sample leases.';
  }

  final results = await Future.wait(
    inputs.map((d) => LeaseApiService.calculateLease(d)),
  );
  final contracts = <LeaseContractModel>[
    for (var i = 0; i < inputs.length; i++) _toContract(inputs[i], results[i], i),
  ];
  ref.read(leaseContractsProvider.notifier).addContracts(contracts);
  return 'Loaded 3 sample leases. Explore schedules, disclosures and journals — remove them anytime.';
}

/// Removes every lease tagged as sample data. Real leases are never touched.
int removeSamplePortfolio(WidgetRef ref) {
  final samples = ref.read(leaseContractsProvider).where(isSampleLease).toList();
  final notifier = ref.read(leaseContractsProvider.notifier);
  for (final s in samples) {
    notifier.removeContract(s.id);
  }
  return samples.length;
}
