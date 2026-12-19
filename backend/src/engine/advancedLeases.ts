import Decimal from 'decimal.js';
import {
    computePeriodicRate,
    addMonthsSafe,
    parseIsoDateUTC,
    formatIsoDateUTC,
} from '../helpers';
import { calculatePresentValue } from './leaseMath';
import { generateAmortizationSchedule, AmortizationRow } from './amortization';

export interface SimpleJournalLine {
    account: string;
    debit: number;
    credit: number;
    narration?: string;
}

// ═════════════════════════════════════════════════════════════════════════════
// 1. SUBLEASE ACCOUNTING (Ind AS 116.B58 / IFRS 16.B58 — Intermediate Lessor)
// ═════════════════════════════════════════════════════════════════════════════

export interface SubleaseInput {
    headLeaseRemainingRou: number;
    headLeaseRemainingTermMonths: number;
    headLeaseIbr: number;
    subleaseStartDate: string;
    subleaseTermMonths: number;
    subleaseCashFlows: number[];
    subleaseImplicitRate?: number;      // If not readily determinable, Ind AS 116.68 mandates head-lease IBR
    periodsPerYear?: number;
    paymentTiming?: string;
    subleaseAreaProportion?: number;    // 0 < pct <= 1 (e.g., 0.5 if subleasing 50% of floor)
    initialDirectCosts?: number;
}

export interface SubleaseReceivableRow {
    period: number;
    date: string;
    openingReceivable: Decimal;
    receipt: Decimal;
    financeIncome: Decimal;
    closingReceivable: Decimal;
}

export interface SubleaseResult {
    classification: 'FINANCE_SUBLEASE' | 'OPERATING_SUBLEASE';
    classificationReason: string;
    discountRateUsed: number;
    rouDerecognized: Decimal;
    netInvestmentInSublease: Decimal;
    gainLossOnSublease: Decimal;
    straightLineSubleaseIncomePerPeriod?: Decimal;
    receivableSchedule: SubleaseReceivableRow[];
    journalEntries: SimpleJournalLine[];
}

/**
 * Classifies and accounts for a Sublease under Ind AS 116.B58:
 * Classification is assessed strictly by reference to the HEAD-LEASE ROU ASSET
 * (NOT the underlying physical asset!).
 */
