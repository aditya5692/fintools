import Decimal from 'decimal.js';
import ExcelJS from 'exceljs';
import {
    FREQ_MAP,
    computeTotalPeriods,
    computeElapsedPeriods,
} from '../helpers';
import { AmortizationRow } from './amortization';
import {
    JournalEntry,
    computeModifiedRetrospective,
    computeModifiedRetrospectiveC8b1,
    computeFullRetrospective,
} from './transition';

export type AdoptionApproach =
    | 'MODIFIED_RETROSPECTIVE_C8B2'
    | 'MODIFIED_RETROSPECTIVE_C8B1'
    | 'FULL_RETROSPECTIVE';

export interface BulkAdoptionLeaseInput {
    title: string;
    contractReference?: string;
    vendor?: string;
    scope?: string;
    currency?: string;
    originalStartDate?: string;
    originalTermMonths?: number;
    remainingTermMonths: number;
    periodicPayment: number;
    paymentFrequency?: string;
    paymentTiming?: string;
    ibr?: number;
    originalIBR?: number;
    ibrType?: string;
    escalationRate?: number;
    escalationFrequencyMonths?: number;
    rentFreePeriods?: number;
    prepaidAccrued?: number;
    leaseIncentives?: number;
    onerousLeaseProvision?: number;
    initialDirectCosts?: number;
    restorationCosts?: number;
    securityDeposit?: number;
    extensionMonths?: number;
    extensionReasonablyCertain?: boolean;
    isLowValueAsset?: boolean;
}

export interface BulkAdoptionInput {
    approach: AdoptionApproach;
    transitionDate: string;
    defaultIBR?: number;
    taxRate?: number;
    applyShortTermExpedient?: boolean;
    applyLowValueExemption?: boolean;
    excludeInitialDirectCosts?: boolean;
    leases: BulkAdoptionLeaseInput[];
}

export type AdoptionLeaseStatus =
    | 'RECOGNISED'
    | 'EXEMPT_SHORT_TERM'
    | 'EXEMPT_LOW_VALUE';

export interface BulkAdoptionLeaseResult {
    title: string;
    contractReference: string;
    vendor: string;
    scope: string;
    currency: string;
    originalStartDate?: string;
    remainingTermMonths: number;
    effectiveRemainingMonths: number;
    periodicPayment: number;
    paymentFrequency: string;
    paymentTiming: string;
    appliedIBR: number;
    escalationRate: number;
    escalationFrequencyMonths: number;
    securityDeposit: number;
    restorationCosts: number;
    status: AdoptionLeaseStatus;
    exemptionNote?: string;
    undiscountedCommitments: number;
    leaseLiability: number;
    rouAsset: number;
    retainedEarningsAdjustment: number;
    deferredTaxAdjustment: number;
    netRetainedEarningsImpact: number;
    prospectiveSchedule: AmortizationRow[];
}

export interface BulkAdoptionResult {
    approach: AdoptionApproach;
    transitionDate: string;
    expedientsApplied: {
        shortTermC10c: boolean;
        lowValuePara5: boolean;
        excludeIdcC10d: boolean;
    };
    summary: {
        totalLeases: number;
        recognisedCount: number;
        exemptShortTermCount: number;
        exemptLowValueCount: number;
        totalOpeningLiability: number;
        totalOpeningRou: number;
        totalRetainedEarningsAdjustment: number;
        totalDeferredTaxAdjustment: number;
        netEquityImpact: number;
        weightedAverageIBR: number;
    };
    c12Reconciliation: {
        undiscountedOperatingLeaseCommitments: number;
        lessShortTermExemption: number;
        lessLowValueExemption: number;
        plusExtensionOptionsReasonablyCertain: number;
        netUndiscountedCommitmentsInScope: number;
        lessDiscountingEffect: number;
        weightedAverageTransitionIBR: number;
        openingIndAs116LeaseLiability: number;
    };
    consolidatedJournalEntries: JournalEntry[];
    leases: BulkAdoptionLeaseResult[];
}

function buildEscalatedCashFlows(
    periods: number,
    baseRent: number,
    periodsPerYear: number,
    escalationRate: number,
    escalationFrequencyMonths: number,
    rentFreePeriods: number
): number[] {
    const monthsPerPeriod = 12 / periodsPerYear;
    const escRate = Math.max(0, escalationRate) / 100;
    const escFreqPeriods = Math.max(1, Math.round(Math.max(1, escalationFrequencyMonths) / monthsPerPeriod));
    const free = Math.max(0, rentFreePeriods);
    const out: number[] = [];

    for (let p = 0; p < periods; p++) {
        if (p < free) {
            out.push(0);
            continue;
        }
        const steps = escRate > 0 ? Math.floor(p / escFreqPeriods) : 0;
        const amt = new Decimal(Math.max(0, baseRent)).times(new Decimal(1 + escRate).pow(steps));
        out.push(amt.toDecimalPlaces(4).toNumber());
    }
    return out;
}

