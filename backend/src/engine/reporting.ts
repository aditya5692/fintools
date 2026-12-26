import Decimal from 'decimal.js';
import { FREQ_MAP, parseIsoDateUTC, formatIsoDateUTC, computeElapsedPeriods } from '../helpers';

// ─── Types ───────────────────────────────────────────────────────────────────

export interface ScheduleRow {
    period: number;
    date?: string;
    openingBalance: number;
    payment: number;
    interest: number;
    principalReduction?: number;
    closingBalance: number;
    openingRou?: number;
    depreciation?: number;
    closingRou?: number;
    isExemptExpense?: boolean;
    straightLineExpense?: number;
    isTerminationRow?: boolean;
    exchangeDifference?: number;
}

export interface MaturityAnalysis {
    lessThanOneYear: number;
    oneToFiveYears: number;
    moreThanFiveYears: number;
    year1: number;
    year2: number;
    year3: number;
    year4: number;
    year5: number;
    year6Plus: number;
    totalUndiscountedLeasePayments: number;
    lessFutureFinanceCharges: number;
    presentValueOfLeaseLiability: number;
}

export interface AssetClassRollForward {
    assetClass: string;
    leaseCount: number;
    openingRou: number;
    additions: number;
    modifications: number;
    depreciationForPeriod: number;
    impairmentForPeriod: number;
    derecognitions: number;
    closingRou: number;
}

export interface LiabilityMovementReconciliation {
    openingLiability: number;
    additions: number;
    interestAccretion: number;
    modifications: number;
    fxTranslationDifference: number;
    cashPayments: number;
    terminationsDerecognized: number;
    closingLiability: number;
}

export interface CashFlowDisclosure {
    totalCashOutflowForLeases: number;
    principalPaidFinancing: number;
    interestPaidFinancing: number;
    terminationPenaltyPaid?: number;
    shortTermAndLowValueOperating: number;
    variableLeasePaymentsOperating: number;
}

export interface LeaseForReporting {
    id: string;
    title: string;
    scope?: string;                 // PROPERTY, VEHICLE, EQUIPMENT, OTHER
    status?: string;                // ACTIVE, MODIFIED, TERMINATED, DRAFT
    paymentFrequency?: string;      // MONTHLY, QUARTERLY, SEMI_ANNUAL, ANNUAL
    termMonths: number;
    monthlyPayment: number;
    discountRate: number;
    initialLiability: number;
    initialROU: number;
    commencementDate?: string;      // ISO date string
    taxRate?: number;               // e.g. 25.0 for 25%
    isExempt?: boolean;
    exemptionType?: 'NONE' | 'SHORT_TERM' | 'LOW_VALUE';
    variableLeaseExpenseForPeriod?: number;
    subleaseIncomeForPeriod?: number;
    impairmentForPeriod?: number;
    modificationAdjustmentForPeriod?: number;
    terminationDate?: string;
    terminationReason?: string;
    terminationGainLoss?: number;
    modificationHistory?: Array<{
        effectiveDate?: string;
        effectivePeriod?: number;
        previousLiability?: number;
        newLiability?: number;
        rouAdjustment?: number;
        gainLoss?: number;
        totalGainLossPnl?: number;
    }>;
    schedule: ScheduleRow[];
}

export interface LeaseReportDetail {
    id: string;
    title: string;
    scope: string;
    commencementDate: string;
    paymentFrequency: string;
    discountRate: number;
    termMonths: number;
    reportingPeriod: number;
    openingLiability: number;
    closingLiability: number;
    currentLeaseLiability: number;
    nonCurrentLeaseLiability: number;
    interestForPeriod: number;
    paymentForPeriod: number;
    principalPaidForPeriod: number;
    openingROU: number;
    closingROU: number;
    depreciationForPeriod: number;
    cumulativeInterest: number;
    cumulativeDepreciation: number;
    isExpired: boolean;
    isNotYetCommenced: boolean;
    isExempt: boolean;
    exemptionType: string;
    shortTermLeaseExpense: number;
    lowValueLeaseExpense: number;
    remainingTermMonths: number;
    uncommencedCommitment: number;
    maturityAnalysis: MaturityAnalysis;
    deferredTaxAsset: number;
    deferredTaxLiability: number;
    netDeferredTax: number;
    temporaryTimingDifference: number;
}

export interface ModificationsDisclosureSummary {
    eventCount: number;
    liabilityAdjustment: number;
    rouAdjustment: number;
    gainLossPnl: number;
}

export interface TerminationsDisclosureSummary {
    leaseCount: number;
    liabilityDerecognized: number;
    rouDerecognized: number;
    penaltyPaid: number;
    gainLossPnl: number;
}

export interface FxDisclosureSummary {
    liabilityFxDifference: number;
    rouFxDifference: number; // Always 0 per Ind AS 21.23(b) (non-monetary asset at historical rate)
}

export interface IndAs118PresentationSummary {
    standardLabel: string;
    operatingCategory: {
        rouDepreciationExpense: number;
        shortTermLeaseExpense: number;
        lowValueLeaseExpense: number;
        variableLeaseExpense: number;
        modificationGainLoss: number;
        terminationGainLoss: number;
        subleaseIncome: number;
        netOperatingImpact: number;
    };
    financingCategory: {
        leaseLiabilityInterestExpense: number;
        fxDifferencesOnLeaseLiability: number;
        netFinancingImpact: number;
    };
    investingCategory: {
        securityDepositInterestIncome: number;
        netInvestingImpact: number;
    };
    mpmLeaseEbitdaBridge: {
        rouDepreciationAddedBack: number;
        operatingLeaseExpensesRetained: number;
        nonCashModTermGainLossAdjusted: number;
        leaseCashRentPaid: number;
        netOperatingProfitToPreIndAs116EbitdaAdjust: number;
        applicableTaxRatePct: number;
        estimatedTaxEffectOnBridge: number;
    };
    cashFlowClassification: {
        startingSubtotal: string;
        leaseInterestPaidCategory: string;
        leasePrincipalPaidCategory: string;
        shortTermLowValuePaidCategory: string;
    };
    depreciationByAssetClass: Array<{
        assetClass: string;
        depreciationForPeriod: number;
    }>;
}

