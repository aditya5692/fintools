import Decimal from 'decimal.js';
import {
    computePeriodicRate,
    getPaymentTimingFraction,
    addMonthsSafe,
    parseIsoDateUTC,
    formatIsoDateUTC,
} from '../helpers';

// ─── Present Value & Initial Measurement (Ind AS 116.22–28) ──────────────────

/**
 * Calculates the Present Value (PV) of a series of future cash flows.
 * Uses the compound-equivalent periodic rate per IFRS 16.B14 / Ind AS 116.B14:
 *   ratePerPeriod = (1 + annualRate)^(1/periodsPerYear) - 1
 *
 * Timing exponents:
 *   BEGINNING -> n = index          (0, 1, 2, ...)
 *   MID       -> n = index + 0.5    (0.5, 1.5, 2.5, ...)
 *   END       -> n = index + 1      (1, 2, 3, ...)
 *   CUSTOM    -> n = index + f      where f = (paymentDayOfMonth - 1) / 30
 */
export function calculatePresentValue(
    cashFlows: number[],
    annualDiscountRate: number,
    periodsPerYear: number = 12,
    paymentTiming: string = 'END',
    ibrType: string = 'ANNUALISED',
    paymentDayOfMonth?: number | null
): Decimal {
    if (cashFlows.length === 0) return new Decimal(0);
    if (annualDiscountRate === 0) {
        return cashFlows.reduce((sum, cf) => sum.plus(cf), new Decimal(0)).toDecimalPlaces(4);
    }

    const ratePerPeriod = computePeriodicRate(annualDiscountRate, periodsPerYear, ibrType);
    const timingFraction = getPaymentTimingFraction(paymentTiming, paymentDayOfMonth);

    let presentValue = new Decimal(0);

    cashFlows.forEach((payment, index) => {
        const n = index + timingFraction;
        if (n === 0) {
            presentValue = presentValue.plus(payment);
        } else {
            const discountFactor = new Decimal(1).plus(ratePerPeriod).pow(n);
            presentValue = presentValue.plus(new Decimal(payment).dividedBy(discountFactor));
        }
    });

    return presentValue.toDecimalPlaces(4);
}

/**
 * Calculates the Initial Right-of-Use (ROU) Asset per Ind AS 116.24(a)–(d):
 *   ROU = Lease Liability
 *       + Lease payments made at or before commencement date (prepaidLeasePayments + commencementPayment)
 *       + Initial Direct Costs
 *       - Lease Incentives Received
 *       + PV of Estimated Restoration / Dismantling Costs (Ind AS 37)
 */
export function calculateInitialROU(
    leaseLiability: Decimal,
    initialDirectCosts: number = 0,
    prepaidLeasePayments: number = 0,
    leaseIncentivesReceived: number = 0,
    estimatedRestorationCostsPV: number = 0
): Decimal {
    return Decimal.max(
        0,
        leaseLiability
            .plus(initialDirectCosts)
            .plus(prepaidLeasePayments)
            .minus(leaseIncentivesReceived)
            .plus(estimatedRestorationCostsPV)
    ).toDecimalPlaces(4);
}

// ─── Recognition Exemptions Check (Ind AS 116.5–8) ───────────────────────────

export interface ExemptionAssessment {
    isExempt: boolean;
    exemptionType: 'NONE' | 'SHORT_TERM' | 'LOW_VALUE';
    reason: string;
}

/**
 * Evaluates Ind AS 116.5–8 / IFRS 16.5–8 recognition exemptions:
 * - Short-term lease: lease term <= 12 months AND contains NO purchase option (para 5(a), Appendix A).
 * - Low-value asset: underlying asset value when new <= $5,000 USD equivalent (~₹4,20,000) (para 5(b), B3–B8).
 */
