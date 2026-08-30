import Decimal from 'decimal.js';

// ─── Types ───────────────────────────────────────────────────────────────────

interface ScheduleRow {
    period: number;
    date?: string;
    openingBalance: number;
    payment: number;
    interest: number;
    closingBalance: number;
    openingRou?: number;
    depreciation?: number;
    closingRou?: number;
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
}

interface LeaseForReporting {
    id: string;
    title: string;
    termMonths: number;
    monthlyPayment: number;
    discountRate: number;
    initialLiability: number;
    initialROU: number;
    commencementDate?: string;   // ISO date string
    taxRate?: number;            // e.g. 25.0 for 25%
    schedule: ScheduleRow[];
}

export interface LeaseReportDetail {
    id: string;
    title: string;
    commencementDate: string;
    discountRate: number;
    termMonths: number;
    reportingPeriod: number;            // 1-indexed period matching reporting date
    openingLiability: number;
    closingLiability: number;
    interestForPeriod: number;
    paymentForPeriod: number;
    openingROU: number;
    closingROU: number;
    depreciationForPeriod: number;
    cumulativeInterest: number;
    cumulativeDepreciation: number;
    isExpired: boolean;                  // true if reporting date is beyond lease end
    maturityAnalysis: MaturityAnalysis;
    temporaryTimingDifference: number;   // ROU Asset - Lease Liability
    deferredTaxAsset: number;
    deferredTaxLiability: number;
}

export interface ReportingSummary {
    reportingDate: string;
    totalLeases: number;
    activeLeases: number;
    expiredLeases: number;
    totalOpeningLiability: number;
    totalClosingLiability: number;
    totalInterestForPeriod: number;
    totalPaymentForPeriod: number;
    totalOpeningROU: number;
    totalClosingROU: number;
    totalDepreciationForPeriod: number;
    totalCumulativeInterest: number;
    totalCumulativeDepreciation: number;
    totalMaturityAnalysis: MaturityAnalysis;
    totalTemporaryTimingDifference: number;
    totalDeferredTaxAsset: number;
    totalDeferredTaxLiability: number;
}

export interface ReportingResult {
    summary: ReportingSummary;
    leaseDetails: LeaseReportDetail[];
}

// ─── Reporting Engine ────────────────────────────────────────────────────────

/**
 * Generates a reporting snapshot at a given date for a portfolio of leases.
 * For each lease, determines which period matches the reporting date based on
 * the commencement date, and extracts the schedule data at that point.
 */
export function generateReportingSnapshot(
    reportingDate: string,
    leases: LeaseForReporting[]
): ReportingResult {
    const repDate = new Date(reportingDate);
    const leaseDetails: LeaseReportDetail[] = [];

    for (const lease of leases) {
        const detail = computeLeaseAtDate(repDate, lease);
        leaseDetails.push(detail);
    }

    // Aggregate summary
    const activeLeases = leaseDetails.filter(d => !d.isExpired);
    const summary: ReportingSummary = {
        reportingDate,
        totalLeases: leaseDetails.length,
        activeLeases: activeLeases.length,
        expiredLeases: leaseDetails.length - activeLeases.length,
        totalOpeningLiability: round(leaseDetails.reduce((s, d) => s + d.openingLiability, 0)),
        totalClosingLiability: round(leaseDetails.reduce((s, d) => s + d.closingLiability, 0)),
        totalInterestForPeriod: round(leaseDetails.reduce((s, d) => s + d.interestForPeriod, 0)),
        totalPaymentForPeriod: round(leaseDetails.reduce((s, d) => s + d.paymentForPeriod, 0)),
        totalOpeningROU: round(leaseDetails.reduce((s, d) => s + d.openingROU, 0)),
        totalClosingROU: round(leaseDetails.reduce((s, d) => s + d.closingROU, 0)),
        totalDepreciationForPeriod: round(leaseDetails.reduce((s, d) => s + d.depreciationForPeriod, 0)),
        totalCumulativeInterest: round(leaseDetails.reduce((s, d) => s + d.cumulativeInterest, 0)),
        totalCumulativeDepreciation: round(leaseDetails.reduce((s, d) => s + d.cumulativeDepreciation, 0)),
        totalTemporaryTimingDifference: round(leaseDetails.reduce((s, d) => s + d.temporaryTimingDifference, 0)),
        totalDeferredTaxAsset: round(leaseDetails.reduce((s, d) => s + d.deferredTaxAsset, 0)),
        totalDeferredTaxLiability: round(leaseDetails.reduce((s, d) => s + d.deferredTaxLiability, 0)),
        totalMaturityAnalysis: {
            lessThanOneYear: round(leaseDetails.reduce((s, d) => s + d.maturityAnalysis.lessThanOneYear, 0)),
            oneToFiveYears: round(leaseDetails.reduce((s, d) => s + d.maturityAnalysis.oneToFiveYears, 0)),
            moreThanFiveYears: round(leaseDetails.reduce((s, d) => s + d.maturityAnalysis.moreThanFiveYears, 0)),
            year1: round(leaseDetails.reduce((s, d) => s + d.maturityAnalysis.year1, 0)),
            year2: round(leaseDetails.reduce((s, d) => s + d.maturityAnalysis.year2, 0)),
            year3: round(leaseDetails.reduce((s, d) => s + d.maturityAnalysis.year3, 0)),
            year4: round(leaseDetails.reduce((s, d) => s + d.maturityAnalysis.year4, 0)),
            year5: round(leaseDetails.reduce((s, d) => s + d.maturityAnalysis.year5, 0)),
            year6Plus: round(leaseDetails.reduce((s, d) => s + d.maturityAnalysis.year6Plus, 0)),
            totalUndiscountedLeasePayments: round(leaseDetails.reduce((s, d) => s + d.maturityAnalysis.totalUndiscountedLeasePayments, 0))
        }
    };

    return { summary, leaseDetails };
}