function reconstructPastFlows(
    elapsedPeriods: number,
    firstRemainingRent: number,
    periodsPerYear: number,
    escalationRate: number,
    escalationFrequencyMonths: number
): number[] {
    const monthsPerPeriod = 12 / periodsPerYear;
    const escRate = Math.max(0, escalationRate) / 100;
    const escFreqPeriods = Math.max(1, Math.round(Math.max(1, escalationFrequencyMonths) / monthsPerPeriod));
    const past: number[] = [];
    for (let p = elapsedPeriods; p >= 1; p--) {
        const stepsBack = escRate > 0 ? Math.ceil(p / escFreqPeriods) : 0;
        const amt = new Decimal(Math.max(0, firstRemainingRent)).dividedBy(
            new Decimal(1 + escRate).pow(stepsBack)
        );
        past.push(amt.toDecimalPlaces(4).toNumber());
    }
    return past;
}

/**
 * Portfolio-level First-Time Adoption Engine for Ind AS 116 / IFRS 16 / Ind AS 101.
 * Supports C8(b)(ii), C8(b)(i), and Full Retrospective (C3), including
 * C10 practical expedients, Ind AS 12 deferred tax, consolidated Day-1 journals,
 * and the mandatory Para C12 Operating Lease Commitments Reconciliation Bridge.
 */