export function assessRecognitionExemption(params: {
    effectiveTermMonths: number;
    hasPurchaseOption?: boolean;
    applyShortTermExemption?: boolean;
    applyLowValueExemption?: boolean;
    underlyingAssetNewValueUsd?: number;
}): ExemptionAssessment {
    if (params.applyShortTermExemption) {
        if (params.effectiveTermMonths <= 12 && !params.hasPurchaseOption) {
            return {
                isExempt: true,
                exemptionType: 'SHORT_TERM',
                reason: 'Qualifies under Ind AS 116.5(a): lease term ≤ 12 months with no purchase option.',
            };
        }
        return {
            isExempt: false,
            exemptionType: 'NONE',
            reason: params.hasPurchaseOption
                ? 'Ineligible for short-term exemption: lease contains a purchase option (Ind AS 116 Appendix A).'
                : 'Ineligible for short-term exemption: effective lease term exceeds 12 months.',
        };
    }

    if (params.applyLowValueExemption) {
        if (params.underlyingAssetNewValueUsd != null && params.underlyingAssetNewValueUsd > 5000) {
            return {
                isExempt: false,
                exemptionType: 'NONE',
                reason: 'Ineligible for low-value exemption: underlying asset value when new exceeds $5,000 threshold (IFRS 16.BC100).',
            };
        }
        return {
            isExempt: true,
            exemptionType: 'LOW_VALUE',
            reason: 'Qualifies under Ind AS 116.5(b) / B3–B8: low-value underlying asset.',
        };
    }

    return { isExempt: false, exemptionType: 'NONE', reason: 'Standard on-balance-sheet ROU & Liability recognition.' };
}

// ─── Initial Measurement Composite (Ind AS 116.22–28 + 109 + 37) ─────────────

export interface InitialMeasurementResult {
    isExempt: boolean;
    exemptionType: 'NONE' | 'SHORT_TERM' | 'LOW_VALUE';
    exemptionReason: string;
    commencementDatePayment: Decimal; // Ind AS 116.24(b) — excluded from Liability per para 26
    initialLiability: Decimal;        // Ind AS 116.26 — PV of unpaid future payments
    initialRou: Decimal;              // Ind AS 116.24(a)–(d)
    securityDepositPV: Decimal;       // Ind AS 109 financial asset initial carrying value
    securityDepositPrepaid: Decimal;  // Nominal − PV, added to ROU
    restorationProvisionPV: Decimal;  // Ind AS 37.45 discounted decommissioning liability
    scheduleCashFlows: number[];      // Cash flows driving the liability amortization schedule
    securityDepositSchedule: SecurityDepositRow[];
    restorationSchedule: RestorationProvisionRow[];
}

/**
 * Full Ind AS 116.22–28 Day-1 Initial Measurement orchestrator:
 * - Evaluates short-term / low-value exemptions.
 * - For BEGINNING (advance) timing, excludes the commencement-date payment from
 *   Lease Liability (para 26) and includes it directly in ROU Asset (para 24(b)).
 * - Discounts refundable Security Deposit at market rate (Ind AS 109) and builds unwinding schedule.
 * - Discounts future Restoration / ARO cost (Ind AS 37.45) and builds unwinding schedule.
 */