export interface ReportingSummary {
    reportingDate: string;
    periodStartDate?: string;
    totalLeases: number;
    activeLeases: number;
    expiredLeases: number;
    notYetCommencedLeases: number;
    exemptLeases: number;
    totalOpeningLiability: number;
    totalClosingLiability: number;
    totalCurrentLeaseLiability: number;
    totalNonCurrentLeaseLiability: number;
    totalInterestForPeriod: number;
    totalPaymentForPeriod: number;
    totalOpeningROU: number;
    totalClosingROU: number;
    totalDepreciationForPeriod: number;
    totalCumulativeInterest: number;
    totalCumulativeDepreciation: number;
    totalShortTermLeaseExpense: number;
    totalLowValueLeaseExpense: number;
    totalVariableLeaseExpense: number;
    totalSubleaseIncome: number;
    totalGainLossOnModification: number;
    totalGainLossOnTermination: number;
    totalFxTranslationDifference: number;
    modificationsSummary: ModificationsDisclosureSummary;
    terminationsSummary: TerminationsDisclosureSummary;
    fxSummary: FxDisclosureSummary;
    totalUncommencedLeaseCommitments: number; // Ind AS 116.59(b)(iv)
    weightedAverageRemainingTermYears: number;
    weightedAverageDiscountRate: number;
    totalMaturityAnalysis: MaturityAnalysis;
    rouRollForwardByAssetClass: AssetClassRollForward[];
    liabilityReconciliation: LiabilityMovementReconciliation;
    cashFlowDisclosure: CashFlowDisclosure;
    // Ind AS 12 / IAS 12 (Gross DTA & DTL + Net)
    totalDeferredTaxAsset: number;
    totalDeferredTaxLiability: number;
    netDeferredTax: number;
    totalTemporaryTimingDifference: number;
    // Ind AS 118 / IFRS 18 P&L Categories, MPM EBITDA Bridge & Amended Ind AS 7 Cash Flow Map
    indAs118Presentation?: IndAs118PresentationSummary;
    // 3-Column Comparative / Cumulative Audit Snapshot (Cumulative | Beginning | Current Period)
    comparative?: {
        priorCutoffDate: string | null;
        cumulative: ReportingSummary;
        beginning: ReportingSummary | null;
    };
}

export interface ReportingResult {
    summary: ReportingSummary;
    leaseDetails: LeaseReportDetail[];
}

// ─── Reporting Engine (Ind AS 116.47–60, Schedule III, Ind AS 7, Ind AS 12) ──

/**
 * Generates an Ind AS 116 / IFRS 16 statutory reporting & disclosure pack as of `reportingDate`,
 * optionally aggregating P&L and roll-forward movements across `[periodStartDate, reportingDate]`.
 */
export function generateReportingSnapshot(
    reportingDate: string,
    leases: LeaseForReporting[],
    periodStartDate?: string
): ReportingResult {
    const current = computeReportingSnapshotCore(reportingDate, leases, periodStartDate);
    const cumulative = computeReportingSnapshotCore(reportingDate, leases, '1900-01-01');
    let priorCutoffDate: string | null = null;
    let beginning: ReportingSummary | null = null;
    if (periodStartDate) {
        const psObj = parseIsoDateUTC(periodStartDate);
        const cutoffObj = new Date(psObj.getTime() - 24 * 60 * 60 * 1000);
        priorCutoffDate = formatIsoDateUTC(cutoffObj);
        beginning = computeReportingSnapshotCore(priorCutoffDate, leases, '1900-01-01').summary;
    }
    current.summary.comparative = {
        priorCutoffDate,
        cumulative: cumulative.summary,
        beginning,
    };
    return current;
}

