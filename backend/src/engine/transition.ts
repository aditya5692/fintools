import Decimal from 'decimal.js';
import { calculatePresentValue, calculateInitialROU, generateRestorationProvisionSchedule } from './leaseMath';
import { generateAmortizationSchedule, AmortizationRow } from './amortization';
import {
    computeElapsedPeriods,
    FREQ_MAP,
    computeTotalPeriods,
} from '../helpers';

// â”€â”€â”€ Types â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€

export type TransitionApproach =
    | 'MODIFIED_RETROSPECTIVE'      // Alias for C8(b)(ii) â€” ROU = Liability Â± prepaid/accrued
    | 'MODIFIED_RETROSPECTIVE_C8B2' // Ind AS 116.C8(b)(ii) â€” ROU = Liability Â± prepaid/accrued
    | 'MODIFIED_RETROSPECTIVE_C8B1' // Ind AS 116.C8(b)(i) â€” ROU retrospective at transition IBR
    | 'FULL_RETROSPECTIVE'          // Ind AS 116.C3 â€” Full retrospective at original IBR
    | 'IND_AS_101_IPO'              // Ind AS 101.D9B â€” First-time Ind AS adoption (IPO / IGAAP->Ind AS)
    | 'MID_STREAM_CUTOVER';         // Migration of active Ind AS 116 portfolio from Excel/legacy ERP

export interface JournalEntry {
    account: string;
    debit: number;
    credit: number;
    narration?: string;
}

export interface ModifiedRetrospectiveInput {
    transitionDate: string;
    remainingPayments: number[];
    ibr: number;                        // IBR at transition date (%)
    remainingTerm: number;              // remaining periods
    prepaidAccrued?: number;            // + prepaid rent (reclass from Prepaid Asset), - accrued rent (reclass from Accrued Liab)
    onerousLeaseProvision?: number;     // Ind AS 116.C10(b) existing Ind AS 37 onerous lease provision offset against ROU
    initialDirectCosts?: number;        // Excluded under C10(d) practical expedient by default
    leaseIncentives?: number;           // Existing deferred lease incentive balance reclassified to ROU
    restorationCosts?: number;          // Future restoration cost -> discounted to Ind AS 37 Provision
    restorationDiscountRate?: number;
    taxRate?: number;                   // For Ind AS 12 transition DTA/DTL impact
    periodsPerYear?: number;
    paymentTiming?: string;
    ibrType?: string;
    // Required when using C8(b)(i) retrospective ROU at transition IBR:
    originalStartDate?: string;
    fullCashFlows?: number[];
}

export interface FullRetrospectiveInput {
    originalStartDate: string;
    transitionDate: string;
    fullCashFlows: number[];            // ALL cash flows from original start to end
    originalIBR: number;                // IBR at inception (%)
    taxRate?: number;
    periodsPerYear?: number;
    paymentTiming?: string;
    ibrType?: string;
}

export interface MidStreamCutoverInput {
    cutoverDate: string;
    carryingLiability: number;
    carryingRou: number;
    remainingPayments: number[];
    historicalIBR: number;
    periodsPerYear?: number;
    paymentTiming?: string;
    ibrType?: string;
}

export interface TransitionReconciliation {
    undiscountedOperatingLeaseCommitments: number;
    weightedAverageTransitionIBR: number;
    discountedCommitments: number;
    lessShortTermExemption: number;
    lessLowValueExemption: number;
    plusExtensionOptionsReasonablyCertain: number;
    openingIndAs116LeaseLiability: number;
}

export interface TransitionResult {
    approach: TransitionApproach;
    transitionDate: string;
    leaseLiability: Decimal;
    rouAsset: Decimal;
    retainedEarningsAdjustment: Decimal;
    deferredTaxOnRetainedEarnings: Decimal;
    netRetainedEarningsImpact: Decimal;
    journalEntries: JournalEntry[];
    openingScheduleRow: AmortizationRow | null;
    prospectiveSchedule: AmortizationRow[];
    c12Reconciliation?: TransitionReconciliation;
}

// â”€â”€â”€ Modified Retrospective C8(b)(ii) & Ind AS 101.D9B â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€
// Ind AS 116.C8(b)(ii): ROU = Lease Liability adjusted ONLY for previously recognized
// prepaid/accrued lease payments, deferred incentives, onerous provisions (C10(b)),
// and PV of restoration provisions. These reclassify EXISTING Balance Sheet accounts
// (NOT Retained Earnings!).