export function calculateInitialMeasurement(params: {
    cashFlows: number[];
    effectiveTermMonths: number;
    annualDiscountRate: number;
    periodsPerYear: number;
    commencementDate: string;
    paymentTiming?: string;
    paymentDayOfMonth?: number | null;
    ibrType?: string;
    initialDirectCosts?: number;
    prepaidLeasePayments?: number;
    leaseIncentives?: number;
    restorationFutureCost?: number;
    restorationDiscountRate?: number;
    securityDepositNominal?: number;
    securityDepositMarketRate?: number;
    applyShortTermExemption?: boolean;
    applyLowValueExemption?: boolean;
    hasPurchaseOption?: boolean;
    underlyingAssetNewValueUsd?: number;
}): InitialMeasurementResult {
    const {
        cashFlows,
        effectiveTermMonths,
        annualDiscountRate,
        periodsPerYear,
        commencementDate,
        paymentTiming = 'END',
        paymentDayOfMonth,
        ibrType = 'ANNUALISED',
        initialDirectCosts = 0,
        prepaidLeasePayments = 0,
        leaseIncentives = 0,
        restorationFutureCost = 0,
        restorationDiscountRate = annualDiscountRate,
        securityDepositNominal = 0,
        securityDepositMarketRate = annualDiscountRate,
        applyShortTermExemption = false,
        applyLowValueExemption = false,
        hasPurchaseOption = false,
        underlyingAssetNewValueUsd,
    } = params;

    const exemption = assessRecognitionExemption({
        effectiveTermMonths,
        hasPurchaseOption,
        applyShortTermExemption,
        applyLowValueExemption,
        underlyingAssetNewValueUsd,
    });

    const totalPeriods = cashFlows.length;
    const sdResult = generateSecurityDepositSchedule(
        securityDepositNominal,
        securityDepositMarketRate,
        totalPeriods,
        periodsPerYear,
        commencementDate
    );
    const aroResult = generateRestorationProvisionSchedule(
        restorationFutureCost,
        restorationDiscountRate,
        totalPeriods,
        periodsPerYear,
        commencementDate
    );

    if (exemption.isExempt) {
        return {
            isExempt: true,
            exemptionType: exemption.exemptionType,
            exemptionReason: exemption.reason,
            commencementDatePayment: new Decimal(0),
            initialLiability: new Decimal(0),
            initialRou: new Decimal(0),
            securityDepositPV: sdResult.pv,
            securityDepositPrepaid: sdResult.prepaidRent,
            restorationProvisionPV: aroResult.pv,
            scheduleCashFlows: cashFlows,
            securityDepositSchedule: sdResult.schedule,
            restorationSchedule: aroResult.schedule,
        };
    }

    let commencementDatePayment = new Decimal(0);
    let initialLiability: Decimal;

    if (paymentTiming === 'BEGINNING' && cashFlows.length > 0) {
        // Ind AS 116.26: Day-0 payment is PAID at commencement -> NOT part of Lease Liability.
        // Remaining N-1 payments occur at t = 1, 2, ..., N-1 -> discount as END of periods 1..N-1.
        commencementDatePayment = new Decimal(cashFlows[0]).toDecimalPlaces(4);
        const unpaidFutureFlows = cashFlows.slice(1);
        initialLiability = calculatePresentValue(
            unpaidFutureFlows,
            annualDiscountRate,
            periodsPerYear,
            'END',
            ibrType
        );
    } else {
        initialLiability = calculatePresentValue(
            cashFlows,
            annualDiscountRate,
            periodsPerYear,
            paymentTiming,
            ibrType,
            paymentDayOfMonth
        );
    }

    const totalPrepaidIntoRou = new Decimal(prepaidLeasePayments)
        .plus(commencementDatePayment)
        .plus(sdResult.prepaidRent)
        .toNumber();

    const initialRou = calculateInitialROU(
        initialLiability,
        initialDirectCosts,
        totalPrepaidIntoRou,
        leaseIncentives,
        aroResult.pv.toNumber()
    );

    return {
        isExempt: false,
        exemptionType: 'NONE',
        exemptionReason: exemption.reason,
        commencementDatePayment,
        initialLiability,
        initialRou,
        securityDepositPV: sdResult.pv,
        securityDepositPrepaid: sdResult.prepaidRent,
        restorationProvisionPV: aroResult.pv,
        scheduleCashFlows: cashFlows,
        securityDepositSchedule: sdResult.schedule,
        restorationSchedule: aroResult.schedule,
    };
}

// ─── Security Deposit Unwinding (Ind AS 109 + Ind AS 116) ────────────────────

export interface SecurityDepositRow {
    period: number;
    date: string;
    openingAsset: Decimal;
    interestIncome: Decimal;
    closingAsset: Decimal;
}

/**
 * Calculates Fair Value (PV) & Prepaid Rent of a refundable Security Deposit under Ind AS 109.
 */