function computeReportingSnapshotCore(
    reportingDate: string,
    leases: LeaseForReporting[],
    periodStartDate?: string
): ReportingResult {
    const repDate = parseIsoDateUTC(reportingDate);
    const periodStart = periodStartDate ? parseIsoDateUTC(periodStartDate) : null;
    const leaseDetails: LeaseReportDetail[] = [];

    for (const lease of leases) {
        if (lease.status === 'DRAFT') continue;
        leaseDetails.push(computeLeaseAtDate(repDate, periodStart, lease));
    }

    const sum = (items: number[]): number =>
        items.reduce((acc, val) => acc.plus(new Decimal(val || 0)), new Decimal(0)).toDecimalPlaces(2).toNumber();

    const activeLeases = leaseDetails.filter(d => !d.isExpired && !d.isNotYetCommenced && !d.isExempt);
    const notYetCommencedLeases = leaseDetails.filter(d => d.isNotYetCommenced);
    const exemptLeases = leaseDetails.filter(d => d.isExempt);

    const totalClosingLiability = sum(leaseDetails.map(d => d.closingLiability));
    const totalClosingROU = sum(leaseDetails.map(d => d.closingROU));
    const totalCurrentLeaseLiability = sum(leaseDetails.map(d => d.currentLeaseLiability));
    const totalNonCurrentLeaseLiability = sum(leaseDetails.map(d => d.nonCurrentLeaseLiability));

    // Weighted-average remaining term (years) & IBR (%) weighted by Closing Lease Liability
    let weightedTermNum = new Decimal(0);
    let weightedIbrNum = new Decimal(0);
    let weightDenom = new Decimal(0);
    for (const d of leaseDetails) {
        if (d.closingLiability > 0) {
            const w = new Decimal(d.closingLiability);
            weightedTermNum = weightedTermNum.plus(w.times(d.remainingTermMonths / 12));
            weightedIbrNum = weightedIbrNum.plus(w.times(d.discountRate));
            weightDenom = weightDenom.plus(w);
        }
    }
    const weightedAverageRemainingTermYears = weightDenom.greaterThan(0)
        ? weightedTermNum.dividedBy(weightDenom).toDecimalPlaces(2).toNumber()
        : 0;
    const weightedAverageDiscountRate = weightDenom.greaterThan(0)
        ? weightedIbrNum.dividedBy(weightDenom).toDecimalPlaces(2).toNumber()
        : 0;

    // Helper: extract ROU, Liability, and P&L Gain/Loss modification adjustments inside [periodStart, repDate]
    const getModificationDeltasInRange = (
        leaseOrig: LeaseForReporting | undefined
    ): { rouDelta: number; liabDelta: number; gainLoss: number; count: number } => {
        if (!leaseOrig) return { rouDelta: 0, liabDelta: 0, gainLoss: 0, count: 0 };
        if (leaseOrig.modificationAdjustmentForPeriod != null && leaseOrig.modificationAdjustmentForPeriod !== 0) {
            return {
                rouDelta: leaseOrig.modificationAdjustmentForPeriod,
                liabDelta: leaseOrig.modificationAdjustmentForPeriod,
                gainLoss: 0,
                count: 1,
            };
        }
        const mods = leaseOrig.modificationHistory || [];
        let rouDelta = 0;
        let liabDelta = 0;
        let gainLoss = 0;
        let count = 0;
        if (mods.length > 0) {
            for (const m of mods) {
                if (!m || !m.effectiveDate) continue;
                const md = parseIsoDateUTC(m.effectiveDate);
                const inRange = periodStart
                    ? (md >= periodStart && md <= repDate)
                    : (md.getUTCFullYear() === repDate.getUTCFullYear() && md.getUTCMonth() === repDate.getUTCMonth());
                if (inRange) {
                    rouDelta += Number(m.rouAdjustment || 0);
                    liabDelta += Number(m.newLiability || 0) - Number(m.previousLiability || 0);
                    gainLoss += Number(m.totalGainLossPnl ?? m.gainLoss ?? 0);
                    count += 1;
                }
            }
        } else {
            // Fallback: detect implicit modification jumps directly in the schedule within [periodStart, repDate]
            const sched = leaseOrig.schedule || [];
            for (let i = 1; i < sched.length; i++) {
                const cur = sched[i];
                const prev = sched[i - 1];
                if (cur.isTerminationRow || !isRowInRange(cur, repDate, periodStart)) continue;
                const lJump = Number(cur.openingBalance || 0) - Number(prev.closingBalance || 0);
                const rJump = Number(cur.openingRou || 0) - Number(prev.closingRou || 0);
                if (Math.abs(lJump) > 0.5 || Math.abs(rJump) > 0.5) {
                    liabDelta += lJump;
                    rouDelta += rJump;
                    count += 1;
                }
            }
        }
        return { rouDelta: round2(rouDelta), liabDelta: round2(liabDelta), gainLoss: round2(gainLoss), count };
    };

    // ROU Asset Roll-Forward grouped by Asset Class (Ind AS 116.53(a), (h), (j) & Schedule III)
    const classMap = new Map<string, AssetClassRollForward>();
    for (const d of leaseDetails) {
        if (d.isExempt || d.isNotYetCommenced) continue;
        const leaseOrig = leases.find(l => l.id === d.id);
        const cls = d.scope || 'OTHER';
        if (!classMap.has(cls)) {
            classMap.set(cls, {
                assetClass: cls,
                leaseCount: 0,
                openingRou: 0,
                additions: 0,
                modifications: 0,
                depreciationForPeriod: 0,
                impairmentForPeriod: 0,
                derecognitions: 0,
                closingRou: 0,
            });
        }
        const bucket = classMap.get(cls)!;
        bucket.leaseCount += 1;

        const isNewInPeriod = periodStart != null && parseIsoDateUTC(d.commencementDate) >= periodStart;
        if (isNewInPeriod) {
            bucket.additions = round2(bucket.additions + (leaseOrig?.initialROU ?? d.openingROU));
        } else {
            bucket.openingRou = round2(bucket.openingRou + d.openingROU);
        }
        const modDeltas = getModificationDeltasInRange(leaseOrig);
        bucket.modifications = round2(bucket.modifications + modDeltas.rouDelta);
        bucket.depreciationForPeriod = round2(bucket.depreciationForPeriod + d.depreciationForPeriod);
        bucket.impairmentForPeriod = round2(bucket.impairmentForPeriod + (leaseOrig?.impairmentForPeriod || 0));

        // Capture ROU derecognition on early termination inside reporting range
        const termRow = (leaseOrig?.schedule || []).find(r => r.isTerminationRow && isRowInRange(r, repDate, periodStart));
        if (termRow) {
            bucket.derecognitions = round2(bucket.derecognitions + (termRow.openingRou || 0));
        }
        bucket.closingRou = round2(bucket.closingRou + d.closingROU);
    }

    // Lease Liability Movement Reconciliation (Ind AS 7.44A) & Separate Event Summaries
    let liabOpening = new Decimal(0);
    let liabAdditions = new Decimal(0);
    let liabModifications = new Decimal(0);
    let rouModificationsTotal = new Decimal(0);
    let modGainLossTotal = new Decimal(0);
    let modEventCount = 0;
    let liabFx = new Decimal(0);
    let liabTerminations = new Decimal(0);
    let rouTerminationsTotal = new Decimal(0);
    let termLeaseCount = 0;
    let totalTerminationPenaltyDec = new Decimal(0);
    let totalGainLossOnTerminationDec = new Decimal(0);
    let day0AdvanceExcludedPayments = new Decimal(0);

    for (const d of leaseDetails) {
        if (d.isExempt || d.isNotYetCommenced) continue;
        const leaseOrig = leases.find(l => l.id === d.id);
        const isNewInPeriod = periodStart != null && parseIsoDateUTC(d.commencementDate) >= periodStart;
        if (isNewInPeriod) {
            liabAdditions = liabAdditions.plus(leaseOrig?.initialLiability ?? d.openingLiability);
        } else {
            liabOpening = liabOpening.plus(d.openingLiability);
        }
        const modDeltas = getModificationDeltasInRange(leaseOrig);
        liabModifications = liabModifications.plus(modDeltas.liabDelta);
        rouModificationsTotal = rouModificationsTotal.plus(modDeltas.rouDelta);
        modGainLossTotal = modGainLossTotal.plus(modDeltas.gainLoss);
        modEventCount += modDeltas.count;
        const schedRows = leaseOrig?.schedule || [];
        const fxSum = schedRows
            .filter(r => isRowInRange(r, repDate, periodStart))
            .reduce((acc, r) => acc.plus(r.exchangeDifference || 0), new Decimal(0));
        liabFx = liabFx.plus(fxSum);

        // Ind AS 116.26: Period 1 Day-0 advance payment is excluded from initialLiability (capitalized directly to ROU),
        // so it must not be deducted again from Liability in the Ind AS 7.44A movement reconciliation.
        if (schedRows.length > 0 && isRowInRange(schedRows[0], repDate, periodStart)) {
            const r0 = schedRows[0];
            const isDay0Excluded =
                (r0.payment || 0) > 0 &&
                Math.abs(((r0.openingBalance || 0) + (r0.interest || 0)) - (r0.closingBalance || 0)) < 0.5;
            if (isDay0Excluded) {
                day0AdvanceExcludedPayments = day0AdvanceExcludedPayments.plus(r0.payment || 0);
            }
        }

        const termRow = schedRows.find(r => r.isTerminationRow && isRowInRange(r, repDate, periodStart));
        if (termRow) {
            termLeaseCount += 1;
            liabTerminations = liabTerminations.plus(termRow.openingBalance || 0);
            rouTerminationsTotal = rouTerminationsTotal.plus(termRow.openingRou || 0);
            const termPenalty = termRow.payment || 0;
            if (termPenalty > 0) {
                totalTerminationPenaltyDec = totalTerminationPenaltyDec.plus(termPenalty);
            }
            const computedTermGL = leaseOrig?.terminationGainLoss != null
                ? leaseOrig.terminationGainLoss
                : ((termRow.openingBalance || 0) - (termRow.openingRou || 0) - termPenalty);
            totalGainLossOnTerminationDec = totalGainLossOnTerminationDec.plus(computedTermGL);
        } else if (leaseOrig?.status === 'TERMINATED' && leaseOrig.terminationDate && leaseOrig.terminationGainLoss != null) {
            const td = parseIsoDateUTC(leaseOrig.terminationDate);
            const inRange = periodStart ? (td >= periodStart && td <= repDate) : (td.getUTCFullYear() === repDate.getUTCFullYear() && td.getUTCMonth() === repDate.getUTCMonth());
            if (inRange) {
                termLeaseCount += 1;
                totalGainLossOnTerminationDec = totalGainLossOnTerminationDec.plus(leaseOrig.terminationGainLoss);
            }
        }
    }

    const totalInterestForPeriod = sum(leaseDetails.map(d => d.interestForPeriod));
    const totalPaymentForPeriod = sum(leaseDetails.map(d => d.paymentForPeriod));
    const totalLiabilityCashPayments = new Decimal(totalPaymentForPeriod)
        .minus(day0AdvanceExcludedPayments)
        .toDecimalPlaces(2)
        .toNumber();
    const totalPrincipalPaid = sum(leaseDetails.map(d => d.principalPaidForPeriod));
    const totalShortTermLeaseExpense = sum(leaseDetails.map(d => d.shortTermLeaseExpense));
    const totalLowValueLeaseExpense = sum(leaseDetails.map(d => d.lowValueLeaseExpense));
    const totalVariableLeaseExpense = sum(leases.map(l => l.variableLeaseExpenseForPeriod || 0));
    const totalSubleaseIncome = sum(leases.map(l => l.subleaseIncomeForPeriod || 0));

    const totalUndiscounted = sum(leaseDetails.map(d => d.maturityAnalysis.totalUndiscountedLeasePayments));
    const totalFutureFinanceCharges = sum(leaseDetails.map(d => d.maturityAnalysis.lessFutureFinanceCharges));

    const totalDeferredTaxAsset = sum(leaseDetails.map(d => d.deferredTaxAsset));
    const totalDeferredTaxLiability = sum(leaseDetails.map(d => d.deferredTaxLiability));
    const netDeferredTax = round2(totalDeferredTaxAsset - totalDeferredTaxLiability);
    const totalTemporaryTimingDifference = round2(totalClosingLiability - totalClosingROU);

    const totalDepForPeriodVal = sum(leaseDetails.map(d => d.depreciationForPeriod));
    const modGLVal = modGainLossTotal.toDecimalPlaces(2).toNumber();
    const termGLVal = totalGainLossOnTerminationDec.toDecimalPlaces(2).toNumber();
    const fxDiffVal = liabFx.toDecimalPlaces(2).toNumber();
    const effectiveTaxRatePct = leases.find(l => l.taxRate != null)?.taxRate ?? 25.0;
    const rouByClassList = Array.from(classMap.values());
    const netOpImpact = round2(
        -totalDepForPeriodVal -
        totalShortTermLeaseExpense -
        totalLowValueLeaseExpense -
        totalVariableLeaseExpense +
        modGLVal +
        termGLVal +
        totalSubleaseIncome
    );
    const netFinImpact = round2(-totalInterestForPeriod + fxDiffVal);
    const nonCashModTerm = round2(modGLVal + termGLVal);
    const mpmAdjust = round2(totalDepForPeriodVal - nonCashModTerm - totalPaymentForPeriod);
    const mpmTaxEffect = round2(mpmAdjust * (effectiveTaxRatePct / 100));

    const indAs118Presentation: IndAs118PresentationSummary = {
        standardLabel: 'Ind AS 118 / IFRS 18 (Effective FY 2027-28; FY 2026-27 Comparative)',
        operatingCategory: {
            rouDepreciationExpense: totalDepForPeriodVal,
            shortTermLeaseExpense: totalShortTermLeaseExpense,
            lowValueLeaseExpense: totalLowValueLeaseExpense,
            variableLeaseExpense: totalVariableLeaseExpense,
            modificationGainLoss: modGLVal,
            terminationGainLoss: termGLVal,
            subleaseIncome: totalSubleaseIncome,
            netOperatingImpact: netOpImpact,
        },
        financingCategory: {
            leaseLiabilityInterestExpense: totalInterestForPeriod,
            fxDifferencesOnLeaseLiability: fxDiffVal,
            netFinancingImpact: netFinImpact,
        },
        investingCategory: {
            securityDepositInterestIncome: 0,
            netInvestingImpact: 0,
        },
        mpmLeaseEbitdaBridge: {
            rouDepreciationAddedBack: totalDepForPeriodVal,
            operatingLeaseExpensesRetained: round2(
                totalShortTermLeaseExpense + totalLowValueLeaseExpense + totalVariableLeaseExpense
            ),
            nonCashModTermGainLossAdjusted: nonCashModTerm,
            leaseCashRentPaid: totalPaymentForPeriod,
            netOperatingProfitToPreIndAs116EbitdaAdjust: mpmAdjust,
            applicableTaxRatePct: effectiveTaxRatePct,
            estimatedTaxEffectOnBridge: mpmTaxEffect,
        },
        cashFlowClassification: {
            startingSubtotal: 'Operating Profit (Amended Ind AS 7 / IAS 7)',
            leaseInterestPaidCategory: 'Financing Cash Outflow (Mandatory for General Corporates)',
            leasePrincipalPaidCategory: 'Financing Cash Outflow',
            shortTermLowValuePaidCategory: 'Operating Cash Outflow',
        },
        depreciationByAssetClass: rouByClassList.map(ac => ({
            assetClass: ac.assetClass,
            depreciationForPeriod: ac.depreciationForPeriod,
        })),
    };

    const summary: ReportingSummary = {
        reportingDate,
        ...(periodStartDate ? { periodStartDate } : {}),
        totalLeases: leaseDetails.length,
        activeLeases: activeLeases.length,
        expiredLeases: leaseDetails.filter(d => d.isExpired).length,
        notYetCommencedLeases: notYetCommencedLeases.length,
        exemptLeases: exemptLeases.length,
        totalOpeningLiability: sum(leaseDetails.map(d => d.openingLiability)),
        totalClosingLiability,
        totalCurrentLeaseLiability,
        totalNonCurrentLeaseLiability,
        totalInterestForPeriod,
        totalPaymentForPeriod,
        totalOpeningROU: sum(leaseDetails.map(d => d.openingROU)),
        totalClosingROU,
        totalDepreciationForPeriod: totalDepForPeriodVal,
        totalCumulativeInterest: sum(leaseDetails.map(d => d.cumulativeInterest)),
        totalCumulativeDepreciation: sum(leaseDetails.map(d => d.cumulativeDepreciation)),
        totalShortTermLeaseExpense,
        totalLowValueLeaseExpense,
        totalVariableLeaseExpense,
        totalSubleaseIncome,
        totalGainLossOnModification: modGLVal,
        totalGainLossOnTermination: termGLVal,
        totalFxTranslationDifference: fxDiffVal,
        modificationsSummary: {
            eventCount: modEventCount,
            liabilityAdjustment: liabModifications.toDecimalPlaces(2).toNumber(),
            rouAdjustment: rouModificationsTotal.toDecimalPlaces(2).toNumber(),
            gainLossPnl: modGLVal,
        },
        terminationsSummary: {
            leaseCount: termLeaseCount,
            liabilityDerecognized: liabTerminations.toDecimalPlaces(2).toNumber(),
            rouDerecognized: rouTerminationsTotal.toDecimalPlaces(2).toNumber(),
            penaltyPaid: totalTerminationPenaltyDec.toDecimalPlaces(2).toNumber(),
            gainLossPnl: termGLVal,
        },
        fxSummary: {
            liabilityFxDifference: fxDiffVal,
            rouFxDifference: 0,
        },
        totalUncommencedLeaseCommitments: sum(leaseDetails.map(d => d.uncommencedCommitment)),
        weightedAverageRemainingTermYears,
        weightedAverageDiscountRate,
        totalMaturityAnalysis: {
            lessThanOneYear: sum(leaseDetails.map(d => d.maturityAnalysis.lessThanOneYear)),
            oneToFiveYears: sum(leaseDetails.map(d => d.maturityAnalysis.oneToFiveYears)),
            moreThanFiveYears: sum(leaseDetails.map(d => d.maturityAnalysis.moreThanFiveYears)),
            year1: sum(leaseDetails.map(d => d.maturityAnalysis.year1)),
            year2: sum(leaseDetails.map(d => d.maturityAnalysis.year2)),
            year3: sum(leaseDetails.map(d => d.maturityAnalysis.year3)),
            year4: sum(leaseDetails.map(d => d.maturityAnalysis.year4)),
            year5: sum(leaseDetails.map(d => d.maturityAnalysis.year5)),
            year6Plus: sum(leaseDetails.map(d => d.maturityAnalysis.year6Plus)),
            totalUndiscountedLeasePayments: totalUndiscounted,
            lessFutureFinanceCharges: totalFutureFinanceCharges,
            presentValueOfLeaseLiability: totalClosingLiability,
        },
        rouRollForwardByAssetClass: rouByClassList,
        liabilityReconciliation: {
            openingLiability: liabOpening.toDecimalPlaces(2).toNumber(),
            additions: liabAdditions.toDecimalPlaces(2).toNumber(),
            interestAccretion: totalInterestForPeriod,
            modifications: liabModifications.toDecimalPlaces(2).toNumber(),
            fxTranslationDifference: fxDiffVal,
            cashPayments: totalLiabilityCashPayments,
            terminationsDerecognized: liabTerminations.toDecimalPlaces(2).toNumber(),
            closingLiability: totalClosingLiability,
        },
        cashFlowDisclosure: {
            totalCashOutflowForLeases: round2(
                totalPaymentForPeriod +
                totalTerminationPenaltyDec.toNumber() +
                totalShortTermLeaseExpense +
                totalLowValueLeaseExpense +
                totalVariableLeaseExpense
            ),
            principalPaidFinancing: totalPrincipalPaid,
            interestPaidFinancing: totalInterestForPeriod,
            terminationPenaltyPaid: totalTerminationPenaltyDec.toDecimalPlaces(2).toNumber(),
            shortTermAndLowValueOperating: round2(totalShortTermLeaseExpense + totalLowValueLeaseExpense),
            variableLeasePaymentsOperating: totalVariableLeaseExpense,
        },
        totalDeferredTaxAsset,
        totalDeferredTaxLiability,
        netDeferredTax,
        totalTemporaryTimingDifference,
        indAs118Presentation,
    };

    return { summary, leaseDetails };
}

