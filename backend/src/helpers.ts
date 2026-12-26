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
 * Adds (or subtracts) an exact number of calendar days in UTC without DST drift.
 */
export function addDaysUTC(date: Date, days: number): Date {
    return new Date(Date.UTC(date.getUTCFullYear(), date.getUTCMonth(), date.getUTCDate() + days));
}

/**
 * Checks whether a string matches YYYY-MM-DD (or full ISO timestamp) or DD-MM-YYYY / DD/MM/YYYY.
 */
export function isFlexibleDateString(val: string): boolean {
    const trimmed = String(val || '').trim();
    return /^(\d{4})[-/](\d{1,2})[-/](\d{1,2})/.test(trimmed) || /^(\d{1,2})[-/](\d{1,2})[-/](\d{4})$/.test(trimmed);
}

/**
 * Parses an ISO date string ('YYYY-MM-DD' or full ISO timestamp) OR a DD-MM-YYYY / DD/MM/YYYY
 * string into a UTC midnight Date.
 */
export function parseIsoDateUTC(dateInput: string | Date): Date {
    if (dateInput instanceof Date) {
        return new Date(Date.UTC(dateInput.getUTCFullYear(), dateInput.getUTCMonth(), dateInput.getUTCDate()));
    }
    const trimmed = String(dateInput).trim();
    const dmyMatch = trimmed.match(/^(\d{1,2})[-/](\d{1,2})[-/](\d{4})$/);
    if (dmyMatch) {
        const d = Number(dmyMatch[1]);
        const m = Number(dmyMatch[2]);
        const y = Number(dmyMatch[3]);
        return new Date(Date.UTC(y, m - 1, d));
    }
    const isoPart = trimmed.split('T')[0];
    const ymdMatch = isoPart.match(/^(\d{4})[-/](\d{1,2})[-/](\d{1,2})$/);
    if (ymdMatch) {
        const y = Number(ymdMatch[1]);
        const m = Number(ymdMatch[2]);
        const d = Number(ymdMatch[3]);
        return new Date(Date.UTC(y, m - 1, d));
    }
    return new Date(dateInput);
}

export function formatIsoDateUTC(date: Date): string {
    const y = date.getUTCFullYear().toString().padStart(4, '0');
    const m = (date.getUTCMonth() + 1).toString().padStart(2, '0');
    const d = date.getUTCDate().toString().padStart(2, '0');
    return `${y}-${m}-${d}`;
}

/**
 * Normalizes any flexible date string (DD-MM-YYYY, DD/MM/YYYY, YYYY-MM-DD, ISO) to 'YYYY-MM-DD'.
 */
export function normalizeDateToIso(dateInput: string | Date): string {
    const parsed = parseIsoDateUTC(dateInput);
    if (isNaN(parsed.getTime())) return String(dateInput);
    return formatIsoDateUTC(parsed);
}

/**
 * Formats a Date or date string into human-readable 'DD-MM-YYYY'.
 * Returns '' for empty/null values, or the original string if unparseable.
 */
