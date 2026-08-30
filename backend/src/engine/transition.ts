import Decimal from 'decimal.js';
import { calculatePresentValue, calculateInitialROU } from './leaseMath';
import { generateAmortizationSchedule, AmortizationRow } from './amortization';

// ─── Types ───────────────────────────────────────────────────────────────────

export interface ModifiedRetrospectiveInput {
    transitionDate: string;          // ISO date
    remainingPayments: number[];     // future cash flows from transition date onwards
    ibr: number;                     // IBR at transition date (%)
    remainingTerm: number;           // months
    prepaidAccrued?: number;         // prepaid (+) or accrued (-) lease payment adjustment
    initialDirectCosts?: number;
    leaseIncentives?: number;
    restorationCosts?: number;
}

export interface FullRetrospectiveInput {
    originalStartDate: string;       // ISO date
    transitionDate: string;          // ISO date
    fullCashFlows: number[];         // ALL cash flows from original start to end
    originalIBR: number;             // IBR at inception (%)
    periodsPerYear?: number;
}

export interface TransitionResult {
    approach: 'MODIFIED_RETROSPECTIVE' | 'FULL_RETROSPECTIVE';
    transitionDate: string;
    leaseLiability: Decimal;
    rouAsset: Decimal;
    retainedEarningsAdjustment: Decimal;
    journalEntries: JournalEntry[];
    openingScheduleRow: AmortizationRow | null;
    prospectiveSchedule: AmortizationRow[];
}

export interface JournalEntry {
    account: string;
    debit: number;
    credit: number;
}

// ─── Modified Retrospective Approach ─────────────────────────────────────────
// Ind AS 116.C8: Measure lease liability at PV of remaining payments discounted
// at lessee's IBR at transition date. ROU = Liability (adjusted for prepayments).

export function computeModifiedRetrospective(input: ModifiedRetrospectiveInput): TransitionResult {
    const {
        transitionDate,
        remainingPayments,
        ibr,
        remainingTerm,
        prepaidAccrued = 0,
        initialDirectCosts = 0,
        leaseIncentives = 0,
        restorationCosts = 0,
    } = input;

    const periodsPerYear = 12;

    // Step 1: Lease Liability = PV of remaining payments at IBR on transition date
    const cashFlows = remainingPayments.length > 0
        ? remainingPayments
        : Array(remainingTerm).fill(remainingPayments[0] || 0);

    const leaseLiability = calculatePresentValue(cashFlows, ibr, periodsPerYear);

    // Step 2: ROU Asset = Liability ± prepaid/accrued adjustments
    // Under modified retrospective (practical expedient C8(b)(i)):
    // ROU = Lease Liability + prepaid − accrued (at transition date)
    const rouAsset = leaseLiability
        .plus(prepaidAccrued)
        .plus(initialDirectCosts)
        .minus(leaseIncentives)
        .plus(restorationCosts)
        .toDecimalPlaces(4);

    // Step 3: Retained Earnings adjustment = ROU − Liability
    // (Under the practical expedient where ROU = Liability, this is zero.
    //  When prepaid/accrued adjustments exist, the difference flows to retained earnings.)
    const retainedEarningsAdjustment = rouAsset.minus(leaseLiability).toDecimalPlaces(4);

    // Step 4: Journal Entries
    const journalEntries: JournalEntry[] = [];

    journalEntries.push({
        account: 'Right-of-Use Asset',
        debit: rouAsset.toNumber(),
        credit: 0,
    });

    journalEntries.push({
        account: 'Lease Liability',
        debit: 0,
        credit: leaseLiability.toNumber(),
    });

    if (!retainedEarningsAdjustment.isZero()) {
        if (retainedEarningsAdjustment.isPositive()) {
            // Debit was higher, so credit retained earnings
            journalEntries.push({
                account: 'Retained Earnings',
                debit: 0,
                credit: retainedEarningsAdjustment.toNumber(),
            });
        } else {
            journalEntries.push({
                account: 'Retained Earnings',
                debit: retainedEarningsAdjustment.abs().toNumber(),
                credit: 0,
            });
        }
    }

    // Step 5: Generate prospective schedule from transition date
    const initialRou = rouAsset;
    const prospectiveSchedule = generateAmortizationSchedule(
        leaseLiability,
        initialRou,
        cashFlows,
        ibr,
        periodsPerYear
    );

    const openingScheduleRow = prospectiveSchedule.length > 0 ? prospectiveSchedule[0] : null;

    return {
        approach: 'MODIFIED_RETROSPECTIVE',
        transitionDate,
        leaseLiability: leaseLiability.toDecimalPlaces(4),
        rouAsset: rouAsset.toDecimalPlaces(4),
        retainedEarningsAdjustment,
        journalEntries,
        openingScheduleRow,
        prospectiveSchedule,
    };
}

