import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lease_saas_frontend/main.dart';
import 'package:lease_saas_frontend/core/providers/user_provider.dart';
import 'package:lease_saas_frontend/core/providers/live_notifications_provider.dart';
import 'package:lease_saas_frontend/core/utils/formatters.dart';
import 'package:lease_saas_frontend/features/audit/data/audit_service.dart';
import 'package:lease_saas_frontend/features/lease_contracts/data/lease_contract_model.dart';
import 'package:lease_saas_frontend/features/lease_contracts/providers/lease_contracts_provider.dart';
import 'package:lease_saas_frontend/features/onboarding/onboarding_provider.dart';
import 'package:lease_saas_frontend/features/onboarding/sample_portfolio.dart';

void main() {
  testWidgets('LeaseSaaSApp boots cleanly to LandingPage without runtime error', (
    WidgetTester tester,
  ) async {
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    await tester.pumpWidget(const ProviderScope(child: LeaseSaaSApp()));
    await tester.pumpAndSettle(const Duration(seconds: 2));

    expect(find.textContaining('Ind AS 116'), findsWidgets);
    expect(find.textContaining('SIMULATOR'), findsOneWidget);
  });
  test('LeaseContractsNotifier preserves initialLiability & initialROU on modification', () {
    final notifier = LeaseContractsNotifier();
    final initial = LeaseContractModel(
      id: 'LSE-TEST-1',
      title: 'Mumbai Office',
      termMonths: 36,
      monthlyPayment: 100000,
      discountRate: 9.0,
      initialLiability: 3160903.29,
      initialROU: 3160903.29,
      commencementDate: DateTime(2024, 4, 1),
      schedule: [
        {'period': 1, 'date': '2024-05-01', 'openingBalance': 3160903.29, 'payment': 100000, 'interest': 22781.65, 'closingBalance': 3083684.94, 'openingRou': 3160903.29, 'depreciation': 87802.87, 'closingRou': 3073100.42},
      ],
    );
    notifier.addContract(initial);

    notifier.addModification(
      'LSE-TEST-1',
      LeaseModificationRecord(
        effectiveDate: DateTime(2025, 4, 1),
        effectivePeriod: 13,
        previousLiability: 2200000,
        newLiability: 2500000,
        rouAdjustment: 300000,
        previousIBR: 9.0,
        newIBR: 8.5,
        reason: 'Extension',
      ),
      newLiability: 2500000,
      newROU: 2400000,
      newTermMonths: 48,
      newIBR: 8.5,
    );

    final updated = notifier.state.first;
    expect(updated.status, 'MODIFIED');
    expect(updated.initialLiability, 3160903.29);
    expect(updated.initialROU, 3160903.29);
    expect(updated.termMonths, 48);
  });

  test('LeaseContractsNotifier zeros closing balances upon termination', () {
    final notifier = LeaseContractsNotifier();
    notifier.addContract(
      LeaseContractModel(
        id: 'LSE-TERM-1',
        title: 'Warehouse',
        termMonths: 24,
        monthlyPayment: 50000,
        discountRate: 8.0,
        initialLiability: 1100000,
        initialROU: 1100000,
        commencementDate: DateTime(2024, 1, 1),
        schedule: [
          {'period': 1, 'date': '2024-02-01', 'openingBalance': 1100000.0, 'payment': 50000.0, 'interest': 7000.0, 'closingBalance': 1057000.0, 'openingRou': 1100000.0, 'depreciation': 45833.33, 'closingRou': 1054166.67},
          {'period': 2, 'date': '2024-03-01', 'openingBalance': 1057000.0, 'payment': 50000.0, 'interest': 6700.0, 'closingBalance': 1013700.0, 'openingRou': 1054166.67, 'depreciation': 45833.33, 'closingRou': 1008333.34},
        ],
      ),
    );

    notifier.terminateContract(
      'LSE-TERM-1',
      terminationDate: DateTime(2024, 2, 15),
      terminationReason: 'Early Exit',
      terminationGainLoss: 2833.33,
    );

    final terminated = notifier.state.first;
    expect(terminated.status, 'TERMINATED');
    expect(terminated.schedule.last['closingBalance'], 0.0);
    expect(terminated.schedule.last['closingRou'], 0.0);
    expect(terminated.schedule.last['isTerminationRow'], true);
  });

  test('OnboardingStatus stays reactively in sync as milestones complete over time', () async {
    final container = ProviderContainer();
    addTearDown(container.dispose);

    // Initially 0/5
    expect(container.read(onboardingStatusProvider).completedCount, 0);

    // 1. User configures company in Settings
    await container
        .read(userProfileProvider.notifier)
        .updateProfile(companyName: 'Acme Logistics Pvt Ltd');
    expect(container.read(onboardingStatusProvider).completedCount, 1);

    // Adding sample data does NOT falsely mark real lease step complete
    container.read(leaseContractsProvider.notifier).addContract(
      LeaseContractModel(
        id: 'SAMPLE-1',
        title: '${kSampleLeasePrefix}Demo Office',
        termMonths: 36,
        monthlyPayment: 100000,
        discountRate: 9,
        initialLiability: 3100000,
        initialROU: 3100000,
        schedule: const [],
      ),
      syncToBackend: false,
    );
    expect(container.read(onboardingStatusProvider).completedCount, 1);

    // 2. Adding a real active lease advances to 2/5
    container.read(leaseContractsProvider.notifier).addContract(
      LeaseContractModel(
        id: 'REAL-1',
        title: 'Head Office Mumbai',
        termMonths: 60,
        monthlyPayment: 250000,
        discountRate: 9.5,
        initialLiability: 11800000,
        initialROU: 11800000,
        schedule: const [],
      ),
      syncToBackend: false,
    );
    expect(container.read(onboardingStatusProvider).completedCount, 2);

    // 3. Reviewing an amortisation schedule advances to 3/5
    container.read(onboardingProgressProvider.notifier).markScheduleReviewed();
    expect(container.read(onboardingStatusProvider).completedCount, 3);

    // 4. Generating statutory disclosures advances to 4/5
    container
        .read(onboardingProgressProvider.notifier)
        .markDisclosuresGenerated();
    expect(container.read(onboardingStatusProvider).completedCount, 4);

    // 5. Approving a lease (ICFR maker-checker) completes 5/5!
    container.read(leaseContractsProvider.notifier).approveContract('REAL-1');
    final finalStatus = container.read(onboardingStatusProvider);
    expect(finalStatus.completedCount, 5);
    expect(finalStatus.allComplete, true);
  });

  test('Contracts created in same millisecond get unique IDs & amendments stay strictly isolated', () {
    final notifier = LeaseContractsNotifier();
    final c1 = LeaseContractModel(
      title: '[Sample] Office A',
      termMonths: 36,
      monthlyPayment: 100000,
      discountRate: 9,
      initialLiability: 3100000,
      initialROU: 3100000,
      schedule: const [],
    );
    final c2 = LeaseContractModel(
      title: '[Sample] Office B',
      termMonths: 36,
      monthlyPayment: 200000,
      discountRate: 9,
      initialLiability: 6200000,
      initialROU: 6200000,
      schedule: const [],
    );
    final c3 = LeaseContractModel(
      title: '[Sample] Office C',
      termMonths: 36,
      monthlyPayment: 300000,
      discountRate: 9,
      initialLiability: 9300000,
      initialROU: 9300000,
      schedule: const [],
    );
    expect({c1.id, c2.id, c3.id}.length, 3);

    notifier.setContracts([c1, c2, c3]);
    notifier.addModification(
      c1.id,
      LeaseModificationRecord(
        effectiveDate: DateTime(2026, 4, 1),
        effectivePeriod: 13,
        previousLiability: 2200000,
        newLiability: 2600000,
        rouAdjustment: 400000,
        previousIBR: 9,
        newIBR: 9,
        reason: 'Rent ₹1,00,000 → ₹1,20,000',
      ),
      newRent: 120000,
    );

    expect(notifier.state[0].status, 'MODIFIED');
    expect(notifier.state[0].monthlyPayment, 120000);
    expect(notifier.state[1].status, 'ACTIVE');
    expect(notifier.state[1].monthlyPayment, 200000);
    expect(notifier.state[2].status, 'ACTIVE');
    expect(notifier.state[2].monthlyPayment, 300000);
  });

  test('Notifications stay reactively synced to contract lifecycle, upcoming alerts, and user preferences', () {
    final container = ProviderContainer();
    addTearDown(container.dispose);

    // Add a lease expiring in ~20 days with a rent escalation and pending approval
    final now = DateTime.now();
    final start = DateTime(now.year - 1, now.month, now.day).add(const Duration(days: 20));
    final lease = LeaseContractModel(
      id: 'LSE-NOTIF-1',
      title: 'Bengaluru Hub Office',
      termMonths: 12,
      monthlyPayment: 150000,
      discountRate: 9.25,
      initialLiability: 1700000,
      initialROU: 1700000,
      commencementDate: start,
      approvalStatus: 'PENDING_REVIEW',
      schedule: const [],
    );

    container
        .read(leaseContractsProvider.notifier)
        .addContract(lease, syncToBackend: false);

    final afterAdd = container.read(allNotificationsProvider);
    // Activity event for addition
    expect(
      afterAdd.any((n) => n.title == 'New Lease Contract Added' && n.message.contains('Bengaluru Hub Office')),
      true,
    );
    // Live upcoming expiry alert (<= 30 days => urgent)
    expect(
      afterAdd.any((n) => n.isLiveAlert && n.title.contains('Lease expiring') && n.severity == NotificationSeverity.urgent),
      true,
    );
    // Live pending ICFR approval alert
    expect(
      afterAdd.any((n) => n.isLiveAlert && n.title.contains('awaiting ICFR approval')),
      true,
    );

    // Approving resolves the pending ICFR live alert and logs an approval event
    container.read(leaseContractsProvider.notifier).approveContract('LSE-NOTIF-1');
    final afterApprove = container.read(allNotificationsProvider);
    expect(
      afterApprove.any((n) => n.isLiveAlert && n.title.contains('awaiting ICFR approval')),
      false,
    );
    expect(
      afterApprove.any((n) => n.title == 'Lease Approved (ICFR)'),
      true,
    );

    // Modifying logs an amendment event
    container.read(leaseContractsProvider.notifier).addModification(
      'LSE-NOTIF-1',
      LeaseModificationRecord(
        effectiveDate: now,
        effectivePeriod: 6,
        previousLiability: 900000,
        newLiability: 1050000,
        rouAdjustment: 150000,
        previousIBR: 9.25,
        newIBR: 9.0,
        reason: 'Rent revised +10%',
      ),
      newRent: 165000,
    );
    expect(
      container.read(allNotificationsProvider).any((n) => n.title == 'Lease Modified & Remeasured'),
      true,
    );

    // Mark all read zeroes unread count across both live alerts & activity events
    final liveIds = container.read(liveUpcomingAlertsProvider).map((a) => a.id).toList();
    container.read(notificationsProvider.notifier).markAllAsRead(liveIds);
    expect(container.read(unreadNotificationCountProvider), 0);

    // Deleting logs a warning notification & removes live expiry alert
    container.read(leaseContractsProvider.notifier).removeContract('LSE-NOTIF-1');
    final afterDelete = container.read(allNotificationsProvider);
    expect(afterDelete.any((n) => n.title == 'Lease Contract Deleted'), true);
    expect(afterDelete.any((n) => n.isLiveAlert && n.title.contains('Bengaluru Hub Office')), false);

    // Disabling upcoming & contract alerts respects user preferences immediately
    container.read(notificationPreferencesProvider.notifier).update(
      enableContractAlerts: false,
      enableUpcomingAlerts: false,
    );
    expect(container.read(liveUpcomingAlertsProvider), isEmpty);
    expect(
      container.read(allNotificationsProvider).where((n) => n.category == NotificationCategory.contracts),
      isEmpty,
    );
  });

  test('AuditService records persistent local audit trail entries across lease lifecycle without Firebase', () {
    final container = ProviderContainer();
    addTearDown(container.dispose);

    final lease = LeaseContractModel(
      id: 'LSE-AUD-1',
      title: 'Hyderabad R&D Lab',
      termMonths: 36,
      monthlyPayment: 200000,
      discountRate: 9.0,
      initialLiability: 6300000,
      initialROU: 6300000,
      commencementDate: DateTime(2026, 4, 1),
      schedule: const [],
    );

    container.read(leaseContractsProvider.notifier).addContract(lease, syncToBackend: false);
    container.read(leaseContractsProvider.notifier).approveContract('LSE-AUD-1');
    container.read(leaseContractsProvider.notifier).removeContract('LSE-AUD-1');

    final logs = container.read(auditLogsProvider);
    expect(logs.any((l) => l.action == 'Lease Created' && l.details.contains('Hyderabad R&D Lab')), true);
    expect(logs.any((l) => l.action == 'ICFR Approved' && l.details.contains('Hyderabad R&D Lab')), true);
    expect(logs.any((l) => l.action == 'Lease Deleted' && l.details.contains('Hyderabad R&D Lab')), true);
  });

  test('Indian DD-MM-YYYY date helpers, tenure computation, and comma-safe INR parsing', () {
    final start = parseFlexibleDate('01-04-2019')!;
    final end = parseFlexibleDate('31-12-2027')!;
    expect(formatDateDdMmYyyy(start), '01-04-2019');
    expect(formatDateDdMmYyyy(end), '31-12-2027');
    expect(formatDateStrDdMmYyyy('2019-04-01'), '01-04-2019');
    expect(formatDateStrDdMmYyyy('2027-12-01T00:00:00.000Z'), '01-12-2027');
    expect(toIsoDateString(start), '2019-04-01');
    expect(normalizeToIsoDateOrEmpty('01-11-2021'), '2021-11-01');

    final tenure = computeTenureSummary(start, end);
    expect(tenure.months, 105);
    expect(tenure.extraDays, 0);
    expect(tenure.label, '105 months (8 yrs 9 mos)');
    expect(formatDateDdMmYyyy(computeInclusiveEndDate(start, 105)), '31-12-2027');

    expect(tryParseInr('1,39,475'), 139475);
    expect(tryParseInr('₹2,12,124.50'), 212124.5);
    expect(formatInr(139475), '1,39,475');
    expect(formatInr(160396), '1,60,396');
  });
}