export function computeBulkTransitionAdoption(input: BulkAdoptionInput): BulkAdoptionResult {
    const {
        approach,
        transitionDate,
        defaultIBR = 9.0,
        taxRate = 25.0,
        applyShortTermExpedient = true,
        applyLowValueExemption = true,
        excludeInitialDirectCosts = true,
        leases,
    } = input;

    if (!leases || leases.length === 0) {
        throw new Error('Add at least one lease to compute your transition.');
    }

    let sumUndiscountedBase = new Decimal(0);
    let sumShortTermExempt = new Decimal(0);
    let sumLowValueExempt = new Decimal(0);
    let sumExtensionUndiscounted = new Decimal(0);

    let totalLiab = new Decimal(0);
    let totalRou = new Decimal(0);
    let totalReAdj = new Decimal(0);
    let totalDtaAdj = new Decimal(0);
    let weightedIbrNumerator = new Decimal(0);

    // Accumulate consolidated Day-1 journal buckets so Dr == Cr strictly holds
    const journalTotals = new Map<string, { debit: Decimal; credit: Decimal; narration: string }>();
    const addJournal = (account: string, debit: number, credit: number, narration: string) => {
        if (debit === 0 && credit === 0) return;
        const cur = journalTotals.get(account) || {
            debit: new Decimal(0),
            credit: new Decimal(0),
            narration,
        };
        cur.debit = cur.debit.plus(debit);
        cur.credit = cur.credit.plus(credit);
        journalTotals.set(account, cur);
    };

    let recognisedCount = 0;
    let exemptShortTermCount = 0;
    let exemptLowValueCount = 0;

    const results: BulkAdoptionLeaseResult[] = leases.map((lease) => {
        const freq = (lease.paymentFrequency || 'MONTHLY').toUpperCase();
        const periodsPerYear = FREQ_MAP[freq] || 12;
        const timing = (lease.paymentTiming || 'END').toUpperCase();
        const ibrType = (lease.ibrType || 'ANNUALISED').toUpperCase();
        const escRate = lease.escalationRate ?? 0;
        const escFreqMonths = lease.escalationFrequencyMonths ?? 12;
        const rentFree = lease.rentFreePeriods ?? 0;

        const appliedIBR =
            approach === 'FULL_RETROSPECTIVE'
                ? (lease.originalIBR ?? lease.ibr ?? defaultIBR)
                : (lease.ibr ?? lease.originalIBR ?? defaultIBR);

        const extMonths = lease.extensionReasonablyCertain
            ? Math.max(0, lease.extensionMonths ?? 0)
            : 0;
        const effectiveRemainingMonths = lease.remainingTermMonths + extMonths;

        const basePeriods = computeTotalPeriods(lease.remainingTermMonths, periodsPerYear);
        const totalRemainingPeriods = computeTotalPeriods(effectiveRemainingMonths, periodsPerYear);

        const allRemainingFlows = buildEscalatedCashFlows(
            totalRemainingPeriods,
            lease.periodicPayment,
            periodsPerYear,
            escRate,
            escFreqMonths,
            rentFree
        );
        const baseFlows = allRemainingFlows.slice(0, basePeriods);
        const extFlows = allRemainingFlows.slice(basePeriods);

        const baseUndiscounted = baseFlows.reduce((s, v) => s.plus(v), new Decimal(0));
        const extUndiscounted = extFlows.reduce((s, v) => s.plus(v), new Decimal(0));
        const totalUndiscounted = baseUndiscounted.plus(extUndiscounted);

        sumUndiscountedBase = sumUndiscountedBase.plus(baseUndiscounted);

        // Practical Expedient 1: Short-term lease <= 12 months remaining (Ind AS 116.C10(c))
        if (applyShortTermExpedient && effectiveRemainingMonths <= 12) {
            exemptShortTermCount++;
            sumShortTermExempt = sumShortTermExempt.plus(baseUndiscounted);
            return {
                title: lease.title,
                contractReference: lease.contractReference || '',
                vendor: lease.vendor || '',
                scope: (lease.scope || 'PROPERTY').toUpperCase(),
                currency: (lease.currency || 'INR').toUpperCase(),
                originalStartDate: lease.originalStartDate,
                remainingTermMonths: lease.remainingTermMonths,
                effectiveRemainingMonths,
                periodicPayment: lease.periodicPayment,
                paymentFrequency: freq,
                paymentTiming: timing,
                appliedIBR,
                escalationRate: escRate,
                escalationFrequencyMonths: escFreqMonths,
                securityDeposit: lease.securityDeposit ?? 0,
                restorationCosts: lease.restorationCosts ?? 0,
                status: 'EXEMPT_SHORT_TERM',
                exemptionNote: 'Exempt under C10(c) — ≤ 12 months remaining; expense rent straight-line in P&L.',
                undiscountedCommitments: totalUndiscounted.toDecimalPlaces(2).toNumber(),
                leaseLiability: 0,
                rouAsset: 0,
                retainedEarningsAdjustment: 0,
                deferredTaxAdjustment: 0,
                netRetainedEarningsImpact: 0,
                prospectiveSchedule: [],
            };
        }

        // Practical Expedient 2: Low-value underlying asset (Ind AS 116.5 / B3-B8)
        if (applyLowValueExemption && lease.isLowValueAsset) {
            exemptLowValueCount++;
            sumLowValueExempt = sumLowValueExempt.plus(baseUndiscounted);
            return {
                title: lease.title,
                contractReference: lease.contractReference || '',
                vendor: lease.vendor || '',
                scope: (lease.scope || 'IT').toUpperCase(),
                currency: (lease.currency || 'INR').toUpperCase(),
                originalStartDate: lease.originalStartDate,
                remainingTermMonths: lease.remainingTermMonths,
                effectiveRemainingMonths,
                periodicPayment: lease.periodicPayment,
                paymentFrequency: freq,
                paymentTiming: timing,
                appliedIBR,
                escalationRate: escRate,
                escalationFrequencyMonths: escFreqMonths,
                securityDeposit: lease.securityDeposit ?? 0,
                restorationCosts: lease.restorationCosts ?? 0,
                status: 'EXEMPT_LOW_VALUE',
                exemptionNote: 'Exempt low-value asset (Para 5 / ≤ ₹4L); expense rent straight-line in P&L.',
                undiscountedCommitments: totalUndiscounted.toDecimalPlaces(2).toNumber(),
                leaseLiability: 0,
                rouAsset: 0,
                retainedEarningsAdjustment: 0,
                deferredTaxAdjustment: 0,
                netRetainedEarningsImpact: 0,
                prospectiveSchedule: [],
            };
        }

        recognisedCount++;
        sumExtensionUndiscounted = sumExtensionUndiscounted.plus(extUndiscounted);

        let res;
        if (approach === 'MODIFIED_RETROSPECTIVE_C8B1' || approach === 'FULL_RETROSPECTIVE') {
            let elapsedPeriods = 0;
            if (lease.originalStartDate && lease.originalStartDate < transitionDate) {
                elapsedPeriods = Math.max(
                    0,
                    computeElapsedPeriods(lease.originalStartDate, transitionDate, periodsPerYear)
                );
            } else if (
                lease.originalTermMonths != null &&
                lease.originalTermMonths > lease.remainingTermMonths
            ) {
                elapsedPeriods = Math.max(
                    0,
                    computeTotalPeriods(lease.originalTermMonths, periodsPerYear) - basePeriods
                );
            }

            const firstRemRent = allRemainingFlows.find((v) => v > 0) ?? lease.periodicPayment;
            const pastFlows =
                elapsedPeriods > 0
                    ? reconstructPastFlows(
                          elapsedPeriods,
                          firstRemRent,
                          periodsPerYear,
                          escRate,
                          escFreqMonths
                      )
                    : [];
            const fullFlows = [...pastFlows, ...allRemainingFlows];
            const effectiveOrigStart =
                lease.originalStartDate && lease.originalStartDate < transitionDate
                    ? lease.originalStartDate
                    : transitionDate;

            if (approach === 'MODIFIED_RETROSPECTIVE_C8B1') {
                res = computeModifiedRetrospectiveC8b1({
                    originalStartDate: effectiveOrigStart,
                    transitionDate,
                    fullCashFlows: fullFlows,
                    remainingPayments: allRemainingFlows,
                    ibr: appliedIBR,
                    remainingTerm: totalRemainingPeriods,
                    taxRate,
                    periodsPerYear,
                    paymentTiming: timing,
                    ibrType,
                });
            } else {
                res = computeFullRetrospective({
                    originalStartDate: effectiveOrigStart,
                    transitionDate,
                    fullCashFlows: fullFlows,
                    originalIBR: appliedIBR,
                    taxRate,
                    periodsPerYear,
                    paymentTiming: timing,
                    ibrType,
                });
            }
        } else {
            res = computeModifiedRetrospective(
                {
                    transitionDate,
                    remainingPayments: allRemainingFlows,
                    ibr: appliedIBR,
                    remainingTerm: totalRemainingPeriods,
                    prepaidAccrued: lease.prepaidAccrued ?? 0,
                    onerousLeaseProvision: lease.onerousLeaseProvision ?? 0,
                    initialDirectCosts: excludeInitialDirectCosts ? 0 : (lease.initialDirectCosts ?? 0),
                    leaseIncentives: lease.leaseIncentives ?? 0,
                    restorationCosts: lease.restorationCosts ?? 0,
                    taxRate,
                    periodsPerYear,
                    paymentTiming: timing,
                    ibrType,
                },
                'MODIFIED_RETROSPECTIVE_C8B2'
            );
        }

        totalLiab = totalLiab.plus(res.leaseLiability);
        totalRou = totalRou.plus(res.rouAsset);
        totalReAdj = totalReAdj.plus(res.retainedEarningsAdjustment);
        totalDtaAdj = totalDtaAdj.plus(res.deferredTaxOnRetainedEarnings);
        weightedIbrNumerator = weightedIbrNumerator.plus(res.leaseLiability.times(appliedIBR));

        for (const je of res.journalEntries) {
            addJournal(je.account, je.debit, je.credit, je.narration || '');
        }

        return {
            title: lease.title,
            contractReference: lease.contractReference || '',
            vendor: lease.vendor || '',
            scope: (lease.scope || 'PROPERTY').toUpperCase(),
            currency: (lease.currency || 'INR').toUpperCase(),
            originalStartDate: lease.originalStartDate,
            remainingTermMonths: lease.remainingTermMonths,
            effectiveRemainingMonths,
            periodicPayment: lease.periodicPayment,
            paymentFrequency: freq,
            paymentTiming: timing,
            appliedIBR,
            escalationRate: escRate,
            escalationFrequencyMonths: escFreqMonths,
            securityDeposit: lease.securityDeposit ?? 0,
            restorationCosts: lease.restorationCosts ?? 0,
            status: 'RECOGNISED',
            undiscountedCommitments: totalUndiscounted.toDecimalPlaces(2).toNumber(),
            leaseLiability: res.leaseLiability.toDecimalPlaces(2).toNumber(),
            rouAsset: res.rouAsset.toDecimalPlaces(2).toNumber(),
            retainedEarningsAdjustment: res.retainedEarningsAdjustment.toDecimalPlaces(2).toNumber(),
            deferredTaxAdjustment: res.deferredTaxOnRetainedEarnings.toDecimalPlaces(2).toNumber(),
            netRetainedEarningsImpact: res.netRetainedEarningsImpact.toDecimalPlaces(2).toNumber(),
            prospectiveSchedule: res.prospectiveSchedule,
        };
    });

    const weightedAverageIBR = totalLiab.greaterThan(0)
        ? weightedIbrNumerator.dividedBy(totalLiab).toDecimalPlaces(2).toNumber()
        : defaultIBR;

    const netInScopeUndiscounted = sumUndiscountedBase
        .minus(sumShortTermExempt)
        .minus(sumLowValueExempt)
        .plus(sumExtensionUndiscounted)
        .toDecimalPlaces(2);

    const openingLiability2 = totalLiab.toDecimalPlaces(2);
    const discountingEffect = netInScopeUndiscounted.minus(openingLiability2).toDecimalPlaces(2);

    // Net out Dr/Cr on accounts that appeared on both sides across leases (e.g. Retained Earnings)
    const consolidatedJournalEntries: JournalEntry[] = [];
    for (const [account, val] of journalTotals.entries()) {
        const net = val.debit.minus(val.credit).toDecimalPlaces(2);
        if (net.isZero()) continue;
        consolidatedJournalEntries.push({
            account,
            debit: net.greaterThan(0) ? net.toNumber() : 0,
            credit: net.lessThan(0) ? net.abs().toNumber() : 0,
            narration: val.narration,
        });
    }

    return {
        approach,
        transitionDate,
        expedientsApplied: {
            shortTermC10c: applyShortTermExpedient,
            lowValuePara5: applyLowValueExemption,
            excludeIdcC10d: excludeInitialDirectCosts,
        },
        summary: {
            totalLeases: leases.length,
            recognisedCount,
            exemptShortTermCount,
            exemptLowValueCount,
            totalOpeningLiability: openingLiability2.toNumber(),
            totalOpeningRou: totalRou.toDecimalPlaces(2).toNumber(),
            totalRetainedEarningsAdjustment: totalReAdj.toDecimalPlaces(2).toNumber(),
            totalDeferredTaxAdjustment: totalDtaAdj.toDecimalPlaces(2).toNumber(),
            netEquityImpact: totalReAdj.plus(totalDtaAdj).toDecimalPlaces(2).toNumber(),
            weightedAverageIBR,
        },
        c12Reconciliation: {
            undiscountedOperatingLeaseCommitments: sumUndiscountedBase.toDecimalPlaces(2).toNumber(),
            lessShortTermExemption: sumShortTermExempt.toDecimalPlaces(2).toNumber(),
            lessLowValueExemption: sumLowValueExempt.toDecimalPlaces(2).toNumber(),
            plusExtensionOptionsReasonablyCertain: sumExtensionUndiscounted.toDecimalPlaces(2).toNumber(),
            netUndiscountedCommitmentsInScope: netInScopeUndiscounted.toNumber(),
            lessDiscountingEffect: discountingEffect.toNumber(),
            weightedAverageTransitionIBR: weightedAverageIBR,
            openingIndAs116LeaseLiability: openingLiability2.toNumber(),
        },
        consolidatedJournalEntries,
        leases: results,
    };
}

