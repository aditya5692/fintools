import Decimal from 'decimal.js';
import { calculatePresentValue } from './leaseMath';
import { AmortizationRow, generateAmortizationSchedule } from './amortization';
import { addMonthsSafe, addDaysUTC, parseIsoDateUTC, formatIsoDateUTC } from '../helpers';

export type ModificationType =
    | 'MODIFICATION_REVISED_IBR'     // Ind AS 116.45(c) / 41: Term change, rent mod, scope decrease
    | 'REMEASUREMENT_UNCHANGED_IBR'  // Ind AS 116.42–43: CPI/index/rate reset, RVG change -> uses ORIGINAL IBR
    | 'SEPARATE_LEASE'               // Ind AS 116.44: Added ROU at standalone price -> new separate schedule
    | 'IMPAIRMENT_ONLY'              // Ind AS 36: ROU impairment without changing Lease Liability
    | 'FULL_TERMINATION';            // Ind AS 116.46(a): Complete early exit / derecognition

export type ScopeDecreaseMethod = 'PROPORTIONAL_ROU' | 'LIABILITY_PROPORTION';

export interface JournalEntryLine {
    account: string;
    debit: number;
    credit: number;
    narration?: string;
}

export interface ModificationResult {
    modificationType: ModificationType;
    effectivePeriod: number;
    discountRateApplied: number;
    preModificationLiability: Decimal;
    preModificationRou: Decimal;
    newLiability: Decimal;
    newRou: Decimal;
    liabilityAdjustment: Decimal;
    rouAdjustment: Decimal;
    liabilityDerecognized: Decimal;
    rouDerecognized: Decimal;
    gainLossOnTermination: Decimal;    // P&L from scope decrease / termination (positive = Gain, negative = Loss)
    gainLossOnRouFloor: Decimal;       // P&L gain when liability decrease exceeds carrying ROU (Ind AS 116.39 / 46(b))
    totalGainLossPnl: Decimal;         // gainLossOnTermination + gainLossOnRouFloor
    impairmentLoss: Decimal;
    terminationPenalty: Decimal;
    journalEntries: JournalEntryLine[];
    frozenHistoricalSchedule: AmortizationRow[];
    newProspectiveSchedule: AmortizationRow[];
    separateLeaseSchedule?: AmortizationRow[];
}

export interface ModificationOptions {
    modificationType?: ModificationType;
    originalDiscountRate?: number;
    scopeDecreaseMethod?: ScopeDecreaseMethod;
    spaceDecreasePercentage?: number;       // 0.0 to 1.0
    timeDecreasePercentage?: number;        // 0.0 to 1.0 (combined multiplicatively with spaceDecrease)
    terminationPenalty?: number;
    separateLeaseCashFlows?: number[];
    separateLeaseDiscountRate?: number;
    paymentDayOfMonth?: number | null;
    usefulLifePeriods?: number | null;
}

/**
 * Processes all Day-2 lease accounting events under Ind AS 116.39–46A & Ind AS 36:
 * - Separate Lease (para 44)
 * - Remeasurement at Unchanged Original IBR (para 42–43: CPI/index/RVG)
 * - Modification / Scope Decrease at Revised IBR (para 45–46, incl. IE18 two-step options)
 * - Ind AS 36 ROU Impairment (impairment only or combined)
 * - Full Early Termination with balanced derecognition JEs and zeroed terminal row
 * - Properly captures P&L Gain whenever ROU floors at 0 (para 39 / 46(b))
 */
