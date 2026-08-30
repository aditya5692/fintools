import Decimal from 'decimal.js';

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
}

/**
 * Generates an IFRS 16 compliant Amortization Schedule (Effective Interest Method).
 * 
 * @param initialLiability The starting present value of the lease
 * @param initialRou The starting Right-of-Use asset value
 * @param cashFlows Array of periodic lease payments (assuming payments in arrears for base logic)
 * @param annualDiscountRate The Incremental Borrowing Rate (IBR)
 * @param periodsPerYear Number of periods in a year (e.g., 12 for monthly)
 */
export function generateAmortizationSchedule(
    initialLiability: Decimal,
    initialRou: Decimal,
    cashFlows: number[],
    annualDiscountRate: number,
    periodsPerYear: number = 12,
    commencementDate: string = new Date().toISOString().split('T')[0],
    paymentTiming: string = 'END',
    ibrType: string = 'ANNUALISED'
): AmortizationRow[] {
    const schedule: AmortizationRow[] = [];
    const totalPeriods = cashFlows.length;

    if (totalPeriods === 0) return schedule;

    const ratePerPeriod = ibrType === 'PERIOD_SPECIFIC'
        ? new Decimal(annualDiscountRate).dividedBy(100)
        : new Decimal(annualDiscountRate).dividedBy(100).dividedBy(periodsPerYear);
    const periodicDepreciation = initialRou.dividedBy(totalPeriods);

    let currentLiability = new Decimal(initialLiability);
    let currentRou = new Decimal(initialRou);
    let currentDate = new Date(commencementDate);

    cashFlows.forEach((payment, index) => {
        const period = index + 1;
        const paymentDec = new Decimal(payment);

        // Calculate date for this period (assuming payment in arrears, date is end of period)
        const periodDate = new Date(currentDate);
        periodDate.setMonth(periodDate.getMonth() + (12 / periodsPerYear));
        const formattedDate = periodDate.toISOString().split('T')[0];

        // Advance current date for next iteration calculation
        currentDate = new Date(periodDate);

        // -- LEASE LIABILITY CALCULATION (Effective Interest Method) --

        let interestExpense: Decimal;
        if (paymentTiming === 'BEGINNING') {
            const liabilityAfterPayment = currentLiability.minus(paymentDec);
            const principalForInterest = liabilityAfterPayment.isNegative() ? new Decimal(0) : liabilityAfterPayment;
            interestExpense = principalForInterest.times(ratePerPeriod).toDecimalPlaces(4);
        } else if (paymentTiming === 'MID') {
            const approxPrincipal = currentLiability.minus(paymentDec.dividedBy(2));
            const principalForInterest = approxPrincipal.isNegative() ? new Decimal(0) : approxPrincipal;
            interestExpense = principalForInterest.times(ratePerPeriod).toDecimalPlaces(4);
        } else {
            interestExpense = currentLiability.times(ratePerPeriod).toDecimalPlaces(4);
        }

        // Principal reduction is the cash payment minus the interest expense
        const principalReduction = paymentDec.minus(interestExpense).toDecimalPlaces(4);

        // Closing liability is reduced by the principal reduction
        const closingLiability = currentLiability.minus(principalReduction).toDecimalPlaces(4);

        // -- ROU ASSET AMORTIZATION (Straight Line Method) --
        const closingRou = currentRou.minus(periodicDepreciation).toDecimalPlaces(4);

        schedule.push({
            period,
            date: formattedDate,
            openingLiability: currentLiability.toDecimalPlaces(4),
            payment: paymentDec.toDecimalPlaces(4),
            interestExpense,
            principalReduction,
            closingLiability,
            openingRou: currentRou.toDecimalPlaces(4),
            depreciationExpense: periodicDepreciation.toDecimalPlaces(4),
            closingRou
        });

        currentLiability = closingLiability;
        currentRou = closingRou;
    });

    // Handle rounding differences in the final period to ensure liability array bottoms out to exactly 0.
    if (schedule.length > 0) {
        const lastPeriod = schedule[schedule.length - 1];

        // If there's a tiny fractional remainder in the liability
        const liabilityRemainder = lastPeriod.closingLiability.toNumber();
        if (Math.abs(liabilityRemainder) > 0 && Math.abs(liabilityRemainder) < 5) {
            lastPeriod.principalReduction = lastPeriod.principalReduction.plus(lastPeriod.closingLiability);
            lastPeriod.interestExpense = lastPeriod.payment.minus(lastPeriod.principalReduction);
            lastPeriod.closingLiability = new Decimal(0);
        }

        // If there's a tiny fractional remainder in ROU
        const rouRemainder = lastPeriod.closingRou.toNumber();
        if (Math.abs(rouRemainder) > 0 && Math.abs(rouRemainder) < 1) {
            lastPeriod.depreciationExpense = lastPeriod.depreciationExpense.plus(lastPeriod.closingRou);
            lastPeriod.closingRou = new Decimal(0);
        }
    }

    return schedule;
}