export function computeSubleaseAccounting(input: SubleaseInput): SubleaseResult {
    const {
        headLeaseRemainingRou,
        headLeaseRemainingTermMonths,
        headLeaseIbr,
        subleaseStartDate,
        subleaseTermMonths,
        subleaseCashFlows,
        subleaseImplicitRate,
        periodsPerYear = 12,
        paymentTiming = 'END',
        subleaseAreaProportion = 1.0,
        initialDirectCosts = 0,
    } = input;

    const discountRateUsed = subleaseImplicitRate ?? headLeaseIbr;
    const areaPct = new Decimal(Math.max(0.01, Math.min(1, subleaseAreaProportion)));
    const proportionalRou = new Decimal(headLeaseRemainingRou).times(areaPct).toDecimalPlaces(4);

    const pvReceipts = calculatePresentValue(
        subleaseCashFlows,
        discountRateUsed,
        periodsPerYear,
        paymentTiming,
        'ANNUALISED'
    );

    const termRatio = headLeaseRemainingTermMonths > 0
        ? subleaseTermMonths / headLeaseRemainingTermMonths
        : 0;
    const valueRatio = proportionalRou.greaterThan(0)
        ? pvReceipts.dividedBy(proportionalRou).toNumber()
        : 0;

    // Ind AS 116.63 & B58: Finance sublease if sublease covers major part (>= 75%) of remaining ROU term
    // or PV of sublease receipts is substantially all (>= 90%) of proportional ROU carrying value.
    const isFinance = termRatio >= 0.75 || valueRatio >= 0.90;

    if (!isFinance) {
        const totalReceipts = subleaseCashFlows.reduce((s, c) => s.plus(c), new Decimal(0));
        const slIncome = subleaseCashFlows.length > 0
            ? totalReceipts.dividedBy(subleaseCashFlows.length).toDecimalPlaces(4)
            : new Decimal(0);

        return {
            classification: 'OPERATING_SUBLEASE',
            classificationReason: `Sublease term (${(termRatio * 100).toFixed(1)}% of remaining head-lease ROU) and PV (${(valueRatio * 100).toFixed(1)}%) do not transfer substantially all risks & rewards of the ROU asset (Ind AS 116.B58). Head-lease ROU remains on balance sheet.`,
            discountRateUsed,
            rouDerecognized: new Decimal(0),
            netInvestmentInSublease: new Decimal(0),
            gainLossOnSublease: new Decimal(0),
            straightLineSubleaseIncomePerPeriod: slIncome,
            receivableSchedule: [],
            journalEntries: [],
        };
    }

    // Finance Sublease: derecognize proportional head-lease ROU, recognize Net Investment in Sublease
    const netInvestment = pvReceipts.plus(initialDirectCosts).toDecimalPlaces(4);
    const gainLoss = netInvestment.minus(proportionalRou).minus(initialDirectCosts).toDecimalPlaces(4);

    const journalEntries: SimpleJournalLine[] = [
        { account: 'Net Investment in Sublease (Financial Asset)', debit: netInvestment.toNumber(), credit: 0, narration: 'Ind AS 116.B58 finance sublease receivable' },
        { account: 'Right-of-Use Asset (Head Lease)', debit: 0, credit: proportionalRou.toNumber(), narration: 'Derecognize subleased portion of head-lease ROU' },
    ];
    if (initialDirectCosts > 0) {
        journalEntries.push({ account: 'Cash / Bank (Sublease IDC)', debit: 0, credit: initialDirectCosts });
    }
    if (gainLoss.greaterThan(0)) {
        journalEntries.push({ account: 'Gain on Derecognition of ROU / Sublease (P&L)', debit: 0, credit: gainLoss.toNumber() });
    } else if (gainLoss.lessThan(0)) {
        journalEntries.push({ account: 'Loss on Derecognition of ROU / Sublease (P&L)', debit: gainLoss.abs().toNumber(), credit: 0 });
    }

    // Generate Sublease Receivable Unwinding Schedule
    const rate = computePeriodicRate(discountRateUsed, periodsPerYear, 'ANNUALISED');
    const baseDate = parseIsoDateUTC(subleaseStartDate);
    const monthsPerPeriod = Math.round(12 / periodsPerYear);
    let currentBal = new Decimal(netInvestment);
    const receivableSchedule: SubleaseReceivableRow[] = [];

    subleaseCashFlows.forEach((cf, idx) => {
        const period = idx + 1;
        const receipt = new Decimal(cf).toDecimalPlaces(4);
        const date = formatIsoDateUTC(
            addMonthsSafe(baseDate, paymentTiming === 'BEGINNING' ? monthsPerPeriod * idx : monthsPerPeriod * period)
        );
        const interestBase = paymentTiming === 'BEGINNING' ? Decimal.max(0, currentBal.minus(receipt)) : currentBal;
        let financeIncome = interestBase.times(rate).toDecimalPlaces(4);
        let closing = currentBal.plus(financeIncome).minus(receipt).toDecimalPlaces(4);

        if (period === subleaseCashFlows.length && closing.abs().lessThan('0.05')) {
            financeIncome = financeIncome.minus(closing).toDecimalPlaces(4);
            closing = new Decimal(0);
        }

        receivableSchedule.push({
            period,
            date,
            openingReceivable: currentBal.toDecimalPlaces(4),
            receipt,
            financeIncome,
            closingReceivable: closing,
        });
        currentBal = closing;
    });

    return {
        classification: 'FINANCE_SUBLEASE',
        classificationReason: `Sublease covers ${(termRatio * 100).toFixed(1)}% of remaining head-lease ROU term (PV ratio ${(valueRatio * 100).toFixed(1)}%), qualifying as a Finance Sublease under Ind AS 116.B58.`,
        discountRateUsed,
        rouDerecognized: proportionalRou,
        netInvestmentInSublease: netInvestment,
        gainLossOnSublease: gainLoss,
        receivableSchedule,
        journalEntries,
    };
}

// ═════════════════════════════════════════════════════════════════════════════
// 2. SALE AND LEASEBACK + 2024 AMENDMENT (Ind AS 116.98–102A / IFRS 16.98–102A)
// ═════════════════════════════════════════════════════════════════════════════