export function computeModifiedRetrospective(
    input: ModifiedRetrospectiveInput,
    approach: TransitionApproach = 'MODIFIED_RETROSPECTIVE_C8B2'
): TransitionResult {
    const {
        transitionDate,
        remainingPayments,
        ibr,
        remainingTerm,
        prepaidAccrued = 0,
        onerousLeaseProvision = 0,
        leaseIncentives = 0,
        restorationCosts = 0,
        restorationDiscountRate = ibr,
        periodsPerYear = 12,
        paymentTiming = 'END',
        ibrType = 'ANNUALISED',
    } = input;

    const cashFlows = remainingPayments.length > 0
        ? remainingPayments
        : Array(remainingTerm).fill(0);

    const leaseLiability = calculatePresentValue(cashFlows, ibr, periodsPerYear, paymentTiming, ibrType);
    const aro = generateRestorationProvisionSchedule(
        restorationCosts,
        restorationDiscountRate,
        cashFlows.length,
        periodsPerYear,
        transitionDate
    );

    const rouAsset = Decimal.max(
        0,
        leaseLiability
            .plus(prepaidAccrued)
            .minus(onerousLeaseProvision)
            .minus(leaseIncentives)
            .plus(aro.pv)
    ).toDecimalPlaces(4);

    // Under C8(b)(ii) / Ind AS 101.D9B(b), BS reclassifications have ZERO Retained Earnings impact!
    const retainedEarningsAdjustment = new Decimal(0);

    const journalEntries: JournalEntry[] = [
        {
            account: 'Right-of-Use Asset',
            debit: rouAsset.toNumber(),
            credit: 0,
            narration: 'Initial recognition under Ind AS 116.C8(b)(ii)',
        },
        {
            account: 'Lease Liability',
            debit: 0,
            credit: leaseLiability.toNumber(),
            narration: 'PV of remaining lease payments at transition IBR',
        },
    ];

    if (prepaidAccrued > 0) {
        journalEntries.push({
            account: 'Prepaid Lease Rent (BS Reclass)',
            debit: 0,
            credit: new Decimal(prepaidAccrued).toDecimalPlaces(4).toNumber(),
            narration: 'Derecognize pre-transition prepaid rent into ROU',
        });
    } else if (prepaidAccrued < 0) {
        journalEntries.push({
            account: 'Accrued Lease Rent / Equalisation Reserve (BS Reclass)',
            debit: new Decimal(prepaidAccrued).abs().toDecimalPlaces(4).toNumber(),
            credit: 0,
            narration: 'Derecognize pre-transition accrued rent against ROU',
        });
    }

    if (onerousLeaseProvision > 0) {
        journalEntries.push({
            account: 'Provision for Onerous Lease (Ind AS 37 / C10(b))',
            debit: new Decimal(onerousLeaseProvision).toDecimalPlaces(4).toNumber(),
            credit: 0,
            narration: 'Practical expedient C10(b): offset onerous provision against ROU',
        });
    }

    if (leaseIncentives > 0) {
        journalEntries.push({
            account: 'Deferred Lease Incentive Liability (BS Reclass)',
            debit: new Decimal(leaseIncentives).toDecimalPlaces(4).toNumber(),
            credit: 0,
            narration: 'Reclassify unamortized lease incentive against ROU',
        });
    }

    if (aro.pv.greaterThan(0)) {
        journalEntries.push({
            account: 'Provision for Restoration / Dismantling (Ind AS 37)',
            debit: 0,
            credit: aro.pv.toNumber(),
            narration: 'PV of restoration obligation capitalized to ROU',
        });
    }

    const prospectiveSchedule = generateAmortizationSchedule(
        leaseLiability,
        rouAsset,
        cashFlows,
        ibr,
        periodsPerYear,
        transitionDate,
        paymentTiming,
        ibrType
    );

    const undiscountedSum = cashFlows.reduce((s, v) => s.plus(v), new Decimal(0)).toDecimalPlaces(2).toNumber();

    return {
        approach,
        transitionDate,
        leaseLiability: leaseLiability.toDecimalPlaces(4),
        rouAsset,
        retainedEarningsAdjustment,
        deferredTaxOnRetainedEarnings: new Decimal(0),
        netRetainedEarningsImpact: new Decimal(0),
        journalEntries,
        openingScheduleRow: prospectiveSchedule[0] || null,
        prospectiveSchedule,
        c12Reconciliation: {
            undiscountedOperatingLeaseCommitments: undiscountedSum,
            weightedAverageTransitionIBR: ibr,
            discountedCommitments: leaseLiability.toDecimalPlaces(2).toNumber(),
            lessShortTermExemption: 0,
            lessLowValueExemption: 0,
            plusExtensionOptionsReasonablyCertain: 0,
            openingIndAs116LeaseLiability: leaseLiability.toDecimalPlaces(2).toNumber(),
        },
    };
}

// â”€â”€â”€ Modified Retrospective Option C8(b)(i) â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€
// Ind AS 116.C8(b)(i): Measure Lease Liability at transition IBR on remaining payments,
// AND measure ROU retrospectively as if Ind AS 116 always applied from inception,
// but discounted using the TRANSITION DATE IBR! Difference goes to Retained Earnings.