// ─── First-Time Adoption Excel Template & Flexible Parser ───────────────────

const CLEAN_PAGE_SETUP: Partial<ExcelJS.PageSetup> = {
    orientation: 'landscape',
    fitToPage: true,
    fitToWidth: 1,
    fitToHeight: 0,
    paperSize: 9,
    horizontalDpi: 300,
    verticalDpi: 300,
};

const ADOPTION_COLUMNS = [
    { header: 'Lease Title *', key: 'title', width: 28, note: 'Descriptive lease name (e.g. Mumbai Corporate Office)' },
    { header: 'Contract Ref', key: 'contractReference', width: 16, note: 'Optional agreement / contract code' },
    { header: 'Vendor / Lessor', key: 'vendor', width: 22, note: 'Landlord or equipment lessor name' },
    { header: 'Asset Class', key: 'scope', width: 14, note: 'PROPERTY, EQUIPMENT, VEHICLE, IT, or LAND' },
    { header: 'Currency', key: 'currency', width: 10, note: 'INR, USD, EUR, or GBP (default INR)' },
    { header: 'Original Start Date', key: 'originalStartDate', width: 18, note: 'YYYY-MM-DD (Required for C8(b)(i) & Full Retro C3)' },
    { header: 'Remaining Months *', key: 'remainingTermMonths', width: 18, note: 'Months left from adoption date (<=12m auto-exempt under C10(c))' },
    { header: 'Periodic Rent *', key: 'periodicPayment', width: 16, note: 'Current rent per payment period' },
    { header: 'Frequency', key: 'paymentFrequency', width: 14, note: 'MONTHLY, QUARTERLY, SEMI_ANNUAL, or ANNUAL' },
    { header: 'Timing', key: 'paymentTiming', width: 12, note: 'END (Arrears) or BEGINNING (Advance)' },
    { header: 'Discount Rate / IBR (%)', key: 'ibr', width: 20, note: 'Leave blank to use Portfolio Default IBR (C10(a))' },
    { header: 'Escalation (% p.a.)', key: 'escalationRate', width: 18, note: 'Fixed contractual rent hike % per year (0 if flat)' },
    { header: 'Prepaid (+) / Accrued (-) Rent', key: 'prepaidAccrued', width: 24, note: 'Existing BS balance on adoption day (C8(b)(ii) reclass)' },
    { header: 'Deferred Lease Incentive', key: 'leaseIncentives', width: 20, note: 'Existing unamortised fit-out / rent incentive on old BS' },
    { header: 'Onerous Provision (C10(b))', key: 'onerousLeaseProvision', width: 22, note: 'Existing Ind AS 37 onerous lease provision if any' },
    { header: 'Restoration / ARO Cost', key: 'restorationCosts', width: 20, note: 'Expected dismantling / restoration cost at lease end' },
    { header: 'Security Deposit', key: 'securityDeposit', width: 16, note: 'Refundable landlord deposit (Ind AS 109)' },
    { header: 'Extension Months (If Certain)', key: 'extensionMonths', width: 24, note: 'Renewal months reasonably certain to be exercised' },
    { header: 'Low-Value Asset? (YES/NO)', key: 'isLowValueAsset', width: 22, note: 'YES for laptops/printers <= ₹4L to apply Para 5 exemption' },
];