export interface SaleAndLeasebackInput {
    isSaleUnderIndAs115: boolean;
    carryingAmountOfAsset: number;
    fairValueOfAsset: number;
    saleProceeds: number;
    leasebackCashFlows: number[];       // Fixed OR expected variable payments under 2024 Amendment (102A)
    hasVariableLeasePayments?: boolean; // Triggers 2024 Amendment (IFRS 16.102A / Ind AS 116.102A)
    actualVariablePayments?: number[];  // Optional actuals to demonstrate 102A P&L variance without retained-ROU gain
    sellerLesseeIbr: number;
    commencementDate: string;
    periodsPerYear?: number;
    paymentTiming?: string;
}

export interface SaleAndLeasebackResult {
    accountingTreatment: 'SALE_AND_LEASEBACK_INDAS116' | 'FINANCING_TRANSACTION_INDAS109';
    offMarketAdjustmentType: 'AT_FAIR_VALUE' | 'BELOW_MARKET_PREPAYMENT' | 'ABOVE_MARKET_ADDITIONAL_FINANCING';
    offMarketAdjustmentAmount: Decimal;
    pvOfLeasebackPayments: Decimal;
    leaseLiabilityRecognized: Decimal;
    additionalFinancingLiability: Decimal;
    rouAssetRecognized: Decimal;
    totalEconomicGainLoss: Decimal;
    gainLossRecognizedImmediately: Decimal;
    gainDeferredInRou: Decimal;
    amendment2024Applied: boolean;
    variablePaymentVariances?: Array<{ period: number; expected: number; actual: number; pnlVariance: number }>;
    leasebackSchedule: AmortizationRow[];
    journalEntries: SimpleJournalLine[];
}

/**
 * Seller-Lessee Sale and Leaseback accounting under Ind AS 116.98–102A & the
 * mandatory 2024 Amendment ("Lease Liability in a Sale and Leaseback", effective Apr 1, 2024):
 * - If NOT a sale under Ind AS 115 -> Ind AS 109 financial liability; asset stays on books.
 * - Adjusts for off-market sale price (para 101): below-market = prepayment, above-market = additional financing.
 * - Measures ROU strictly as retained proportion of carrying amount (para 100(a)).
 * - Restricts immediate P&L gain strictly to rights transferred to buyer-lessor.
 * - Under 2024 Amendment (para 102A): when variable payments exist, lease liability is reduced by
 *   initial EXPECTED payments each period, with (Actual - Expected) recognized directly in P&L so
 *   zero gain/loss is ever recognized on the right-of-use retained!
 */