// ─── Per-Lease Computation ───────────────────────────────────────────────────

function isRowInRange(row: ScheduleRow, repDate: Date, periodStart: Date | null): boolean {
    if (!row.date) return false;
    const d = parseIsoDateUTC(row.date);
    if (periodStart) {
        return d >= periodStart && d <= repDate;
    }
    return d.getUTCFullYear() === repDate.getUTCFullYear() && d.getUTCMonth() === repDate.getUTCMonth();
}

function emptyMaturity(): MaturityAnalysis {
    return {
        lessThanOneYear: 0,
        oneToFiveYears: 0,
        moreThanFiveYears: 0,
        year1: 0,
        year2: 0,
        year3: 0,
        year4: 0,
        year5: 0,
        year6Plus: 0,
        totalUndiscountedLeasePayments: 0,
        lessFutureFinanceCharges: 0,
        presentValueOfLeaseLiability: 0,
    };
}

function computeLeaseAtDate(
    repDate: Date,
    periodStart: Date | null,
    lease: LeaseForReporting
): LeaseReportDetail {
    const commDate = lease.commencementDate ? parseIsoDateUTC(lease.commencementDate) : new Date();
    const commIso = lease.commencementDate ? lease.commencementDate.split('T')[0] : commDate.toISOString().split('T')[0];
    const paymentFrequency = lease.paymentFrequency || 'MONTHLY';
    const periodsPerYear = FREQ_MAP[paymentFrequency] || 12;
    const monthsPerPeriod = Math.round(12 / periodsPerYear);
    const schedule = lease.schedule || [];
    const scope = lease.scope || 'OTHER';
    const isExempt = Boolean(lease.isExempt) || (schedule.length > 0 && Boolean(schedule[0].isExemptExpense));
    const exemptionType = lease.exemptionType || (isExempt ? 'SHORT_TERM' : 'NONE');

    // ── CASE 1: Pre-Commencement Lease (Ind AS 116.22 & 59(b)(iv)) ───────────
    // Strictly ZERO on Balance Sheet before commencement; undiscounted sum disclosed as commitment.
    if (repDate < commDate) {
        const commitment = schedule.reduce((acc, r) => acc.plus(r.payment || 0), new Decimal(0)).toDecimalPlaces(2).toNumber();
        return {
            id: lease.id,
            title: lease.title,
            scope,
            commencementDate: commIso,
            paymentFrequency,
            discountRate: lease.discountRate,
            termMonths: lease.termMonths,
            reportingPeriod: 0,
            openingLiability: 0,
            closingLiability: 0,
            currentLeaseLiability: 0,
            nonCurrentLeaseLiability: 0,
            interestForPeriod: 0,
            paymentForPeriod: 0,
            principalPaidForPeriod: 0,
            openingROU: 0,
            closingROU: 0,
            depreciationForPeriod: 0,
            cumulativeInterest: 0,
            cumulativeDepreciation: 0,
            isExpired: false,
            isNotYetCommenced: true,
            isExempt,
            exemptionType,
            shortTermLeaseExpense: 0,
            lowValueLeaseExpense: 0,
            remainingTermMonths: lease.termMonths,
            uncommencedCommitment: commitment,
            maturityAnalysis: emptyMaturity(),
            deferredTaxAsset: 0,
            deferredTaxLiability: 0,
            netDeferredTax: 0,
            temporaryTimingDifference: 0,
        };
    }

    // ── CASE 2: Exempt Lease (Ind AS 116.5–6: Short-Term or Low-Value) ───────
    if (isExempt) {
        let expForPeriod = new Decimal(0);
        for (const r of schedule) {
            if (isRowInRange(r, repDate, periodStart)) {
                expForPeriod = expForPeriod.plus(r.straightLineExpense ?? r.payment ?? 0);
            }
        }
        const expNum = expForPeriod.toDecimalPlaces(2).toNumber();
        return {
            id: lease.id,
            title: lease.title,
            scope,
            commencementDate: commIso,
            paymentFrequency,
            discountRate: lease.discountRate,
            termMonths: lease.termMonths,
            reportingPeriod: 0,
            openingLiability: 0,
            closingLiability: 0,
            currentLeaseLiability: 0,
            nonCurrentLeaseLiability: 0,
            interestForPeriod: 0,
            paymentForPeriod: 0,
            principalPaidForPeriod: 0,
            openingROU: 0,
            closingROU: 0,
            depreciationForPeriod: 0,
            cumulativeInterest: 0,
            cumulativeDepreciation: 0,
            isExpired: false,
            isNotYetCommenced: false,
            isExempt: true,
            exemptionType,
            shortTermLeaseExpense: exemptionType === 'SHORT_TERM' ? expNum : 0,
            lowValueLeaseExpense: exemptionType === 'LOW_VALUE' ? expNum : 0,
            remainingTermMonths: 0,
            uncommencedCommitment: 0,
            maturityAnalysis: emptyMaturity(),
            deferredTaxAsset: 0,
            deferredTaxLiability: 0,
            netDeferredTax: 0,
            temporaryTimingDifference: 0,
        };
    }

    // ── CASE 3: Active / Modified / Terminated / Expired On-Balance-Sheet Lease
    // Match exact reporting period using schedule dates when available (frequency-safe!),
    // falling back to frequency-aware elapsed periods.
    let matchedIndex = -1;
    const hasDates = schedule.length > 0 && schedule.every(r => Boolean(r.date));

    if (hasDates) {
        for (let i = 0; i < schedule.length; i++) {
            if (parseIsoDateUTC(schedule[i].date!) <= repDate) {
                matchedIndex = i;
            } else {
                break;
            }
        }
    } else {
        const elapsed = computeElapsedPeriods(commDate, repDate, periodsPerYear);
        matchedIndex = elapsed > 0 ? Math.min(elapsed - 1, schedule.length - 1) : -1;
    }

    // If commencementDate <= repDate < first schedule row date (e.g., arrears quarterly lease at Month 1)
    const isBeforeFirstRow = matchedIndex === -1;
    const lastRow = schedule[schedule.length - 1];
    const isTerminatedOrZero =
        lease.status === 'TERMINATED' &&
        matchedIndex >= 0 &&
        schedule[matchedIndex]?.isTerminationRow === true;
    const isExpired =
        schedule.length === 0 ||
        isTerminatedOrZero ||
        (hasDates && lastRow?.date != null && repDate > parseIsoDateUTC(lastRow.date) && (lastRow.closingBalance || 0) <= 0.01);

    const reportingPeriod = isBeforeFirstRow ? 0 : matchedIndex + 1;
    const currentRow = isBeforeFirstRow ? null : schedule[matchedIndex];

    // Closing balances as of reportingDate
    const closingLiab = isBeforeFirstRow
        ? lease.initialLiability
        : (currentRow?.closingBalance ?? 0);
    const closingROU = isBeforeFirstRow
        ? lease.initialROU
        : (currentRow?.closingRou ?? 0);

    // Opening balances & P&L for the reporting period (either [periodStart, repDate] or single matched period)
    let openingLiab: number;
    let openingROU: number;
    let interestForPeriod = new Decimal(0);
    let paymentForPeriod = new Decimal(0);
    let principalForPeriod = new Decimal(0);
    let depForPeriod = new Decimal(0);

    if (periodStart) {
        // Find opening balance just prior to periodStart
        let preRangeIdx = -1;
        for (let i = 0; i < schedule.length; i++) {
            if (schedule[i].date && parseIsoDateUTC(schedule[i].date!) < periodStart) {
                preRangeIdx = i;
            }
        }
        openingLiab = preRangeIdx >= 0 ? (schedule[preRangeIdx].closingBalance ?? 0) : lease.initialLiability;
        openingROU = preRangeIdx >= 0 ? (schedule[preRangeIdx].closingRou ?? 0) : lease.initialROU;

        for (let i = 0; i < schedule.length; i++) {
            const r = schedule[i];
            if (r.date) {
                const rd = parseIsoDateUTC(r.date);
                if (rd >= periodStart && rd <= repDate) {
                    if (r.isTerminationRow) {
                        // Ind AS 7.43-44A: Termination derecognition is non-cash; settlement penalty is disclosed separately, not as liability principal/payment.
                        continue;
                    }
                    interestForPeriod = interestForPeriod.plus(r.interest || 0);
                    paymentForPeriod = paymentForPeriod.plus(r.payment || 0);
                    const rawPrin = r.principalReduction != null ? r.principalReduction : (r.payment || 0) - (r.interest || 0);
                    principalForPeriod = principalForPeriod.plus(Math.max(0, rawPrin));
                    depForPeriod = depForPeriod.plus(r.depreciation || 0);
                }
            }
        }
    } else if (currentRow) {
        openingLiab = currentRow.openingBalance ?? 0;
        openingROU = currentRow.openingRou ?? 0;
        if (!currentRow.isTerminationRow) {
            interestForPeriod = new Decimal(currentRow.interest || 0);
            paymentForPeriod = new Decimal(currentRow.payment || 0);
            const rawCurPrin = currentRow.principalReduction != null
                ? currentRow.principalReduction
                : (currentRow.payment || 0) - (currentRow.interest || 0);
            principalForPeriod = new Decimal(Math.max(0, rawCurPrin));
            depForPeriod = new Decimal(currentRow.depreciation || 0);
        }
    } else {
        openingLiab = lease.initialLiability;
        openingROU = lease.initialROU;
    }

    // Cumulative interest & depreciation up to reportingDate
    let cumulativeInterest = new Decimal(0);
    let cumulativeDepreciation = new Decimal(0);
    for (let i = 0; i <= matchedIndex && i < schedule.length; i++) {
        cumulativeInterest = cumulativeInterest.plus(schedule[i].interest || 0);
        cumulativeDepreciation = cumulativeDepreciation.plus(schedule[i].depreciation || 0);
    }

    // Maturity Analysis (Undiscounted future cash flows AFTER reportingDate — frequency & date accurate!)
    // + Current vs Non-Current Lease Liability Split (Ind AS 1.69 / Schedule III)
    let lessThanOneYear = new Decimal(0);
    let oneToFiveYears = new Decimal(0);
    let moreThanFiveYears = new Decimal(0);
    let year1 = new Decimal(0), year2 = new Decimal(0), year3 = new Decimal(0);
    let year4 = new Decimal(0), year5 = new Decimal(0), year6Plus = new Decimal(0);
    let totalUndiscounted = new Decimal(0);
    let totalFutureInterest = new Decimal(0);
    let hitFutureTermination = false;
    let currentPrincipal = new Decimal(0);
    let remainingPeriodsCount = 0;

    for (let i = matchedIndex + 1; i < schedule.length; i++) {
        const r = schedule[i];
        if (r.isTerminationRow) {
            hitFutureTermination = true;
            break;
        }
        const pay = new Decimal(r.payment || 0);
        totalFutureInterest = totalFutureInterest.plus(r.interest || 0);
        remainingPeriodsCount += 1;

        // Calculate exact months ahead from reportingDate (handles monthly, quarterly, semi-annual, annual!)
        let monthsAhead: number;
        if (r.date) {
            const rd = parseIsoDateUTC(r.date);
            monthsAhead =
                (rd.getUTCFullYear() - repDate.getUTCFullYear()) * 12 +
                (rd.getUTCMonth() - repDate.getUTCMonth()) +
                (rd.getUTCDate() > repDate.getUTCDate() ? 0.5 : 0);
        } else {
            monthsAhead = remainingPeriodsCount * monthsPerPeriod;
        }

        if (monthsAhead <= 12) {
            lessThanOneYear = lessThanOneYear.plus(pay);
            year1 = year1.plus(pay);
            // Net liability reduction over next 12 months (Opening - Closing) properly nets any rent-free
            // accrued interest capitalisations against subsequent principal repayments (Ind AS 1.69 / Schedule III).
            const netLiabReduction = new Decimal(r.openingBalance ?? 0).minus(r.closingBalance ?? 0);
            currentPrincipal = currentPrincipal.plus(netLiabReduction);
        } else if (monthsAhead <= 24) {
            oneToFiveYears = oneToFiveYears.plus(pay);
            year2 = year2.plus(pay);
        } else if (monthsAhead <= 36) {
            oneToFiveYears = oneToFiveYears.plus(pay);
            year3 = year3.plus(pay);
        } else if (monthsAhead <= 48) {
            oneToFiveYears = oneToFiveYears.plus(pay);
            year4 = year4.plus(pay);
        } else if (monthsAhead <= 60) {
            oneToFiveYears = oneToFiveYears.plus(pay);
            year5 = year5.plus(pay);
        } else {
            moreThanFiveYears = moreThanFiveYears.plus(pay);
            year6Plus = year6Plus.plus(pay);
        }

        totalUndiscounted = totalUndiscounted.plus(pay);
    }

    const currentLeaseLiability = round2(
        Math.max(0, Math.min(closingLiab, currentPrincipal.toNumber()))
    );
    const nonCurrentLeaseLiability = round2(Math.max(0, closingLiab - currentLeaseLiability));
    const totalUndiscountedNum = totalUndiscounted.toDecimalPlaces(2).toNumber();
    // If a future termination row truncates payments after reportingDate, use exact scheduled future interest
    // so Future Finance Charges stays accurate instead of clamping to 0.
    const lessFutureFinanceCharges = hitFutureTermination
        ? totalFutureInterest.toDecimalPlaces(2).toNumber()
        : round2(Math.max(0, totalUndiscountedNum - closingLiab));

    const maturityAnalysis: MaturityAnalysis = {
        lessThanOneYear: lessThanOneYear.toDecimalPlaces(2).toNumber(),
        oneToFiveYears: oneToFiveYears.toDecimalPlaces(2).toNumber(),
        moreThanFiveYears: moreThanFiveYears.toDecimalPlaces(2).toNumber(),
        year1: year1.toDecimalPlaces(2).toNumber(),
        year2: year2.toDecimalPlaces(2).toNumber(),
        year3: year3.toDecimalPlaces(2).toNumber(),
        year4: year4.toDecimalPlaces(2).toNumber(),
        year5: year5.toDecimalPlaces(2).toNumber(),
        year6Plus: year6Plus.toDecimalPlaces(2).toNumber(),
        totalUndiscountedLeasePayments: totalUndiscountedNum,
        lessFutureFinanceCharges,
        presentValueOfLeaseLiability: round2(closingLiab),
    };

    // Ind AS 12 / IAS 12 (2023 Single Transaction Amendment): Gross DTA & Gross DTL
    const taxRate = (lease.taxRate ?? 25.0) / 100.0;
    const deferredTaxAsset = new Decimal(closingLiab).times(taxRate).toDecimalPlaces(2).toNumber();
    const deferredTaxLiability = new Decimal(closingROU).times(taxRate).toDecimalPlaces(2).toNumber();
    const netDeferredTax = round2(deferredTaxAsset - deferredTaxLiability);
    const temporaryTimingDifference = round2(closingLiab - closingROU);

    return {
        id: lease.id,
        title: lease.title,
        scope,
        commencementDate: commIso,
        paymentFrequency,
        discountRate: lease.discountRate,
        termMonths: lease.termMonths,
        reportingPeriod,
        openingLiability: round2(openingLiab),
        closingLiability: round2(closingLiab),
        currentLeaseLiability,
        nonCurrentLeaseLiability,
        interestForPeriod: interestForPeriod.toDecimalPlaces(2).toNumber(),
        paymentForPeriod: paymentForPeriod.toDecimalPlaces(2).toNumber(),
        principalPaidForPeriod: principalForPeriod.toDecimalPlaces(2).toNumber(),
        openingROU: round2(openingROU),
        closingROU: round2(closingROU),
        depreciationForPeriod: depForPeriod.toDecimalPlaces(2).toNumber(),
        cumulativeInterest: cumulativeInterest.toDecimalPlaces(2).toNumber(),
        cumulativeDepreciation: cumulativeDepreciation.toDecimalPlaces(2).toNumber(),
        isExpired,
        isNotYetCommenced: false,
        isExempt: false,
        exemptionType: 'NONE',
        shortTermLeaseExpense: 0,
        lowValueLeaseExpense: 0,
        remainingTermMonths: remainingPeriodsCount * monthsPerPeriod,
        uncommencedCommitment: 0,
        maturityAnalysis,
        deferredTaxAsset,
        deferredTaxLiability,
        netDeferredTax,
        temporaryTimingDifference,
    };
}

function round2(val: number): number {
    return new Decimal(val || 0).toDecimalPlaces(2).toNumber();
}