// ─── Helpers ─────────────────────────────────────────────────────────────────

function computeLeaseAtDate(repDate: Date, lease: LeaseForReporting): LeaseReportDetail {
    const commDate = lease.commencementDate ? new Date(lease.commencementDate) : new Date();
    const schedule = lease.schedule;

    // Determine reporting period (1-indexed)
    const monthsPassed = (repDate.getFullYear() - commDate.getFullYear()) * 12
        + (repDate.getMonth() - commDate.getMonth());

    const isExpired = monthsPassed > lease.termMonths || monthsPassed < 0;

    // Clamp to valid range
    let reportingPeriod: number;
    if (monthsPassed <= 0) {
        reportingPeriod = 1;
    } else if (monthsPassed > lease.termMonths) {
        reportingPeriod = lease.termMonths;
    } else {
        reportingPeriod = monthsPassed;
    }

    // Get the row at the reporting period
    const rowIndex = Math.min(reportingPeriod - 1, schedule.length - 1);
    const row = schedule[rowIndex] || schedule[0];

    // Compute ROU values — use actual schedule values if present, fall back to straight-line
    const periodicDepreciation = lease.termMonths > 0 ? lease.initialROU / lease.termMonths : 0;
    const elapsedPeriods = Math.min(reportingPeriod, lease.termMonths);

    const hasActualRou = row.openingRou != null && row.closingRou != null;
    const openingROU = hasActualRou ? (row.openingRou ?? 0) : Math.max(0, lease.initialROU - periodicDepreciation * (elapsedPeriods - 1));
    const closingROU = hasActualRou ? (row.closingRou ?? 0) : Math.max(0, lease.initialROU - periodicDepreciation * elapsedPeriods);
    const actualDepreciation = row.depreciation ?? periodicDepreciation;

    // Cumulative calculations
    let cumulativeInterest = 0;
    let cumulativeDepreciation = 0;
    for (let i = 0; i < elapsedPeriods && i < schedule.length; i++) {
        cumulativeInterest += schedule[i].interest || 0;
        cumulativeDepreciation += schedule[i].depreciation ?? periodicDepreciation;
    }

    // Maturity Analysis (Undiscounted future payments)
    let lessThanOneYear = 0;
    let oneToFiveYears = 0;
    let moreThanFiveYears = 0;
    let totalUndiscountedLeasePayments = 0;

    let year1 = 0, year2 = 0, year3 = 0, year4 = 0, year5 = 0, year6Plus = 0;
    for (let i = reportingPeriod; i < schedule.length; i++) {
        const payment = schedule[i].payment || 0;
        const remainingMonths = i - reportingPeriod + 1;
        if (remainingMonths <= 12) {
            lessThanOneYear += payment;
            year1 += payment;
        } else if (remainingMonths <= 24) {
            oneToFiveYears += payment;
            year2 += payment;
        } else if (remainingMonths <= 36) {
            oneToFiveYears += payment;
            year3 += payment;
        } else if (remainingMonths <= 48) {
            oneToFiveYears += payment;
            year4 += payment;
        } else if (remainingMonths <= 60) {
            oneToFiveYears += payment;
            year5 += payment;
        } else {
            moreThanFiveYears += payment;
            year6Plus += payment;
        }
        totalUndiscountedLeasePayments += payment;
    }

    const maturityAnalysis: MaturityAnalysis = {
        lessThanOneYear,
        oneToFiveYears,
        moreThanFiveYears,
        year1,
        year2,
        year3,
        year4,
        year5,
        year6Plus,
        totalUndiscountedLeasePayments
    };

    // Deferred Tax 
    const temporaryTimingDifference = (row.closingBalance || 0) - closingROU; // Ind AS 12 / IAS 12 approach
    let deferredTaxAsset = 0;
    let deferredTaxLiability = 0;
    const taxRate = (lease.taxRate || 25.0) / 100.0;
    if (temporaryTimingDifference > 0) {
        deferredTaxAsset = temporaryTimingDifference * taxRate;
    } else {
        deferredTaxLiability = Math.abs(temporaryTimingDifference) * taxRate;
    }

    return {
        id: lease.id,
        title: lease.title,
        commencementDate: lease.commencementDate || commDate.toISOString().split('T')[0],
        discountRate: lease.discountRate,
        termMonths: lease.termMonths,
        reportingPeriod,
        openingLiability: row.openingBalance || 0,
        closingLiability: row.closingBalance || 0,
        interestForPeriod: row.interest || 0,
        paymentForPeriod: row.payment || 0,
        openingROU: round(openingROU),
        closingROU: round(closingROU),
        depreciationForPeriod: round(actualDepreciation),
        cumulativeInterest: round(cumulativeInterest),
        cumulativeDepreciation: round(cumulativeDepreciation),
        isExpired,
        maturityAnalysis,
        temporaryTimingDifference: round(temporaryTimingDifference),
        deferredTaxAsset: round(deferredTaxAsset),
        deferredTaxLiability: round(deferredTaxLiability),
    };
}

function round(val: number): number {
    return Math.round(val * 100) / 100;
}