export function computeSaleAndLeaseback(input: SaleAndLeasebackInput): SaleAndLeasebackResult {
    const {
        isSaleUnderIndAs115,
        carryingAmountOfAsset,
        fairValueOfAsset,
        saleProceeds,
        leasebackCashFlows,
        hasVariableLeasePayments = false,
        actualVariablePayments,
        sellerLesseeIbr,
        commencementDate,
        periodsPerYear = 12,
        paymentTiming = 'END',
    } = input;

    const carrying = new Decimal(carryingAmountOfAsset);
    const fv = new Decimal(fairValueOfAsset);
    const proceeds = new Decimal(saleProceeds);

    // Non-sale: failed sale under Ind AS 115 -> secured financing (Ind AS 109)
    if (!isSaleUnderIndAs115) {
        return {
            accountingTreatment: 'FINANCING_TRANSACTION_INDAS109',
            offMarketAdjustmentType: 'AT_FAIR_VALUE',
            offMarketAdjustmentAmount: new Decimal(0),
            pvOfLeasebackPayments: new Decimal(0),
            leaseLiabilityRecognized: new Decimal(0),
            additionalFinancingLiability: proceeds.toDecimalPlaces(4),
            rouAssetRecognized: new Decimal(0),
            totalEconomicGainLoss: new Decimal(0),
            gainLossRecognizedImmediately: new Decimal(0),
            gainDeferredInRou: new Decimal(0),
            amendment2024Applied: false,
            leasebackSchedule: [],
            journalEntries: [
                { account: 'Cash / Bank', debit: proceeds.toNumber(), credit: 0, narration: 'Ind AS 116.103(a) failed sale — financing proceeds' },
                { account: 'Financial Liability (Ind AS 109)', debit: 0, credit: proceeds.toNumber(), narration: 'Asset remains on seller-lessee balance sheet' },
            ],
        };
    }

    const pvAllPayments = calculatePresentValue(
        leasebackCashFlows,
        sellerLesseeIbr,
        periodsPerYear,
        paymentTiming,
        'ANNUALISED'
    );

    // Off-market terms adjustment (Ind AS 116.101)
    let offMarketType: SaleAndLeasebackResult['offMarketAdjustmentType'] = 'AT_FAIR_VALUE';
    const offMarketDiff = proceeds.minus(fv).toDecimalPlaces(4);
    let prepaymentForBelowMarket = new Decimal(0);
    let additionalFinancing = new Decimal(0);

    if (offMarketDiff.greaterThan('0.01')) {
        offMarketType = 'ABOVE_MARKET_ADDITIONAL_FINANCING';
        additionalFinancing = offMarketDiff;
    } else if (offMarketDiff.lessThan('-0.01')) {
        offMarketType = 'BELOW_MARKET_PREPAYMENT';
        prepaymentForBelowMarket = offMarketDiff.abs();
    }

    // Lease liability portion vs additional financing (para 101(b))
    const leaseLiability = Decimal.max(0, pvAllPayments.minus(additionalFinancing)).toDecimalPlaces(4);
    const pvOfRightsRetained = leaseLiability.plus(prepaymentForBelowMarket);

    // Proportion of asset retained by seller-lessee (capped at 100%)
    const retainedProportion = fv.greaterThan(0)
        ? Decimal.min(1, pvOfRightsRetained.dividedBy(fv))
        : new Decimal(0);

    const rouAsset = carrying.times(retainedProportion).toDecimalPlaces(4);
    const totalEconomicGainLoss = fv.minus(carrying).toDecimalPlaces(4);
    const gainLossRecognized = totalEconomicGainLoss.times(new Decimal(1).minus(retainedProportion)).toDecimalPlaces(4);
    const gainDeferredInRou = totalEconomicGainLoss.minus(gainLossRecognized).toDecimalPlaces(4);

    const journalEntries: SimpleJournalLine[] = [
        { account: 'Cash / Bank (Sale Proceeds)', debit: proceeds.toNumber(), credit: 0 },
        { account: 'Right-of-Use Asset (Retained Proportion)', debit: rouAsset.toNumber(), credit: 0, narration: 'Ind AS 116.100(a)' },
        { account: 'Underlying PPE / Asset Derecognized', debit: 0, credit: carrying.toNumber() },
        { account: 'Lease Liability (SLB)', debit: 0, credit: leaseLiability.toNumber(), narration: hasVariableLeasePayments ? 'Ind AS 116.102A (2024 Amend.)' : 'Ind AS 116.100(a)' },
    ];
    if (additionalFinancing.greaterThan(0)) {
        journalEntries.push({ account: 'Financial Liability — Above-Market Financing (Ind AS 116.101)', debit: 0, credit: additionalFinancing.toNumber() });
    }
    if (gainLossRecognized.greaterThan(0)) {
        journalEntries.push({ account: 'Gain on Rights Transferred — SLB (P&L)', debit: 0, credit: gainLossRecognized.toNumber() });
    } else if (gainLossRecognized.lessThan(0)) {
        journalEntries.push({ account: 'Loss on Sale & Leaseback (P&L)', debit: gainLossRecognized.abs().toNumber(), credit: 0 });
    }

    // Scale cash flows strictly for the lease liability portion (excluding additional financing)
    const leaseRatio = pvAllPayments.greaterThan(0) ? leaseLiability.dividedBy(pvAllPayments) : new Decimal(1);
    const leaseOnlyFlows = leasebackCashFlows.map(cf => new Decimal(cf).times(leaseRatio).toDecimalPlaces(4).toNumber());

    const leasebackSchedule = generateAmortizationSchedule(
        leaseLiability,
        rouAsset,
        leaseOnlyFlows,
        sellerLesseeIbr,
        periodsPerYear,
        commencementDate,
        paymentTiming,
        'ANNUALISED'
    );

    // 2024 Amendment (102A): Actual vs Expected variable lease payment variances go to P&L
    let variablePaymentVariances: SaleAndLeasebackResult['variablePaymentVariances'];
    if (hasVariableLeasePayments && actualVariablePayments && actualVariablePayments.length > 0) {
        variablePaymentVariances = leaseOnlyFlows.map((exp, idx) => {
            const act = actualVariablePayments[idx] ?? exp;
            return {
                period: idx + 1,
                expected: exp,
                actual: act,
                pnlVariance: new Decimal(act).minus(exp).toDecimalPlaces(4).toNumber(),
            };
        });
    }

    return {
        accountingTreatment: 'SALE_AND_LEASEBACK_INDAS116',
        offMarketAdjustmentType: offMarketType,
        offMarketAdjustmentAmount: offMarketDiff.abs(),
        pvOfLeasebackPayments: pvAllPayments,
        leaseLiabilityRecognized: leaseLiability,
        additionalFinancingLiability: additionalFinancing,
        rouAssetRecognized: rouAsset,
        totalEconomicGainLoss,
        gainLossRecognizedImmediately: gainLossRecognized,
        gainDeferredInRou,
        amendment2024Applied: hasVariableLeasePayments,
        ...(variablePaymentVariances ? { variablePaymentVariances } : {}),
        leasebackSchedule,
        journalEntries,
    };
}