export function computeModifiedRetrospectiveC8b1(input: ModifiedRetrospectiveInput): TransitionResult {
    const {
        originalStartDate,
        transitionDate,
        fullCashFlows = [],
        ibr,
        taxRate = 25.0,
        periodsPerYear = 12,
        paymentTiming = 'END',
        ibrType = 'ANNUALISED',
    } = input;

    if (!originalStartDate || fullCashFlows.length === 0) {
        throw new Error('Modified Retrospective C8(b)(i) requires originalStartDate and fullCashFlows from inception.');
    }

    // Recompute inception ROU using TRANSITION DATE IBR (key distinction from Full Retrospective C3!)
    const inceptionPVAtTransitionIBR = calculatePresentValue(fullCashFlows, ibr, periodsPerYear, paymentTiming, ibrType);
    const inceptionROU = calculateInitialROU(inceptionPVAtTransitionIBR);
    const fullSchedule = generateAmortizationSchedule(
        inceptionPVAtTransitionIBR,
        inceptionROU,
        fullCashFlows,
        ibr,
        periodsPerYear,
        originalStartDate,
        paymentTiming,
        ibrType
    );

    const elapsed = Math.max(0, Math.min(computeElapsedPeriods(originalStartDate, transitionDate, periodsPerYear), fullSchedule.length));
    const remainingCashFlows = fullCashFlows.slice(elapsed);

    const transitionLiability = calculatePresentValue(remainingCashFlows, ibr, periodsPerYear, paymentTiming, ibrType);
    const transitionRou =
        elapsed === 0
            ? inceptionROU
            : elapsed >= fullSchedule.length
                ? new Decimal(0)
                : new Decimal(fullSchedule[elapsed - 1].closingRou);

    const retainedEarningsAdjustment = transitionRou.minus(transitionLiability).toDecimalPlaces(4);
    const deferredTaxOnRetainedEarnings = retainedEarningsAdjustment
        .negated()
        .times(taxRate / 100)
        .toDecimalPlaces(4);
    const netRetainedEarningsImpact = retainedEarningsAdjustment.plus(deferredTaxOnRetainedEarnings).toDecimalPlaces(4);

    const journalEntries: JournalEntry[] = [
        { account: 'Right-of-Use Asset', debit: transitionRou.toNumber(), credit: 0, narration: 'Ind AS 116.C8(b)(i) retrospective ROU at transition IBR' },
        { account: 'Lease Liability', debit: 0, credit: transitionLiability.toNumber(), narration: 'PV of remaining payments at transition IBR' },
    ];

    if (retainedEarningsAdjustment.greaterThan(0)) {
        journalEntries.push({ account: 'Retained Earnings (Opening Equity)', debit: 0, credit: retainedEarningsAdjustment.toNumber() });
    } else if (retainedEarningsAdjustment.lessThan(0)) {
        journalEntries.push({ account: 'Retained Earnings (Opening Equity)', debit: retainedEarningsAdjustment.abs().toNumber(), credit: 0 });
    }

    if (!deferredTaxOnRetainedEarnings.isZero()) {
        if (deferredTaxOnRetainedEarnings.greaterThan(0)) {
            journalEntries.push(
                { account: 'Deferred Tax Asset (Ind AS 12)', debit: deferredTaxOnRetainedEarnings.toNumber(), credit: 0 },
                { account: 'Retained Earnings (Tax on Transition)', debit: 0, credit: deferredTaxOnRetainedEarnings.toNumber() }
            );
        } else {
            journalEntries.push(
                { account: 'Retained Earnings (Tax on Transition)', debit: deferredTaxOnRetainedEarnings.abs().toNumber(), credit: 0 },
                { account: 'Deferred Tax Liability (Ind AS 12)', debit: 0, credit: deferredTaxOnRetainedEarnings.abs().toNumber() }
            );
        }
    }

    const prospectiveSchedule = remainingCashFlows.length > 0
        ? generateAmortizationSchedule(
            transitionLiability, transitionRou, remainingCashFlows, ibr, periodsPerYear,
            transitionDate, paymentTiming, ibrType
        ).map((row, i) => ({ ...row, period: elapsed + i + 1 }))
        : [];

    return {
        approach: 'MODIFIED_RETROSPECTIVE_C8B1',
        transitionDate,
        leaseLiability: transitionLiability.toDecimalPlaces(4),
        rouAsset: transitionRou.toDecimalPlaces(4),
        retainedEarningsAdjustment,
        deferredTaxOnRetainedEarnings,
        netRetainedEarningsImpact,
        journalEntries,
        openingScheduleRow: prospectiveSchedule[0] || null,
        prospectiveSchedule,
    };
}
// â”€â”€â”€ Full Retrospective Approach (Ind AS 116.C3) â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€


