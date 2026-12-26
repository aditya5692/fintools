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
        // Self-heal legacy duplicate IDs + legacy END-of-month (+1 day) dates & negative principal
        final seen = <String>{};
        bool repaired = false;
        final unique = <LeaseContractModel>[];
        for (var i = 0; i < loaded.length; i++) {
          var c = loaded[i];
          if (!seen.add(c.id)) {
            repaired = true;
            final freshId = '${c.id}-${i + 1}';
            seen.add(freshId);
            c = c.copyWith(id: freshId);
          }

          // Idempotent migration: older END/MID/CUSTOM schedules dated Period 1 on
          // (commencement + monthsPerPeriod) instead of inclusive period end (-1 day),
          // causing the commencement month (e.g. Apr 2025) to be skipped.
          if (c.paymentTiming != 'BEGINNING' &&
              c.commencementDate != null &&
              c.schedule.isNotEmpty) {
            final monthsPerPeriod = c.paymentFrequency == 'ANNUAL'
                ? 12
                : c.paymentFrequency == 'SEMI_ANNUAL'
                ? 6
                : c.paymentFrequency == 'QUARTERLY'
                ? 3
                : 1;
            final cd = c.commencementDate!;
            final targetMonthTotal = (cd.month - 1) + monthsPerPeriod;
            final targetYear = cd.year + (targetMonthTotal ~/ 12);
            final targetMonth = (targetMonthTotal % 12) + 1;
            final lastDay = DateTime.utc(targetYear, targetMonth + 1, 0).day;
            final legacyFirstDate = DateTime.utc(
              targetYear,
              targetMonth,
              cd.day > lastDay ? lastDay : cd.day,
            );
            final legacyFirstIso =
                '${legacyFirstDate.year.toString().padLeft(4, '0')}-${legacyFirstDate.month.toString().padLeft(2, '0')}-${legacyFirstDate.day.toString().padLeft(2, '0')}';
            final firstRowDate =
                (c.schedule.first['date']?.toString() ?? '').split('T').first;

            if (firstRowDate == legacyFirstIso) {
              repaired = true;
              final fixedSched = c.schedule.map((r) {
                final copy = Map<String, dynamic>.from(r);
                if (copy['isTerminationRow'] != true && copy['date'] != null) {
                  final parsed = DateTime.tryParse(
                    copy['date'].toString().split('T').first,
                  );
                  if (parsed != null) {
                    final shifted = DateTime.utc(
                      parsed.year,
                      parsed.month,
                      parsed.day - 1,
                    );
                    copy['date'] =
                        '${shifted.year.toString().padLeft(4, '0')}-${shifted.month.toString().padLeft(2, '0')}-${shifted.day.toString().padLeft(2, '0')}';
                  }
                }
                if (copy['isTerminationRow'] != true) {
                  final pr = (copy['principalReduction'] as num?)?.toDouble();
                  if (pr != null && pr < 0) {
                    copy['principalReduction'] = 0.0;
                  }
                }
                return copy;
              }).toList();
              c = c.copyWith(schedule: fixedSched);
            }
          }

          // Clamp any legacy negative principalReduction on non-termination rows
          if (c.schedule.any(
            (r) =>
                r['isTerminationRow'] != true &&
                (((r['principalReduction'] as num?)?.toDouble() ?? 0) < 0),
          )) {
            repaired = true;
            final fixedSched = c.schedule.map((r) {
              final copy = Map<String, dynamic>.from(r);
              if (copy['isTerminationRow'] != true) {
                final pr = (copy['principalReduction'] as num?)?.toDouble();
                if (pr != null && pr < 0) {
                  copy['principalReduction'] = 0.0;
                }
              }
              return copy;
            }).toList();
            c = c.copyWith(schedule: fixedSched);
          }

          unique.add(c);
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
                if (sm['exchangeDifference'] != null)
                  'exchangeDifference':
                      double.tryParse('${sm['exchangeDifference']}') ?? 0.0,
                if (sm['isTerminationRow'] == true) 'isTerminationRow': true,
                if (sm['isExemptExpense'] == true) 'isExemptExpense': true,
                if (sm['straightLineExpense'] != null)
                  'straightLineExpense':
                      double.tryParse('${sm['straightLineExpense']}') ?? 0.0,
              };
            }).toList();

            List<RentSlabModel> parsedSlabs = const [];
            if (map['rentSlabsJson'] != null &&
                map['rentSlabsJson'].toString().isNotEmpty) {
              try {
                final slabList = jsonDecode(map['rentSlabsJson'].toString()) as List;
                parsedSlabs = slabList
                    .map(
                      (s) => RentSlabModel.fromJson(
                        Map<String, dynamic>.from(s as Map),
                      ),
                    )
                    .toList();
              } catch (_) {}
            }
            List<LeaseModificationRecord> parsedMods = const [];
            if (map['modificationHistoryJson'] != null &&
                map['modificationHistoryJson'].toString().isNotEmpty) {
              try {
                final modList =
                    jsonDecode(map['modificationHistoryJson'].toString()) as List;
                parsedMods = modList
                    .map(
                      (m) => LeaseModificationRecord.fromJson(
                        Map<String, dynamic>.from(m as Map),
                      ),
                    )
                    .toList();
              } catch (_) {}
            }

            return LeaseContractModel(
              id: map['id']?.toString(),
              title: (map['title'] ?? 'Untitled Lease').toString(),
              contractReference: (map['contractReference'] ?? '').toString(),
              vendor: (map['vendor'] ?? map['lessor'])?.toString(),
              lessee: map['lessee']?.toString(),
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
              possessionDate: map['possessionDate'] != null
                  ? DateTime.tryParse(map['possessionDate'].toString())
                  : null,
              rentScheduleMode: parsedSlabs.isNotEmpty ? 'CUSTOM_SLABS' : 'FIXED',
              rentSlabs: parsedSlabs,
              advanceAdjustedPeriods:
                  (map['advanceAdjustedPeriods'] as num?)?.toInt() ?? 0,
              scope: (map['scope'] ?? 'PROPERTY').toString(),
              paymentFrequency: (map['paymentFrequency'] ?? 'MONTHLY')
                  .toString(),
              paymentTiming: (map['paymentTiming'] ?? 'END').toString(),
              paymentDayOfMonth: (map['paymentDayOfMonth'] as num?)?.toInt(),
              ibrType: (map['ibrType'] ?? 'ANNUALISED').toString(),
              securityDeposit:
                  double.tryParse('${map['securityDeposit'] ?? 0}') ?? 0.0,
              securityDepositRate: map['securityDepositRate'] != null
                  ? double.tryParse('${map['securityDepositRate']}')
                  : null,
              prepaidLeasePayments:
                  double.tryParse('${map['prepaidLeasePayments'] ?? 0}') ?? 0.0,
              initialDirectCosts:
                  double.tryParse('${map['initialDirectCosts'] ?? 0}') ?? 0.0,
              leaseIncentives:
                  double.tryParse('${map['leaseIncentives'] ?? 0}') ?? 0.0,
              restorationCosts:
                  double.tryParse('${map['restorationCosts'] ?? 0}') ?? 0.0,
              restorationDiscountRate: map['restorationDiscountRate'] != null
                  ? double.tryParse('${map['restorationDiscountRate']}')
                  : null,
              rentFreePeriods: (map['rentFreePeriods'] as num?)?.toInt() ?? 0,
              escalationRate:
                  double.tryParse('${map['escalationRate'] ?? 0}') ?? 0.0,
              escalationFrequencyMonths:
                  (map['escalationFrequencyMonths'] as num?)?.toInt() ?? 12,
              nonLeaseComponent:
                  double.tryParse('${map['nonLeaseComponent'] ?? 0}') ?? 0.0,
              combineNonLeaseComponents:
                  (map['combineNonLeaseComponents'] as bool?) ?? false,
              nonRecoverableGstRate:
                  double.tryParse('${map['nonRecoverableGstRate'] ?? 0}') ?? 0.0,
              recoverableGstRate:
                  double.tryParse('${map['gstRate'] ?? 0}') ?? 0.0,
              tdsRate194I: double.tryParse('${map['tdsRate'] ?? 0}') ?? 0.0,
              extensionMonths: (map['extensionMonths'] as num?)?.toInt() ?? 0,
              extensionReasonablyCertain:
                  (map['extensionReasonablyCertain'] as bool?) ?? false,
              purchaseOptionPrice:
                  double.tryParse('${map['purchaseOptionPrice'] ?? 0}') ?? 0.0,
              purchaseOptionReasonablyCertain:
                  (map['purchaseOptionReasonablyCertain'] as bool?) ?? false,
              ownershipTransfers: (map['ownershipTransfers'] as bool?) ?? false,
              usefulLifeMonths: (map['usefulLifeMonths'] as num?)?.toInt(),
              residualValueGuarantee:
                  double.tryParse('${map['residualValueGuarantee'] ?? 0}') ?? 0.0,
              isExempt: (map['isExempt'] as bool?) ?? false,
              exemptionType: (map['exemptionType'] ?? 'NONE').toString(),
              terminationDate: map['terminationDate'] != null
                  ? DateTime.tryParse(map['terminationDate'].toString())
                  : null,
              terminationReason: map['terminationReason']?.toString(),
              terminationGainLoss: map['terminationGainLoss'] != null
                  ? double.tryParse('${map['terminationGainLoss']}')
                  : null,
              terminationPenalty: map['terminationPenalty'] != null
                  ? double.tryParse('${map['terminationPenalty']}')
                  : null,
              assetDetails: map['assetDetailsJson'] != null &&
                      map['assetDetailsJson'].toString().isNotEmpty
                  ? (() {
                      try {
                        return Map<String, dynamic>.from(
                          jsonDecode(map['assetDetailsJson'].toString()) as Map,
                        );
                      } catch (_) {
                        return const <String, dynamic>{};
                      }
                    })()
                  : const {},
              modificationHistory: parsedMods,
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
      // Protect against 5 MB browser localStorage quota on large portfolios:
      // strip verbose GL journals when > 40 leases, and gracefully skip schedules if > 3.8 MB
      final compact = state.length > 40;
      final serialized = jsonEncode(
        state.map((c) {
          final m = c.toJson();
          if (compact) {
            m.remove('journals');
          }
          return m;
        }).toList(),
      );
      if (serialized.length <= 3800000) {
        writeLocalStorage(_kStorageKey, serialized);
      } else {
        // Fallback: store lean contract headers (PostgreSQL remains source of truth for full schedules)
        final lean = jsonEncode(
          state.map((c) {
            final m = c.toJson();
            m.remove('journals');
            m['schedule'] = const [];
            m['securityDepositSchedule'] = const [];
            m['restorationSchedule'] = const [];
            return m;
          }).toList(),
        );
        writeLocalStorage(_kStorageKey, lean);
      }
    } catch (_) {
      // Ignore storage quota issues
    }
  }

  Map<String, dynamic> _buildBackendPayload(
    LeaseContractModel contract, {
    bool includeSchedule = false,
    String? effectiveDateIso,
  }) {
    return {
      'title': contract.title,
      'contractReference': contract.contractReference,
      'vendor': contract.vendor,
      if (contract.lessee != null) 'lessee': contract.lessee,
      if (contract.vendor != null) 'lessor': contract.vendor,
      'scope': contract.scope,
      'status': contract.status,
      'approvalStatus': contract.approvalStatus,
      'currency': contract.currency,
      'leaseTermMonths': contract.termMonths,
      'monthlyPayment': contract.monthlyPayment,
      'initialDiscountRate': contract.discountRate,
      if (contract.commencementDate != null)
        'commencementDate':
            contract.commencementDate!.toIso8601String().split('T')[0],
      if (contract.endDate != null)
        'endDate': contract.endDate!.toIso8601String().split('T')[0],
      if (contract.possessionDate != null)
        'possessionDate':
            contract.possessionDate!.toIso8601String().split('T')[0],
      if (contract.rentSlabs.isNotEmpty)
        'rentSlabs': contract.rentSlabs.map((s) => s.toJson()).toList(),
      'advanceAdjustedPeriods': contract.advanceAdjustedPeriods,
      'proRataBrokenPeriods': true,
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
      'recoverableGstRate': contract.recoverableGstRate,
      'tdsRate194I': contract.tdsRate194I,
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
      'isExempt': contract.isExempt,
      'exemptionType': contract.exemptionType,
      'initialLiability': contract.initialLiability,
      'initialROU': contract.initialROU,
      if (contract.terminationDate != null)
        'terminationDate':
            contract.terminationDate!.toIso8601String().split('T')[0],
      if (contract.terminationReason != null)
        'terminationReason': contract.terminationReason,
      if (contract.terminationGainLoss != null)
        'terminationGainLoss': contract.terminationGainLoss,
      if (contract.terminationPenalty != null)
        'terminationPenalty': contract.terminationPenalty,
      if (contract.assetDetails.isNotEmpty) 'assetDetails': contract.assetDetails,
      if (contract.modificationHistory.isNotEmpty)
        'modificationHistory':
            contract.modificationHistory.map((m) => m.toJson()).toList(),
      if (includeSchedule) 'schedule': contract.schedule,
      if (includeSchedule) 'preserveProvidedSchedule': true,
      if (effectiveDateIso != null) 'effectiveDate': effectiveDateIso,
    };
  }

  Future<void> _syncCreateToBackend(LeaseContractModel contract) async {
    try {
      final res = await http
          .post(
            Uri.parse('$_kApiBase/api/leases'),
            headers: await _authHeaders(),
            body: jsonEncode(
              _buildBackendPayload(contract, includeSchedule: contract.schedule.isNotEmpty),
            ),
          )
          .timeout(const Duration(seconds: 6));

      // Adopt the server-generated ID so later approve/delete/update calls hit the same DB row.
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

  Future<void> _syncBulkCreateToBackend(List<LeaseContractModel> contracts) async {
    final persistable = contracts.where((c) => c.status != 'DRAFT').toList();
    if (persistable.isEmpty) return;

    const chunkSize = 100;
    for (var start = 0; start < persistable.length; start += chunkSize) {
      final chunk = persistable.sublist(
        start,
        start + chunkSize > persistable.length ? persistable.length : start + chunkSize,
      );
      try {
        final res = await http
            .post(
              Uri.parse('$_kApiBase/api/leases/bulk-create'),
              headers: await _authHeaders(),
              body: jsonEncode({
                'leases': chunk
                    .map((c) => _buildBackendPayload(c, includeSchedule: c.schedule.isNotEmpty))
                    .toList(),
              }),
            )
            .timeout(const Duration(seconds: 30));
        if (res.statusCode == 201 || res.statusCode == 200) {
          final body = jsonDecode(res.body) as Map<String, dynamic>;
          final created = (body['created'] as List?) ?? const [];
          if (created.isNotEmpty) {
            final idMap = <String, String>{};
            for (final item in created) {
              final m = Map<String, dynamic>.from(item as Map);
              final idx = (m['clientIndex'] as num?)?.toInt();
              final serverId = m['id']?.toString();
              if (idx != null && idx >= 0 && idx < chunk.length && serverId != null && serverId.isNotEmpty) {
                idMap[chunk[idx].id] = serverId;
              }
            }
            if (idMap.isNotEmpty) {
              state = state
                  .map((c) => idMap.containsKey(c.id) ? c.copyWith(id: idMap[c.id]) : c)
                  .toList();
              _persistToStorage();
            }
          }
        }
      } catch (_) {
        // Offline fallback: localStorage retains imported contracts
      }
    }
  }

  Future<void> _syncUpdateToBackend(
    LeaseContractModel contract, {
    String? effectiveDateIso,
  }) async {
    if (contract.status == 'DRAFT') return;
    try {
      await http
          .put(
            Uri.parse('$_kApiBase/api/leases/${contract.id}'),
            headers: await _authHeaders(),
            body: jsonEncode(
              _buildBackendPayload(
                contract,
                includeSchedule: true,
                effectiveDateIso: effectiveDateIso,
              ),
            ),
          )
          .timeout(const Duration(seconds: 6));
    } catch (_) {
      // Silent fallback if PostgreSQL DB is offline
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
    _syncBulkCreateToBackend(contracts);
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
    final prev = state.where((c) => c.id == id).firstOrNull;
    state = state.map((c) => c.id == id ? updated : c).toList();
    _persistToStorage();
    if (updated.status != 'DRAFT') {
      if (prev?.status == 'DRAFT') {
        _syncCreateToBackend(updated);
      } else {
        _syncUpdateToBackend(updated);
      }
    }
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
    double terminationPenalty = 0.0,
    List<Map<String, dynamic>>? terminationJournalEntries,
  }) {
    state = state.map((c) {
      if (c.id == id) {
        List<Map<String, dynamic>> updatedSchedule = c.schedule;
        if (terminationDate != null && updatedSchedule.isNotEmpty) {
          final termIso =
              '${terminationDate.year.toString().padLeft(4, '0')}-${terminationDate.month.toString().padLeft(2, '0')}-${terminationDate.day.toString().padLeft(2, '0')}';

          // Match exact schedule rows whose period date is on or before termination date
          final hasDates = updatedSchedule.every(
            (r) => r['date'] != null && r['date'].toString().length >= 10,
          );
          int keepCount = 0;
          if (hasDates) {
            for (var i = 0; i < updatedSchedule.length; i++) {
              final rDate = updatedSchedule[i]['date'].toString().substring(0, 10);
              if (rDate.compareTo(termIso) <= 0) {
                keepCount = i + 1;
              } else {
                break;
              }
            }
          } else if (c.commencementDate != null) {
            final monthsElapsed =
                (terminationDate.year - c.commencementDate!.year) * 12 +
                terminationDate.month -
                c.commencementDate!.month;
            final divisor = c.paymentFrequency == 'ANNUAL'
                ? 12
                : c.paymentFrequency == 'SEMI_ANNUAL'
                ? 6
                : c.paymentFrequency == 'QUARTERLY'
                ? 3
                : 1;
            keepCount = (monthsElapsed / divisor).floor().clamp(
              0,
              updatedSchedule.length,
            );
          }

          final isPreCommencement =
              c.commencementDate != null &&
              terminationDate.isBefore(
                DateTime(
                  c.commencementDate!.year,
                  c.commencementDate!.month,
                  c.commencementDate!.day,
                ),
              );

          final keptRows = isPreCommencement
              ? <Map<String, dynamic>>[]
              : updatedSchedule.sublist(0, keepCount);
          final lastClosingLiab = isPreCommencement
              ? 0.0
              : (keptRows.isNotEmpty
                    ? ((keptRows.last['closingBalance'] as num?)?.toDouble() ??
                          0.0)
                    : c.initialLiability);
          final lastClosingRou = isPreCommencement
              ? 0.0
              : (keptRows.isNotEmpty
                    ? ((keptRows.last['closingRou'] as num?)?.toDouble() ?? 0.0)
                    : c.initialROU);

          final derecognitionRow = <String, dynamic>{
            'period': keptRows.length + 1,
            'date': termIso,
            'openingBalance': lastClosingLiab,
            'payment': terminationPenalty,
            'interest': 0.0,
            'principalReduction': lastClosingLiab,
            'closingBalance': 0.0,
            'openingRou': lastClosingRou,
            'depreciation': 0.0,
            'closingRou': 0.0,
            'gainLossOnTermination':
                terminationGainLoss ??
                (lastClosingLiab - lastClosingRou - terminationPenalty),
            'isTerminationRow': true,
          };

          updatedSchedule = [...keptRows, derecognitionRow];
        }

        return c.copyWith(
          status: 'TERMINATED',
          terminationDate: terminationDate,
          terminationReason: terminationReason,
          terminationGainLoss: terminationGainLoss,
          terminationPenalty: terminationPenalty,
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
      _syncUpdateToBackend(
        target,
        effectiveDateIso: terminationDate?.toIso8601String().split('T').first,
      );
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
      _syncUpdateToBackend(target, effectiveDateIso: effDate);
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