export function processLeaseModification(
    effectivePeriod: number,
    currentSchedule: AmortizationRow[],
    newRemainingCashFlows: number[],
    revisedDiscountRate: number,
    periodsPerYear: number = 12,
    scopeDecreasePercentage: number = 0, // 0.0 to 1.0
    impairmentAmount: number = 0,
    paymentTiming: string = 'END',
    ibrType: string = 'ANNUALISED',
    options: ModificationOptions = {}
): ModificationResult {
    if (effectivePeriod <= 1) {
        throw new Error('Modification must occur after the initial recognition date (period > 1).');
    }
    if (currentSchedule.length < effectivePeriod - 1) {
        throw new Error('Invalid effective period. Period exceeds the current schedule bounds.');
    }

    const modificationType: ModificationType = options.modificationType || 'MODIFICATION_REVISED_IBR';
    const frozenHistoricalSchedule = currentSchedule.filter(row => row.period < effectivePeriod);
    const lastPeriodBeforeMod = frozenHistoricalSchedule[frozenHistoricalSchedule.length - 1];

    const startingLiability = new Decimal(lastPeriodBeforeMod.closingLiability);
    const startingRou = new Decimal(lastPeriodBeforeMod.closingRou);
    const lastFrozenDate = lastPeriodBeforeMod.date || new Date().toISOString().split('T')[0];
    const monthsPerPeriod = Math.max(1, Math.round(12 / (periodsPerYear || 12)));
    // For BEGINNING leases, Period k-1 is dated at the START of Period k-1, so Period k starts 1 period later.
    // For END/MID/CUSTOM leases, Period k-1 is dated at the INCLUSIVE END of Period k-1 (e.g. 31-03-2026),
    // so Period k starts the very next calendar day (e.g. 01-04-2026).
    const prospectiveBaseDate = paymentTiming === 'BEGINNING'
        ? formatIsoDateUTC(addMonthsSafe(parseIsoDateUTC(lastFrozenDate), monthsPerPeriod))
        : formatIsoDateUTC(addDaysUTC(parseIsoDateUTC(lastFrozenDate), 1));

    const journalEntries: JournalEntryLine[] = [];

    // ── CASE 1: Separate Lease (Ind AS 116.44) ───────────────────────────────
    if (modificationType === 'SEPARATE_LEASE') {
        const sepFlows = options.separateLeaseCashFlows || newRemainingCashFlows;
        const sepRate = options.separateLeaseDiscountRate ?? revisedDiscountRate;
        const sepLiability = calculatePresentValue(
            sepFlows, sepRate, periodsPerYear, paymentTiming, ibrType, options.paymentDayOfMonth
        );
        const sepRou = new Decimal(sepLiability);
        const sepSchedule = generateAmortizationSchedule(
            sepLiability, sepRou, sepFlows, sepRate, periodsPerYear, prospectiveBaseDate, paymentTiming, ibrType
        );

        journalEntries.push(
            { account: 'Right-of-Use Asset (Separate Lease)', debit: sepRou.toNumber(), credit: 0, narration: 'Ind AS 116.44 separate lease recognition' },
            { account: 'Lease Liability (Separate Lease)', debit: 0, credit: sepLiability.toNumber(), narration: 'Ind AS 116.44 separate lease liability' }
        );

        return {
            modificationType,
            effectivePeriod,
            discountRateApplied: sepRate,
            preModificationLiability: startingLiability.toDecimalPlaces(4),
            preModificationRou: startingRou.toDecimalPlaces(4),
            newLiability: startingLiability.toDecimalPlaces(4), // Original lease unchanged
            newRou: startingRou.toDecimalPlaces(4),
            liabilityAdjustment: new Decimal(0),
            rouAdjustment: new Decimal(0),
            liabilityDerecognized: new Decimal(0),
            rouDerecognized: new Decimal(0),
            gainLossOnTermination: new Decimal(0),
            gainLossOnRouFloor: new Decimal(0),
            totalGainLossPnl: new Decimal(0),
            impairmentLoss: new Decimal(0),
            terminationPenalty: new Decimal(0),
            journalEntries,
            frozenHistoricalSchedule,
            newProspectiveSchedule: currentSchedule.filter(row => row.period >= effectivePeriod),
            separateLeaseSchedule: sepSchedule,
        };
    }

    // ── CASE 2: Full Early Termination (Ind AS 116.46(a)) ────────────────────
    if (modificationType === 'FULL_TERMINATION' || scopeDecreasePercentage >= 1) {
        const penalty = new Decimal(options.terminationPenalty || 0).toDecimalPlaces(4);
        const gainLoss = startingLiability.minus(startingRou).minus(penalty).toDecimalPlaces(4);

        journalEntries.push(
            { account: 'Lease Liability', debit: startingLiability.toNumber(), credit: 0, narration: 'Derecognize remaining lease liability' },
            { account: 'Right-of-Use Asset', debit: 0, credit: startingRou.toNumber(), narration: 'Derecognize remaining ROU asset' }
        );
        if (!penalty.isZero()) {
            journalEntries.push({ account: 'Cash / Bank (Termination Penalty)', debit: 0, credit: penalty.toNumber(), narration: 'Early termination settlement' });
        }
        if (gainLoss.greaterThan(0)) {
            journalEntries.push({ account: 'Gain on Lease Termination (P&L)', debit: 0, credit: gainLoss.toNumber(), narration: 'Ind AS 116.46(a) termination gain' });
        } else if (gainLoss.lessThan(0)) {
            journalEntries.push({ account: 'Loss on Lease Termination (P&L)', debit: gainLoss.abs().toNumber(), credit: 0, narration: 'Ind AS 116.46(a) termination loss' });
        }

        // Terminal zero-balance derecognition row so Reporting shows 0 Liability and 0 ROU after termination
        const terminationZeroRow: AmortizationRow = {
            period: effectivePeriod,
            date: lastFrozenDate,
            openingLiability: startingLiability.toDecimalPlaces(4),
            payment: penalty,
            interestExpense: new Decimal(0),
            principalReduction: startingLiability.toDecimalPlaces(4),
            closingLiability: new Decimal(0),
            openingRou: startingRou.toDecimalPlaces(4),
            depreciationExpense: new Decimal(0),
            closingRou: new Decimal(0),
        };

        return {
            modificationType: 'FULL_TERMINATION',
            effectivePeriod,
            discountRateApplied: revisedDiscountRate,
            preModificationLiability: startingLiability.toDecimalPlaces(4),
            preModificationRou: startingRou.toDecimalPlaces(4),
            newLiability: new Decimal(0),
            newRou: new Decimal(0),
            liabilityAdjustment: startingLiability.negated().toDecimalPlaces(4),
            rouAdjustment: startingRou.negated().toDecimalPlaces(4),
            liabilityDerecognized: startingLiability.toDecimalPlaces(4),
            rouDerecognized: startingRou.toDecimalPlaces(4),
            gainLossOnTermination: gainLoss,
            gainLossOnRouFloor: new Decimal(0),
            totalGainLossPnl: gainLoss,
            impairmentLoss: new Decimal(0),
            terminationPenalty: penalty,
            journalEntries,
            frozenHistoricalSchedule,
            newProspectiveSchedule: [terminationZeroRow],
        };
    }

    // ── CASE 3: Impairment Only (Ind AS 36) ──────────────────────────────────
    if (modificationType === 'IMPAIRMENT_ONLY') {
        const imp = Decimal.min(startingRou, new Decimal(Math.max(0, impairmentAmount))).toDecimalPlaces(4);
        const postImpRou = startingRou.minus(imp).toDecimalPlaces(4);

        if (!imp.isZero()) {
            journalEntries.push(
                { account: 'Impairment Loss on ROU Asset (P&L)', debit: imp.toNumber(), credit: 0, narration: 'Ind AS 36 ROU impairment' },
                { account: 'Accumulated Impairment — ROU Asset', debit: 0, credit: imp.toNumber(), narration: 'Reduce ROU carrying value' }
            );
        }

        const remainingRows = currentSchedule.filter(row => row.period >= effectivePeriod);
        const remainingCount = remainingRows.length;
        const newDep = remainingCount > 0 ? postImpRou.dividedBy(remainingCount) : new Decimal(0);

        let curRou = new Decimal(postImpRou);
        const newProspectiveSchedule = remainingRows.map((r, idx) => {
            const isLast = idx === remainingCount - 1;
            const dep = isLast ? curRou.toDecimalPlaces(4) : newDep.toDecimalPlaces(4);
            const closingRou = curRou.minus(dep).toDecimalPlaces(4);
            const row: AmortizationRow = {
                ...r,
                openingRou: curRou.toDecimalPlaces(4),
                depreciationExpense: dep,
                closingRou,
            };
            curRou = closingRou;
            return row;
        });

        return {
            modificationType,
            effectivePeriod,
            discountRateApplied: options.originalDiscountRate ?? revisedDiscountRate,
            preModificationLiability: startingLiability.toDecimalPlaces(4),
            preModificationRou: startingRou.toDecimalPlaces(4),
            newLiability: startingLiability.toDecimalPlaces(4),
            newRou: postImpRou,
            liabilityAdjustment: new Decimal(0),
            rouAdjustment: imp.negated().toDecimalPlaces(4),
            liabilityDerecognized: new Decimal(0),
            rouDerecognized: new Decimal(0),
            gainLossOnTermination: new Decimal(0),
            gainLossOnRouFloor: new Decimal(0),
            totalGainLossPnl: new Decimal(0),
            impairmentLoss: imp,
            terminationPenalty: new Decimal(0),
            journalEntries,
            frozenHistoricalSchedule,
            newProspectiveSchedule,
        };
    }

    // ── CASE 4: Remeasurement (Unchanged IBR) or Modification (Revised IBR) ──
    let workingLiability = new Decimal(startingLiability);
    let workingRou = new Decimal(startingRou);
    let liabilityDerecognized = new Decimal(0);
    let rouDerecognized = new Decimal(0);
    let gainLossOnTermination = new Decimal(0);
    let impairmentLoss = new Decimal(0);

    // 4.A Optional Ind AS 36 Impairment applied prior to modification
    if (impairmentAmount > 0) {
        impairmentLoss = Decimal.min(workingRou, new Decimal(impairmentAmount)).toDecimalPlaces(4);
        workingRou = workingRou.minus(impairmentLoss);
        journalEntries.push(
            { account: 'Impairment Loss on ROU Asset (P&L)', debit: impairmentLoss.toNumber(), credit: 0, narration: 'Ind AS 36 pre-modification impairment' },
            { account: 'Accumulated Impairment — ROU Asset', debit: 0, credit: impairmentLoss.toNumber() }
        );
    }

    // 4.B Combined Multiplicative Scope Decrease (Space & Time) — Ind AS 116.46(a)
    let effectiveScopeDecrease = scopeDecreasePercentage;
    if (options.spaceDecreasePercentage != null || options.timeDecreasePercentage != null) {
        const s = Math.max(0, Math.min(1, options.spaceDecreasePercentage || 0));
        const t = Math.max(0, Math.min(1, options.timeDecreasePercentage || 0));
        effectiveScopeDecrease = 1 - (1 - s) * (1 - t);
    }

    if (effectiveScopeDecrease > 0 && effectiveScopeDecrease < 1) {
        const method = options.scopeDecreaseMethod || 'PROPORTIONAL_ROU';
        let derecognitionPct = new Decimal(effectiveScopeDecrease);

        if (method === 'LIABILITY_PROPORTION' && options.originalDiscountRate != null && workingLiability.greaterThan(0)) {
            // IFRS 16 IE18 Approach 2: Compare PV of remaining cash flows (for retained scope) at ORIGINAL IBR
            const retainedLiabAtOldRate = calculatePresentValue(
                newRemainingCashFlows,
                options.originalDiscountRate,
                periodsPerYear,
                paymentTiming,
                ibrType,
                options.paymentDayOfMonth
            );
            const liabDropRatio = workingLiability.minus(retainedLiabAtOldRate).dividedBy(workingLiability);
            if (liabDropRatio.greaterThan(0) && liabDropRatio.lessThan(1)) {
                derecognitionPct = liabDropRatio;
            }
        }

        liabilityDerecognized = workingLiability.times(derecognitionPct).toDecimalPlaces(4);
        rouDerecognized = workingRou.times(derecognitionPct).toDecimalPlaces(4);
        gainLossOnTermination = liabilityDerecognized.minus(rouDerecognized).toDecimalPlaces(4);

        workingLiability = workingLiability.minus(liabilityDerecognized);
        workingRou = workingRou.minus(rouDerecognized);

        journalEntries.push(
            { account: 'Lease Liability', debit: liabilityDerecognized.toNumber(), credit: 0, narration: 'Ind AS 116.46(a) partial scope derecognition' },
            { account: 'Right-of-Use Asset', debit: 0, credit: rouDerecognized.toNumber(), narration: 'Ind AS 116.46(a) proportional ROU reduction' }
        );
        if (gainLossOnTermination.greaterThan(0)) {
            journalEntries.push({ account: 'Gain on Partial Termination (P&L)', debit: 0, credit: gainLossOnTermination.toNumber() });
        } else if (gainLossOnTermination.lessThan(0)) {
            journalEntries.push({ account: 'Loss on Partial Termination (P&L)', debit: gainLossOnTermination.abs().toNumber(), credit: 0 });
        }
    }

    // 4.C Select Discount Rate per Ind AS 116.41 vs 116.43:
    // - CPI / index / RVG remeasurement -> MUST use ORIGINAL unchanged IBR (para 43)
    // - Contractual modification / term reassessment -> MUST use REVISED IBR (para 41 / 45(c))
    const discountRateApplied =
        modificationType === 'REMEASUREMENT_UNCHANGED_IBR' && options.originalDiscountRate != null
            ? options.originalDiscountRate
            : revisedDiscountRate;

    const newLiability = calculatePresentValue(
        newRemainingCashFlows,
        discountRateApplied,
        periodsPerYear,
        paymentTiming,
        ibrType,
        options.paymentDayOfMonth
    );

    const liabilityAdjustment = newLiability.minus(workingLiability).toDecimalPlaces(4);

    // 4.D Adjust ROU Asset — Ind AS 116.39 / 46(b):
    // If downward liability adjustment exceeds remaining ROU, floor ROU at 0 and book excess to P&L!
    let newRou = workingRou.plus(liabilityAdjustment).toDecimalPlaces(4);
    let rouAdjustment = liabilityAdjustment;
    let gainLossOnRouFloor = new Decimal(0);

    if (newRou.isNegative()) {
        gainLossOnRouFloor = newRou.abs().toDecimalPlaces(4); // Excess liability reduction = P&L Gain!
        rouAdjustment = workingRou.negated().toDecimalPlaces(4);
        newRou = new Decimal(0);
    }

    // Balanced remeasurement / modification journal entry
    if (liabilityAdjustment.greaterThan(0)) {
        journalEntries.push(
            { account: 'Right-of-Use Asset', debit: rouAdjustment.toNumber(), credit: 0, narration: 'Remeasurement upward adjustment' },
            { account: 'Lease Liability', debit: 0, credit: liabilityAdjustment.toNumber(), narration: 'Increase in lease liability' }
        );
    } else if (liabilityAdjustment.lessThan(0)) {
        journalEntries.push({ account: 'Lease Liability', debit: liabilityAdjustment.abs().toNumber(), credit: 0, narration: 'Reduction in lease liability' });
        if (!rouAdjustment.isZero()) {
            journalEntries.push({ account: 'Right-of-Use Asset', debit: 0, credit: rouAdjustment.abs().toNumber(), narration: 'Downward ROU adjustment' });
        }
        if (gainLossOnRouFloor.greaterThan(0)) {
            journalEntries.push({
                account: 'Gain on Lease Remeasurement — ROU Floor (P&L)',
                debit: 0,
                credit: gainLossOnRouFloor.toNumber(),
                narration: 'Ind AS 116.39 / 46(b) excess reduction above zero ROU',
            });
        }
    }

    // 4.E Generate Prospective Schedule
    const prospectiveScheduleRaw = generateAmortizationSchedule(
        newLiability,
        newRou,
        newRemainingCashFlows,
        discountRateApplied,
        periodsPerYear,
        prospectiveBaseDate,
        paymentTiming,
        ibrType,
        {
            paymentDayOfMonth: options.paymentDayOfMonth,
            usefulLifePeriods: options.usefulLifePeriods,
        }
    );

    const newProspectiveSchedule = prospectiveScheduleRaw.map((row, index) => ({
        ...row,
        period: effectivePeriod + index,
    }));

    const totalGainLossPnl = gainLossOnTermination.plus(gainLossOnRouFloor).toDecimalPlaces(4);
    const netLiabilityAdjustment = newLiability.minus(startingLiability).toDecimalPlaces(4);
    const netRouAdjustment = newRou.minus(startingRou).toDecimalPlaces(4);

    return {
        modificationType,
        effectivePeriod,
        discountRateApplied,
        preModificationLiability: startingLiability.toDecimalPlaces(4),
        preModificationRou: startingRou.toDecimalPlaces(4),
        newLiability: newLiability.toDecimalPlaces(4),
        newRou: newRou.toDecimalPlaces(4),
        liabilityAdjustment: netLiabilityAdjustment,
        rouAdjustment: netRouAdjustment,
        liabilityDerecognized,
        rouDerecognized,
        gainLossOnTermination,
        gainLossOnRouFloor,
        totalGainLossPnl,
        impairmentLoss,
        terminationPenalty: new Decimal(0),
        journalEntries,
        frozenHistoricalSchedule,
        newProspectiveSchedule,
    };
}