export async function generateAdoptionTemplateExcel(approach: string = 'c8b2'): Promise<Buffer> {
    const workbook = new ExcelJS.Workbook();
    workbook.creator = 'Fintools Ind AS 116 Platform';
    workbook.created = new Date();

    const ws = workbook.addWorksheet('First_Time_Adoption', {
        views: [{ state: 'frozen', ySplit: 1 }],
        pageSetup: CLEAN_PAGE_SETUP,
    });
    ws.columns = ADOPTION_COLUMNS.map((c) => ({ header: c.header, key: c.key, width: c.width }));

    const headerRow = ws.getRow(1);
    headerRow.height = 28;
    headerRow.eachCell((cell) => {
        cell.font = { bold: true, color: { argb: 'FFFFFFFF' }, size: 10.5 };
        cell.fill = { type: 'pattern', pattern: 'solid', fgColor: { argb: 'FF1E293B' } };
        cell.alignment = { vertical: 'middle', horizontal: 'center', wrapText: true };
    });

    const sampleRows = [
        {
            title: 'Mumbai HQ Corporate Office',
            contractReference: 'HQ-MUM-01',
            vendor: 'Lodha Commercial Spaces',
            scope: 'PROPERTY',
            currency: 'INR',
            originalStartDate: '2024-04-01',
            remainingTermMonths: 48,
            periodicPayment: 350000,
            paymentFrequency: 'MONTHLY',
            paymentTiming: 'BEGINNING',
            ibr: 9.25,
            escalationRate: 5,
            prepaidAccrued: 350000,
            leaseIncentives: 0,
            onerousLeaseProvision: 0,
            restorationCosts: 400000,
            securityDeposit: 2100000,
            extensionMonths: 0,
            isLowValueAsset: 'NO',
        },
        {
            title: 'Bhiwandi Fulfilment Warehouse',
            contractReference: 'WH-BWD-02',
            vendor: 'IndoSpace Logistics LLP',
            scope: 'PROPERTY',
            currency: 'INR',
            originalStartDate: '2024-10-01',
            remainingTermMonths: 36,
            periodicPayment: 600000,
            paymentFrequency: 'QUARTERLY',
            paymentTiming: 'END',
            ibr: 9.5,
            escalationRate: 5,
            prepaidAccrued: -120000,
            leaseIncentives: 0,
            onerousLeaseProvision: 0,
            restorationCosts: 0,
            securityDeposit: 1200000,
            extensionMonths: 12,
            isLowValueAsset: 'NO',
        },
        {
            title: 'Jaipur Sales Branch (Short-Term)',
            contractReference: 'BR-JPR-03',
            vendor: 'PinkCity Realtors',
            scope: 'PROPERTY',
            currency: 'INR',
            originalStartDate: '2025-07-01',
            remainingTermMonths: 9,
            periodicPayment: 45000,
            paymentFrequency: 'MONTHLY',
            paymentTiming: 'END',
            ibr: 9.25,
            escalationRate: 0,
            prepaidAccrued: 0,
            leaseIncentives: 0,
            onerousLeaseProvision: 0,
            restorationCosts: 0,
            securityDeposit: 90000,
            extensionMonths: 0,
            isLowValueAsset: 'NO',
        },
        {
            title: 'Office Printers & Scanners',
            contractReference: 'IT-PRT-04',
            vendor: 'Ricoh India Leasing',
            scope: 'IT',
            currency: 'INR',
            originalStartDate: '2025-04-01',
            remainingTermMonths: 24,
            periodicPayment: 12000,
            paymentFrequency: 'MONTHLY',
            paymentTiming: 'END',
            ibr: 9.25,
            escalationRate: 0,
            prepaidAccrued: 0,
            leaseIncentives: 0,
            onerousLeaseProvision: 0,
            restorationCosts: 0,
            securityDeposit: 0,
            extensionMonths: 0,
            isLowValueAsset: 'YES',
        },
    ];

    sampleRows.forEach((r) => {
        const row = ws.addRow(r);
        row.eachCell({ includeEmpty: true }, (cell) => {
            cell.font = { size: 10, color: { argb: 'FF0F172A' } };
            cell.border = {
                top: { style: 'thin', color: { argb: 'FFE2E8F0' } },
                bottom: { style: 'thin', color: { argb: 'FFE2E8F0' } },
                left: { style: 'thin', color: { argb: 'FFE2E8F0' } },
                right: { style: 'thin', color: { argb: 'FFE2E8F0' } },
            };
        });
    });

    const guide = workbook.addWorksheet('Instructions_Guide', { pageSetup: CLEAN_PAGE_SETUP });
    guide.columns = [
        { header: 'Column', key: 'header', width: 32 },
        { header: 'Plain-English Guidance', key: 'note', width: 82 },
    ];
    guide.getRow(1).eachCell((cell) => {
        cell.font = { bold: true, color: { argb: 'FFFFFFFF' }, size: 10.5 };
        cell.fill = { type: 'pattern', pattern: 'solid', fgColor: { argb: 'FF4F46E5' } };
    });
    guide.addRow({
        header: 'SELECTED ADOPTION METHOD',
        note:
            approach === 'c8b1'
                ? 'Modified Retrospective C8(b)(i): Enter Original Start Date so ROU is depreciated retrospectively at transition IBR.'
                : approach === 'full'
                    ? 'Full Retrospective (Para C3): Enter Original Start Date & Historical IBR from lease commencement.'
                    : 'Simple First-Time Adoption C8(b)(ii) / Ind AS 101: ROU = Liability (± prepaid/accrued rent), Zero Retained Earnings hit!',
    });
    ADOPTION_COLUMNS.forEach((c) => guide.addRow({ header: c.header, note: c.note }));

    const raw = await workbook.xlsx.writeBuffer();
    return Buffer.isBuffer(raw) ? raw : Buffer.from(raw);
}