// ─── Full Retrospective Approach ─────────────────────────────────────────────
// Ind AS 116.C3: Recompute as if the standard always applied from lease inception.

export function computeFullRetrospective(input: FullRetrospectiveInput): TransitionResult {
    const {
        originalStartDate,
        transitionDate,
        fullCashFlows,
        originalIBR,
        periodsPerYear = 12,
    } = input;

    // Step 1: Compute the full schedule from inception using original IBR
    const totalLiability = calculatePresentValue(fullCashFlows, originalIBR, periodsPerYear);
    const totalRou = calculateInitialROU(totalLiability);
    const fullSchedule = generateAmortizationSchedule(
        totalLiability, totalRou, fullCashFlows, originalIBR, periodsPerYear
    );

    // Step 2: Determine number of elapsed periods from original start to transition
    const startDate = new Date(originalStartDate);
    const transDate = new Date(transitionDate);
    const elapsedMonths = (transDate.getFullYear() - startDate.getFullYear()) * 12
        + (transDate.getMonth() - startDate.getMonth());

    const clampedElapsed = Math.max(0, Math.min(elapsedMonths, fullSchedule.length));

    // Step 3: Carrying amounts at transition date
    let transitionLiability: Decimal;
    let transitionRou: Decimal;

    if (clampedElapsed === 0) {
        transitionLiability = totalLiability;
        transitionRou = totalRou;
    } else if (clampedElapsed >= fullSchedule.length) {
        transitionLiability = new Decimal(0);
        transitionRou = new Decimal(0);
    } else {
        const row = fullSchedule[clampedElapsed - 1];
        transitionLiability = new Decimal(row.closingLiability);
        transitionRou = new Decimal(row.closingRou);
    }

    // Step 4: Retained Earnings = difference between ROU and Liability at transition
    // This represents the cumulative P&L impact (interest + depreciation) that would
    // have been recognized had the standard applied from inception.
    const retainedEarningsAdjustment = transitionRou.minus(transitionLiability).toDecimalPlaces(4);

    // Step 5: Journal Entries
    const journalEntries: JournalEntry[] = [
        { account: 'Right-of-Use Asset', debit: transitionRou.toNumber(), credit: 0 },
        { account: 'Lease Liability', debit: 0, credit: transitionLiability.toNumber() },
    ];

    if (!retainedEarningsAdjustment.isZero()) {
        if (retainedEarningsAdjustment.isPositive()) {
            journalEntries.push({ account: 'Retained Earnings', debit: 0, credit: retainedEarningsAdjustment.toNumber() });
        } else {
            journalEntries.push({ account: 'Retained Earnings', debit: retainedEarningsAdjustment.abs().toNumber(), credit: 0 });
        }
    }

    // Step 6: Prospective schedule from transition date onwards
    const remainingCashFlows = fullCashFlows.slice(clampedElapsed);
    const prospectiveSchedule = remainingCashFlows.length > 0
        ? generateAmortizationSchedule(transitionLiability, transitionRou, remainingCashFlows, originalIBR, periodsPerYear)
            .map((row, i) => ({ ...row, period: clampedElapsed + i + 1 }))
        : [];

    const openingScheduleRow = prospectiveSchedule.length > 0 ? prospectiveSchedule[0] : null;

    return {
        approach: 'FULL_RETROSPECTIVE',
        transitionDate,
        leaseLiability: transitionLiability.toDecimalPlaces(4),
        rouAsset: transitionRou.toDecimalPlaces(4),
        retainedEarningsAdjustment,
        journalEntries,
        openingScheduleRow,
        prospectiveSchedule,
    };
}