export function computeFullRetrospective(input: FullRetrospectiveInput): TransitionResult {
    const {
        originalStartDate,
        transitionDate,
        fullCashFlows,
        originalIBR,
        taxRate = 25.0,
        periodsPerYear = 12,
        paymentTiming = 'END',
        ibrType = 'ANNUALISED',
    } = input;

    const totalLiability = calculatePresentValue(fullCashFlows, originalIBR, periodsPerYear, paymentTiming, ibrType);
    const totalRou = calculateInitialROU(totalLiability);
    const fullSchedule = generateAmortizationSchedule(
        totalLiability, totalRou, fullCashFlows, originalIBR, periodsPerYear,
        originalStartDate, paymentTiming, ibrType
    );

    const clampedElapsed = Math.max(
        0,
        Math.min(computeElapsedPeriods(originalStartDate, transitionDate, periodsPerYear), fullSchedule.length)
    );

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

    const retainedEarningsAdjustment = transitionRou.minus(transitionLiability).toDecimalPlaces(4);
    const deferredTaxOnRetainedEarnings = retainedEarningsAdjustment
        .negated()
        .times(taxRate / 100)
        .toDecimalPlaces(4);
    const netRetainedEarningsImpact = retainedEarningsAdjustment.plus(deferredTaxOnRetainedEarnings).toDecimalPlaces(4);

    const journalEntries: JournalEntry[] = [
        { account: 'Right-of-Use Asset', debit: transitionRou.toNumber(), credit: 0, narration: 'Ind AS 116.C3 retrospective ROU' },
        { account: 'Lease Liability', debit: 0, credit: transitionLiability.toNumber(), narration: 'Ind AS 116.C3 retrospective Liability' },
    ];

    if (retainedEarningsAdjustment.greaterThan(0)) {
        journalEntries.push({ account: 'Retained Earnings (Opening Equity)', debit: 0, credit: retainedEarningsAdjustment.toNumber() });
    } else if (retainedEarningsAdjustment.lessThan(0)) {
        journalEntries.push({ account: 'Retained Earnings (Opening Equity)', debit: retainedEarningsAdjustment.abs().toNumber(), credit: 0 });
    }

    const remainingCashFlows = fullCashFlows.slice(clampedElapsed);
    const prospectiveSchedule = remainingCashFlows.length > 0
        ? generateAmortizationSchedule(
            transitionLiability, transitionRou, remainingCashFlows, originalIBR, periodsPerYear,
            transitionDate, paymentTiming, ibrType
        ).map((row, i) => ({ ...row, period: clampedElapsed + i + 1 }))
        : [];

    return {
        approach: 'FULL_RETROSPECTIVE',
        transitionDate,
        leaseLiability: transitionLiability.toDecimalPlaces(4),
        rouAsset: transitionRou.toDecimalPlaces(4),
        retainedEarningsAdjustment,
        deferredTaxOnRetainedEarnings,
        netRetainedEarningsImpact,
        journalEntries,
        openingScheduleRow: prospectiveSchedule[0] || null,
        prospectiveSchedule,
    };
}
// â”€â”€â”€ Mid-Stream Cutover (Migrating Existing Ind AS 116 Leases from Excel) â”€â”€â”€â”€


export function computeMidStreamCutover(input: MidStreamCutoverInput): TransitionResult {
    const {
        cutoverDate,
        carryingLiability,
        carryingRou,
        remainingPayments,
        historicalIBR,
        periodsPerYear = 12,
        paymentTiming = 'END',
        ibrType = 'ANNUALISED',
    } = input;

    const liab = new Decimal(carryingLiability).toDecimalPlaces(4);
    const rou = new Decimal(carryingRou).toDecimalPlaces(4);

    const prospectiveSchedule = generateAmortizationSchedule(
        liab,
        rou,
        remainingPayments,
        historicalIBR,
        periodsPerYear,
        cutoverDate,
        paymentTiming,
        ibrType
    );

    return {
        approach: 'MID_STREAM_CUTOVER',
        transitionDate: cutoverDate,
        leaseLiability: liab,
        rouAsset: rou,
        retainedEarningsAdjustment: new Decimal(0),
        deferredTaxOnRetainedEarnings: new Decimal(0),
        netRetainedEarningsImpact: new Decimal(0),
        journalEntries: [
            { account: 'Right-of-Use Asset (Cutover Opening Balance)', debit: rou.toNumber(), credit: 0 },
            { account: 'Lease Liability (Cutover Opening Balance)', debit: 0, credit: liab.toNumber() },
            {
                account: 'Migration Clearing Account',
                debit: liab.greaterThan(rou) ? liab.minus(rou).toNumber() : 0,
                credit: rou.greaterThan(liab) ? rou.minus(liab).toNumber() : 0,
            },
        ],
        openingScheduleRow: prospectiveSchedule[0] || null,
        prospectiveSchedule,
    };
}

// ─── Bulk Portfolio Mid-Stream Migration & Balance-Sheet Reconciliation ──────

export interface BulkMigrationLeaseInput {
    id?: string;
    title: string;
    contractReference?: string;
    vendor?: string;
    scope?: string;
    currency?: string;
    originalStartDate?: string;
    originalTermMonths?: number;
    remainingTermMonths: number;
    periodicPayment: number;
    paymentFrequency?: string;
    paymentTiming?: string;
    historicalIBR: number;
    ibrType?: string;
    escalationRate?: number;
    escalationFrequencyMonths?: number;
    rentFreePeriods?: number;
    nonLeaseComponent?: number;
    combineNonLeaseComponents?: boolean;
    nonRecoverableGstRate?: number;
    securityDeposit?: number;
    securityDepositRate?: number;
    restorationCosts?: number;
    restorationDiscountRate?: number;
    purchaseOptionPrice?: number;
    purchaseOptionReasonablyCertain?: boolean;
    residualValueGuarantee?: number;
    carryingLiability?: number | null;
    carryingRou?: number | null;
}

export interface BulkMigrationInput {
    cutoverDate: string;
    targetTotalLiability?: number | null;
    targetTotalRou?: number | null;
    reconciliationMode?: 'PRO_RATA_RECONCILE' | 'COMPUTED_ONLY';
    taxRate?: number;
    leases: BulkMigrationLeaseInput[];
}

export type BalanceSource =
    | 'PROVIDED'
    | 'COMPUTED'
    | 'ESTIMATED_RETRO'
    | 'ESTIMATED_FROM_LIAB'
    | 'RECONCILED';

