import Decimal from 'decimal.js';

/**
 * Calculates the Present Value (PV) of a series of future cash flows.
 * Under IFRS 16, this represents the initial measurement of the Lease Liability.
 * 
 * @param cashFlows Array of payment amounts (e.g., [10000, 10000, 10000]) for each period
 * @param annualDiscountRate The Incremental Borrowing Rate (IBR) as a percentage (e.g., 5.0 for 5%)
 * @param periodsPerYear Number of periods in a year (e.g., 12 for monthly payments, 1 for annual)
 * @returns The present value rounded to 4 decimal places
 */
export function calculatePresentValue(
  cashFlows: number[],
  annualDiscountRate: number,
  periodsPerYear: number = 12,
  paymentTiming: string = 'END',
  ibrType: string = 'ANNUALISED'
): Decimal {
  if (cashFlows.length === 0) return new Decimal(0);
  if (annualDiscountRate === 0) {
    return cashFlows.reduce((sum, cf) => sum.plus(cf), new Decimal(0)).toDecimalPlaces(4);
  }

  const ratePerPeriod = ibrType === 'PERIOD_SPECIFIC'
    ? new Decimal(annualDiscountRate).dividedBy(100)
    : new Decimal(annualDiscountRate).dividedBy(100).dividedBy(periodsPerYear);

  let presentValue = new Decimal(0);

  cashFlows.forEach((payment, index) => {
    let n: number;
    if (paymentTiming === 'BEGINNING') {
      n = index;
    } else if (paymentTiming === 'MID') {
      n = index + 0.5;
    } else {
      n = index + 1;
    }

    const discountFactor = new Decimal(1).plus(ratePerPeriod).pow(n);
    const pvForPeriod = new Decimal(payment).dividedBy(discountFactor);
    presentValue = presentValue.plus(pvForPeriod);
  });

  return presentValue.toDecimalPlaces(4);
}

/**
 * Calculates the Initial Right-of-Use (ROU) Asset.
 * ROU = Lease Liability + Initial Direct Costs + Prepays - Lease Incentives Received + Restoration Costs
 */
export function calculateInitialROU(
  leaseLiability: Decimal,
  initialDirectCosts: number = 0,
  prepaidLeasePayments: number = 0,
  leaseIncentivesReceived: number = 0,
  estimatedRestorationCosts: number = 0
): Decimal {
  return leaseLiability
    .plus(initialDirectCosts)
    .plus(prepaidLeasePayments)
    .minus(leaseIncentivesReceived)
    .plus(estimatedRestorationCosts)
    .toDecimalPlaces(4);
}

/**
 * Calculates the Fair Value (Present Value) of a Security Deposit.
 * Under Ind AS 109, refundable security deposits must be discounted to PV.
 * The difference between nominal value and PV is treated as Prepaid Rent under Ind AS 116.
 * 
 * @param nominalDeposit The actual amount paid as deposit
 * @param annualDiscountRate The discount rate (IBR)
 * @param totalPeriods Total number of periods the deposit is held (usually lease term)
 * @param periodsPerYear Number of periods in a year
 * @returns Object containing the pv (Fair Value) and prepaidRent
 */
export function calculateSecurityDepositUnwinding(
  nominalDeposit: number,
  annualDiscountRate: number,
  totalPeriods: number,
  periodsPerYear: number = 12
): { pv: Decimal; prepaidRent: Decimal } {
  if (nominalDeposit === 0) return { pv: new Decimal(0), prepaidRent: new Decimal(0) };
  if (annualDiscountRate === 0) return { pv: new Decimal(nominalDeposit), prepaidRent: new Decimal(0) };

  const ratePerPeriod = new Decimal(annualDiscountRate).dividedBy(100).dividedBy(periodsPerYear);
  const discountFactor = new Decimal(1).plus(ratePerPeriod).pow(totalPeriods);
  const pv = new Decimal(nominalDeposit).dividedBy(discountFactor).toDecimalPlaces(4);
  const prepaidRent = new Decimal(nominalDeposit).minus(pv).toDecimalPlaces(4);

  return { pv, prepaidRent };
}

/**
 * Calculates the remeasurement for a Lease Modification (e.g. Term Extension, Change in payments).
 * Day 2 Accounting: Recalculates remaining cash flows using a revised discount rate.
 * The adjustment (Delta) is uniformly applied to both Lease Liability and ROU Asset.
 * 
 * @param carryingLiability Current Liability balance exactly at `effectiveDate`
 * @param remainingCashFlows Array of remaining + new future payments from `effectiveDate`
 * @param revisedAnnualDiscountRate The new IBR as of `effectiveDate`
 * @param periodsPerYear Usually 12
 * @returns { newLiability: Decimal, deltaAdjustment: Decimal }
 */
export function calculateTermExtension(
  carryingLiability: Decimal | number,
  remainingCashFlows: number[],
  revisedAnnualDiscountRate: number,
  periodsPerYear: number = 12
): { newLiability: Decimal; deltaAdjustment: Decimal } {
  const newLiability = calculatePresentValue(remainingCashFlows, revisedAnnualDiscountRate, periodsPerYear);
  const oldLiabValue = new Decimal(carryingLiability);
  const deltaAdjustment = newLiability.minus(oldLiabValue).toDecimalPlaces(4);

  return { newLiability, deltaAdjustment };
}

/**
 * Calculates an Early Termination or Partial Scope Decrease.
 * For a full termination: remaining asset/liability are written off to 0, difference goes to P&L.
 * For a partial termination: proportion is applied to reduce both, difference goes to P&L.
 * 
 * @param carryingLiability Liability balance exactly at `effectiveDate`
 * @param carryingRouAsset ROU balance exactly at `effectiveDate`
 * @param terminationPercentage Value between 0 and 100 (100 = full termination, 40 = surrender 40% area)
 * @param terminationPenalty Any cash paid for termination (increases loss)
 * @returns { liabilityWriteOff, rouWriteOff, gainLossOnTermination }
 */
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

  // Gain/Loss = (Liability written off) - (ROU written off) - (Termination penalty paid)
  // Positive result = Gain in P&L. Negative result = Loss in P&L.
  const gainLossOnTermination = liabilityWriteOff.minus(rouWriteOff).minus(penalty).toDecimalPlaces(4);

  return {
    liabilityWriteOff,
    rouWriteOff,
    gainLossOnTermination
  };
}