function normH(h: string): string {
    return h
        .toLowerCase()
        .replace(/[*()%₹$+?/-]/g, ' ')
        .replace(/[^a-z0-9]+/g, '_')
        .replace(/^_+|_+$/g, '');
}

function parseNum(v: unknown): number | null {
    if (v == null) return null;
    if (typeof v === 'number') return Number.isFinite(v) ? v : null;
    const cleaned = String(v).replace(/[₹$,%\s,]/g, '').trim();
    if (!cleaned) return null;
    const n = Number(cleaned);
    return Number.isFinite(n) ? n : null;
}

function parseDate(v: unknown): string | undefined {
    if (v == null) return undefined;
    if (v instanceof Date && !Number.isNaN(v.getTime())) return v.toISOString().split('T')[0];
    const s = String(v).trim();
    if (!s) return undefined;
    if (/^\d{4}-\d{2}-\d{2}/.test(s)) return s.slice(0, 10);
    const dmy = s.match(/^(\d{1,2})[/-](\d{1,2})[/-](\d{4})$/);
    if (dmy) return `${dmy[3]}-${dmy[2].padStart(2, '0')}-${dmy[1].padStart(2, '0')}`;
    return undefined;
}

function splitCsv(line: string): string[] {
    const out: string[] = [];
    let cur = '';
    let q = false;
    for (let i = 0; i < line.length; i++) {
        const ch = line[i];
        if (ch === '"') {
            if (q && line[i + 1] === '"') {
                cur += '"';
                i++;
            } else {
                q = !q;
            }
        } else if (ch === ',' && !q) {
            out.push(cur.trim());
            cur = '';
        } else {
            cur += ch;
        }
    }
    out.push(cur.trim());
    return out;
}

