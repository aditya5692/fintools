import Decimal from 'decimal.js';
import { AmortizationRow } from './amortization';
import { SecurityDepositRow, RestorationProvisionRow } from './leaseMath';

// ─── Ind AS 21 / IAS 21 Multi-Currency FX Engine ─────────────────────────────

export interface FxRatePoint {
    period: number;
    averageRate: number;    // For P&L Interest Expense & Payments
    closingRate: number;    // For Balance Sheet monetary Lease Liability retranslation
}

export interface FxTranslatedScheduleRow {
    period: number;
    date: string;
    // Functional currency (e.g. INR)
    openingLiabilityFC: Decimal;
    paymentFC: Decimal;
    interestExpenseFC: Decimal;
    fxGainLossPnlFC: Decimal;        // Positive = FX Gain, Negative = FX Loss (Ind AS 21.28)
    closingLiabilityFC: Decimal;
    // Non-monetary ROU Asset locked at historical commencement spot rate (Ind AS 21.23(b))
    openingRouFC: Decimal;
    depreciationExpenseFC: Decimal;
    closingRouFC: Decimal;
    closingFxRate: number;
}

/**
 * Translates a foreign-currency lease schedule into the entity's functional currency
 * strictly following Ind AS 21 / IAS 21:
 * - Lease Liability (Monetary item): Closing balance retranslated at closing spot rate;
 *   exchange difference recognized in P&L (`fxGainLossPnlFC`, positive = Gain, negative = Loss).
 * - ROU Asset (Non-monetary item): Carried and depreciated strictly at historical
 *   commencement spot rate (`commencementFxRate`) — NEVER retranslated!
 */
export function translateScheduleWithFX(
    schedule: AmortizationRow[],
    commencementFxRate: number,
    fxRates: FxRatePoint[]
): {
    rows: FxTranslatedScheduleRow[];
    totalFxGainLossFC: Decimal;
} {
    const rateByPeriod = new Map<number, FxRatePoint>();
    fxRates.forEach(r => rateByPeriod.set(r.period, r));

    const histRate = new Decimal(commencementFxRate);
    let prevClosingRate = histRate;
    let totalFx = new Decimal(0);
    const rows: FxTranslatedScheduleRow[] = [];

    for (const row of schedule) {
        const fx = rateByPeriod.get(row.period);
        const avgRate = new Decimal(fx?.averageRate ?? prevClosingRate);
        const closeRate = new Decimal(fx?.closingRate ?? prevClosingRate);

        const openingLiabFC = row.openingLiability.times(prevClosingRate).toDecimalPlaces(4);
        const interestFC = row.interestExpense.times(avgRate).toDecimalPlaces(4);
        const paymentFC = row.payment.times(avgRate).toDecimalPlaces(4);

        const expectedClosingBeforeFx = openingLiabFC.plus(interestFC).minus(paymentFC);
        const retranslatedClosingFC = row.closingLiability.times(closeRate).toDecimalPlaces(4);

        // If liability in FC INCREASED due to FX weakening -> FX Loss (negative);
        // If liability in FC DECREASED due to FX strengthening -> FX Gain (positive).
        const fxGainLossPnlFC = expectedClosingBeforeFx.minus(retranslatedClosingFC).toDecimalPlaces(4);
        totalFx = totalFx.plus(fxGainLossPnlFC);

        // Non-monetary ROU stays at historical spot rate
        const openingRouFC = row.openingRou.times(histRate).toDecimalPlaces(4);
        const depFC = row.depreciationExpense.times(histRate).toDecimalPlaces(4);
        const closingRouFC = row.closingRou.times(histRate).toDecimalPlaces(4);

        rows.push({
            period: row.period,
            date: row.date,
            openingLiabilityFC: openingLiabFC,
            paymentFC,
            interestExpenseFC: interestFC,
            fxGainLossPnlFC,
            closingLiabilityFC: retranslatedClosingFC,
            openingRouFC,
            depreciationExpenseFC: depFC,
            closingRouFC,
            closingFxRate: closeRate.toNumber(),
        });

        prevClosingRate = closeRate;
    }

    return {
        rows,
        totalFxGainLossFC: totalFx.toDecimalPlaces(4),
    };
}

// ─── Automated GL Journal Entry Generator (Tally / SAP / Zoho / Oracle) ──────

