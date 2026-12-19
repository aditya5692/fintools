import 'dart:convert';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;
import 'package:firebase_auth/firebase_auth.dart';
import '../../../../main.dart';
import '../../../../core/config/api_config.dart';
import '../../../../core/providers/notifications_provider.dart';
import '../../../../core/storage/web_storage.dart';
import '../../audit/data/audit_service.dart';
import '../data/lease_contract_model.dart';

const String _kStorageKey = 'fintools_indas116_lease_portfolio_v1';
String get _kApiBase => apiBaseUrl;

/// Global lease portfolio provider backed by PostgreSQL API (`/api/leases`)
/// with automatic `localStorage` caching for resilience & instant rendering.
final leaseContractsProvider =
    StateNotifierProvider<LeaseContractsNotifier, List<LeaseContractModel>>(
      (ref) => LeaseContractsNotifier(ref),
    );

class LeaseContractsNotifier extends StateNotifier<List<LeaseContractModel>> {
  final Ref? _ref;

  LeaseContractsNotifier([this._ref]) : super([]) {
    _hydrateFromStorage();
    hydrateFromBackend();
  }

  void _emitNotif({
    required String title,
    required String message,
    NotificationCategory category = NotificationCategory.contracts,
    NotificationSeverity severity = NotificationSeverity.info,
    String? actionRoute,
    String? actionLabel,
  }) {
    _ref?.read(notificationsProvider.notifier).notify(
      title: title,
      message: message,
      category: category,
      severity: severity,
      actionRoute: actionRoute,
      actionLabel: actionLabel,
    );
  }

