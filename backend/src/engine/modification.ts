import Decimal from 'decimal.js';
import { calculatePresentValue } from './leaseMath';
import { AmortizationRow, generateAmortizationSchedule } from './amortization';

export interface ModificationResult {
    preModificationLiability: Decimal;
    preModificationRou: Decimal;
    newLiability: Decimal;
    newRou: Decimal;
    rouAdjustment: Decimal;
    liabilityDerecognized: Decimal;
    rouDerecognized: Decimal;
    gainLossOnTermination: Decimal;
    impairmentLoss: Decimal;
    frozenHistoricalSchedule: AmortizationRow[];
    newProspectiveSchedule: AmortizationRow[];
}

/**
 * Processes a lease modification that is NOT accounted for as a separate lease.
 * This function remeasures the lease liability based on new cash flows and a revised
 * discount rate, and makes the corresponding adjustment to the Right-of-Use (ROU) asset.
 * 
 * @param effectivePeriod The 1-indexed period at which the modification takes effect
 * @param currentSchedule The active amortization schedule before the modification
 * @param newRemainingCashFlows Array of all future cash flows from the effective date outwards
 * @param revisedDiscountRate The new Incremental Borrowing Rate (IBR)
 * @param periodsPerYear Normal frequency (e.g., 12 for monthly)
 */
export function processLeaseModification(
    effectivePeriod: number,
    currentSchedule: AmortizationRow[],
    newRemainingCashFlows: number[],
    revisedDiscountRate: number,
    periodsPerYear: number = 12,
    scopeDecreasePercentage: number = 0, // 0.0 to 1.0
    impairmentAmount: number = 0
): ModificationResult {

    if (effectivePeriod <= 1) {
        throw new Error("Modification must occur after the initial recognition date (period > 1).");
    }

    if (currentSchedule.length < effectivePeriod - 1) {
        throw new Error("Invalid effective period. Period exceeds the current schedule bounds.");
    }

    // 1. Freeze historical periods (strictly BEFORE the modification effective period)
    const frozenHistoricalSchedule = currentSchedule.filter(row => row.period < effectivePeriod);

    // 2. Fetch carrying amounts matching the exact end of the prior period
    const lastPeriodBeforeModification = frozenHistoricalSchedule[frozenHistoricalSchedule.length - 1];
    let preModificationLiability = new Decimal(lastPeriodBeforeModification.closingLiability);
    let preModificationRou = new Decimal(lastPeriodBeforeModification.closingRou);

    let liabilityDerecognized = new Decimal(0);
    let rouDerecognized = new Decimal(0);
    let gainLossOnTermination = new Decimal(0);
    let impairmentLoss = new Decimal(0);

    // 2.A Impairment (Ind AS 36)
    if (impairmentAmount > 0) {
        const impairment = new Decimal(impairmentAmount);
        if (impairment.greaterThan(preModificationRou)) {
            impairmentLoss = preModificationRou;
            preModificationRou = new Decimal(0);
        } else {
            impairmentLoss = impairment;
            preModificationRou = preModificationRou.minus(impairment);
        }
    }

    // 2.B Decrease in Scope / Partial Termination
    if (scopeDecreasePercentage > 0 && scopeDecreasePercentage <= 1) {
        const pct = new Decimal(scopeDecreasePercentage);
        liabilityDerecognized = preModificationLiability.times(pct);
        rouDerecognized = preModificationRou.times(pct);
        // Gain/Loss on termination is difference between liability & ROU derecognized
        gainLossOnTermination = liabilityDerecognized.minus(rouDerecognized);

        preModificationLiability = preModificationLiability.minus(liabilityDerecognized);
        preModificationRou = preModificationRou.minus(rouDerecognized);
    }

    // 3. Remeasure the Lease Liability (PV of NEW cash flows at REVISED discount rate)
    const newLiability = calculatePresentValue(newRemainingCashFlows, revisedDiscountRate, periodsPerYear);

    // 4. Calculate the Liability Adjustment
    const liabilityAdjustment = newLiability.minus(preModificationLiability);

    // 5. Adjust the ROU Asset
    // Standard Ind AS 116 rule: adjust the ROU by the exact liability variance.
    let newRou = preModificationRou.plus(liabilityAdjustment);
    let rouAdjustment = liabilityAdjustment;

    // IFRS Edge Case: ROU cannot be reduced below zero.
    // If the adjustment decreases ROU below 0, it caps at 0 and the rest goes to P&L.
    if (newRou.isNegative()) {
        // Here in a full audit system, the variance vs 'liabilityAdjustment' would be routed to 
        // a 'Gain/Loss on Lease Modification' account. For the math engine, we floor ROU to 0.
        rouAdjustment = preModificationRou.negated();
        newRou = new Decimal(0);
    }

    // 6. Generate New Prospective Schedule (the future)
    // Derive the effective date from the last frozen period's date, or fall back
    const lastFrozenDate = frozenHistoricalSchedule.length > 0
        ? frozenHistoricalSchedule[frozenHistoricalSchedule.length - 1].date
        : undefined;
    const prospectiveScheduleRaw = generateAmortizationSchedule(
        newLiability,
        newRou,
        newRemainingCashFlows,
        revisedDiscountRate,
        periodsPerYear,
        lastFrozenDate || new Date().toISOString().split('T')[0]
    );

    // 7. Re-index periods to map continuously from the historical timeline
    const newProspectiveSchedule = prospectiveScheduleRaw.map((row, index) => ({
        ...row,
        period: effectivePeriod + index
    }));

    return {
        preModificationLiability: preModificationLiability.toDecimalPlaces(4),
        preModificationRou: preModificationRou.toDecimalPlaces(4),
        newLiability: newLiability.toDecimalPlaces(4),
        newRou: newRou.toDecimalPlaces(4),
        rouAdjustment: rouAdjustment.toDecimalPlaces(4),
        liabilityDerecognized: liabilityDerecognized.toDecimalPlaces(4),
        rouDerecognized: rouDerecognized.toDecimalPlaces(4),
        gainLossOnTermination: gainLossOnTermination.toDecimalPlaces(4),
        impairmentLoss: impairmentLoss.toDecimalPlaces(4),
        frozenHistoricalSchedule,
        newProspectiveSchedule
    };
}
