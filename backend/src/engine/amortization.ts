import Decimal from 'decimal.js';
import {
    computePeriodicRate,
    addMonthsSafe,
    addDaysUTC,
    parseIsoDateUTC,
    formatIsoDateUTC,
    getPaymentTimingFraction,
    daysBetween,
    computeDayCountFraction,
    DayCountConvention,
} from '../helpers';

export interface AmortizationRow {
    period: number;
    date: string;
    openingLiability: Decimal;
    payment: Decimal;
    interestExpense: Decimal;
    principalReduction: Decimal;
    closingLiability: Decimal;
    openingRou: Decimal;
    depreciationExpense: Decimal;
    closingRou: Decimal;
    isExemptExpense?: boolean;
    straightLineExpense?: Decimal;
    exchangeDifference?: Decimal;
}

export interface ScheduleOptions {
    paymentDayOfMonth?: number | null;
    /**
     * Ind AS 116.32: If ownership transfers at end of lease or purchase option is reasonably
     * certain, ROU asset is depreciated over the underlying asset's useful life (in periods)
     * rather than the lease term.
     */
    usefulLifePeriods?: number | null;
    /**
     * When true (Ind AS 116.26), `initialLiability` already excludes the commencement-date
     * advance payment `cashFlows[0]` (which was capitalized directly into `initialRou` per para 24(b)).
     */
    commencementPaymentExcludedFromLiability?: boolean;
    /**
     * For Short-Term or Low-Value Exempt Leases (Ind AS 116.5–6): recognizes straight-line
     * lease expense with zero Liability and zero ROU Asset.
     */
    isExempt?: boolean;
    /**
     * Optional exact period start dates ('YYYY-MM-DD') computed from inclusive start/end dates
     * (handles mid-month move-ins and broken stub periods accurately).
     */
    periodStartDates?: string[];
}

/**
 * Generates an Ind AS 116 / IFRS 16 compliant Amortization Schedule:
 * - Effective Interest Method for Lease Liability (exact two-stage compounding for MID & CUSTOM)
 * - Straight-line depreciation for ROU Asset (respecting Ind AS 116.32 useful-life override)
 * - Accurate period dating for BEGINNING (commencementDate) vs END/MID (end of period)
 * - Short-term / low-value straight-line expense schedules when exempt
 */