export interface ChartOfAccountsConfig {
    rouAsset: string;
    accumulatedDepreciationRou: string;
    leaseLiability: string;
    interestExpenseLease: string;
    depreciationExpenseRou: string;
    bankOrAccountsPayable: string;
    initialDirectCostsPayable: string;
    leaseIncentivesReceivable: string;
    securityDepositAsset: string;
    interestIncomeDeposit: string;
    restorationProvision: string;
    restorationFinanceCost: string;
    gstInputTaxCredit: string;
    tdsPayable194I: string;
    fxGainLossPnl: string;
    deferredTaxAsset: string;
    deferredTaxLiability: string;
    deferredTaxExpense: string;
}

export const DEFAULT_COA: ChartOfAccountsConfig = {
    rouAsset: '1500 - Right-of-Use Asset',
    accumulatedDepreciationRou: '1505 - Accumulated Depreciation - ROU Asset',
    leaseLiability: '2400 - Lease Liability (Ind AS 116)',
    interestExpenseLease: '6100 - Finance Cost - Interest on Lease Liability',
    depreciationExpenseRou: '6200 - Depreciation Expense - ROU Asset',
    bankOrAccountsPayable: '1010 - Bank / Accounts Payable (Landlord)',
    initialDirectCostsPayable: '1015 - Bank / Stamp Duty & Brokerage Payable',
    leaseIncentivesReceivable: '1020 - Bank / Lease Incentive Received',
    securityDepositAsset: '1350 - Security Deposit (Financial Asset - Ind AS 109)',
    interestIncomeDeposit: '4500 - Finance Income - Security Deposit Unwinding',
    restorationProvision: '2600 - Provision for Restoration (Ind AS 37)',
    restorationFinanceCost: '6110 - Finance Cost - Restoration Provision Unwinding',
    gstInputTaxCredit: '1210 - GST Input Tax Credit Receivable',
    tdsPayable194I: '2210 - TDS Payable u/s 194-I (Rent)',
    fxGainLossPnl: '6300 - Foreign Exchange Gain/(Loss) - Lease Liability',
    deferredTaxAsset: '1700 - Deferred Tax Asset (Ind AS 12)',
    deferredTaxLiability: '2700 - Deferred Tax Liability (Ind AS 12)',
    deferredTaxExpense: '7100 - Deferred Tax Expense / (Income)',
};

export interface GlJournalLine {
    account: string;
    debit: number;
    credit: number;
    narration: string;
}

export interface GlJournalVoucher {
    voucherType: 'INITIAL_RECOGNITION' | 'PERIODIC_ACCRUAL_AND_PAYMENT' | 'DEFERRED_TAX';
    date: string;
    period?: number;
    contractTitle: string;
    lines: GlJournalLine[];
    totalDebit: number;
    totalCredit: number;
    isBalanced: boolean;
}

function finalizeVoucher(
    voucherType: GlJournalVoucher['voucherType'],
    date: string,
    contractTitle: string,
    lines: GlJournalLine[],
    period?: number
): GlJournalVoucher {
    const cleanLines = lines.filter(l => l.debit > 0 || l.credit > 0);
    const totalDebit = cleanLines.reduce((s, l) => s.plus(l.debit), new Decimal(0)).toDecimalPlaces(2).toNumber();
    const totalCredit = cleanLines.reduce((s, l) => s.plus(l.credit), new Decimal(0)).toDecimalPlaces(2).toNumber();
    const isBalanced = Math.abs(totalDebit - totalCredit) <= 0.02;

    return {
        voucherType,
        date,
        ...(period != null ? { period } : {}),
        contractTitle,
        lines: cleanLines,
        totalDebit,
        totalCredit,
        isBalanced,
    };
}

/**
 * Generates a complete, strictly balanced Day-1 Initial Recognition Journal Voucher
 * covering Ind AS 116.24(a)–(d), Ind AS 109 Security Deposit, and Ind AS 37 Restoration Provision.
 */
