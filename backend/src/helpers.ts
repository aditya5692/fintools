import Decimal from 'decimal.js';
import { AmortizationRow } from './engine/amortization';

// ─── Constants ───────────────────────────────────────────────────────────────

export const FREQ_MAP: Record<string, number> = {
    MONTHLY: 12,
    QUARTERLY: 4,
    SEMI_ANNUAL: 2,
    ANNUAL: 1,
};

export type DayCountConvention = 'ACTUAL_365' | 'ACTUAL_360' | '30_360';
export type PaymentTiming = 'END' | 'BEGINNING' | 'MID' | 'CUSTOM';
export type IbrType = 'ANNUALISED' | 'PERIOD_SPECIFIC';

// ─── Rate Conversion ─────────────────────────────────────────────────────────

/**
 * Converts an annual discount rate to the effective periodic rate using
 * compound interest, as required by IFRS 16.B14 / Ind AS 116.B14.
 *
 * Formula: ratePerPeriod = (1 + annualRate)^(1/periodsPerYear) - 1
 */
export function computePeriodicRate(
    annualDiscountRate: number,
    periodsPerYear: number,
    ibrType: string = 'ANNUALISED'
): Decimal {
    if (annualDiscountRate === 0) return new Decimal(0);

    if (ibrType === 'PERIOD_SPECIFIC') {
        return new Decimal(annualDiscountRate).dividedBy(100);
    }

    const annualRateDecimal = new Decimal(annualDiscountRate).dividedBy(100);
    return new Decimal(1)
        .plus(annualRateDecimal)
        .pow(new Decimal(1).dividedBy(periodsPerYear))
        .minus(1);
}

/**
 * Converts lease term in months into the exact number of payment periods
 * for the given payment frequency.
 *
 * Example: 36 months at QUARTERLY (4/yr -> 3 months/period) = 12 periods (NOT 36!).
 */
export function computeTotalPeriods(termMonths: number, periodsPerYear: number = 12): number {
    const monthsPerPeriod = 12 / (periodsPerYear || 12);
    return Math.max(1, Math.round(termMonths / monthsPerPeriod));
}

/**
 * Computes the within-period timing fraction f in [0, 1] at which payment occurs:
 *   BEGINNING -> 0.0
 *   MID       -> 0.5
 *   END       -> 1.0
 *   CUSTOM    -> (paymentDayOfMonth - 1) / 30 clamped to [0, 1]
 */
export function getPaymentTimingFraction(
    paymentTiming: string = 'END',
    paymentDayOfMonth?: number | null
): number {
    if (paymentTiming === 'BEGINNING') return 0;
    if (paymentTiming === 'MID') return 0.5;
    if (paymentTiming === 'CUSTOM' && paymentDayOfMonth != null) {
        const clamped = Math.max(1, Math.min(30, paymentDayOfMonth));
        return (clamped - 1) / 30;
    }
    return 1;
}

// ─── Safe Date Arithmetic & Day Count ────────────────────────────────────────

function isLastDayOfMonth(d: Date): boolean {
    const nextDay = new Date(Date.UTC(d.getUTCFullYear(), d.getUTCMonth(), d.getUTCDate() + 1));
    return nextDay.getUTCDate() === 1;
}

/**
 * Adds a given number of months to a date in UTC, clamping end-of-month safely
 * (e.g., Jan 31 + 1 month -> Feb 28/29, Jan 31 + 2 months -> Mar 31).
 */
export function addMonthsSafe(date: Date, months: number): Date {
    const origYear = date.getUTCFullYear();
    const origMonth = date.getUTCMonth();
    const origDay = date.getUTCDate();

    const targetMonthTotal = origMonth + months;
    const targetYear = origYear + Math.floor(targetMonthTotal / 12);
    const normalizedMonth = ((targetMonthTotal % 12) + 12) % 12;

    const lastDayOfTargetMonth = new Date(Date.UTC(targetYear, normalizedMonth + 1, 0)).getUTCDate();
    const clampedDay = Math.min(origDay, lastDayOfTargetMonth);

    return new Date(Date.UTC(targetYear, normalizedMonth, clampedDay));
}