export function generateAmortizationSchedule(
    initialLiability: Decimal,
    initialRou: Decimal,
    cashFlows: number[],
    annualDiscountRate: number,
    periodsPerYear: number = 12,
    commencementDate: string = new Date().toISOString().split('T')[0],
    paymentTiming: string = 'END',
    ibrType: string = 'ANNUALISED',
    options: ScheduleOptions = {}
): AmortizationRow[] {
    const schedule: AmortizationRow[] = [];
    const totalPeriods = cashFlows.length;

    if (totalPeriods === 0) return schedule;

    const baseDate = parseIsoDateUTC(commencementDate);
    const monthsPerPeriod = Math.round(12 / periodsPerYear);

    // ── Exempt Lease Path (Ind AS 116.5–6: Short-Term or Low-Value) ──────────
    if (options.isExempt) {
        const totalPayments = cashFlows.reduce((s, cf) => s.plus(cf), new Decimal(0));
        const straightLineExp = totalPayments.dividedBy(totalPeriods).toDecimalPlaces(4);

        cashFlows.forEach((payment, index) => {
            const period = index + 1;
            let formattedDate: string;
            if (options.periodStartDates && options.periodStartDates[index]) {
                if (paymentTiming === 'BEGINNING') {
                    formattedDate = options.periodStartDates[index];
                } else if (index + 1 < options.periodStartDates.length) {
                    formattedDate = formatIsoDateUTC(addDaysUTC(parseIsoDateUTC(options.periodStartDates[index + 1]), -1));
                } else {
                    formattedDate = formatIsoDateUTC(
                        addDaysUTC(addMonthsSafe(parseIsoDateUTC(options.periodStartDates[index]), monthsPerPeriod), -1)
                    );
                }
            } else {
                const periodDate =
                    paymentTiming === 'BEGINNING'
                        ? addMonthsSafe(baseDate, monthsPerPeriod * index)
                        : addDaysUTC(addMonthsSafe(baseDate, monthsPerPeriod * period), -1);
                formattedDate = formatIsoDateUTC(periodDate);
            }
            schedule.push({
                period,
                date: formattedDate,
                openingLiability: new Decimal(0),
                payment: new Decimal(payment).toDecimalPlaces(4),
                interestExpense: new Decimal(0),
                principalReduction: new Decimal(0),
                closingLiability: new Decimal(0),
                openingRou: new Decimal(0),
                depreciationExpense: new Decimal(0),
                closingRou: new Decimal(0),
                isExemptExpense: true,
                straightLineExpense: straightLineExp,
            });
        });
        return schedule;
    }

    const ratePerPeriod = computePeriodicRate(annualDiscountRate, periodsPerYear, ibrType);
    const timingFraction = getPaymentTimingFraction(paymentTiming, options.paymentDayOfMonth);

    // Ind AS 116.32: Depreciate over useful life if ownership transfers or purchase option is reasonably certain
    const depreciationPeriods =
        options.usefulLifePeriods && options.usefulLifePeriods > 0
            ? options.usefulLifePeriods
            : totalPeriods;
    const periodicDepreciation = initialRou.dividedBy(depreciationPeriods);

    // Exact two-stage compound rates for intra-period payments (MID / CUSTOM)
    const isIntraPeriod = paymentTiming === 'MID' || (paymentTiming === 'CUSTOM' && timingFraction > 0 && timingFraction < 1);
    const prePaymentRate = isIntraPeriod
        ? new Decimal(1).plus(ratePerPeriod).pow(timingFraction).minus(1)
        : new Decimal(0);
    const postPaymentRate = isIntraPeriod
        ? new Decimal(1).plus(ratePerPeriod).pow(1 - timingFraction).minus(1)
        : new Decimal(0);

    let currentLiability = new Decimal(initialLiability);
    let currentRou = new Decimal(initialRou);

    cashFlows.forEach((payment, index) => {
        const period = index + 1;
        const paymentDec = new Decimal(payment);

        // Date convention:
        //   BEGINNING -> payment due at start of period (Period 1 = commencementDate, e.g. 01-04-2025)
        //   END/MID/CUSTOM -> inclusive end date of the period (next period start - 1 day, e.g. 30-04-2025)
        //   so the first period month (e.g. April 2025) is never skipped and FY cut-offs align cleanly (31-03-2026).
        let formattedDate: string;
        if (options.periodStartDates && options.periodStartDates[index]) {
            if (paymentTiming === 'BEGINNING') {
                formattedDate = options.periodStartDates[index];
            } else if (index + 1 < options.periodStartDates.length) {
                formattedDate = formatIsoDateUTC(addDaysUTC(parseIsoDateUTC(options.periodStartDates[index + 1]), -1));
            } else {
                formattedDate = formatIsoDateUTC(
                    addDaysUTC(addMonthsSafe(parseIsoDateUTC(options.periodStartDates[index]), monthsPerPeriod), -1)
                );
            }
        } else {
            const periodDate =
                paymentTiming === 'BEGINNING'
                    ? addMonthsSafe(baseDate, monthsPerPeriod * index)
                    : addDaysUTC(addMonthsSafe(baseDate, monthsPerPeriod * period), -1);
            formattedDate = formatIsoDateUTC(periodDate);
        }

        let interestExpense: Decimal;
        let liabilityPayment = paymentDec;

        if (paymentTiming === 'BEGINNING') {
            if (options.commencementPaymentExcludedFromLiability && index === 0) {
                // Ind AS 116.26: Period 1 advance payment was paid at commencement (capitalized to ROU, NOT in liability).
                // Liability accrues interest over Period 1 on the opening unpaid liability balance;
                // no cash payment is deducted from liability in Period 1.
                liabilityPayment = new Decimal(0);
                interestExpense = currentLiability.times(ratePerPeriod).toDecimalPlaces(4);
            } else if (options.commencementPaymentExcludedFromLiability) {
                // Subsequent periods (index >= 1): payment at start of period reduces opening liability,
                // then interest accrues on remaining balance for the period (except final period where closing = 0).
                const afterPay = currentLiability.minus(paymentDec);
                const principalForInterest = afterPay.isNegative() ? new Decimal(0) : afterPay;
                interestExpense = principalForInterest.times(ratePerPeriod).toDecimalPlaces(4);
            } else {
                // Legacy annuity-due mode where Day-0 payment is inside initialLiability:
                const liabilityAfterPayment = currentLiability.minus(paymentDec);
                const principalForInterest = liabilityAfterPayment.isNegative() ? new Decimal(0) : liabilityAfterPayment;
                interestExpense = principalForInterest.times(ratePerPeriod).toDecimalPlaces(4);
            }
        } else if (isIntraPeriod) {
            // Exact two-stage compound interest for MID (f=0.5) and CUSTOM day (0 < f < 1):
            // 1. Accrue from start of period to payment date: L * ((1+r)^f - 1)
            // 2. Deduct payment at t = f
            // 3. Accrue remaining balance from payment date to period end: L_after * ((1+r)^(1-f) - 1)
            const firstHalfInterest = currentLiability.times(prePaymentRate);
            const balanceAtPayment = currentLiability.plus(firstHalfInterest);
            const balanceAfterPayment = balanceAtPayment.minus(paymentDec);
            const secondHalfInterest = balanceAfterPayment.times(postPaymentRate);
            interestExpense = firstHalfInterest.plus(secondHalfInterest).toDecimalPlaces(4);
        } else {
            // Ordinary annuity (END / arrears): interest accrues on full opening balance
            interestExpense = currentLiability.times(ratePerPeriod).toDecimalPlaces(4);
        }

        // Closing Liability = Opening Liability + Interest Expense - Liability Payment (Ind AS 116.36).
        // Principal Repaid is always non-negative (>= 0): during rent-free months (payment = 0) or
        // Day-0 Advance Period 1 (liabilityPayment = 0, advance capitalized to ROU per Ind AS 116.26),
        // accrued interest capitalises into Closing Liability and Principal Repaid is 0 (never negative).
        const closingLiability = currentLiability.plus(interestExpense).minus(liabilityPayment).toDecimalPlaces(4);
        const rawPrincipal = liabilityPayment.minus(interestExpense);
        const principalReduction = (rawPrincipal.greaterThan(0) ? rawPrincipal : new Decimal(0)).toDecimalPlaces(4);

        // ROU straight-line depreciation (capped so closing ROU never goes negative)
        const depThisPeriod = Decimal.min(currentRou, periodicDepreciation).toDecimalPlaces(4);
        const closingRou = currentRou.minus(depThisPeriod).toDecimalPlaces(4);

        schedule.push({
            period,
            date: formattedDate,
            openingLiability: currentLiability.toDecimalPlaces(4),
            payment: paymentDec.toDecimalPlaces(4),
            interestExpense,
            principalReduction,
            closingLiability,
            openingRou: currentRou.toDecimalPlaces(4),
            depreciationExpense: depThisPeriod,
            closingRou,
        });

        currentLiability = closingLiability;
        currentRou = closingRou;
    });

    // Final-period rounding true-up (tight tolerance < 0.05 to absorb multi-period 4dp rounding without masking real math bugs)
    if (schedule.length > 0) {
        const lastPeriod = schedule[schedule.length - 1];

        const liabilityRemainder = lastPeriod.closingLiability;
        if (!liabilityRemainder.isZero() && liabilityRemainder.abs().lessThan(new Decimal('0.05'))) {
            const adjustedPrincipal = lastPeriod.principalReduction.plus(liabilityRemainder).toDecimalPlaces(4);
            lastPeriod.principalReduction = adjustedPrincipal.greaterThan(0) ? adjustedPrincipal : new Decimal(0);
            // Keep interest non-negative for BEGINNING final period where closing balance is already paid off
            const adjustedInterest = lastPeriod.interestExpense.minus(liabilityRemainder).toDecimalPlaces(4);
            if (adjustedInterest.greaterThanOrEqualTo(0)) {
                lastPeriod.interestExpense = adjustedInterest;
            }
            lastPeriod.closingLiability = new Decimal(0);
        }

        // Only true-up ROU to 0 when depreciation period equals lease term
        if (depreciationPeriods === totalPeriods) {
            const rouRemainder = lastPeriod.closingRou;
            if (!rouRemainder.isZero() && rouRemainder.abs().lessThan(new Decimal('0.05'))) {
                lastPeriod.depreciationExpense = lastPeriod.depreciationExpense.plus(rouRemainder).toDecimalPlaces(4);
                lastPeriod.closingRou = new Decimal(0);
            }
        }
    }

    return schedule;
}