export async function parseAdoptionSpreadsheet(
    fileName: string,
    fileBase64?: string,
    csvText?: string
): Promise<BulkAdoptionLeaseInput[]> {
    const lower = (fileName || '').toLowerCase();
    const rows: Record<string, unknown>[] = [];

    if (lower.endsWith('.xlsx') && fileBase64) {
        const wb = new ExcelJS.Workbook();
        await wb.xlsx.load(Buffer.from(fileBase64, 'base64') as any);
        const ws = wb.worksheets[0];
        if (!ws) throw new Error('Uploaded workbook has no worksheets.');
        const headers: string[] = [];
        ws.getRow(1).eachCell({ includeEmpty: true }, (cell, col) => {
            headers[col - 1] = normH(cell.text || String(cell.value ?? ''));
        });
        ws.eachRow((row, rn) => {
            if (rn === 1) return;
            const obj: Record<string, unknown> = {};
            row.eachCell({ includeEmpty: true }, (cell, col) => {
                const k = headers[col - 1];
                if (!k) return;
                const val = cell.value;
                if (val && typeof val === 'object' && 'result' in (val as any)) obj[k] = (val as any).result;
                else if (val && typeof val === 'object' && 'text' in (val as any)) obj[k] = (val as any).text;
                else obj[k] = val;
            });
            rows.push(obj);
        });
    } else {
        const text = csvText || (fileBase64 ? Buffer.from(fileBase64, 'base64').toString('utf8') : '');
        const lines = text.replace(/^\uFEFF/, '').split(/\r?\n/).map((l) => l.trim()).filter(Boolean);
        if (lines.length < 2) throw new Error('CSV must have a header row and at least one lease row.');
        const headers = splitCsv(lines[0]).map(normH);
        for (let i = 1; i < lines.length; i++) {
            const cells = splitCsv(lines[i]);
            const obj: Record<string, unknown> = {};
            headers.forEach((h, idx) => {
                if (h) obj[h] = cells[idx] ?? '';
            });
            rows.push(obj);
        }
    }

    const out: BulkAdoptionLeaseInput[] = [];
    rows.forEach((r, idx) => {
        const pick = (keys: string[]) => {
            for (const k of keys) {
                if (r[k] !== undefined && r[k] !== null && String(r[k]).trim() !== '') return r[k];
            }
            return undefined;
        };
        const title = String(pick(['lease_title', 'title', 'lease_name', 'contract_name']) ?? '').trim();
        const rem = parseNum(pick(['remaining_months', 'remaining_term_months', 'remaining_term', 'term_months']));
        const rent = parseNum(pick(['periodic_rent', 'periodic_payment', 'monthly_rent', 'rent', 'payment']));
        if (!title && rem == null && rent == null) return;

        const freqRaw = String(pick(['frequency', 'payment_frequency']) ?? 'MONTHLY').trim().toUpperCase().replace(/[\s-]+/g, '_');
        const freq = ['MONTHLY', 'QUARTERLY', 'SEMI_ANNUAL', 'ANNUAL'].includes(freqRaw)
            ? freqRaw
            : freqRaw.startsWith('Q') ? 'QUARTERLY' : freqRaw.startsWith('S') ? 'SEMI_ANNUAL' : freqRaw.startsWith('A') ? 'ANNUAL' : 'MONTHLY';

        const timRaw = String(pick(['timing', 'payment_timing']) ?? 'END').trim().toUpperCase();
        const timing = timRaw.includes('BEG') || timRaw.includes('ADV') ? 'BEGINNING' : 'END';

        const extMonths = Math.max(0, Math.round(parseNum(pick(['extension_months_if_certain', 'extension_months'])) ?? 0));
        const lowValRaw = String(pick(['low_value_asset_yes_no', 'low_value_asset', 'is_low_value_asset', 'low_value']) ?? 'NO').trim().toUpperCase();
        const isLowValue = lowValRaw === 'YES' || lowValRaw === 'TRUE' || lowValRaw === '1' || lowValRaw === 'Y';
        const ibrVal = parseNum(pick(['discount_rate_ibr', 'ibr', 'historical_ibr', 'discount_rate']));

        out.push({
            title: title || `Adopted Lease #${idx + 1}`,
            contractReference: String(pick(['contract_ref', 'contract_reference', 'ref']) ?? '').trim(),
            vendor: String(pick(['vendor_lessor', 'vendor', 'lessor', 'landlord']) ?? '').trim(),
            scope: String(pick(['asset_class', 'scope', 'category']) ?? 'PROPERTY').trim().toUpperCase(),
            currency: String(pick(['currency', 'ccy']) ?? 'INR').trim().toUpperCase(),
            originalStartDate: parseDate(pick(['original_start_date', 'start_date', 'commencement_date'])),
            remainingTermMonths: Math.max(1, Math.round(rem ?? 36)),
            periodicPayment: Math.max(0, rent ?? 0),
            paymentFrequency: freq,
            paymentTiming: timing,
            ibr: ibrVal ?? undefined,
            originalIBR: ibrVal ?? undefined,
            escalationRate: parseNum(pick(['escalation_p_a', 'escalation_rate', 'escalation'])) ?? 0,
            escalationFrequencyMonths: 12,
            prepaidAccrued: parseNum(pick(['prepaid_accrued_rent', 'prepaid_accrued', 'prepaid_rent'])) ?? 0,
            leaseIncentives: Math.max(0, parseNum(pick(['deferred_lease_incentive', 'lease_incentives'])) ?? 0),
            onerousLeaseProvision: Math.max(0, parseNum(pick(['onerous_provision_c10_b', 'onerous_lease_provision'])) ?? 0),
            restorationCosts: Math.max(0, parseNum(pick(['restoration_aro_cost', 'restoration_costs', 'aro'])) ?? 0),
            securityDeposit: Math.max(0, parseNum(pick(['security_deposit', 'deposit'])) ?? 0),
            extensionMonths: extMonths,
            extensionReasonablyCertain: extMonths > 0,
            isLowValueAsset: isLowValue,
        });
    });

    if (out.length === 0) throw new Error('No valid lease rows found in the uploaded file.');
    return out;
}