/**
 * Parses an ISO date string ('YYYY-MM-DD' or full ISO timestamp) into a UTC midnight Date.
 */
export function parseIsoDateUTC(dateInput: string | Date): Date {
    if (dateInput instanceof Date) {
        return new Date(Date.UTC(dateInput.getUTCFullYear(), dateInput.getUTCMonth(), dateInput.getUTCDate()));
    }
    const isoPart = String(dateInput).split('T')[0];
    const [y, m, d] = isoPart.split('-').map(Number);
    if (!y || !m || !d) return new Date(dateInput);
    return new Date(Date.UTC(y, m - 1, d));
}

export function formatIsoDateUTC(date: Date): string {
    const y = date.getUTCFullYear().toString().padStart(4, '0');
    const m = (date.getUTCMonth() + 1).toString().padStart(2, '0');
    const d = date.getUTCDate().toString().padStart(2, '0');
    return `${y}-${m}-${d}`;
}

/**
 * Exact calendar days between two dates (end - start).
 */
export function daysBetween(start: string | Date, end: string | Date): number {
    const s = parseIsoDateUTC(start);
    const e = parseIsoDateUTC(end);
    return Math.round((e.getTime() - s.getTime()) / (1000 * 60 * 60 * 24));
}

/**
 * Computes annual day-count fraction under ACTUAL_365, ACTUAL_360, or 30_360.
 */
export function computeDayCountFraction(
    start: string | Date,
    end: string | Date,
    convention: DayCountConvention = 'ACTUAL_365'
): Decimal {
    const s = parseIsoDateUTC(start);
    const e = parseIsoDateUTC(end);
    if (e <= s) return new Decimal(0);

    if (convention === '30_360') {
        const d1 = Math.min(30, s.getUTCDate());
        const d2 = d1 === 30 ? Math.min(30, e.getUTCDate()) : e.getUTCDate();
        const days360 =
            (e.getUTCFullYear() - s.getUTCFullYear()) * 360 +
            (e.getUTCMonth() - s.getUTCMonth()) * 30 +
            (d2 - d1);
        return new Decimal(Math.max(0, days360)).dividedBy(360);
    }

    const actualDays = daysBetween(s, e);
    const denom = convention === 'ACTUAL_360' ? 360 : 365;
    return new Decimal(actualDays).dividedBy(denom);
}

/**
 * Computes the number of completed elapsed periods between two dates.
 * Properly handles end-of-month dates (e.g., 2024-01-31 to 2024-02-29 = 1 full month).
 */
export function computeElapsedPeriods(
    startDate: string | Date,
    endDate: string | Date,
    periodsPerYear: number = 12
): number {
    const start = parseIsoDateUTC(startDate);
    const end = parseIsoDateUTC(endDate);
    if (end <= start) return 0;

    let fullMonths =
        (end.getUTCFullYear() - start.getUTCFullYear()) * 12 +
        (end.getUTCMonth() - start.getUTCMonth());

    // If end day is before start day, subtract 1 month UNLESS end is the last day of its month
    // and start day was beyond that month's last day (e.g., Jan 31 -> Feb 28/29 = 1 full month).
    const endDay = end.getUTCDate();
    const startDay = start.getUTCDate();
    if (endDay < startDay) {
        const endIsMonthEnd = isLastDayOfMonth(end);
        const startExceedsEndMonth = startDay >= endDay && endIsMonthEnd;
        if (!startExceedsEndMonth) {
            fullMonths -= 1;
        }
    }

    const monthsPerPeriod = 12 / (periodsPerYear || 12);
    return Math.max(0, Math.floor(fullMonths / monthsPerPeriod));
}

// ─── Variable / Escalating Cash Flow Builder ─────────────────────────────────