  void _emitAudit({
    required String action,
    String module = 'Contracts',
    required String details,
  }) {
    _ref?.read(auditServiceProvider).logEvent(
      action: action,
      module: module,
      details: details,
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

  void _hydrateFromStorage() {
    try {
      final raw = readLocalStorage(_kStorageKey);
      if (raw != null && raw.isNotEmpty) {
        final decoded = jsonDecode(raw) as List;
        final loaded = decoded
            .map(
              (e) => LeaseContractModel.fromJson(
                Map<String, dynamic>.from(e as Map),
              ),
            )
            .toList();
        // Self-heal any legacy duplicate IDs (e.g. bulk/sample leases created in same ms)
        final seen = <String>{};
        bool repaired = false;
        final unique = <LeaseContractModel>[];
        for (var i = 0; i < loaded.length; i++) {
          final c = loaded[i];
          if (seen.add(c.id)) {
            unique.add(c);
          } else {
            repaired = true;
            final freshId = '${c.id}-${i + 1}';
            seen.add(freshId);
            unique.add(c.copyWith(id: freshId));
          }
        }
        state = unique;
        if (repaired) _persistToStorage();
      }
    } catch (_) {
      // Ignore corrupt local storage
    }
  }

  /// Hydrates lease portfolio from live PostgreSQL API (`GET /api/leases`).
  Future<void> hydrateFromBackend() async {
    try {
      final res = await http
          .get(
            Uri.parse('$_kApiBase/api/leases'),
            headers: await _authHeaders(),
          )
          .timeout(const Duration(seconds: 5));
      if (res.statusCode == 200) {
        final decoded = jsonDecode(res.body) as Map<String, dynamic>;
        final rows = (decoded['data'] as List<dynamic>?) ?? const [];
        if (rows.isNotEmpty) {
          final remoteContracts = rows.map((raw) {
            final map = Map<String, dynamic>.from(raw as Map);
            final events = (map['events'] as List<dynamic>?) ?? const [];
            final lastEvent = events.isNotEmpty
                ? Map<String, dynamic>.from(events.last as Map)
                : null;
            final dbSchedules =
                (lastEvent?['schedules'] as List<dynamic>?) ?? const [];
            final schedule = dbSchedules.map((s) {
              final sm = Map<String, dynamic>.from(s as Map);
              return <String, dynamic>{
                'period': sm['periodNumber'] ?? 1,
                'date': (sm['periodEnd']?.toString() ?? '').split('T').first,
                'openingBalance':
                    double.tryParse('${sm['openingLiability'] ?? 0}') ?? 0.0,
                'payment': double.tryParse('${sm['payment'] ?? 0}') ?? 0.0,
                'interest':
                    double.tryParse('${sm['interestExpense'] ?? 0}') ?? 0.0,
                'principalReduction':
                    double.tryParse('${sm['principalReduction'] ?? 0}') ?? 0.0,
                'closingBalance':
                    double.tryParse('${sm['closingLiability'] ?? 0}') ?? 0.0,
                'openingRou':
                    double.tryParse('${sm['openingRou'] ?? 0}') ?? 0.0,
                'depreciation':
                    double.tryParse('${sm['depreciationExpense'] ?? 0}') ?? 0.0,
                'closingRou':
                    double.tryParse('${sm['closingRou'] ?? 0}') ?? 0.0,
              };
            }).toList();

            return LeaseContractModel(
              id: map['id']?.toString(),
              title: (map['title'] ?? 'Untitled Lease').toString(),
              contractReference: (map['contractReference'] ?? '').toString(),
              vendor: map['vendor']?.toString(),
              currency: (map['currency'] ?? 'INR').toString(),
              status: (map['status'] ?? 'ACTIVE').toString(),
              approvalStatus: (map['approvalStatus'] ?? 'PENDING_REVIEW')
                  .toString(),
              termMonths: (map['termMonths'] as num?)?.toInt() ?? 36,
              monthlyPayment:
                  double.tryParse('${map['basePeriodicPayment'] ?? 0}') ?? 0.0,
              discountRate:
                  double.tryParse('${map['initialDiscountRate'] ?? 0}') ?? 0.0,
              initialLiability:
                  double.tryParse('${map['initialLiability'] ?? 0}') ?? 0.0,
              initialROU: double.tryParse('${map['initialRou'] ?? 0}') ?? 0.0,
              commencementDate: DateTime.tryParse(
                map['commencementDate']?.toString() ?? '',
              ),
              endDate: DateTime.tryParse(map['endDate']?.toString() ?? ''),
              scope: (map['scope'] ?? 'PROPERTY').toString(),
              paymentFrequency: (map['paymentFrequency'] ?? 'MONTHLY')
                  .toString(),
              paymentTiming: (map['paymentTiming'] ?? 'END').toString(),
              ibrType: (map['ibrType'] ?? 'ANNUALISED').toString(),
              securityDeposit:
                  double.tryParse('${map['securityDeposit'] ?? 0}') ?? 0.0,
              prepaidLeasePayments:
                  double.tryParse('${map['prepaidLeasePayments'] ?? 0}') ?? 0.0,
              initialDirectCosts:
                  double.tryParse('${map['initialDirectCosts'] ?? 0}') ?? 0.0,
              leaseIncentives:
                  double.tryParse('${map['leaseIncentives'] ?? 0}') ?? 0.0,
              restorationCosts:
                  double.tryParse('${map['restorationCosts'] ?? 0}') ?? 0.0,
              isExempt: (map['isExempt'] as bool?) ?? false,
              exemptionType: (map['exemptionType'] ?? 'NONE').toString(),
              schedule: schedule,
            );
          }).toList();

          // Keep local-only drafts (never persisted server-side) alongside DB leases.
          final localDrafts = state.where((c) => c.status == 'DRAFT').toList();
          state = [...remoteContracts, ...localDrafts];
          _persistToStorage();
        }
      }
    } catch (_) {
      // Backend DB not configured yet — localStorage cache remains active.
    }
  }

  void _persistToStorage() {
    try {
      writeLocalStorage(
        _kStorageKey,
        jsonEncode(state.map((c) => c.toJson()).toList()),
      );
    } catch (_) {
      // Ignore storage quota issues
    }
  }

  Future<void> _syncCreateToBackend(LeaseContractModel contract) async {
    try {
      final res = await http
          .post(
            Uri.parse('$_kApiBase/api/leases'),
            headers: await _authHeaders(),
            body: jsonEncode({
              'title': contract.title,
              'contractReference': contract.contractReference,
              'vendor': contract.vendor,
              'scope': contract.scope,
              'currency': contract.currency,
              'leaseTermMonths': contract.termMonths,
              'monthlyPayment': contract.monthlyPayment,
              'initialDiscountRate': contract.discountRate,
              if (contract.commencementDate != null)
                'commencementDate':
                    contract.commencementDate!.toIso8601String().split('T')[0],
              'paymentFrequency': contract.paymentFrequency,
              'paymentTiming': contract.paymentTiming,
              if (contract.paymentDayOfMonth != null)
                'paymentDayOfMonth': contract.paymentDayOfMonth,
              'ibrType': contract.ibrType,
              'securityDeposit': contract.securityDeposit,
              if (contract.securityDepositRate != null)
                'securityDepositRate': contract.securityDepositRate,
              'prepaidLeasePayments': contract.prepaidLeasePayments,
              'initialDirectCosts': contract.initialDirectCosts,
              'leaseIncentives': contract.leaseIncentives,
              'restorationCosts': contract.restorationCosts,
              if (contract.restorationDiscountRate != null)
                'restorationDiscountRate': contract.restorationDiscountRate,
              'rentFreePeriods': contract.rentFreePeriods,
              'escalationRate': contract.escalationRate,
              'escalationFrequencyMonths': contract.escalationFrequencyMonths,
              'nonLeaseComponent': contract.nonLeaseComponent,
              'combineNonLeaseComponents': contract.combineNonLeaseComponents,
              'nonRecoverableGstRate': contract.nonRecoverableGstRate,
              'extensionMonths': contract.extensionMonths,
              'extensionReasonablyCertain': contract.extensionReasonablyCertain,
              'purchaseOptionPrice': contract.purchaseOptionPrice,
              'purchaseOptionReasonablyCertain':
                  contract.purchaseOptionReasonablyCertain,
              'ownershipTransfers': contract.ownershipTransfers,
              if (contract.usefulLifeMonths != null)
                'underlyingAssetUsefulLifeMonths': contract.usefulLifeMonths,
              'residualValueGuarantee': contract.residualValueGuarantee,
              'applyShortTermExemption': contract.applyShortTermExemption,
              'applyLowValueExemption': contract.applyLowValueExemption,
            }),
          )
          .timeout(const Duration(seconds: 6));

      // Adopt the server-generated ID so later approve/delete calls hit the same DB row.
      if (res.statusCode == 201 || res.statusCode == 200) {
        final body = jsonDecode(res.body) as Map<String, dynamic>;
        final serverId = (body['data'] as Map?)?['id']?.toString();
        if (serverId != null && serverId.isNotEmpty && serverId != contract.id) {
          state = state
              .map((c) => c.id == contract.id ? c.copyWith(id: serverId) : c)
              .toList();
          _persistToStorage();
        }
      }
    } catch (_) {
      // Silent fallback if PostgreSQL DB is offline in local sandbox
    }
  }

  Future<void> _syncDeleteToBackend(String id) async {
    try {
      await http
          .delete(
            Uri.parse('$_kApiBase/api/leases/$id'),
            headers: await _authHeaders(),
          )
          .timeout(const Duration(seconds: 5));
    } catch (_) {}
  }

  Future<void> _syncApproveToBackend(String id) async {
    try {
      await http
          .post(
            Uri.parse('$_kApiBase/api/leases/$id/approve'),
            headers: await _authHeaders(),
          )
          .timeout(const Duration(seconds: 5));
    } catch (_) {}
  }

  void setContracts(List<LeaseContractModel> contracts) {
    state = contracts;
    _persistToStorage();
  }

  void addContract(LeaseContractModel contract, {bool syncToBackend = true}) {
    state = [...state, contract];
    _persistToStorage();
    // Drafts stay local until computed; they are never written to the ledger DB.
    if (syncToBackend && contract.status != 'DRAFT') {
      _syncCreateToBackend(contract);
    }
    if (contract.status == 'DRAFT') {
      _emitNotif(
        title: 'Draft Lease Saved',
        message:
            '"${contract.title}" saved as draft. Resume anytime to compute Ind AS 116 schedules.',
        severity: NotificationSeverity.info,
        actionRoute: '/contracts',
        actionLabel: 'Open contracts',
      );
      _emitAudit(
        action: 'Draft Saved',
        details:
            'Saved draft lease "${contract.title}" (${contract.termMonths} mos, IBR ${contract.discountRate.toStringAsFixed(2)}%).',
      );
    } else {
      _emitNotif(
        title: 'New Lease Contract Added',
        message:
            '"${contract.title}" added (${contract.termMonths} months, IBR ${contract.discountRate.toStringAsFixed(2)}%).',
        severity: NotificationSeverity.success,
        actionRoute: '/amortisation',
        actionLabel: 'View schedule',
      );
      _emitAudit(
        action: 'Lease Created',
        details:
            'Added "${contract.title}" (ID: ${contract.id}, ${contract.termMonths} mos, Liab ${contract.initialLiability.toStringAsFixed(2)}, ROU ${contract.initialROU.toStringAsFixed(2)}).',
      );
    }
  }

  void addContracts(List<LeaseContractModel> contracts) {
    if (contracts.isEmpty) return;
    state = [...state, ...contracts];
    _persistToStorage();
    for (final c in contracts) {
      if (c.status != 'DRAFT') _syncCreateToBackend(c);
    }
    _emitNotif(
      title: '${contracts.length} Lease Contracts Imported',
      message:
          'Added ${contracts.take(2).map((c) => c.title).join(', ')}${contracts.length > 2 ? ' +${contracts.length - 2} more' : ''} to your portfolio.',
      severity: NotificationSeverity.success,
      actionRoute: '/contracts',
      actionLabel: 'View portfolio',
    );
    final totalLiab = contracts.fold<double>(0, (s, c) => s + c.initialLiability);
    final totalRou = contracts.fold<double>(0, (s, c) => s + c.initialROU);
    _emitAudit(
      action: 'Bulk Import',
      details:
          'Imported ${contracts.length} lease(s): ${contracts.take(3).map((c) => c.title).join(', ')}${contracts.length > 3 ? ' +${contracts.length - 3} more' : ''} (Total Liab ${totalLiab.toStringAsFixed(2)}, Total ROU ${totalRou.toStringAsFixed(2)}).',
    );
  }

  void updateContract(String id, LeaseContractModel updated) {
    state = state.map((c) => c.id == id ? updated : c).toList();
    _persistToStorage();
    _emitNotif(
      title: 'Lease Contract Updated',
      message: '"${updated.title}" terms and schedule were updated.',
      severity: NotificationSeverity.info,
      actionRoute: '/contracts',
      actionLabel: 'View contract',
    );
    _emitAudit(
      action: 'Lease Updated',
      details:
          'Updated "${updated.title}" (ID: $id, ${updated.termMonths} mos, IBR ${updated.discountRate.toStringAsFixed(2)}%).',
    );
  }

  void removeContract(String id) {
    final target = state.where((c) => c.id == id).firstOrNull;
    state = state.where((c) => c.id != id).toList();
    _persistToStorage();
    _syncDeleteToBackend(id);
    if (target != null) {
      _emitNotif(
        title: 'Lease Contract Deleted',
        message: '"${target.title}" was removed from your lease portfolio.',
        severity: NotificationSeverity.warning,
        actionRoute: '/contracts',
        actionLabel: 'Open contracts',
      );
      _emitAudit(
        action: 'Lease Deleted',
        details:
            'Deleted "${target.title}" (ID: $id, Status: ${target.status}).',
      );
    }
  }

  /// ICFR Maker-Checker approval transition
  void approveContract(String id) {
    final target = state.where((c) => c.id == id).firstOrNull;
    state = state.map((c) {
      if (c.id == id) {
        return c.copyWith(approvalStatus: 'APPROVED');
      }
      return c;
    }).toList();
    _persistToStorage();
    _syncApproveToBackend(id);
    if (target != null) {
      _emitNotif(
        title: 'Lease Approved (ICFR)',
        message:
            '"${target.title}" passed Maker-Checker review and is approved for reporting.',
        severity: NotificationSeverity.success,
        actionRoute: '/reporting',
        actionLabel: 'Open disclosures',
      );
      _emitAudit(
        action: 'ICFR Approved',
        details:
            'Approved "${target.title}" (ID: $id) under Maker-Checker control.',
      );
    }
  }

  /// Terminates a lease contract and appends a terminal derecognition row
  /// (closingBalance = 0, closingRou = 0) so Reporting & Lead Sheets properly
  /// show zero carrying amounts after the termination date.
  void terminateContract(
    String id, {
    DateTime? terminationDate,
    String? terminationReason,
    double? terminationGainLoss,
    List<Map<String, dynamic>>? terminationJournalEntries,
  }) {
    state = state.map((c) {
      if (c.id == id) {
        List<Map<String, dynamic>> updatedSchedule = c.schedule;
        if (terminationDate != null &&
            c.commencementDate != null &&
            updatedSchedule.isNotEmpty) {
          final monthsElapsed =
              (terminationDate.year - c.commencementDate!.year) * 12 +
              terminationDate.month -
              c.commencementDate!.month;

          int divisor = 1;
          switch (c.paymentFrequency) {
            case 'ANNUAL':
              divisor = 12;
              break;
            case 'SEMI_ANNUAL':
              divisor = 6;
              break;
            case 'QUARTERLY':
              divisor = 3;
              break;
            case 'MONTHLY':
            default:
              divisor = 1;
          }
          final periodsElapsed = (monthsElapsed / divisor).floor();
          final keepCount = periodsElapsed.clamp(0, updatedSchedule.length);
          final keptRows = updatedSchedule.sublist(0, keepCount);
          final lastClosingLiab = keptRows.isNotEmpty
              ? ((keptRows.last['closingBalance'] as num?)?.toDouble() ?? 0.0)
              : c.initialLiability;
          final lastClosingRou = keptRows.isNotEmpty
              ? ((keptRows.last['closingRou'] as num?)?.toDouble() ?? 0.0)
              : c.initialROU;

          final derecognitionRow = <String, dynamic>{
            'period': keptRows.length + 1,
            'date': terminationDate.toIso8601String().split('T')[0],
            'openingBalance': lastClosingLiab,
            'payment': 0.0,
            'interest': 0.0,
            'principalReduction': lastClosingLiab,
            'closingBalance': 0.0,
            'openingRou': lastClosingRou,
            'depreciation': 0.0,
            'closingRou': 0.0,
            'isTerminationRow': true,
          };

          updatedSchedule = [...keptRows, derecognitionRow];
        }

        return c.copyWith(
          status: 'TERMINATED',
          terminationDate: terminationDate,
          terminationReason: terminationReason,
          terminationGainLoss: terminationGainLoss,
          terminationJournalEntries: terminationJournalEntries,
          schedule: updatedSchedule,
        );
      }
      return c;
    }).toList();
    _persistToStorage();
    final target = state.where((c) => c.id == id).firstOrNull;
    if (target != null) {
      final dateStr = terminationDate != null
          ? terminationDate.toIso8601String().split('T').first
          : 'effective date';
      _emitNotif(
        title: 'Lease Terminated Early',
        message:
            '"${target.title}" derecognised on $dateStr${terminationReason != null && terminationReason.isNotEmpty ? ' ($terminationReason)' : ''}. Closing balances zeroed.',
        severity: NotificationSeverity.warning,
        actionRoute: '/amortisation',
        actionLabel: 'View schedule',
      );
      _emitAudit(
        action: 'Lease Terminated',
        module: 'Amendments',
        details:
            'Terminated "${target.title}" on $dateStr (${terminationReason ?? 'Early Exit'}). Gain/Loss: ${(terminationGainLoss ?? 0).toStringAsFixed(2)}.',
      );
    }
  }

  /// Records a Day-2 modification while strictly PRESERVING historical
  /// `initialLiability` and `initialROU` for audit trail & Ind AS 116.53 roll-forwards.
  void addModification(
    String id,
    LeaseModificationRecord mod, {
    List<Map<String, dynamic>>? newSchedule,
    double? newLiability,
    double? newROU,
    int? newTermMonths,
    double? newRent,
    double? newIBR,
  }) {
    state = state.map((c) {
      if (c.id == id) {
        return c.copyWith(
          status: 'MODIFIED',
          modificationHistory: [...c.modificationHistory, mod],
          schedule: newSchedule ?? c.schedule,
          termMonths: newTermMonths ?? c.termMonths,
          monthlyPayment: newRent ?? c.monthlyPayment,
          discountRate: newIBR ?? c.discountRate,
        );
      }
      return c;
    }).toList();
    _persistToStorage();
    final target = state.where((c) => c.id == id).firstOrNull;
    if (target != null) {
      final effDate = mod.effectiveDate.toIso8601String().split('T').first;
      _emitNotif(
        title: 'Lease Modified & Remeasured',
        message:
            '"${target.title}" amended effective $effDate (${mod.reason}). Schedule & remeasurement columns updated.',
        severity: NotificationSeverity.info,
        actionRoute: '/amortisation',
        actionLabel: 'Inspect amendment',
      );
      _emitAudit(
        action: 'Lease Modified',
        module: 'Amendments',
        details:
            'Amended "${target.title}" effective $effDate (${mod.reason}): Liab ${mod.previousLiability.toStringAsFixed(2)} -> ${mod.newLiability.toStringAsFixed(2)}, ROU adj ${mod.rouAdjustment.toStringAsFixed(2)}.',
      );
    }
  }
}
