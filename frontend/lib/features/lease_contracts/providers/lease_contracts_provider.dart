import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../data/lease_contract_model.dart';

/// Global lease portfolio provider — shared across all 4 modules.
/// This replaces the old `leasePortfolioProvider` from lease_wizard_page.dart.
final leaseContractsProvider =
    StateNotifierProvider<LeaseContractsNotifier, List<LeaseContractModel>>(
      (ref) => LeaseContractsNotifier(),
    );

class LeaseContractsNotifier extends StateNotifier<List<LeaseContractModel>> {
  LeaseContractsNotifier() : super([]);

  void addContract(LeaseContractModel contract) {
    state = [...state, contract];
  }

  void addContracts(List<LeaseContractModel> contracts) {
    state = [...state, ...contracts];
  }

  void updateContract(String id, LeaseContractModel updated) {
    state = state.map((c) => c.id == id ? updated : c).toList();
  }

  void removeContract(String id) {
    state = state.where((c) => c.id != id).toList();
  }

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

          // Convert months to periods based on payment frequency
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
          final clampedPeriods = periodsElapsed.clamp(
            0,
            updatedSchedule.length - 1,
          );
          updatedSchedule = updatedSchedule.sublist(0, clampedPeriods + 1);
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
  }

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
          initialLiability: newLiability ?? c.initialLiability,
          initialROU: newROU ?? c.initialROU,
          termMonths: newTermMonths ?? c.termMonths,
          monthlyPayment: newRent ?? c.monthlyPayment,
          discountRate: newIBR ?? c.discountRate,
        );
      }
      return c;
    }).toList();
  }
}