export interface CashFlowBuilderOptions {
    termMonths: number;
    basePayment: number;
    periodsPerYear: number;
    explicitCashFlows?: number[];
    rentFreePeriods?: number;
    escalationRate?: number;            // e.g., 5.0 for 5% escalation
    escalationFrequencyMonths?: number; // e.g., 12 for annual, 36 for every 3 years
    escalationFixedAmount?: number;     // fixed currency step-up per escalation cycle
    nonLeaseComponent?: number;         // CAM/maintenance excluded when separated (Ind AS 116.12)
    combineNonLeaseComponents?: boolean;// Practical expedient Ind AS 116.15 (default false)
    nonRecoverableGstRate?: number;     // Blocked ITC GST % included in lease payments (e.g. 18)
    purchaseOptionPrice?: number;       // Ind AS 116.27(d)
    purchaseOptionReasonablyCertain?: boolean;
    residualValueGuarantee?: number;    // Ind AS 116.27(c)
    terminationPenalty?: number;        // Ind AS 116.27(e)
    terminationOptionReasonablyCertain?: boolean;
    extensionMonths?: number;           // Ind AS 116.18(a)
    extensionReasonablyCertain?: boolean;
}

/**
 * Generates the exact per-period lease payment cash flow array under Ind AS 116.27,
 * handling rent-free periods, escalations, non-lease component separation,
 * blocked GST/VAT, purchase options, RVG, and reasonably certain extensions.
 */
export function buildLeaseCashFlows(opts: CashFlowBuilderOptions): number[] {
    const periodsPerYear = opts.periodsPerYear || 12;
    const monthsPerPeriod = 12 / periodsPerYear;

    if (opts.explicitCashFlows && opts.explicitCashFlows.length > 0) {
        return opts.explicitCashFlows.map(v => new Decimal(v).toDecimalPlaces(4).toNumber());
    }

    const effectiveTermMonths =
        opts.termMonths + (opts.extensionReasonablyCertain && opts.extensionMonths ? opts.extensionMonths : 0);
    const totalPeriods = computeTotalPeriods(effectiveTermMonths, periodsPerYear);

    const rentFree = Math.max(0, opts.rentFreePeriods || 0);
    const escRate = (opts.escalationRate || 0) / 100;
    const escFixed = opts.escalationFixedAmount || 0;
    const escFreqPeriods = Math.max(1, Math.round((opts.escalationFrequencyMonths || 12) / monthsPerPeriod));
    const nonLeaseDed = opts.combineNonLeaseComponents ? 0 : Math.max(0, opts.nonLeaseComponent || 0);
    const gstMultiplier = new Decimal(1).plus(new Decimal(opts.nonRecoverableGstRate || 0).dividedBy(100));

    const flows: number[] = [];
    for (let i = 0; i < totalPeriods; i++) {
        if (i < rentFree) {
            flows.push(0);
            continue;
        }
        const escalationSteps = Math.floor(i / escFreqPeriods);
        let periodRent = new Decimal(opts.basePayment);
        if (escRate !== 0 && escalationSteps > 0) {
            periodRent = periodRent.times(new Decimal(1).plus(escRate).pow(escalationSteps));
        }
        if (escFixed !== 0 && escalationSteps > 0) {
            periodRent = periodRent.plus(new Decimal(escFixed).times(escalationSteps));
        }
        // Subtract separated non-lease component (cannot go below 0)
        periodRent = Decimal.max(0, periodRent.minus(nonLeaseDed));
        // Apply non-recoverable GST if applicable
        periodRent = periodRent.times(gstMultiplier);
        flows.push(periodRent.toDecimalPlaces(4).toNumber());
    }

    // Add terminal Ind AS 116.27(c)-(e) components to final period
    if (flows.length > 0) {
        let terminalAdd = new Decimal(0);
        if (opts.purchaseOptionReasonablyCertain && opts.purchaseOptionPrice) {
            terminalAdd = terminalAdd.plus(opts.purchaseOptionPrice);
        }
        if (opts.residualValueGuarantee) {
            terminalAdd = terminalAdd.plus(opts.residualValueGuarantee);
        }
        if (opts.terminationOptionReasonablyCertain && opts.terminationPenalty) {
            terminalAdd = terminalAdd.plus(opts.terminationPenalty);
        }
        if (!terminalAdd.isZero()) {
            flows[flows.length - 1] = new Decimal(flows[flows.length - 1])
                .plus(terminalAdd)
                .toDecimalPlaces(4)
                .toNumber();
        }
    }

    return flows;
}