// ─── Calendar-Month / Broken-Period Pro-Rata Accrual Engine ──────────────────

export interface CalendarAccrualRow {
    month: string;              // 'YYYY-MM'
    periodStart: string;        // 'YYYY-MM-DD'
    periodEnd: string;          // 'YYYY-MM-DD'
    daysInSlice: number;
    openingLiability: Decimal;
    payment: Decimal;
    accruedInterest: Decimal;
    closingLiability: Decimal;
    openingRou: Decimal;
    depreciation: Decimal;
    closingRou: Decimal;
}

/**
 * Generates exact calendar-month-end accrual slices for mid-month commencements
 * (e.g., commencement 2026-03-15 -> slice 1 is 2026-03-15 to 2026-03-31 so FY 2025-26
 * captures exact 17-day interest & depreciation under Ind AS 116 / Ind AS 34).
 */
export function generateCalendarMonthlyAccrualSchedule(
    initialLiability: Decimal,
    initialRou: Decimal,
    cashFlows: number[],
    annualDiscountRate: number,
    periodsPerYear: number = 12,
    commencementDate: string,
    paymentTiming: string = 'END',
    dayCount: DayCountConvention = 'ACTUAL_365'
): CalendarAccrualRow[] {
    if (cashFlows.length === 0) return [];

    const start = parseIsoDateUTC(commencementDate);
    const monthsPerPeriod = Math.round(12 / periodsPerYear);
    const leaseEnd = addMonthsSafe(start, monthsPerPeriod * cashFlows.length);
    const totalLeaseDays = Math.max(1, daysBetween(start, leaseEnd));
    const annualRateDec = new Decimal(annualDiscountRate).dividedBy(100);

    // Map payment dates -> total payment due on that date
    const paymentByDate = new Map<string, Decimal>();
    cashFlows.forEach((cf, idx) => {
        const payDate =
            paymentTiming === 'BEGINNING'
                ? addMonthsSafe(start, monthsPerPeriod * idx)
                : addMonthsSafe(start, monthsPerPeriod * (idx + 1));
        const key = formatIsoDateUTC(payDate);
        paymentByDate.set(key, (paymentByDate.get(key) || new Decimal(0)).plus(cf));
    });

    const rows: CalendarAccrualRow[] = [];
    let cursor = start;
    let currentLiab = new Decimal(initialLiability);
    let currentRou = new Decimal(initialRou);

    while (cursor < leaseEnd) {
        const y = cursor.getUTCFullYear();
        const m = cursor.getUTCMonth();
        const monthEnd = new Date(Date.UTC(y, m + 1, 0));
        const sliceEnd = monthEnd < leaseEnd ? monthEnd : leaseEnd;
        const sliceEndExclusive = new Date(Date.UTC(sliceEnd.getUTCFullYear(), sliceEnd.getUTCMonth(), sliceEnd.getUTCDate() + 1));
        const nextCursor = sliceEnd < leaseEnd ? sliceEndExclusive : leaseEnd;

        const daysInSlice = Math.max(1, daysBetween(cursor, nextCursor));
        const yearFrac = computeDayCountFraction(cursor, nextCursor, dayCount);

        // Sum any payments falling in [cursor, sliceEnd]
        let slicePayment = new Decimal(0);
        for (const [pDateStr, amt] of paymentByDate.entries()) {
            const pd = parseIsoDateUTC(pDateStr);
            if (pd >= cursor && pd <= sliceEnd) {
                slicePayment = slicePayment.plus(amt);
                paymentByDate.delete(pDateStr);
            }
        }

        // Continuous/compound interest accrual for the exact day-count fraction
        const sliceRate = new Decimal(1).plus(annualRateDec).pow(yearFrac).minus(1);
        const principalBase =
            paymentTiming === 'BEGINNING'
                ? Decimal.max(0, currentLiab.minus(slicePayment))
                : currentLiab;
        const accruedInterest = principalBase.times(sliceRate).toDecimalPlaces(4);
        const closingLiab = Decimal.max(0, currentLiab.plus(accruedInterest).minus(slicePayment)).toDecimalPlaces(4);

        const sliceDep =
            nextCursor >= leaseEnd
                ? currentRou.toDecimalPlaces(4)
                : initialRou.times(daysInSlice).dividedBy(totalLeaseDays).toDecimalPlaces(4);
        const closingRou = Decimal.max(0, currentRou.minus(sliceDep)).toDecimalPlaces(4);

        rows.push({
            month: `${y}-${String(m + 1).padStart(2, '0')}`,
            periodStart: formatIsoDateUTC(cursor),
            periodEnd: formatIsoDateUTC(sliceEnd),
            daysInSlice,
            openingLiability: currentLiab.toDecimalPlaces(4),
            payment: slicePayment.toDecimalPlaces(4),
            accruedInterest,
            closingLiability: closingLiab,
            openingRou: currentRou.toDecimalPlaces(4),
            depreciation: sliceDep,
            closingRou,
        });

        currentLiab = closingLiab;
        currentRou = closingRou;
        cursor = nextCursor;
    }

    return rows;
}