// ═════════════════════════════════════════════════════════════════════════════
// 3. LESSOR ACCOUNTING (Ind AS 116.61–97 / IFRS 16.61–97)
// ═════════════════════════════════════════════════════════════════════════════

export interface LessorLeaseInput {
    assetFairValue: number;
    assetCarryingAmount?: number;       // For manufacturer/dealer lessor selling profit (para 71)
    assetUsefulLifeMonths: number;
    leaseTermMonths: number;
    leaseReceipts: number[];
    unguaranteedResidualValue?: number;
    interestRateImplicitInLease: number;
    initialDirectCosts?: number;
    commencementDate: string;
    periodsPerYear?: number;
    paymentTiming?: string;
    ownershipTransfersAtEnd?: boolean;
    hasBargainPurchaseOption?: boolean;
    isSpecializedAsset?: boolean;
}

export interface LessorResult {
    classification: 'FINANCE_LEASE' | 'OPERATING_LEASE';
    triggeredCriteria: string[];
    grossInvestmentInLease: Decimal;
    netInvestmentInLease: Decimal;
    unearnedFinanceIncome: Decimal;
    sellingProfitLoss?: Decimal;        // Manufacturer/dealer lessor (Ind AS 116.71)
    straightLineRentalIncomePerPeriod?: Decimal;
    financeSchedule: SubleaseReceivableRow[];
    journalEntries: SimpleJournalLine[];
}

/**
 * Classifies and models a Lessor lease under Ind AS 116.61–97:
 * - Evaluates all 5 primary Finance Lease criteria (para 63).
 * - Finance Lease: Net Investment in Lease receivable + effective-interest finance income schedule.
 * - Operating Lease: Straight-line lease income recognition (Ind AS 116.81).
 */