// ─── Schedule Serialization ──────────────────────────────────────────────────

export interface SerializedScheduleRow {
    period: number;
    date: string;
    openingBalance: number;
    payment: number;
    interest: number;
    principalReduction?: number;
    closingBalance: number;
    openingRou: number;
    depreciation: number;
    closingRou: number;
    isExemptExpense?: boolean;
    straightLineExpense?: number;
    exchangeDifference?: number;
}

export function serializeScheduleRow(row: AmortizationRow): SerializedScheduleRow {
    return {
        period: row.period,
        date: row.date,
        openingBalance: row.openingLiability.toNumber(),
        payment: row.payment.toNumber(),
        interest: row.interestExpense.toNumber(),
        principalReduction: row.principalReduction.toNumber(),
        closingBalance: row.closingLiability.toNumber(),
        openingRou: row.openingRou.toNumber(),
        depreciation: row.depreciationExpense.toNumber(),
        closingRou: row.closingRou.toNumber(),
        ...(row.isExemptExpense ? { isExemptExpense: true, straightLineExpense: row.straightLineExpense?.toNumber() } : {}),
        ...(row.exchangeDifference != null ? { exchangeDifference: row.exchangeDifference.toNumber() } : {}),
    };
}

export function deserializeScheduleRow(r: any): AmortizationRow {
    return {
        period: r.period,
        date: r.date ?? '',
        openingLiability: new Decimal(r.openingBalance ?? r.openingLiability ?? 0),
        openingRou: new Decimal(r.openingRou ?? r.openingBalance ?? 0),
        payment: new Decimal(r.payment ?? 0),
        interestExpense: new Decimal(r.interest ?? r.interestExpense ?? 0),
        principalReduction: new Decimal(r.payment ?? 0).minus(new Decimal(r.interest ?? r.interestExpense ?? 0)),
        depreciationExpense: new Decimal(r.depreciation ?? r.depreciationExpense ?? 0),
        closingLiability: new Decimal(r.closingBalance ?? r.closingLiability ?? 0),
        closingRou: new Decimal(r.closingRou ?? r.closingBalance ?? 0),
    };
}

// ─── Lease Input Parsing ─────────────────────────────────────────────────────

export interface ParsedLeaseInput {
    title: string;
    termMonths: number;
    monthlyPayment: number;
    discountRate: number;
    commencementDate: string;
    initialDirectCosts: number;
    prepaidLeasePayments: number;
    leaseIncentives: number;
    restorationCosts: number;
    restorationDiscountRate: number;
    securityDeposit: number;
    securityDepositRate: number;
    paymentFrequency: string;
    periodsPerYear: number;
    paymentTiming: string;
    paymentDayOfMonth?: number;
    ibrType: string;
    dayCountConvention: DayCountConvention;
    scope: string;
    currency: string;
    functionalCurrency: string;
    spotFxRate: number;
    // Escalation & Components
    cashFlows?: number[];
    rentFreePeriods: number;
    escalationRate: number;
    escalationFrequencyMonths: number;
    escalationFixedAmount: number;
    nonLeaseComponent: number;
    combineNonLeaseComponents: boolean;
    nonRecoverableGstRate: number;
    // Options & Exemptions
    extensionMonths: number;
    extensionReasonablyCertain: boolean;
    purchaseOptionPrice: number;
    purchaseOptionReasonablyCertain: boolean;
    ownershipTransfers: boolean;
    underlyingAssetUsefulLifeMonths?: number;
    residualValueGuarantee: number;
    terminationPenalty: number;
    terminationOptionReasonablyCertain: boolean;
    applyShortTermExemption: boolean;
    applyLowValueExemption: boolean;
    underlyingAssetNewValue?: number;
}