export interface BulkMigrationLeaseResult {
    title: string;
    contractReference: string;
    vendor: string;
    scope: string;
    currency: string;
    originalStartDate?: string;
    remainingTermMonths: number;
    remainingPeriods: number;
    periodicPayment: number;
    paymentFrequency: string;
    paymentTiming: string;
    historicalIBR: number;
    ibrType: string;
    escalationRate: number;
    escalationFrequencyMonths: number;
    rentFreePeriods: number;
    securityDeposit: number;
    restorationCosts: number;
    computedPV: number;
    baseLiability: number;
    finalLiability: number;
    liabilityAdjustment: number;
    liabilitySource: BalanceSource;
    baseRou: number;
    finalRou: number;
    rouAdjustment: number;
    rouSource: BalanceSource;
    prospectiveSchedule: AmortizationRow[];
}

export interface BulkMigrationResult {
    cutoverDate: string;
    reconciliationMode: 'PRO_RATA_RECONCILE' | 'COMPUTED_ONLY';
    summary: {
        leaseCount: number;
        providedLiabilityCount: number;
        autoComputedLiabilityCount: number;
        providedRouCount: number;
        autoComputedRouCount: number;
        totalComputedPV: number;
        totalBaseLiability: number;
        targetAuditedLiability: number | null;
        liabilityVarianceBefore: number;
        totalAllocatedLiability: number;
        liabilityVarianceAfter: number;
        totalBaseRou: number;
        targetAuditedRou: number | null;
        rouVarianceBefore: number;
        totalAllocatedRou: number;
        rouVarianceAfter: number;
        impliedTemporaryDifference: number;
        impliedNetDeferredTaxAsset: number;
    };
    consolidatedJournalEntries: JournalEntry[];
    leases: BulkMigrationLeaseResult[];
}

function buildRemainingCashFlowsForMigration(lease: BulkMigrationLeaseInput): {
    cashFlows: number[];
    periodsPerYear: number;
    remainingPeriods: number;
} {
    const freq = (lease.paymentFrequency || 'MONTHLY').toUpperCase();
    const periodsPerYear = FREQ_MAP[freq] || 12;
    const monthsPerPeriod = 12 / periodsPerYear;
    const remainingPeriods = computeTotalPeriods(lease.remainingTermMonths, periodsPerYear);

    const combineNonLease = lease.combineNonLeaseComponents ?? true;
    const nonLease = Math.max(0, lease.nonLeaseComponent ?? 0);
    const gstMultiplier = 1 + Math.max(0, lease.nonRecoverableGstRate ?? 0) / 100;
    const baseRent = Math.max(0, lease.periodicPayment) - (combineNonLease ? 0 : nonLease);
    const netBaseRent = Math.max(0, baseRent) * gstMultiplier;

    const escRate = Math.max(0, lease.escalationRate ?? 0) / 100;
    const escFreqMonths = Math.max(1, lease.escalationFrequencyMonths ?? 12);
    const escFreqPeriods = Math.max(1, Math.round(escFreqMonths / monthsPerPeriod));
    const rentFree = Math.max(0, lease.rentFreePeriods ?? 0);

    const cashFlows: number[] = [];
    for (let p = 0; p < remainingPeriods; p++) {
        if (p < rentFree) {
            cashFlows.push(0);
            continue;
        }
        const steps = escRate > 0 ? Math.floor(p / escFreqPeriods) : 0;
        const amt = new Decimal(netBaseRent).times(new Decimal(1 + escRate).pow(steps));
        cashFlows.push(amt.toDecimalPlaces(4).toNumber());
    }

    // Add reasonably certain purchase option or residual value guarantee to terminal period
    if (cashFlows.length > 0) {
        let terminalExtra = 0;
        if (lease.purchaseOptionReasonablyCertain && (lease.purchaseOptionPrice ?? 0) > 0) {
            terminalExtra += lease.purchaseOptionPrice!;
        }
        if ((lease.residualValueGuarantee ?? 0) > 0) {
            terminalExtra += lease.residualValueGuarantee!;
        }
        if (terminalExtra > 0) {
            cashFlows[cashFlows.length - 1] = new Decimal(cashFlows[cashFlows.length - 1])
                .plus(terminalExtra)
                .toDecimalPlaces(4)
                .toNumber();
        }
    }

    return { cashFlows, periodsPerYear, remainingPeriods };
}