export function formatDdMmYyyy(dateInput?: string | Date | null): string {
    if (dateInput == null || dateInput === '') return '';
    if (typeof dateInput === 'string' && !isFlexibleDateString(dateInput)) return dateInput;
    const parsed = parseIsoDateUTC(dateInput);
    if (isNaN(parsed.getTime())) return String(dateInput);
    const d = parsed.getUTCDate().toString().padStart(2, '0');
    const m = (parsed.getUTCMonth() + 1).toString().padStart(2, '0');
    const y = parsed.getUTCFullYear().toString().padStart(4, '0');
    return `${d}-${m}-${y}`;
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

// ─── Variable / Escalating / Multi-Slab Cash Flow Builder ────────────────────

export interface RentSlabInput {
    fromDate: string;   // 'YYYY-MM-DD' or 'DD-MM-YYYY'
    toDate?: string;    // 'YYYY-MM-DD' or 'DD-MM-YYYY' (inclusive)
    amount: number;     // Periodic rent (0 = rent-free holiday)
    label?: string;
}

export interface LeaseDateTermResult {
    termMonths: number;
    totalPeriods: number;
    firstPeriodFraction: number;
    lastPeriodFraction: number;
    periodStartDates: string[];
}

/**
 * Computes exact tenure, number of payment periods, broken-period pro-rata fractions,
 * and exact period start dates from inclusive commencement & end dates.
 * Example: '01-04-2019' to '31-12-2027' (monthly) -> 105 months, 105 periods, exact fractions = 1.
 */
export function computeLeaseTermFromDates(
    commencementDate: string,
    endDate: string,
    periodsPerYear: number = 12
): LeaseDateTermResult {
    const start = parseIsoDateUTC(commencementDate);
    const end = parseIsoDateUTC(endDate);
    const endExclusive = new Date(Date.UTC(end.getUTCFullYear(), end.getUTCMonth(), end.getUTCDate() + 1));
    const monthsPerPeriod = Math.max(1, Math.round(12 / (periodsPerYear || 12)));

    if (isNaN(start.getTime()) || isNaN(end.getTime()) || endExclusive <= start) {
        return {
            termMonths: monthsPerPeriod,
            totalPeriods: 1,
            firstPeriodFraction: 1,
            lastPeriodFraction: 1,
            periodStartDates: [formatIsoDateUTC(isNaN(start.getTime()) ? new Date() : start)],
        };
    }

    // 1. Exact boundary match (e.g. 01-04-2019 to 31-12-2027 -> endExclusive is 01-01-2028)
    if (endExclusive.getUTCDate() === start.getUTCDate()) {
        const exactMonths = Math.max(
            1,
            (endExclusive.getUTCFullYear() - start.getUTCFullYear()) * 12 +
            (endExclusive.getUTCMonth() - start.getUTCMonth())
        );
        const totalPeriods = computeTotalPeriods(exactMonths, periodsPerYear);
        const periodStartDates = Array.from({ length: totalPeriods }, (_, i) =>
            formatIsoDateUTC(addMonthsSafe(start, monthsPerPeriod * i))
        );
        return {
            termMonths: exactMonths,
            totalPeriods,
            firstPeriodFraction: 1,
            lastPeriodFraction: 1,
            periodStartDates,
        };
    }

    // 2. Mid-month move-in aligned to month-end expiry (monthly only)
    if (periodsPerYear === 12 && start.getUTCDate() > 1 && endExclusive.getUTCDate() === 1) {
        const daysInStartMonth = new Date(
            Date.UTC(start.getUTCFullYear(), start.getUTCMonth() + 1, 0)
        ).getUTCDate();
        const stubDays = daysInStartMonth - start.getUTCDate() + 1;
        const firstPeriodFraction = stubDays / daysInStartMonth;
        const nextMonth1st = new Date(Date.UTC(start.getUTCFullYear(), start.getUTCMonth() + 1, 1));
        const remainingFullMonths = Math.max(
            0,
            (endExclusive.getUTCFullYear() - nextMonth1st.getUTCFullYear()) * 12 +
            (endExclusive.getUTCMonth() - nextMonth1st.getUTCMonth())
        );
        const termMonths = 1 + remainingFullMonths;
        const periodStartDates = [
            formatIsoDateUTC(start),
            ...Array.from({ length: remainingFullMonths }, (_, i) =>
                formatIsoDateUTC(addMonthsSafe(nextMonth1st, i))
            ),
        ];
        return {
            termMonths,
            totalPeriods: termMonths,
            firstPeriodFraction,
            lastPeriodFraction: 1,
            periodStartDates,
        };
    }

    // 3. General / trailing broken-period case
    const periodStartDates: string[] = [];
    let fullPeriods = 0;
    let cursor = start;
    while (true) {
        const nextBoundary = addMonthsSafe(start, monthsPerPeriod * (fullPeriods + 1));
        if (nextBoundary <= endExclusive) {
            periodStartDates.push(formatIsoDateUTC(cursor));
            fullPeriods += 1;
            cursor = nextBoundary;
        } else {
            break;
        }
    }

    let lastPeriodFraction = 1;
    let hasTrailingStub = false;
    if (cursor < endExclusive) {
        hasTrailingStub = true;
        periodStartDates.push(formatIsoDateUTC(cursor));
        const nextFullEnd = addMonthsSafe(cursor, monthsPerPeriod);
        const fullPeriodDays = Math.max(1, daysBetween(cursor, nextFullEnd));
        lastPeriodFraction = Math.min(1, daysBetween(cursor, endExclusive) / fullPeriodDays);
    }

    const totalPeriods = Math.max(1, fullPeriods + (hasTrailingStub ? 1 : 0));
    const termMonths = Math.max(1, fullPeriods * monthsPerPeriod + (hasTrailingStub ? monthsPerPeriod : 0));
    return {
        termMonths,
        totalPeriods,
        firstPeriodFraction: 1,
        lastPeriodFraction,
        periodStartDates,
    };
}

export interface CashFlowBuilderOptions {
    termMonths: number;
    basePayment: number;
    periodsPerYear: number;
    commencementDate?: string;
    endDate?: string;
    rentSlabs?: RentSlabInput[];
    advanceAdjustedPeriods?: number;    // Final N periods set to 0 (adjusted from Day-1 advance)
    proRataBrokenPeriods?: boolean;     // Default true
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

export interface DetailedCashFlowsResult {
    flows: number[];
    periodStartDates?: string[];
    advanceAdjustedAmount: number;
    effectiveTermMonths: number;
}

/**
 * Generates per-period lease payment cash flows AND exact period start dates /
 * advance-rent adjustment totals under Ind AS 116.27.
 */
export function buildLeaseCashFlowsDetailed(opts: CashFlowBuilderOptions): DetailedCashFlowsResult {
    const periodsPerYear = opts.periodsPerYear || 12;
    const monthsPerPeriod = Math.max(1, 12 / periodsPerYear);

    if (opts.explicitCashFlows && opts.explicitCashFlows.length > 0) {
        return {
            flows: opts.explicitCashFlows.map(v => new Decimal(v).toDecimalPlaces(4).toNumber()),
            advanceAdjustedAmount: 0,
            effectiveTermMonths: Math.round(opts.explicitCashFlows.length * monthsPerPeriod),
        };
    }

    const useProRata = opts.proRataBrokenPeriods !== false;
    const dateInfo = (opts.commencementDate && opts.endDate)
        ? computeLeaseTermFromDates(opts.commencementDate, opts.endDate, periodsPerYear)
        : null;

    const extPeriods = (opts.extensionReasonablyCertain && opts.extensionMonths)
        ? Math.max(0, Math.round(opts.extensionMonths / monthsPerPeriod))
        : 0;

    const basePeriods = dateInfo
        ? dateInfo.totalPeriods
        : computeTotalPeriods(opts.termMonths, periodsPerYear);
    const totalPeriods = Math.max(1, basePeriods + extPeriods);
    const effectiveTermMonths = dateInfo
        ? dateInfo.termMonths + (opts.extensionReasonablyCertain && opts.extensionMonths ? opts.extensionMonths : 0)
        : opts.termMonths + (opts.extensionReasonablyCertain && opts.extensionMonths ? opts.extensionMonths : 0);

    // Build periodStartDates array when endDate is provided (extending past endDate if needed)
    let periodStartDates: string[] | undefined;
    if (dateInfo) {
        periodStartDates = [...dateInfo.periodStartDates];
        const mppInt = Math.round(monthsPerPeriod);
        while (periodStartDates.length < totalPeriods) {
            const lastStart = parseIsoDateUTC(periodStartDates[periodStartDates.length - 1]);
            periodStartDates.push(formatIsoDateUTC(addMonthsSafe(lastStart, mppInt)));
        }
    }

    const rentFree = Math.max(0, opts.rentFreePeriods || 0);
    const nonLeaseDed = opts.combineNonLeaseComponents ? 0 : Math.max(0, opts.nonLeaseComponent || 0);
    const gstMultiplier = new Decimal(1).plus(new Decimal(opts.nonRecoverableGstRate || 0).dividedBy(100));

    const flows: number[] = [];

    if (opts.rentSlabs && opts.rentSlabs.length > 0) {
        const normalizedSlabs = opts.rentSlabs
            .map(s => ({
                fromDate: normalizeDateToIso(s.fromDate),
                toDate: s.toDate ? normalizeDateToIso(s.toDate) : undefined,
                amount: Number(s.amount) || 0,
                label: s.label,
            }))
            .sort((a, b) => a.fromDate.localeCompare(b.fromDate));

        // Auto-close any open-ended slab before the next slab's fromDate so Slabs 2..N are never shadowed
        for (let sIdx = 0; sIdx < normalizedSlabs.length - 1; sIdx++) {
            if (!normalizedSlabs[sIdx].toDate) {
                const nextStart = parseIsoDateUTC(normalizedSlabs[sIdx + 1].fromDate);
                normalizedSlabs[sIdx].toDate = formatIsoDateUTC(addDaysUTC(nextStart, -1));
            }
        }

        const baseStartDate = parseIsoDateUTC(opts.commencementDate || new Date().toISOString());
        const mppInt = Math.round(monthsPerPeriod);

        for (let i = 0; i < totalPeriods; i++) {
            if (i < rentFree) {
                flows.push(0);
                continue;
            }
            const periodStartIso = periodStartDates
                ? periodStartDates[i]
                : formatIsoDateUTC(addMonthsSafe(baseStartDate, mppInt * i));

            let matchedSlab = normalizedSlabs.find(
                s => periodStartIso >= s.fromDate && (!s.toDate || periodStartIso <= s.toDate)
            );
            if (!matchedSlab) {
                matchedSlab = periodStartIso < normalizedSlabs[0].fromDate
                    ? normalizedSlabs[0]
                    : normalizedSlabs[normalizedSlabs.length - 1];
            }

            let periodRent = new Decimal(matchedSlab.amount);

            if (useProRata && dateInfo && !periodRent.isZero()) {
                if (i === 0 && dateInfo.firstPeriodFraction < 1) {
                    periodRent = periodRent.times(dateInfo.firstPeriodFraction);
                } else if (i === basePeriods - 1 && dateInfo.lastPeriodFraction < 1) {
                    periodRent = periodRent.times(dateInfo.lastPeriodFraction);
                }
            }

            if (periodRent.greaterThan(0)) {
                periodRent = Decimal.max(0, periodRent.minus(nonLeaseDed)).times(gstMultiplier);
            }
            flows.push(periodRent.toDecimalPlaces(4).toNumber());
        }
    } else {
        const escRate = (opts.escalationRate || 0) / 100;
        const escFixed = opts.escalationFixedAmount || 0;
        const escFreqPeriods = Math.max(1, Math.round((opts.escalationFrequencyMonths || 12) / monthsPerPeriod));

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

            if (useProRata && dateInfo && !periodRent.isZero()) {
                if (i === 0 && dateInfo.firstPeriodFraction < 1) {
                    periodRent = periodRent.times(dateInfo.firstPeriodFraction);
                } else if (i === basePeriods - 1 && dateInfo.lastPeriodFraction < 1) {
                    periodRent = periodRent.times(dateInfo.lastPeriodFraction);
                }
            }

            // Subtract separated non-lease component (cannot go below 0)
            periodRent = Decimal.max(0, periodRent.minus(nonLeaseDed));
            // Apply non-recoverable GST if applicable
            periodRent = periodRent.times(gstMultiplier);
            flows.push(periodRent.toDecimalPlaces(4).toNumber());
        }
    }

    // Advance rent adjusted in final K periods (cash outflow becomes 0; amount returned to capitalize as prepaid ROU)
    let advanceAdjustedAmount = 0;
    if (opts.advanceAdjustedPeriods && opts.advanceAdjustedPeriods > 0 && flows.length > 0) {
        const count = Math.min(flows.length, Math.max(0, opts.advanceAdjustedPeriods));
        let adjTotal = new Decimal(0);
        for (let i = flows.length - count; i < flows.length; i++) {
            adjTotal = adjTotal.plus(flows[i]);
            flows[i] = 0;
        }
        advanceAdjustedAmount = adjTotal.toDecimalPlaces(4).toNumber();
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

    return {
        flows,
        periodStartDates,
        advanceAdjustedAmount,
        effectiveTermMonths,
    };
}

/**
 * Generates the exact per-period lease payment cash flow array under Ind AS 116.27,
 * handling rent-free periods, escalations, date-wise rent slabs, broken periods,
 * non-lease component separation, blocked GST/VAT, advance adjustments, purchase options,
 * RVG, and reasonably certain extensions.
 */
export function buildLeaseCashFlows(opts: CashFlowBuilderOptions): number[] {
    return buildLeaseCashFlowsDetailed(opts).flows;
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
    endDate?: string;
    possessionDate?: string;
    rentSlabs?: RentSlabInput[];
    advanceAdjustedPeriods: number;
    proRataBrokenPeriods: boolean;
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
    const monthlyPayment = Number(body.monthlyPayment) || 0;
    const discountRate = body.initialDiscountRate != null ? Number(body.initialDiscountRate) : (body.discountRate != null ? Number(body.discountRate) : 5.0);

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
    const rawCommencement = body.commencementDate ? normalizeDateToIso(body.commencementDate) : formatIsoDateUTC(new Date());
    const rawEndDate = body.endDate ? normalizeDateToIso(body.endDate) : undefined;
    const rawPossessionDate = body.possessionDate ? normalizeDateToIso(body.possessionDate) : undefined;

    let rentSlabs: RentSlabInput[] | undefined = Array.isArray(body.rentSlabs) && body.rentSlabs.length > 0
        ? body.rentSlabs.map((s: any) => ({
            fromDate: normalizeDateToIso(s.fromDate),
            toDate: s.toDate ? normalizeDateToIso(s.toDate) : undefined,
            amount: Number(s.amount) || 0,
            label: s.label ? String(s.label) : undefined,
        }))
        : undefined;

    let commencementDate = rawCommencement;
    let rentFreePeriods = Number(body.rentFreePeriods) || 0;

    // Ind AS 116.B43: If possession/fit-out started before rent commencement, ROU depreciation starts on possessionDate
    if (rawPossessionDate && parseIsoDateUTC(rawPossessionDate) < parseIsoDateUTC(rawCommencement)) {
        const possDateObj = parseIsoDateUTC(rawPossessionDate);
        const commDateObj = parseIsoDateUTC(rawCommencement);
        const dayBeforeComm = new Date(Date.UTC(commDateObj.getUTCFullYear(), commDateObj.getUTCMonth(), commDateObj.getUTCDate() - 1));
        if (rentSlabs && rentSlabs.length > 0) {
            const firstFrom = rentSlabs.map(s => s.fromDate).sort()[0];
            if (rawPossessionDate < firstFrom) {
                rentSlabs = [
                    {
                        fromDate: rawPossessionDate,
                        toDate: formatIsoDateUTC(dayBeforeComm),
                        amount: 0,
                        label: 'Fit-out / Rent-Free Possession',
                    },
                    ...rentSlabs,
                ];
            }
        } else {
            const fitOutPeriods = computeElapsedPeriods(possDateObj, commDateObj, periodsPerYear);
            if (fitOutPeriods > 0) {
                rentFreePeriods += fitOutPeriods;
            }
        }
        commencementDate = rawPossessionDate;
    }

    let termMonths = Number(body.leaseTermMonths ?? body.termMonths) || 36;
    if (rawEndDate && parseIsoDateUTC(rawEndDate) >= parseIsoDateUTC(commencementDate)) {
        termMonths = computeLeaseTermFromDates(commencementDate, rawEndDate, periodsPerYear).termMonths;
    }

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
        endDate: rawEndDate,
        possessionDate: rawPossessionDate,
        rentSlabs,
        advanceAdjustedPeriods: Number(body.advanceAdjustedPeriods) || 0,
        proRataBrokenPeriods: body.proRataBrokenPeriods !== false,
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
        rentFreePeriods,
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