export function generateInitialRecognitionJournal(params: {
    contractTitle: string;
    commencementDate: string;
    initialLiability: number;
    initialRou: number;
    commencementDatePayment?: number;
    prepaidLeasePayments?: number;
    initialDirectCosts?: number;
    leaseIncentives?: number;
    securityDepositNominal?: number;
    securityDepositPV?: number;
    restorationProvisionPV?: number;
    coa?: Partial<ChartOfAccountsConfig>;
}): GlJournalVoucher {
    const coa = { ...DEFAULT_COA, ...params.coa };
    const lines: GlJournalLine[] = [];

    if (params.initialRou > 0) {
        lines.push({
            account: coa.rouAsset,
            debit: round2(params.initialRou),
            credit: 0,
            narration: `Initial ROU Asset — ${params.contractTitle}`,
        });
    }
    if ((params.securityDepositPV || 0) > 0) {
        lines.push({
            account: coa.securityDepositAsset,
            debit: round2(params.securityDepositPV!),
            credit: 0,
            narration: 'PV of refundable security deposit (Ind AS 109)',
        });
    }
    if ((params.leaseIncentives || 0) > 0) {
        lines.push({
            account: coa.leaseIncentivesReceivable,
            debit: round2(params.leaseIncentives!),
            credit: 0,
            narration: 'Lease incentive received from lessor (Ind AS 116.24(b))',
        });
    }
    if (params.initialLiability > 0) {
        lines.push({
            account: coa.leaseLiability,
            debit: 0,
            credit: round2(params.initialLiability),
            narration: 'PV of unpaid lease payments (Ind AS 116.26)',
        });
    }
    const upfrontBankOutflow =
        (params.commencementDatePayment || 0) +
        (params.prepaidLeasePayments || 0) +
        (params.securityDepositNominal || 0);
    if (upfrontBankOutflow > 0) {
        lines.push({
            account: coa.bankOrAccountsPayable,
            debit: 0,
            credit: round2(upfrontBankOutflow),
            narration: 'Upfront rent / deposit paid at commencement',
        });
    }
    if ((params.initialDirectCosts || 0) > 0) {
        lines.push({
            account: coa.initialDirectCostsPayable,
            debit: 0,
            credit: round2(params.initialDirectCosts!),
            narration: 'Initial direct costs (stamp duty, registration, brokerage)',
        });
    }
    if ((params.restorationProvisionPV || 0) > 0) {
        lines.push({
            account: coa.restorationProvision,
            debit: 0,
            credit: round2(params.restorationProvisionPV!),
            narration: 'PV of estimated dismantling/restoration obligation (Ind AS 37)',
        });
    }

    return finalizeVoucher('INITIAL_RECOGNITION', params.commencementDate, params.contractTitle, lines);
}

/**
 * Generates periodic (monthly/quarterly) balanced GL Journal Vouchers including:
 * - Lease Interest Expense & Principal Repayment
 * - ROU Depreciation Expense
 * - Optional Indian Recoverable GST (Input Credit) & TDS u/s 194-I (10% / 2%)
 * - Ind AS 109 Security Deposit Interest Income unwinding
 * - Ind AS 37 Restoration Provision Finance Cost unwinding
 */