function reconcileProRata(
    bases: Decimal[],
    isLocked: boolean[],
    targetTotal: Decimal
): { finals: Decimal[]; adjustedFlags: boolean[] } {
    const n = bases.length;
    const sumAll = bases.reduce((s, v) => s.plus(v), new Decimal(0));
    const variance = targetTotal.minus(sumAll);

    if (variance.abs().lessThan(0.005) || n === 0) {
        return {
            finals: bases.map((v) => v.toDecimalPlaces(2)),
            adjustedFlags: bases.map(() => false),
        };
    }

    // Prefer adjusting only auto-computed leases; if every lease was manually provided,
    // allow pro-rata reconciliation across all leases so target Balance Sheet still ties out.
    let eligibleIndices = bases
        .map((_, idx) => idx)
        .filter((idx) => !isLocked[idx]);
    if (eligibleIndices.length === 0) {
        eligibleIndices = bases.map((_, idx) => idx);
    }

    const eligibleWeightSum = eligibleIndices.reduce(
        (s, idx) => s.plus(bases[idx]),
        new Decimal(0)
    );

    const finals = bases.map((v) => v.toDecimalPlaces(2));
    const adjustedFlags = bases.map(() => false);

    for (const idx of eligibleIndices) {
        const weight = eligibleWeightSum.greaterThan(0)
            ? bases[idx].dividedBy(eligibleWeightSum)
            : new Decimal(1).dividedBy(eligibleIndices.length);
        const alloc = bases[idx].plus(variance.times(weight));
        finals[idx] = Decimal.max(0, alloc).toDecimalPlaces(2);
        adjustedFlags[idx] = true;
    }

    // Absorb any sub-paisa rounding residual into the largest eligible lease so Σ === targetTotal to 0.00
    const sumAfter = finals.reduce((s, v) => s.plus(v), new Decimal(0));
    const residual = targetTotal.toDecimalPlaces(2).minus(sumAfter);
    if (!residual.isZero() && eligibleIndices.length > 0) {
        let largestIdx = eligibleIndices[0];
        for (const idx of eligibleIndices) {
            if (finals[idx].greaterThan(finals[largestIdx])) {
                largestIdx = idx;
            }
        }
        finals[largestIdx] = Decimal.max(0, finals[largestIdx].plus(residual)).toDecimalPlaces(2);
    }

    return { finals, adjustedFlags };
}

/**
 * Bulk Mid-Stream Portfolio Migration & Balance-Sheet Reconciliation Engine.
 *
 * Handles:
 *  - Mixed portfolios where some leases have audited per-lease balances and others do not
 *  - Internal PV & Retrospective Depreciated ROU calculation for missing per-lease balances
 *  - Optional exact pro-rata reconciliation to audited Balance Sheet total Liability & total ROU
 *    with penny-exact residual handling (Variance After Reconciliation = 0.00)
 */