export function calculateSecurityDepositUnwinding(
    nominalDeposit: number,
    annualDiscountRate: number,
    totalPeriods: number,
    periodsPerYear: number = 12
): { pv: Decimal; prepaidRent: Decimal } {
    if (nominalDeposit === 0 || totalPeriods <= 0) {
        return { pv: new Decimal(0), prepaidRent: new Decimal(0) };
    }
    if (annualDiscountRate === 0) {
        return { pv: new Decimal(nominalDeposit).toDecimalPlaces(4), prepaidRent: new Decimal(0) };
    }

    const ratePerPeriod = computePeriodicRate(annualDiscountRate, periodsPerYear, 'ANNUALISED');
    const discountFactor = new Decimal(1).plus(ratePerPeriod).pow(totalPeriods);
    const pv = new Decimal(nominalDeposit).dividedBy(discountFactor).toDecimalPlaces(4);
    const prepaidRent = new Decimal(nominalDeposit).minus(pv).toDecimalPlaces(4);

    return { pv, prepaidRent };
}

/**
 * Generates the full Ind AS 109 effective-interest unwinding schedule for a refundable
 * security deposit financial asset (unwinds from PV up to Nominal Deposit via Finance Income).
 */
export function generateSecurityDepositSchedule(
    nominalDeposit: number,
    marketDiscountRate: number,
    totalPeriods: number,
    periodsPerYear: number = 12,
    commencementDate: string = new Date().toISOString().split('T')[0]
): { pv: Decimal; prepaidRent: Decimal; schedule: SecurityDepositRow[] } {
    const { pv, prepaidRent } = calculateSecurityDepositUnwinding(
        nominalDeposit,
        marketDiscountRate,
        totalPeriods,
        periodsPerYear
    );

    if (nominalDeposit === 0 || totalPeriods <= 0) {
        return { pv, prepaidRent, schedule: [] };
    }

    const ratePerPeriod = computePeriodicRate(marketDiscountRate, periodsPerYear, 'ANNUALISED');
    const baseDate = parseIsoDateUTC(commencementDate);
    const monthsPerPeriod = Math.round(12 / periodsPerYear);
    const schedule: SecurityDepositRow[] = [];
    let currentAsset = new Decimal(pv);
    const nominalDec = new Decimal(nominalDeposit).toDecimalPlaces(4);

    for (let i = 0; i < totalPeriods; i++) {
        const period = i + 1;
        const date = formatIsoDateUTC(addMonthsSafe(baseDate, monthsPerPeriod * period));
        let interestIncome = currentAsset.times(ratePerPeriod).toDecimalPlaces(4);
        let closingAsset = currentAsset.plus(interestIncome).toDecimalPlaces(4);

        // Final period true-up to exact nominal refundable amount
        if (period === totalPeriods) {
            closingAsset = nominalDec;
            interestIncome = nominalDec.minus(currentAsset).toDecimalPlaces(4);
        }

        schedule.push({
            period,
            date,
            openingAsset: currentAsset.toDecimalPlaces(4),
            interestIncome,
            closingAsset,
        });
        currentAsset = closingAsset;
    }

    return { pv, prepaidRent, schedule };
}

// ─── Restoration / Decommissioning Provision (Ind AS 37.45 + Ind AS 116.24(d))

export interface RestorationProvisionRow {
    period: number;
    date: string;
    openingProvision: Decimal;
    financeCost: Decimal;
    closingProvision: Decimal;
}

/**
 * Discounts an estimated end-of-lease Restoration / Dismantling obligation to Present Value
 * under Ind AS 37.45 and generates the periodic finance cost unwinding schedule.
 */