export function generatePeriodicJournals(params: {
    contractTitle: string;
    schedule: AmortizationRow[];
    securityDepositSchedule?: SecurityDepositRow[];
    restorationSchedule?: RestorationProvisionRow[];
    recoverableGstRate?: number; // e.g., 18.0 for 18% recoverable GST
    tdsRate194I?: number;        // e.g., 10.0 for land/building rent TDS u/s 194-I
    coa?: Partial<ChartOfAccountsConfig>;
}): GlJournalVoucher[] {
    const coa = { ...DEFAULT_COA, ...params.coa };
    const gstRate = (params.recoverableGstRate || 0) / 100;
    const tdsRate = (params.tdsRate194I || 0) / 100;

    return params.schedule.map((row, idx) => {
        const lines: GlJournalLine[] = [];
        const interest = round2(row.interestExpense.toNumber());
        const payment = round2(row.payment.toNumber());
        const dep = round2(row.depreciationExpense.toNumber());

        // 1. Lease Liability Interest & Payment
        // Detect Ind AS 116.26 Period 1 Day-0 Advance payment (already settled via Bank in Initial Recognition JE):
        // On Period 1 of a BEGINNING lease, liability accrues interest without deducting payment from liability.
        const isAdvanceDay0Period =
            idx === 0 &&
            payment > 0 &&
            Math.abs(
                row.openingLiability.plus(row.interestExpense).minus(row.closingLiability).toNumber()
            ) < 0.5;

        if (interest > 0) {
            lines.push({
                account: coa.interestExpenseLease,
                debit: interest,
                credit: 0,
                narration: `Interest accretion — Period ${row.period}`,
            });
        }

        if (isAdvanceDay0Period) {
            // Day-0 advance rent was already credited to Bank in Day-1 Initial Recognition JE.
            // Period 1 only accrues interest onto Lease Liability (no duplicate Bank payout).
            if (interest > 0) {
                lines.push({
                    account: coa.leaseLiability,
                    debit: 0,
                    credit: interest,
                    narration: `Period 1 interest accrual (Day-0 advance payment already settled on commencement) — Period ${row.period}`,
                });
            }
        } else if (payment > 0) {
            const gstAmt = round2(payment * gstRate);
            const tdsAmt = round2(payment * tdsRate);
            const netBankPay = round2(payment + gstAmt - tdsAmt);

            // Dr/Cr Lease Liability for principal reduction (payment - interest)
            const netLiabDelta = round2(payment - interest);
            if (netLiabDelta > 0) {
                lines.push({
                    account: coa.leaseLiability,
                    debit: netLiabDelta,
                    credit: 0,
                    narration: `Lease liability principal reduction — Period ${row.period}`,
                });
            } else if (netLiabDelta < 0) {
                lines.push({
                    account: coa.leaseLiability,
                    debit: 0,
                    credit: Math.abs(netLiabDelta),
                    narration: `Accrued unpaid interest added to liability — Period ${row.period}`,
                });
            }

            if (gstAmt > 0) {
                lines.push({
                    account: coa.gstInputTaxCredit,
                    debit: gstAmt,
                    credit: 0,
                    narration: `Recoverable GST @ ${params.recoverableGstRate}%`,
                });
            }
            if (tdsAmt > 0) {
                lines.push({
                    account: coa.tdsPayable194I,
                    debit: 0,
                    credit: tdsAmt,
                    narration: `TDS u/s 194-I @ ${params.tdsRate194I}%`,
                });
            }
            lines.push({
                account: coa.bankOrAccountsPayable,
                debit: 0,
                credit: netBankPay,
                narration: `Net rent payout to lessor — Period ${row.period}`,
            });
        } else if (interest > 0) {
            // Rent-free period: interest accrues directly onto Lease Liability
            lines.push({
                account: coa.leaseLiability,
                debit: 0,
                credit: interest,
                narration: `Rent-free period interest accrual — Period ${row.period}`,
            });
        }

        // 2. ROU Asset Depreciation
        if (dep > 0) {
            lines.push(
                { account: coa.depreciationExpenseRou, debit: dep, credit: 0, narration: `ROU depreciation — Period ${row.period}` },
                { account: coa.accumulatedDepreciationRou, debit: 0, credit: dep, narration: `Accumulated ROU depreciation — Period ${row.period}` }
            );
        }

        // 3. Ind AS 109 Security Deposit Interest Income
        const sdRow = params.securityDepositSchedule?.[idx];
        if (sdRow && sdRow.interestIncome.greaterThan(0)) {
            const sdInt = round2(sdRow.interestIncome.toNumber());
            lines.push(
                { account: coa.securityDepositAsset, debit: sdInt, credit: 0, narration: 'Ind AS 109 deposit unwinding' },
                { account: coa.interestIncomeDeposit, debit: 0, credit: sdInt, narration: 'Finance income on security deposit' }
            );
        }

        // 4. Ind AS 37 Restoration Provision Finance Cost
        const aroRow = params.restorationSchedule?.[idx];
        if (aroRow && aroRow.financeCost.greaterThan(0)) {
            const aroInt = round2(aroRow.financeCost.toNumber());
            lines.push(
                { account: coa.restorationFinanceCost, debit: aroInt, credit: 0, narration: 'Ind AS 37 restoration unwinding finance cost' },
                { account: coa.restorationProvision, debit: 0, credit: aroInt, narration: 'Accretion to restoration provision' }
            );
        }

        return finalizeVoucher('PERIODIC_ACCRUAL_AND_PAYMENT', row.date, params.contractTitle, lines, row.period);
    });
}

function round2(v: number): number {
    return new Decimal(v || 0).toDecimalPlaces(2).toNumber();
}
