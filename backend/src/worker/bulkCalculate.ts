import { parentPort, workerData } from 'worker_threads';
import { calculateInitialMeasurement } from '../engine/leaseMath';
import { generateAmortizationSchedule } from '../engine/amortization';
import { processLeaseModification } from '../engine/modification';
import {
    parseLeaseInput,
    buildLeaseCashFlows,
    computeTotalPeriods,
    serializeScheduleRow,
    deserializeScheduleRow,
} from '../helpers';

async function run() {
    if (!parentPort) return;

    const leases = workerData.leases;
    const results = [];

    for (let index = 0; index < leases.length; index++) {
        const lease = leases[index];

        try {
            const parsed = parseLeaseInput(lease, index);
            const {
                title, termMonths, monthlyPayment, discountRate, commencementDate,
                initialDirectCosts, prepaidLeasePayments, leaseIncentives,
                restorationCosts, restorationDiscountRate,
                securityDeposit, securityDepositRate,
                periodsPerYear, paymentTiming, paymentDayOfMonth, ibrType,
                extensionMonths, extensionReasonablyCertain,
                purchaseOptionPrice, purchaseOptionReasonablyCertain,
                ownershipTransfers, underlyingAssetUsefulLifeMonths,
                residualValueGuarantee, terminationPenalty, terminationOptionReasonablyCertain,
                applyShortTermExemption, applyLowValueExemption, underlyingAssetNewValue,
            } = parsed;

            const cashFlows = buildLeaseCashFlows({
                termMonths,
                basePayment: monthlyPayment,
                periodsPerYear,
                explicitCashFlows: parsed.cashFlows,
                rentFreePeriods: parsed.rentFreePeriods,
                escalationRate: parsed.escalationRate,
                escalationFrequencyMonths: parsed.escalationFrequencyMonths,
                escalationFixedAmount: parsed.escalationFixedAmount,
                nonLeaseComponent: parsed.nonLeaseComponent,
                combineNonLeaseComponents: parsed.combineNonLeaseComponents,
                nonRecoverableGstRate: parsed.nonRecoverableGstRate,
                purchaseOptionPrice,
                purchaseOptionReasonablyCertain,
                residualValueGuarantee,
                terminationPenalty,
                terminationOptionReasonablyCertain,
                extensionMonths,
                extensionReasonablyCertain,
            });

            const effectiveTermMonths = termMonths + (extensionReasonablyCertain ? extensionMonths : 0);

            const initial = calculateInitialMeasurement({
                cashFlows,
                effectiveTermMonths,
                annualDiscountRate: discountRate,
                periodsPerYear,
                commencementDate,
                paymentTiming,
                paymentDayOfMonth,
                ibrType,
                initialDirectCosts,
                prepaidLeasePayments,
                leaseIncentives,
                restorationFutureCost: restorationCosts,
                restorationDiscountRate,
                securityDepositNominal: securityDeposit,
                securityDepositMarketRate: securityDepositRate,
                applyShortTermExemption,
                applyLowValueExemption,
                hasPurchaseOption: purchaseOptionPrice > 0 || purchaseOptionReasonablyCertain,
                underlyingAssetNewValueUsd: underlyingAssetNewValue,
            });

            const usefulLifePeriods =
                (ownershipTransfers || purchaseOptionReasonablyCertain) && underlyingAssetUsefulLifeMonths
                    ? computeTotalPeriods(underlyingAssetUsefulLifeMonths, periodsPerYear)
                    : undefined;

            const rawSchedule = generateAmortizationSchedule(
                initial.initialLiability,
                initial.initialRou,
                cashFlows,
                discountRate,
                periodsPerYear,
                commencementDate,
                paymentTiming,
                ibrType,
                {
                    paymentDayOfMonth,
                    usefulLifePeriods,
                    commencementPaymentExcludedFromLiability: paymentTiming === 'BEGINNING',
                    isExempt: initial.isExempt,
                }
            );

            let schedule = rawSchedule.map(serializeScheduleRow);
            let modificationHistory: any = null;

            const modificationEffectivePeriod = Number(lease.modificationEffectivePeriod);
            if (!initial.isExempt && !isNaN(modificationEffectivePeriod) && modificationEffectivePeriod > 1) {
                const revisedMonthlyPayment = Number(lease.revisedMonthlyPayment) || monthlyPayment;
                const revisedDiscountRate = Number(lease.revisedDiscountRate) || discountRate;
                const scopeDecreasePercentage = Number(lease.scopeDecreasePercentage ?? lease.decreaseInScopePercentage) || 0;
                const impairmentAmount = Number(lease.impairmentAmount) || 0;

                const remainingTerm = Math.max(0, cashFlows.length - modificationEffectivePeriod + 1);
                const newRemainingCashFlows = Array(remainingTerm).fill(revisedMonthlyPayment);
                const typedCurrentSchedule = schedule.map(deserializeScheduleRow);

                const modResult = processLeaseModification(
                    modificationEffectivePeriod,
                    typedCurrentSchedule,
                    newRemainingCashFlows,
                    revisedDiscountRate,
                    periodsPerYear,
                    scopeDecreasePercentage,
                    impairmentAmount,
                    paymentTiming,
                    ibrType,
                    { originalDiscountRate: discountRate, paymentDayOfMonth }
                );

                schedule = [
                    ...modResult.frozenHistoricalSchedule,
                    ...modResult.newProspectiveSchedule,
                ].map(serializeScheduleRow);

                modificationHistory = [{
                    effectivePeriod: modificationEffectivePeriod,
                    previousLiability: modResult.preModificationLiability.toNumber(),
                    newLiability: modResult.newLiability.toNumber(),
                    rouAdjustment: modResult.rouAdjustment.toNumber(),
                    gainLossOnTermination: modResult.gainLossOnTermination.toNumber(),
                    gainLossOnRouFloor: modResult.gainLossOnRouFloor.toNumber(),
                    totalGainLossPnl: modResult.totalGainLossPnl.toNumber(),
                    previousIBR: discountRate,
                    newIBR: modResult.discountRateApplied,
                    reason: 'Bulk CSV Import Modification',
                }];
            }

            results.push({
                status: 'success',
                title,
                termMonths: effectiveTermMonths,
                monthlyPayment,
                discountRate,
                isExempt: initial.isExempt,
                exemptionType: initial.exemptionType,
                initialLiability: initial.initialLiability.toNumber(),
                initialROU: initial.initialRou.toNumber(),
                securityDepositPV: initial.securityDepositPV.toNumber(),
                securityDepositPrepaid: initial.securityDepositPrepaid.toNumber(),
                restorationProvisionPV: initial.restorationProvisionPV.toNumber(),
                schedule,
                ...(modificationHistory ? { modificationHistory } : {}),
            });

            if (index % 50 === 0) {
                await new Promise(resolve => setImmediate(resolve));
            }
        } catch (e: any) {
            results.push({ status: 'error', title: lease?.title || `Lease ${index + 1}`, error: e.message });
        }
    }

    parentPort.postMessage(results);
}

run();