export function parseLeaseInput(body: any, index?: number): ParsedLeaseInput {
    const title = body.title || (index != null ? `Lease ${index + 1}` : 'Untitled Lease');
    const termMonths = Number(body.leaseTermMonths ?? body.termMonths) || 36;
    const monthlyPayment = Number(body.monthlyPayment) || 0;
    const discountRate = body.initialDiscountRate != null ? Number(body.initialDiscountRate) : (body.discountRate != null ? Number(body.discountRate) : 5.0);
    const commencementDate = (body.commencementDate || new Date().toISOString()).split('T')[0];

    const initialDirectCosts = Number(body.initialDirectCosts) || 0;
    const prepaidLeasePayments = Number(body.prepaidLeasePayments) || 0;
    const leaseIncentives = Number(body.leaseIncentives) || 0;
    const restorationCosts = Number(body.restorationCosts) || 0;
    const restorationDiscountRate =
        body.restorationDiscountRate != null ? Number(body.restorationDiscountRate) : discountRate;
    const securityDeposit = Number(body.securityDeposit) || 0;
    const securityDepositRate =
        body.securityDepositRate != null ? Number(body.securityDepositRate) : discountRate;

    const paymentFrequency = body.paymentFrequency || 'MONTHLY';
    const periodsPerYear = FREQ_MAP[paymentFrequency] || 12;
    const paymentTiming = body.paymentTiming || 'END';
    const paymentDayOfMonth = body.paymentDayOfMonth != null ? Number(body.paymentDayOfMonth) : undefined;
    const ibrType = body.ibrType || 'ANNUALISED';
    const dayCountConvention = (body.dayCountConvention as DayCountConvention) || 'ACTUAL_365';

    return {
        title,
        termMonths,
        monthlyPayment,
        discountRate,
        commencementDate,
        initialDirectCosts,
        prepaidLeasePayments,
        leaseIncentives,
        restorationCosts,
        restorationDiscountRate,
        securityDeposit,
        securityDepositRate,
        paymentFrequency,
        periodsPerYear,
        paymentTiming,
        paymentDayOfMonth,
        ibrType,
        dayCountConvention,
        scope: body.scope || 'PROPERTY',
        currency: body.currency || 'INR',
        functionalCurrency: body.functionalCurrency || 'INR',
        spotFxRate: Number(body.spotFxRate) || 1.0,
        cashFlows: Array.isArray(body.cashFlows) ? body.cashFlows.map(Number) : undefined,
        rentFreePeriods: Number(body.rentFreePeriods) || 0,
        escalationRate: Number(body.escalationRate) || 0,
        escalationFrequencyMonths: Number(body.escalationFrequencyMonths) || 12,
        escalationFixedAmount: Number(body.escalationFixedAmount) || 0,
        nonLeaseComponent: Number(body.nonLeaseComponent) || 0,
        combineNonLeaseComponents: Boolean(body.combineNonLeaseComponents),
        nonRecoverableGstRate: Number(body.nonRecoverableGstRate) || 0,
        extensionMonths: Number(body.extensionMonths) || 0,
        extensionReasonablyCertain: Boolean(body.extensionReasonablyCertain),
        purchaseOptionPrice: Number(body.purchaseOptionPrice) || 0,
        purchaseOptionReasonablyCertain: Boolean(body.purchaseOptionReasonablyCertain),
        ownershipTransfers: Boolean(body.ownershipTransfers),
        underlyingAssetUsefulLifeMonths:
            body.underlyingAssetUsefulLifeMonths != null ? Number(body.underlyingAssetUsefulLifeMonths) : undefined,
        residualValueGuarantee: Number(body.residualValueGuarantee) || 0,
        terminationPenalty: Number(body.terminationPenalty) || 0,
        terminationOptionReasonablyCertain: Boolean(body.terminationOptionReasonablyCertain),
        applyShortTermExemption: Boolean(body.applyShortTermExemption),
        applyLowValueExemption: Boolean(body.applyLowValueExemption),
        underlyingAssetNewValue:
            body.underlyingAssetNewValue != null ? Number(body.underlyingAssetNewValue) : undefined,
    };
}