export function generateRestorationProvisionSchedule(
    estimatedFutureCost: number,
    preTaxDiscountRate: number,
    totalPeriods: number,
    periodsPerYear: number = 12,
    commencementDate: string = new Date().toISOString().split('T')[0]
): { pv: Decimal; totalFinanceCost: Decimal; schedule: RestorationProvisionRow[] } {
    if (estimatedFutureCost === 0 || totalPeriods <= 0) {
        return { pv: new Decimal(0), totalFinanceCost: new Decimal(0), schedule: [] };
    }

    const futureDec = new Decimal(estimatedFutureCost).toDecimalPlaces(4);
    if (preTaxDiscountRate === 0) {
        const baseDate = parseIsoDateUTC(commencementDate);
        const monthsPerPeriod = Math.round(12 / periodsPerYear);
        const schedule: RestorationProvisionRow[] = Array.from({ length: totalPeriods }, (_, i) => ({
            period: i + 1,
            date: formatIsoDateUTC(addMonthsSafe(baseDate, monthsPerPeriod * (i + 1))),
            openingProvision: futureDec,
            financeCost: new Decimal(0),
            closingProvision: futureDec,
        }));
        return { pv: futureDec, totalFinanceCost: new Decimal(0), schedule };
    }

    const ratePerPeriod = computePeriodicRate(preTaxDiscountRate, periodsPerYear, 'ANNUALISED');
    const discountFactor = new Decimal(1).plus(ratePerPeriod).pow(totalPeriods);
    const pv = futureDec.dividedBy(discountFactor).toDecimalPlaces(4);
    const totalFinanceCost = futureDec.minus(pv).toDecimalPlaces(4);

    const baseDate = parseIsoDateUTC(commencementDate);
    const monthsPerPeriod = Math.round(12 / periodsPerYear);
    const schedule: RestorationProvisionRow[] = [];
    let currentProvision = new Decimal(pv);

    for (let i = 0; i < totalPeriods; i++) {
        const period = i + 1;
        const date = formatIsoDateUTC(addMonthsSafe(baseDate, monthsPerPeriod * period));
        let financeCost = currentProvision.times(ratePerPeriod).toDecimalPlaces(4);
        let closingProvision = currentProvision.plus(financeCost).toDecimalPlaces(4);

        if (period === totalPeriods) {
            closingProvision = futureDec;
            financeCost = futureDec.minus(currentProvision).toDecimalPlaces(4);
        }

        schedule.push({
            period,
            date,
            openingProvision: currentProvision.toDecimalPlaces(4),
            financeCost,
            closingProvision,
        });
        currentProvision = closingProvision;
    }

    return { pv, totalFinanceCost, schedule };
}

// ─── Legacy Utility Wrappers (kept backwards-compatible) ─────────────────────

export function calculateTermExtension(
    carryingLiability: Decimal | number,
    remainingCashFlows: number[],
    revisedAnnualDiscountRate: number,
    periodsPerYear: number = 12,
    paymentTiming: string = 'END',
    ibrType: string = 'ANNUALISED'
): { newLiability: Decimal; deltaAdjustment: Decimal } {
    const newLiability = calculatePresentValue(remainingCashFlows, revisedAnnualDiscountRate, periodsPerYear, paymentTiming, ibrType);
    const oldLiabValue = new Decimal(carryingLiability);
    const deltaAdjustment = newLiability.minus(oldLiabValue).toDecimalPlaces(4);
    return { newLiability, deltaAdjustment };
}

export function calculateEarlyTermination(
    carryingLiability: Decimal | number,
    carryingRouAsset: Decimal | number,
    terminationPercentage: number = 100,
    terminationPenalty: number = 0
): { liabilityWriteOff: Decimal; rouWriteOff: Decimal; gainLossOnTermination: Decimal } {
    const percent = new Decimal(terminationPercentage).dividedBy(100);
    const liabilityWriteOff = new Decimal(carryingLiability).times(percent).toDecimalPlaces(4);
    const rouWriteOff = new Decimal(carryingRouAsset).times(percent).toDecimalPlaces(4);
    const penalty = new Decimal(terminationPenalty);
    const gainLossOnTermination = liabilityWriteOff.minus(rouWriteOff).minus(penalty).toDecimalPlaces(4);

    return { liabilityWriteOff, rouWriteOff, gainLossOnTermination };
}