export function computeLessorAccounting(input: LessorLeaseInput): LessorResult {
    const {
        assetFairValue,
        assetCarryingAmount,
        assetUsefulLifeMonths,
        leaseTermMonths,
        leaseReceipts,
        unguaranteedResidualValue = 0,
        interestRateImplicitInLease,
        initialDirectCosts = 0,
        commencementDate,
        periodsPerYear = 12,
        paymentTiming = 'END',
        ownershipTransfersAtEnd = false,
        hasBargainPurchaseOption = false,
        isSpecializedAsset = false,
    } = input;

    const pvLeasePayments = calculatePresentValue(
        leaseReceipts,
        interestRateImplicitInLease,
        periodsPerYear,
        paymentTiming,
        'ANNUALISED'
    );
    const rate = computePeriodicRate(interestRateImplicitInLease, periodsPerYear, 'ANNUALISED');
    const pvUnguaranteedRv = unguaranteedResidualValue > 0
        ? new Decimal(unguaranteedResidualValue)
            .dividedBy(new Decimal(1).plus(rate).pow(leaseReceipts.length))
            .toDecimalPlaces(4)
        : new Decimal(0);

    const triggeredCriteria: string[] = [];
    if (ownershipTransfersAtEnd) triggeredCriteria.push('Ownership transfers to lessee at end of lease term (para 63(a))');
    if (hasBargainPurchaseOption) triggeredCriteria.push('Lessee has bargain purchase option reasonably certain to be exercised (para 63(b))');
    if (assetUsefulLifeMonths > 0 && leaseTermMonths / assetUsefulLifeMonths >= 0.75) {
        triggeredCriteria.push(`Lease term is ${((leaseTermMonths / assetUsefulLifeMonths) * 100).toFixed(1)}% (≥ 75%) of economic life (para 63(c))`);
    }
    if (assetFairValue > 0 && pvLeasePayments.dividedBy(assetFairValue).toNumber() >= 0.90) {
        triggeredCriteria.push(`PV of lease payments is ${(pvLeasePayments.dividedBy(assetFairValue).toNumber() * 100).toFixed(1)}% (≥ 90%) of asset fair value (para 63(d))`);
    }
    if (isSpecializedAsset) triggeredCriteria.push('Underlying asset is specialized for lessee (para 63(e))');

    const isFinance = triggeredCriteria.length > 0;
    const totalReceipts = leaseReceipts.reduce((s, v) => s.plus(v), new Decimal(0));

    if (!isFinance) {
        const slIncome = leaseReceipts.length > 0
            ? totalReceipts.dividedBy(leaseReceipts.length).toDecimalPlaces(4)
            : new Decimal(0);
        return {
            classification: 'OPERATING_LEASE',
            triggeredCriteria: ['No Finance Lease criteria met — classified as Operating Lease (Ind AS 116.62 & 81)'],
            grossInvestmentInLease: new Decimal(0),
            netInvestmentInLease: new Decimal(0),
            unearnedFinanceIncome: new Decimal(0),
            straightLineRentalIncomePerPeriod: slIncome,
            financeSchedule: [],
            journalEntries: [],
        };
    }

    const grossInvestment = totalReceipts.plus(unguaranteedResidualValue).toDecimalPlaces(4);
    const netInvestment = pvLeasePayments.plus(pvUnguaranteedRv).plus(initialDirectCosts).toDecimalPlaces(4);
    const unearnedFinanceIncome = grossInvestment.minus(netInvestment).toDecimalPlaces(4);

    const carrying = assetCarryingAmount != null ? new Decimal(assetCarryingAmount) : new Decimal(assetFairValue);
    const sellingProfitLoss = pvLeasePayments.minus(carrying.minus(pvUnguaranteedRv)).toDecimalPlaces(4);

    const journalEntries: SimpleJournalLine[] = [
        { account: 'Net Investment in Finance Lease (Receivable)', debit: netInvestment.toNumber(), credit: 0, narration: 'Ind AS 116.67' },
        { account: 'Underlying Asset / Inventory Derecognized', debit: 0, credit: carrying.toNumber() },
    ];
    if (initialDirectCosts > 0) {
        journalEntries.push({ account: 'Cash / Bank (Lessor IDC)', debit: 0, credit: initialDirectCosts });
    }
    if (sellingProfitLoss.greaterThan(0)) {
        journalEntries.push({ account: 'Selling Profit on Finance Lease (P&L)', debit: 0, credit: sellingProfitLoss.toNumber() });
    } else if (sellingProfitLoss.lessThan(0)) {
        journalEntries.push({ account: 'Selling Loss on Finance Lease (P&L)', debit: sellingProfitLoss.abs().toNumber(), credit: 0 });
    }

    const baseDate = parseIsoDateUTC(commencementDate);
    const monthsPerPeriod = Math.round(12 / periodsPerYear);
    let currentBal = new Decimal(netInvestment);
    const financeSchedule: SubleaseReceivableRow[] = [];

    leaseReceipts.forEach((cf, idx) => {
        const period = idx + 1;
        const isLast = period === leaseReceipts.length;
        const receipt = new Decimal(cf).plus(isLast ? unguaranteedResidualValue : 0).toDecimalPlaces(4);
        const date = formatIsoDateUTC(
            addMonthsSafe(baseDate, paymentTiming === 'BEGINNING' ? monthsPerPeriod * idx : monthsPerPeriod * period)
        );
        const base = paymentTiming === 'BEGINNING' ? Decimal.max(0, currentBal.minus(receipt)) : currentBal;
        let financeIncome = base.times(rate).toDecimalPlaces(4);
        let closing = currentBal.plus(financeIncome).minus(receipt).toDecimalPlaces(4);

        if (isLast && closing.abs().lessThan('0.05')) {
            financeIncome = financeIncome.minus(closing).toDecimalPlaces(4);
            closing = new Decimal(0);
        }

        financeSchedule.push({
            period,
            date,
            openingReceivable: currentBal.toDecimalPlaces(4),
            receipt,
            financeIncome,
            closingReceivable: closing,
        });
        currentBal = closing;
    });

    return {
        classification: 'FINANCE_LEASE',
        triggeredCriteria,
        grossInvestmentInLease: grossInvestment,
        netInvestmentInLease: netInvestment,
        unearnedFinanceIncome,
        sellingProfitLoss,
        financeSchedule,
        journalEntries,
    };
}