export function computeBulkMidStreamMigration(input: BulkMigrationInput): BulkMigrationResult {
    const {
        cutoverDate,
        targetTotalLiability = null,
        targetTotalRou = null,
        reconciliationMode = 'PRO_RATA_RECONCILE',
        taxRate = 25.0,
        leases,
    } = input;

    if (!leases || leases.length === 0) {
        throw new Error('At least one lease is required for portfolio migration.');
    }

    interface WorkingRow {
        lease: BulkMigrationLeaseInput;
        cashFlows: number[];
        periodsPerYear: number;
        remainingPeriods: number;
        paymentTiming: string;
        ibrType: string;
        computedPV: Decimal;
        baseLiability: Decimal;
        liabilitySource: BalanceSource;
        baseRou: Decimal;
        rouSource: BalanceSource;
    }

    const working: WorkingRow[] = leases.map((lease) => {
        const paymentTiming = (lease.paymentTiming || 'END').toUpperCase();
        const ibrType = (lease.ibrType || 'ANNUALISED').toUpperCase();
        const { cashFlows, periodsPerYear, remainingPeriods } =
            buildRemainingCashFlowsForMigration(lease);

        const computedPV = calculatePresentValue(
            cashFlows,
            lease.historicalIBR,
            periodsPerYear,
            paymentTiming,
            ibrType
        ).toDecimalPlaces(2);

        const hasProvidedLiab =
            lease.carryingLiability != null &&
            Number.isFinite(lease.carryingLiability) &&
            lease.carryingLiability > 0;

        const baseLiability = hasProvidedLiab
            ? new Decimal(lease.carryingLiability!).toDecimalPlaces(2)
            : computedPV;
        const liabilitySource: BalanceSource = hasProvidedLiab ? 'PROVIDED' : 'COMPUTED';

        const hasProvidedRou =
            lease.carryingRou != null &&
            Number.isFinite(lease.carryingRou) &&
            lease.carryingRou > 0;

        let baseRou: Decimal;
        let rouSource: BalanceSource;

        if (hasProvidedRou) {
            baseRou = new Decimal(lease.carryingRou!).toDecimalPlaces(2);
            rouSource = 'PROVIDED';
        } else {
            // Check if we can estimate true Retrospective Depreciated ROU from original start / original term
            let elapsedPeriods = 0;
            if (lease.originalStartDate && lease.originalStartDate < cutoverDate) {
                elapsedPeriods = Math.max(
                    0,
                    computeElapsedPeriods(lease.originalStartDate, cutoverDate, periodsPerYear)
                );
            } else if (
                lease.originalTermMonths != null &&
                lease.originalTermMonths > lease.remainingTermMonths
            ) {
                const origPeriods = computeTotalPeriods(lease.originalTermMonths, periodsPerYear);
                elapsedPeriods = Math.max(0, origPeriods - remainingPeriods);
            }

            if (elapsedPeriods > 0) {
                const totalOriginalPeriods = elapsedPeriods + remainingPeriods;
                const firstRemainingRent = cashFlows.find((v) => v > 0) ?? lease.periodicPayment;
                const escRate = Math.max(0, lease.escalationRate ?? 0) / 100;
                const monthsPerPeriod = 12 / periodsPerYear;
                const escFreqPeriods = Math.max(
                    1,
                    Math.round((lease.escalationFrequencyMonths ?? 12) / monthsPerPeriod)
                );
                // Reconstruct historical pre-cutover cash flows (deflated back if escalated)
                const pastFlows: number[] = [];
                for (let p = elapsedPeriods; p >= 1; p--) {
                    const stepsBack = escRate > 0 ? Math.ceil(p / escFreqPeriods) : 0;
                    const pastAmt = new Decimal(firstRemainingRent).dividedBy(
                        new Decimal(1 + escRate).pow(stepsBack)
                    );
                    pastFlows.push(pastAmt.toDecimalPlaces(4).toNumber());
                }
                const fullFlows = [...pastFlows, ...cashFlows];
                const inceptionPV = calculatePresentValue(
                    fullFlows,
                    lease.historicalIBR,
                    periodsPerYear,
                    paymentTiming,
                    ibrType
                );
                const aro = generateRestorationProvisionSchedule(
                    lease.restorationCosts ?? 0,
                    lease.restorationDiscountRate ?? lease.historicalIBR,
                    remainingPeriods,
                    periodsPerYear,
                    cutoverDate
                );
                baseRou = inceptionPV
                    .times(remainingPeriods)
                    .dividedBy(totalOriginalPeriods)
                    .plus(aro.pv)
                    .toDecimalPlaces(2);
                rouSource = 'ESTIMATED_RETRO';
            } else {
                // Default base weight equal to liability (when no historical start date is available)
                baseRou = baseLiability;
                rouSource = 'ESTIMATED_FROM_LIAB';
            }
        }

        return {
            lease,
            cashFlows,
            periodsPerYear,
            remainingPeriods,
            paymentTiming,
            ibrType,
            computedPV,
            baseLiability,
            liabilitySource,
            baseRou,
            rouSource,
        };
    });

    const totalComputedPV = working.reduce((s, r) => s.plus(r.computedPV), new Decimal(0));
    const totalBaseLiability = working.reduce((s, r) => s.plus(r.baseLiability), new Decimal(0));
    const totalBaseRou = working.reduce((s, r) => s.plus(r.baseRou), new Decimal(0));

    // Reconcile Liability against Audited Total Liability if provided
    let finalLiabilities = working.map((r) => r.baseLiability);
    let liabAdjustedFlags = working.map(() => false);
    const hasTargetLiab = targetTotalLiability != null && targetTotalLiability > 0;
    const targetLiabDec = hasTargetLiab
        ? new Decimal(targetTotalLiability!).toDecimalPlaces(2)
        : null;

    if (hasTargetLiab && reconciliationMode === 'PRO_RATA_RECONCILE') {
        const rec = reconcileProRata(
            working.map((r) => r.baseLiability),
            working.map((r) => r.liabilitySource === 'PROVIDED'),
            targetLiabDec!
        );
        finalLiabilities = rec.finals;
        liabAdjustedFlags = rec.adjustedFlags;
    }

    // Reconcile ROU against Audited Total ROU if provided
    let finalRous = working.map((r) => r.baseRou);
    let rouAdjustedFlags = working.map(() => false);
    const hasTargetRou = targetTotalRou != null && targetTotalRou > 0;
    const targetRouDec = hasTargetRou
        ? new Decimal(targetTotalRou!).toDecimalPlaces(2)
        : null;

    if (hasTargetRou && reconciliationMode === 'PRO_RATA_RECONCILE') {
        const rec = reconcileProRata(
            working.map((r) => r.baseRou),
            working.map((r) => r.rouSource === 'PROVIDED'),
            targetRouDec!
        );
        finalRous = rec.finals;
        rouAdjustedFlags = rec.adjustedFlags;
    }

    // Build prospective schedules and per-lease outputs
    const leaseResults: BulkMigrationLeaseResult[] = working.map((row, idx) => {
        const finalLiab = finalLiabilities[idx];
        const finalRou = finalRous[idx];
        const liabAdj = finalLiab.minus(row.baseLiability).toDecimalPlaces(2);
        const rouAdj = finalRou.minus(row.baseRou).toDecimalPlaces(2);

        const schedule = generateAmortizationSchedule(
            finalLiab,
            finalRou,
            row.cashFlows,
            row.lease.historicalIBR,
            row.periodsPerYear,
            cutoverDate,
            row.paymentTiming,
            row.ibrType
        );

        return {
            title: row.lease.title,
            contractReference: row.lease.contractReference || '',
            vendor: row.lease.vendor || '',
            scope: (row.lease.scope || 'PROPERTY').toUpperCase(),
            currency: (row.lease.currency || 'INR').toUpperCase(),
            originalStartDate: row.lease.originalStartDate,
            remainingTermMonths: row.lease.remainingTermMonths,
            remainingPeriods: row.remainingPeriods,
            periodicPayment: row.lease.periodicPayment,
            paymentFrequency: (row.lease.paymentFrequency || 'MONTHLY').toUpperCase(),
            paymentTiming: row.paymentTiming,
            historicalIBR: row.lease.historicalIBR,
            ibrType: row.ibrType,
            escalationRate: row.lease.escalationRate ?? 0,
            escalationFrequencyMonths: row.lease.escalationFrequencyMonths ?? 12,
            rentFreePeriods: row.lease.rentFreePeriods ?? 0,
            securityDeposit: row.lease.securityDeposit ?? 0,
            restorationCosts: row.lease.restorationCosts ?? 0,
            computedPV: row.computedPV.toNumber(),
            baseLiability: row.baseLiability.toNumber(),
            finalLiability: finalLiab.toNumber(),
            liabilityAdjustment: liabAdj.toNumber(),
            liabilitySource:
                liabAdjustedFlags[idx] && !liabAdj.isZero()
                    ? 'RECONCILED'
                    : row.liabilitySource,
            baseRou: row.baseRou.toNumber(),
            finalRou: finalRou.toNumber(),
            rouAdjustment: rouAdj.toNumber(),
            rouSource:
                rouAdjustedFlags[idx] && !rouAdj.isZero()
                    ? 'RECONCILED'
                    : row.rouSource,
            prospectiveSchedule: schedule,
        };
    });

    const totalAllocatedLiability = finalLiabilities
        .reduce((s, v) => s.plus(v), new Decimal(0))
        .toDecimalPlaces(2);
    const totalAllocatedRou = finalRous
        .reduce((s, v) => s.plus(v), new Decimal(0))
        .toDecimalPlaces(2);

    const liabilityVarianceBefore = targetLiabDec
        ? targetLiabDec.minus(totalBaseLiability).toDecimalPlaces(2)
        : new Decimal(0);
    const liabilityVarianceAfter = targetLiabDec
        ? targetLiabDec.minus(totalAllocatedLiability).toDecimalPlaces(2)
        : new Decimal(0);

    const rouVarianceBefore = targetRouDec
        ? targetRouDec.minus(totalBaseRou).toDecimalPlaces(2)
        : new Decimal(0);
    const rouVarianceAfter = targetRouDec
        ? targetRouDec.minus(totalAllocatedRou).toDecimalPlaces(2)
        : new Decimal(0);

    // Ind AS 12 net temporary difference = Liability - ROU => Net DTA when Liability > ROU
    const impliedTempDiff = totalAllocatedLiability
        .minus(totalAllocatedRou)
        .toDecimalPlaces(2);
    const impliedNetDta = impliedTempDiff
        .times(taxRate / 100)
        .toDecimalPlaces(2);

    const consolidatedJournalEntries: JournalEntry[] = [
        {
            account: 'Right-of-Use Asset (Migrated Opening Portfolio)',
            debit: totalAllocatedRou.toNumber(),
            credit: 0,
            narration: `Cutover carry-forward for ${leases.length} lease(s) as of ${cutoverDate}`,
        },
        {
            account: 'Lease Liability (Migrated Opening Portfolio)',
            debit: 0,
            credit: totalAllocatedLiability.toNumber(),
            narration: `Audited / reconciled opening liability as of ${cutoverDate}`,
        },
    ];

    const diff = totalAllocatedLiability.minus(totalAllocatedRou);
    if (diff.greaterThan(0)) {
        consolidatedJournalEntries.push({
            account: 'Migration Clearing / Historical Retained Earnings Bridge',
            debit: diff.toDecimalPlaces(2).toNumber(),
            credit: 0,
            narration: 'Cumulative historical depreciation > principal reduction carried from prior system',
        });
    } else if (diff.lessThan(0)) {
        consolidatedJournalEntries.push({
            account: 'Migration Clearing / Historical Retained Earnings Bridge',
            debit: 0,
            credit: diff.abs().toDecimalPlaces(2).toNumber(),
            narration: 'Cumulative historical ROU > Liability carried from prior system',
        });
    }

    return {
        cutoverDate,
        reconciliationMode,
        summary: {
            leaseCount: leases.length,
            providedLiabilityCount: working.filter((r) => r.liabilitySource === 'PROVIDED').length,
            autoComputedLiabilityCount: working.filter((r) => r.liabilitySource !== 'PROVIDED').length,
            providedRouCount: working.filter((r) => r.rouSource === 'PROVIDED').length,
            autoComputedRouCount: working.filter((r) => r.rouSource !== 'PROVIDED').length,
            totalComputedPV: totalComputedPV.toDecimalPlaces(2).toNumber(),
            totalBaseLiability: totalBaseLiability.toDecimalPlaces(2).toNumber(),
            targetAuditedLiability: targetLiabDec ? targetLiabDec.toNumber() : null,
            liabilityVarianceBefore: liabilityVarianceBefore.toNumber(),
            totalAllocatedLiability: totalAllocatedLiability.toNumber(),
            liabilityVarianceAfter: liabilityVarianceAfter.toNumber(),
            totalBaseRou: totalBaseRou.toDecimalPlaces(2).toNumber(),
            targetAuditedRou: targetRouDec ? targetRouDec.toNumber() : null,
            rouVarianceBefore: rouVarianceBefore.toNumber(),
            totalAllocatedRou: totalAllocatedRou.toNumber(),
            rouVarianceAfter: rouVarianceAfter.toNumber(),
            impliedTemporaryDifference: impliedTempDiff.toNumber(),
            impliedNetDeferredTaxAsset: impliedNetDta.toNumber(),
        },
        consolidatedJournalEntries,
        leases: leaseResults,
    };
}
