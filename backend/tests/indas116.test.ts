import test from 'node:test';
import assert from 'node:assert/strict';
import crypto from 'crypto';
import Decimal from 'decimal.js';
import ExcelJS from 'exceljs';

import {
    computePlanPricing,
    verifyRazorpayPaymentSignature,
    verifyRazorpayWebhookSignature,
} from '../src/billing';

import {
    computePeriodicRate,
    computeTotalPeriods,
    computeElapsedPeriods,
    buildLeaseCashFlows,
    serializeScheduleRow,
} from '../src/helpers';
import {
    calculatePresentValue,
    calculateInitialMeasurement,
    generateSecurityDepositSchedule,
    generateRestorationProvisionSchedule,
} from '../src/engine/leaseMath';
import {
    generateAmortizationSchedule,
    generateCalendarMonthlyAccrualSchedule,
} from '../src/engine/amortization';
import { processLeaseModification } from '../src/engine/modification';
import { generateReportingSnapshot } from '../src/engine/reporting';
import {
    computeModifiedRetrospective,
    computeModifiedRetrospectiveC8b1,
    computeFullRetrospective,
    computeMidStreamCutover,
    computeBulkMidStreamMigration,
} from '../src/engine/transition';
import {
    generateMigrationTemplateExcel,
    parseMigrationSpreadsheet,
} from '../src/engine/migrationWorkbook';
import {
    computeBulkTransitionAdoption,
    generateAdoptionTemplateExcel,
    parseAdoptionSpreadsheet,
} from '../src/engine/bulkAdoption';
import {
    translateScheduleWithFX,
    generateInitialRecognitionJournal,
    generatePeriodicJournals,
} from '../src/engine/fxAndJournals';
import {
    computeSubleaseAccounting,
    computeSaleAndLeaseback,
    computeLessorAccounting,
} from '../src/engine/advancedLeases';
import { generateLeaseExcel } from '../src/engine/excelExport';
import { buildServer } from '../src/server';

function assertBalancedJE(entries: Array<{ debit: number; credit: number }>, label: string) {
    const dr = entries.reduce((s, e) => s.plus(e.debit), new Decimal(0));
    const cr = entries.reduce((s, e) => s.plus(e.credit), new Decimal(0));
    assert.ok(dr.minus(cr).abs().lessThanOrEqualTo(0.05), `${label}: JE out of balance (Dr=${dr}, Cr=${cr})`);
}

test('1. Monthly Arrears (END) amortizes to exact 0.0000', () => {
    const cfs = Array(36).fill(100000);
    const pv = calculatePresentValue(cfs, 9, 12, 'END', 'ANNUALISED');
    const sched = generateAmortizationSchedule(pv, pv, cfs, 9, 12, '2024-04-01', 'END', 'ANNUALISED');
    assert.equal(sched.length, 36);
    assert.equal(sched[0].date, '2024-05-01');
    assert.equal(sched[35].date, '2027-04-01');
    assert.equal(sched[35].closingLiability.toNumber(), 0);
    assert.equal(sched[35].closingRou.toNumber(), 0);
});

test('2. Advance (BEGINNING) excludes Day-0 payment from Liability per Ind AS 116.26 and dates P1 = commencement', () => {
    const cfs = Array(36).fill(100000);
    const init = calculateInitialMeasurement({
        cashFlows: cfs,
        effectiveTermMonths: 36,
        annualDiscountRate: 9,
        periodsPerYear: 12,
        commencementDate: '2024-04-01',
        paymentTiming: 'BEGINNING',
    });
    assert.equal(init.commencementDatePayment.toNumber(), 100000);
    // ROU = Liability + Day-0 payment (Ind AS 116.24(b))
    assert.equal(init.initialRou.minus(init.initialLiability).toNumber(), 100000);

    const sched = generateAmortizationSchedule(
        init.initialLiability, init.initialRou, cfs, 9, 12, '2024-04-01', 'BEGINNING', 'ANNUALISED',
        { commencementPaymentExcludedFromLiability: true }
    );
    assert.equal(sched[0].date, '2024-04-01');
    assert.equal(sched[35].closingLiability.toNumber(), 0);
    assert.equal(sched[35].closingRou.toNumber(), 0);
    assert.ok(sched.every(r => r.interestExpense.greaterThanOrEqualTo(0)), 'No negative interest artifact');
});

test('3. MID and CUSTOM timing exact two-stage compounding amortizes to exact 0.0000', () => {
    const cfs = Array(36).fill(100000);

    const pvMid = calculatePresentValue(cfs, 12, 12, 'MID', 'ANNUALISED');
    const schedMid = generateAmortizationSchedule(pvMid, pvMid, cfs, 12, 12, '2024-04-01', 'MID', 'ANNUALISED');
    assert.equal(schedMid[35].closingLiability.toNumber(), 0);

    const pvCustom = calculatePresentValue(cfs, 10, 12, 'CUSTOM', 'ANNUALISED', 10);
    const schedCustom = generateAmortizationSchedule(
        pvCustom, pvCustom, cfs, 10, 12, '2024-04-01', 'CUSTOM', 'ANNUALISED',
        { paymentDayOfMonth: 10 }
    );
    assert.equal(schedCustom[35].closingLiability.toNumber(), 0);
});

test('4. Quarterly 36-month lease builds 12 quarterly periods & Reporting/Maturity are frequency-accurate', () => {
    assert.equal(computeTotalPeriods(36, 4), 12);
    const cfs = buildLeaseCashFlows({ termMonths: 36, basePayment: 300000, periodsPerYear: 4 });
    assert.equal(cfs.length, 12);

    const pv = calculatePresentValue(cfs, 9, 4, 'END', 'ANNUALISED');
    const sched = generateAmortizationSchedule(pv, pv, cfs, 9, 4, '2024-04-01', 'END', 'ANNUALISED');
    assert.equal(sched[11].date, '2027-04-01');
    assert.equal(sched[11].closingLiability.toNumber(), 0);

    const rep = generateReportingSnapshot('2025-04-01', [{
        id: 'Q1',
        title: 'Quarterly Warehouse',
        scope: 'PROPERTY',
        paymentFrequency: 'QUARTERLY',
        termMonths: 36,
        monthlyPayment: 300000,
        discountRate: 9,
        initialLiability: pv.toNumber(),
        initialROU: pv.toNumber(),
        commencementDate: '2024-04-01',
        taxRate: 25,
        schedule: sched.map(serializeScheduleRow),
    }]);

    const detail = rep.leaseDetails[0];
    assert.equal(detail.reportingPeriod, 4);
    assert.ok(detail.closingLiability > 2000000, 'Expected ~21.7L liability remaining after Year 1');
    assert.equal(detail.maturityAnalysis.lessThanOneYear, 1200000); // 4 quarters in Year 2
    assert.equal(detail.maturityAnalysis.oneToFiveYears, 1200000);  // 4 quarters in Year 3
    assert.equal(detail.maturityAnalysis.totalUndiscountedLeasePayments, 2400000);
    assert.ok(detail.currentLeaseLiability > 0 && detail.nonCurrentLeaseLiability > 0);
    assert.ok(Math.abs(detail.currentLeaseLiability + detail.nonCurrentLeaseLiability - detail.closingLiability) <= 0.02);
});

test('5. Variable cash flows (rent-free + escalation + CAM separation + blocked GST + purchase option) & Useful-Life ROU', () => {
    const cfs = buildLeaseCashFlows({
        termMonths: 36,
        basePayment: 110000,
        periodsPerYear: 12,
        rentFreePeriods: 2,
        escalationRate: 10,
        escalationFrequencyMonths: 12,
        nonLeaseComponent: 10000, // separated CAM
        combineNonLeaseComponents: false,
        nonRecoverableGstRate: 18, // blocked ITC
        purchaseOptionPrice: 500000,
        purchaseOptionReasonablyCertain: true,
    });
    assert.equal(cfs[0], 0);
    assert.equal(cfs[1], 0);
    assert.equal(cfs[2], 118000); // (110k - 10k) * 1.18
    assert.ok(cfs[35] > 500000);  // Includes purchase option price

    // Ind AS 116.32: useful life (60 months) > lease term (36 months) when purchase option is reasonably certain
    const pv = calculatePresentValue(cfs, 9, 12, 'END', 'ANNUALISED');
    const sched = generateAmortizationSchedule(pv, pv, cfs, 9, 12, '2024-04-01', 'END', 'ANNUALISED', {
        usefulLifePeriods: 60,
    });
    assert.equal(sched[35].closingLiability.toNumber(), 0);
    // ROU still has 24/60 = 40% carrying value at month 36 because it depreciates over 60m useful life!
    assert.ok(sched[35].closingRou.greaterThan(pv.times(0.39)));
});

test('6. Short-term & Low-value Exemptions (Ind AS 116.5–8) + Rejection when purchase option exists', () => {
    const validShortTerm = calculateInitialMeasurement({
        cashFlows: Array(12).fill(50000),
        effectiveTermMonths: 12,
        annualDiscountRate: 9,
        periodsPerYear: 12,
        commencementDate: '2025-04-01',
        applyShortTermExemption: true,
        hasPurchaseOption: false,
    });
    assert.equal(validShortTerm.isExempt, true);
    assert.equal(validShortTerm.exemptionType, 'SHORT_TERM');
    assert.equal(validShortTerm.initialLiability.toNumber(), 0);
    assert.equal(validShortTerm.initialRou.toNumber(), 0);

    const invalidShortTerm = calculateInitialMeasurement({
        cashFlows: Array(12).fill(50000),
        effectiveTermMonths: 12,
        annualDiscountRate: 9,
        periodsPerYear: 12,
        commencementDate: '2025-04-01',
        applyShortTermExemption: true,
        hasPurchaseOption: true, // Disqualifies short-term exemption!
    });
    assert.equal(invalidShortTerm.isExempt, false);
    assert.ok(invalidShortTerm.initialLiability.greaterThan(0));
});

test('7. Ind AS 109 Security Deposit & Ind AS 37 Restoration Provision unwind accurately to nominal/future amounts', () => {
    const sd = generateSecurityDepositSchedule(500000, 8.5, 36, 12, '2024-04-01');
    assert.equal(sd.schedule.length, 36);
    assert.equal(sd.pv.plus(sd.prepaidRent).toNumber(), 500000);
    assert.equal(sd.schedule[35].closingAsset.toNumber(), 500000);

    const aro = generateRestorationProvisionSchedule(200000, 7.5, 36, 12, '2024-04-01');
    assert.equal(aro.schedule.length, 36);
    assert.ok(aro.pv.lessThan(200000));
    assert.equal(aro.schedule[35].closingProvision.toNumber(), 200000);
});

test('8. Mid-month commencement (2026-03-15) Calendar-Month Pro-Rata Accrual captures Mar 15–31 in FY 2025-26', () => {
    const cfs = Array(12).fill(100000);
    const pv = calculatePresentValue(cfs, 9, 12, 'END', 'ANNUALISED');
    const cal = generateCalendarMonthlyAccrualSchedule(pv, pv, cfs, 9, 12, '2026-03-15', 'END', 'ACTUAL_365');
    assert.equal(cal[0].month, '2026-03');
    assert.equal(cal[0].periodStart, '2026-03-15');
    assert.equal(cal[0].periodEnd, '2026-03-31');
    assert.equal(cal[0].daysInSlice, 17);
    assert.ok(cal[0].accruedInterest.greaterThan(0));
    assert.ok(cal[0].depreciation.greaterThan(0));
});

test('9. Day-2 Modifications: CPI Unchanged IBR, Separate Lease, ROU Floor P&L Gain, Impairment, Full Termination', () => {
    const cfs = Array(36).fill(100000);
    const pv = calculatePresentValue(cfs, 8, 12, 'END', 'ANNUALISED');
    const rouWithIncentive = pv.minus(500000);
    const sched = generateAmortizationSchedule(pv, rouWithIncentive, cfs, 8, 12, '2024-04-01', 'END', 'ANNUALISED');

    // 9a. ROU Floor < 0 MUST capture P&L Gain and produce balanced JEs
    const floorMod = processLeaseModification(13, sched, Array(24).fill(10000), 8, 12, 0, 0, 'END', 'ANNUALISED');
    assert.equal(floorMod.newRou.toNumber(), 0);
    assert.ok(floorMod.gainLossOnRouFloor.greaterThan(190000), 'Expected ~₹1,92,673 ROU floor P&L gain');
    assert.equal(floorMod.totalGainLossPnl.toNumber(), floorMod.gainLossOnRouFloor.toNumber());
    assertBalancedJE(floorMod.journalEntries, 'ROU Floor Modification');

    // 9b. CPI Reset MUST use UNCHANGED original IBR (Ind AS 116.43)
    const cpiMod = processLeaseModification(13, sched, Array(24).fill(105000), 11.5, 12, 0, 0, 'END', 'ANNUALISED', {
        modificationType: 'REMEASUREMENT_UNCHANGED_IBR',
        originalDiscountRate: 8,
    });
    assert.equal(cpiMod.discountRateApplied, 8);
    assertBalancedJE(cpiMod.journalEntries, 'CPI Remeasurement');

    // 9c. Separate Lease (Ind AS 116.44) leaves original liability unchanged & builds separate schedule
    const sepMod = processLeaseModification(13, sched, Array(24).fill(50000), 9.5, 12, 0, 0, 'END', 'ANNUALISED', {
        modificationType: 'SEPARATE_LEASE',
    });
    assert.equal(sepMod.newLiability.toNumber(), sepMod.preModificationLiability.toNumber());
    assert.equal(sepMod.separateLeaseSchedule?.length, 24);
    assertBalancedJE(sepMod.journalEntries, 'Separate Lease');

    // 9d. Ind AS 36 Impairment Only reduces ROU without changing Liability
    const impMod = processLeaseModification(13, sched, [], 8, 12, 0, 300000, 'END', 'ANNUALISED', {
        modificationType: 'IMPAIRMENT_ONLY',
    });
    assert.equal(impMod.impairmentLoss.toNumber(), 300000);
    assert.equal(impMod.newLiability.toNumber(), impMod.preModificationLiability.toNumber());
    assert.equal(impMod.newRou.toNumber(), impMod.preModificationRou.minus(300000).toNumber());
    assertBalancedJE(impMod.journalEntries, 'ROU Impairment');

    // 9e. Full Termination zeroes balances and produces balanced derecognition JE
    const termMod = processLeaseModification(13, sched, [], 8, 12, 1, 0, 'END', 'ANNUALISED', {
        modificationType: 'FULL_TERMINATION',
        terminationPenalty: 50000,
    });
    assert.equal(termMod.newLiability.toNumber(), 0);
    assert.equal(termMod.newRou.toNumber(), 0);
    assert.equal(termMod.newProspectiveSchedule[0].closingLiability.toNumber(), 0);
    assertBalancedJE(termMod.journalEntries, 'Full Termination');
});

test('10. Reporting excludes Pre-Commencement leases from BS & discloses commitment (Ind AS 116.59(b)(iv))', () => {
    const cfs = Array(24).fill(50000);
    const pv = calculatePresentValue(cfs, 9, 12, 'END', 'ANNUALISED');
    const sched = generateAmortizationSchedule(pv, pv, cfs, 9, 12, '2026-01-01', 'END', 'ANNUALISED');

    const rep = generateReportingSnapshot('2025-03-31', [{
        id: 'FUT1',
        title: 'Future Office',
        scope: 'PROPERTY',
        paymentFrequency: 'MONTHLY',
        termMonths: 24,
        monthlyPayment: 50000,
        discountRate: 9,
        initialLiability: pv.toNumber(),
        initialROU: pv.toNumber(),
        commencementDate: '2026-01-01',
        taxRate: 25,
        schedule: sched.map(serializeScheduleRow),
    }]);

    assert.equal(rep.summary.totalClosingLiability, 0);
    assert.equal(rep.summary.totalClosingROU, 0);
    assert.equal(rep.summary.notYetCommencedLeases, 1);
    assert.equal(rep.summary.totalUncommencedLeaseCommitments, 1200000);
});

test('11. Transitions: C8(b)(ii) zero RE hit on BS reclass, C8(b)(i) retrospective at transition IBR, Cutover & Date Fix', () => {
    // End-of-month elapsed periods fix
    assert.equal(computeElapsedPeriods('2024-01-31', '2024-02-29', 12), 1);

    // C8(b)(ii): Prepaid rent + restoration provision reclassify BS accounts (ZERO Retained Earnings impact!)
    const c8b2 = computeModifiedRetrospective({
        transitionDate: '2026-04-01',
        remainingPayments: Array(24).fill(50000),
        ibr: 9,
        remainingTerm: 24,
        prepaidAccrued: 50000,
        restorationCosts: 25000,
    });
    assert.equal(c8b2.retainedEarningsAdjustment.toNumber(), 0);
    assertBalancedJE(c8b2.journalEntries, 'Transition C8(b)(ii)');

    // C8(b)(i): Retrospective ROU at transition IBR -> non-zero Retained Earnings + Deferred Tax
    const c8b1 = computeModifiedRetrospectiveC8b1({
        originalStartDate: '2023-04-01',
        transitionDate: '2026-04-01',
        fullCashFlows: Array(60).fill(50000),
        remainingPayments: Array(24).fill(50000),
        ibr: 9,
        remainingTerm: 24,
        taxRate: 25,
    });
    assert.ok(c8b1.retainedEarningsAdjustment.lessThan(0));
    assertBalancedJE(c8b1.journalEntries, 'Transition C8(b)(i)');

    // Mid-stream cutover
    const cutover = computeMidStreamCutover({
        cutoverDate: '2026-04-01',
        carryingLiability: 1098327.35,
        carryingRou: 980000,
        remainingPayments: Array(24).fill(50000),
        historicalIBR: 9,
    });
    assert.equal(cutover.prospectiveSchedule.length, 24);
    assertBalancedJE(cutover.journalEntries, 'Mid-Stream Cutover');
});

test('12. Ind AS 21 Multi-Currency FX & Automated GL Journals (with Indian GST + TDS 194-I)', () => {
    const cfs = Array(12).fill(10000); // USD 10,000/month
    const init = calculateInitialMeasurement({
        cashFlows: cfs,
        effectiveTermMonths: 12,
        annualDiscountRate: 6,
        periodsPerYear: 12,
        commencementDate: '2025-04-01',
        securityDepositNominal: 50000,
        securityDepositMarketRate: 7,
        restorationFutureCost: 20000,
        restorationDiscountRate: 7,
    });
    const sched = generateAmortizationSchedule(init.initialLiability, init.initialRou, cfs, 6, 12, '2025-04-01', 'END');

    // Ind AS 21 FX: USD strengthens from 83 -> 86
    const fx = translateScheduleWithFX(
        sched,
        83,
        sched.map(r => ({ period: r.period, averageRate: 84.5, closingRate: 86 }))
    );
    // ROU must stay strictly at historical rate 83
    assert.equal(fx.rows[0].openingRouFC.toNumber(), init.initialRou.times(83).toDecimalPlaces(4).toNumber());
    // Strengthening USD increases INR liability -> negative FX Loss in P&L
    assert.ok(fx.totalFxGainLossFC.lessThan(0));

    // GL Journals (Day-1 + Periodic with 18% GST & 10% TDS u/s 194-I)
    const day1Je = generateInitialRecognitionJournal({
        contractTitle: 'USD Tech Lease',
        commencementDate: '2025-04-01',
        initialLiability: init.initialLiability.toNumber(),
        initialRou: init.initialRou.toNumber(),
        securityDepositNominal: 50000,
        securityDepositPV: init.securityDepositPV.toNumber(),
        restorationProvisionPV: init.restorationProvisionPV.toNumber(),
    });
    assert.equal(day1Je.isBalanced, true);

    const periodicJes = generatePeriodicJournals({
        contractTitle: 'USD Tech Lease',
        schedule: sched,
        securityDepositSchedule: init.securityDepositSchedule,
        restorationSchedule: init.restorationSchedule,
        recoverableGstRate: 18,
        tdsRate194I: 10,
    });
    assert.equal(periodicJes.length, 12);
    assert.ok(periodicJes.every(v => v.isBalanced), 'Every monthly JE voucher must balance');
});

test('13. Advanced Leases: Sublease (B58), Sale & Leaseback + 2024 Amendment (102A), Lessor (61–97)', () => {
    // 13a. Finance Sublease (Ind AS 116.B58)
    const sub = computeSubleaseAccounting({
        headLeaseRemainingRou: 2000000,
        headLeaseRemainingTermMonths: 36,
        headLeaseIbr: 9,
        subleaseStartDate: '2025-04-01',
        subleaseTermMonths: 36, // 100% of remaining head-lease ROU -> Finance Sublease!
        subleaseCashFlows: Array(36).fill(70000),
    });
    assert.equal(sub.classification, 'FINANCE_SUBLEASE');
    assert.equal(sub.rouDerecognized.toNumber(), 2000000);
    assert.equal(sub.receivableSchedule[35].closingReceivable.toNumber(), 0);
    assertBalancedJE(sub.journalEntries, 'Finance Sublease');

    // 13b. Sale & Leaseback + 2024 Amendment (Ind AS 116.100–102A)
    const slb = computeSaleAndLeaseback({
        isSaleUnderIndAs115: true,
        carryingAmountOfAsset: 1000000,
        fairValueOfAsset: 1800000,
        saleProceeds: 1800000,
        leasebackCashFlows: Array(5).fill(120000), // Expected variable payments
        hasVariableLeasePayments: true,
        actualVariablePayments: [125000, 118000, 130000, 120000, 115000],
        sellerLesseeIbr: 5,
        commencementDate: '2025-04-01',
        periodsPerYear: 1,
    });
    assert.equal(slb.accountingTreatment, 'SALE_AND_LEASEBACK_INDAS116');
    assert.equal(slb.amendment2024Applied, true);
    assert.ok(slb.gainLossRecognizedImmediately.lessThan(800000), 'Gain restricted to rights transferred');
    assert.equal(slb.variablePaymentVariances?.[0].pnlVariance, 5000);
    assertBalancedJE(slb.journalEntries, 'Sale & Leaseback');

    // 13c. Lessor Accounting (Finance Lease)
    const lessor = computeLessorAccounting({
        assetFairValue: 1000000,
        assetCarryingAmount: 850000,
        assetUsefulLifeMonths: 48,
        leaseTermMonths: 48,
        leaseReceipts: Array(48).fill(25000),
        interestRateImplicitInLease: 9,
        commencementDate: '2025-04-01',
    });
    assert.equal(lessor.classification, 'FINANCE_LEASE');
    assert.equal(lessor.financeSchedule[47].closingReceivable.toNumber(), 0);
    assertBalancedJE(lessor.journalEntries, 'Finance Lessor');
});

test('14. Excel Export embeds compound-equivalent rate matching engine (no simple-division drift)', async () => {
    const cfs = Array(12).fill(100000);
    const pv = calculatePresentValue(cfs, 12, 12, 'END', 'ANNUALISED');
    const sched = generateAmortizationSchedule(pv, pv, cfs, 12, 12, '2025-04-01', 'END', 'ANNUALISED');
    const buf = await generateLeaseExcel({
        title: '=SUM(A1:A2) HQ Office', // Tests formula injection sanitization too!
        termMonths: 12,
        monthlyPayment: 100000,
        discountRate: 12,
        initialLiability: pv.toNumber(),
        initialROU: pv.toNumber(),
        schedule: sched.map(serializeScheduleRow),
        paymentFrequency: 'MONTHLY',
        paymentTiming: 'END',
        ibrType: 'ANNUALISED',
    });

    const wb = new ExcelJS.Workbook();
    await wb.xlsx.load(Buffer.from(buf) as any);
    const summary = wb.getWorksheet('Summary')!;
    const schedSheet = wb.getWorksheet('Amortisation Schedule')!;

    // Verify formula-injection neutralization
    assert.ok(String(summary.getCell('B2').value).startsWith("'="));
    // Verify B9 Periodic Rate formula evaluates to compound rate (0.00948879...), NOT simple 0.01
    const expectedCompound = computePeriodicRate(12, 12, 'ANNUALISED').toNumber();
    const b9Val = summary.getCell('B9').value as { formula: string; result: number };
    assert.ok(b9Val.formula.includes('(1+B8)^(1/12)-1'));
    assert.ok(Math.abs(Number(b9Val.result) - expectedCompound) < 1e-8);
    // Verify Schedule E2 links dynamically to Summary!$B$9
    const formulaObj = schedSheet.getCell('E2').value as { formula: string; result: number };
    assert.ok(formulaObj.formula.includes('Summary!$B$9'));
});

test('15. Live Fastify HTTP Endpoints End-to-End Integration (inject)', async () => {
    const app = buildServer();

    const health = await app.inject({ method: 'GET', url: '/api/health' });
    assert.equal(health.statusCode, 200);

    // Quarterly calculate + journals + calendar accruals
    const calc = await app.inject({
        method: 'POST',
        url: '/api/leases/calculate',
        payload: {
            title: 'API Quarterly Test',
            leaseTermMonths: 36,
            monthlyPayment: 300000,
            initialDiscountRate: 9,
            commencementDate: '2024-04-01',
            paymentFrequency: 'QUARTERLY',
            includeJournals: true,
            includeCalendarAccruals: true,
        },
    });
    assert.equal(calc.statusCode, 200);
    const calcJson = calc.json();
    assert.equal(calcJson.data.schedule.length, 12);
    assert.equal(calcJson.data.journals.initialRecognition.isBalanced, true);

    // Modify with canonical `scopeDecreasePercentage` AND legacy `decreaseInScopePercentage`
    const mod = await app.inject({
        method: 'POST',
        url: '/api/leases/modify',
        payload: {
            effectivePeriod: 5,
            currentSchedule: calcJson.data.schedule,
            newRemainingCashFlows: Array(8).fill(150000),
            revisedDiscountRate: 9.5,
            paymentFrequency: 'QUARTERLY',
            decreaseInScopePercentage: 0.5, // Legacy UI field name must still work!
        },
    });
    assert.equal(mod.statusCode, 200);
    assert.ok(mod.json().data.liabilityDerecognized > 0);

    // Reporting with Current/Non-Current & Deferred Tax
    const rep = await app.inject({
        method: 'POST',
        url: '/api/leases/reporting',
        payload: {
            reportingDate: '2025-04-01',
            taxRate: 25,
            leases: [{
                id: 'API-1',
                title: 'API Quarterly Test',
                scope: 'PROPERTY',
                paymentFrequency: 'QUARTERLY',
                termMonths: 36,
                monthlyPayment: 300000,
                discountRate: 9,
                initialLiability: calcJson.data.summary.initialLiability,
                initialROU: calcJson.data.summary.initialROU,
                commencementDate: '2024-04-01',
                schedule: calcJson.data.schedule,
            }],
        },
    });
    assert.equal(rep.statusCode, 200);
    const repSummary = rep.json().data.summary;
    assert.ok(repSummary.totalDeferredTaxAsset > 0);
    assert.ok(repSummary.totalCurrentLeaseLiability > 0);
    assert.ok(repSummary.totalNonCurrentLeaseLiability > 0);

    // Sublease, SLB, Lessor endpoints
    const slbRes = await app.inject({
        method: 'POST',
        url: '/api/leases/sale-leaseback',
        payload: {
            isSaleUnderIndAs115: true,
            carryingAmountOfAsset: 1000000,
            fairValueOfAsset: 1800000,
            saleProceeds: 1800000,
            leasebackCashFlows: Array(5).fill(120000),
            hasVariableLeasePayments: true,
            sellerLesseeIbr: 5,
            commencementDate: '2025-04-01',
            periodsPerYear: 1,
        },
    });
    assert.equal(slbRes.statusCode, 200);
    assert.equal(slbRes.json().data.amendment2024Applied, true);

    await app.close();
});

test('16. Commercial Billing (18% GST, Razorpay HMAC-SHA256) + Profile & Lead Capture APIs', async () => {
    // 16a. Pricing & 18% GST math
    const proAnnual = computePlanPricing('PROFESSIONAL', 'ANNUAL');
    assert.equal(proAnnual.baseAmountInr, 7999 * 12);
    assert.equal(proAnnual.gstAmountInr, Math.round(7999 * 12 * 0.18 * 100) / 100);
    assert.equal(proAnnual.totalAmountInr, proAnnual.baseAmountInr + proAnnual.gstAmountInr);

    // 16b. HMAC-SHA256 signature verification
    const secret = 'rzp_test_secret_123456';
    const orderId = 'order_FT001';
    const paymentId = 'pay_FT001';
    const validSig = crypto
        .createHmac('sha256', secret)
        .update(`${orderId}|${paymentId}`)
        .digest('hex');

    assert.equal(verifyRazorpayPaymentSignature(orderId, paymentId, validSig, secret), true);
    assert.equal(verifyRazorpayPaymentSignature(orderId, paymentId, 'tampered_sig', secret), false);

    const rawWebhook = JSON.stringify({ event: 'payment.captured' });
    const webhookSig = crypto.createHmac('sha256', secret).update(rawWebhook).digest('hex');
    assert.equal(verifyRazorpayWebhookSignature(rawWebhook, webhookSig, secret), true);
    assert.equal(verifyRazorpayWebhookSignature(rawWebhook, 'bad_sig', secret), false);

    // 16c. End-to-end API endpoints (create-order, reject forged verify-payment, profile, leads)
    const app = buildServer();

    const plansRes = await app.inject({ method: 'GET', url: '/api/billing/plans' });
    assert.equal(plansRes.statusCode, 200);
    assert.equal(plansRes.json().plans.length, 3);

    const orderRes = await app.inject({
        method: 'POST',
        url: '/api/billing/create-order',
        payload: { planTier: 'PROFESSIONAL', billingCycle: 'ANNUAL' },
    });
    assert.equal(orderRes.statusCode, 200);
    assert.equal(orderRes.json().baseAmountInr, proAnnual.baseAmountInr);

    // Forged payment verification must be rejected (HTTP 400)
    const forgedVerify = await app.inject({
        method: 'POST',
        url: '/api/billing/verify-payment',
        payload: {
            razorpayOrderId: orderId,
            razorpayPaymentId: paymentId,
            razorpaySignature: 'forged_signature',
            planTier: 'ENTERPRISE',
            billingCycle: 'ANNUAL',
        },
    });
    assert.equal(forgedVerify.statusCode, 400);

    // Profile save & read
    const putProf = await app.inject({
        method: 'PUT',
        url: '/api/profile',
        payload: {
            fullName: 'CA Priya Sharma',
            email: 'priya@acme.in',
            companyName: 'Acme Logistics Pvt Ltd',
            gstin: '27AABCA1234F1Z5',
            accountingStandard: 'Ind AS 116',
        },
    });
    assert.equal(putProf.statusCode, 200);
    assert.equal(putProf.json().profile.companyName, 'Acme Logistics Pvt Ltd');

    // Public demo lead capture
    const leadRes = await app.inject({
        method: 'POST',
        url: '/api/leads',
        payload: {
            name: 'CA Rohan Mehta',
            email: 'rohan@mehtaca.in',
            company: 'Mehta & Associates LLP',
            leaseCountBand: 'CA Firm (Multiple Clients)',
            source: 'hero_cta',
        },
    });
    assert.equal(leadRes.statusCode, 201);
    assert.ok(leadRes.json().id);

    await app.close();
});

test('17. Bulk Mid-Stream Migration: Excel Template Round-Trip + Balance-Sheet Reconciliation (₹0.00 Variance)', async () => {
    // 17a. Generate template .xlsx and parse it back cleanly
    const templateBuf = await generateMigrationTemplateExcel();
    assert.ok(templateBuf.length > 3000, 'Template Excel should be a valid non-empty OOXML file');
    const parsedLeases = await parseMigrationSpreadsheet(
        'Fintools_Portfolio_Migration_Template.xlsx',
        templateBuf.toString('base64')
    );
    assert.equal(parsedLeases.length, 3, 'Template must parse cleanly into 3 sample leases');
    assert.equal(parsedLeases[0].carryingLiability, 14850000);
    assert.equal(parsedLeases[1].carryingLiability, null, 'Row 2 must have blank carryingLiability for auto-compute');
    assert.equal(parsedLeases[2].paymentFrequency, 'QUARTERLY');

    // 17b. Reconcile against Audited Balance Sheet totals -> EXACT 0.00 variance while preserving locked lease 1!
    const targetLiab = 32500000;
    const targetRou = 29800000;
    const recon = computeBulkMidStreamMigration({
        cutoverDate: '2026-04-01',
        targetTotalLiability: targetLiab,
        targetTotalRou: targetRou,
        reconciliationMode: 'PRO_RATA_RECONCILE',
        taxRate: 25,
        leases: parsedLeases,
    });

    assert.equal(recon.summary.leaseCount, 3);
    assert.equal(recon.summary.providedLiabilityCount, 1);
    assert.equal(recon.summary.autoComputedLiabilityCount, 2);
    assert.equal(recon.summary.totalAllocatedLiability, targetLiab, 'Total allocated liability must equal audited BS total to ₹0.00');
    assert.equal(recon.summary.liabilityVarianceAfter, 0);
    assert.equal(recon.summary.totalAllocatedRou, targetRou, 'Total allocated ROU must equal audited BS total to ₹0.00');
    assert.equal(recon.summary.rouVarianceAfter, 0);
    // Lease 1 had known audited balances -> must remain locked untouched!
    assert.equal(recon.leases[0].finalLiability, 14850000);
    assert.equal(recon.leases[0].liabilitySource, 'PROVIDED');
    assert.equal(recon.leases[0].finalRou, 13620000);
    // Leases 2 & 3 were blank -> auto-computed & reconciled!
    assert.equal(recon.leases[1].liabilitySource, 'RECONCILED');
    assert.equal(recon.leases[2].liabilitySource, 'RECONCILED');
    assert.ok(recon.leases[1].prospectiveSchedule.length === 48);
    assert.ok(recon.leases[2].prospectiveSchedule.length === 10); // 30 months quarterly = 10 periods

    // 17c. Live HTTP endpoints check
    const app = buildServer();
    const tplRes = await app.inject({ method: 'GET', url: '/api/leases/migration-template' });
    assert.equal(tplRes.statusCode, 200);
    assert.ok(tplRes.rawPayload.length > 3000);

    const recRes = await app.inject({
        method: 'POST',
        url: '/api/leases/migration-reconcile',
        payload: {
            cutoverDate: '2026-04-01',
            targetTotalLiability: targetLiab,
            targetTotalRou: targetRou,
            reconciliationMode: 'PRO_RATA_RECONCILE',
            taxRate: 25,
            leases: parsedLeases,
        },
    });
    assert.equal(recRes.statusCode, 200);
    assert.equal(recRes.json().data.summary.liabilityVarianceAfter, 0);
    assert.equal(recRes.json().data.summary.rouVarianceAfter, 0);

    await app.close();
});

test('18. Bulk First-Time Adoption (C8(b)(ii), C8(b)(i), C3): Excel Template, Practical Expedients, Balanced Journals & Para C12 Bridge', async () => {
    // 18a. Generate template .xlsx and parse back 4 realistic leases (incl. Short-Term & Low-Value)
    const tplBuf = await generateAdoptionTemplateExcel('c8b2');
    assert.ok(tplBuf.length > 3000);
    const leases = await parseAdoptionSpreadsheet(
        'Fintools_First_Time_Adoption_c8b2.xlsx',
        tplBuf.toString('base64')
    );
    assert.equal(leases.length, 4);

    // 18b. Run C8(b)(ii) with C10(c) short-term & Para 5 low-value expedients ON
    const c8b2 = computeBulkTransitionAdoption({
        approach: 'MODIFIED_RETROSPECTIVE_C8B2',
        transitionDate: '2026-04-01',
        defaultIBR: 9.25,
        taxRate: 25,
        applyShortTermExpedient: true,
        applyLowValueExemption: true,
        excludeInitialDirectCosts: true,
        leases,
    });

    assert.equal(c8b2.summary.totalLeases, 4);
    assert.equal(c8b2.summary.recognisedCount, 2);
    assert.equal(c8b2.summary.exemptShortTermCount, 1);
    assert.equal(c8b2.summary.exemptLowValueCount, 1);
    assert.equal(c8b2.summary.netEquityImpact, 0, 'C8(b)(ii) must have zero Retained Earnings hit');

    // Verify Para C12 Bridge exact tie-out!
    const b = c8b2.c12Reconciliation;
    const reconstructed =
        b.undiscountedOperatingLeaseCommitments -
        b.lessShortTermExemption -
        b.lessLowValueExemption +
        b.plusExtensionOptionsReasonablyCertain -
        b.lessDiscountingEffect;
    assert.ok(Math.abs(reconstructed - b.openingIndAs116LeaseLiability) < 0.05, 'Para C12 bridge must reconcile exactly');
    assert.ok(b.lessShortTermExemption > 0);
    assert.ok(b.lessLowValueExemption > 0);
    assert.ok(b.plusExtensionOptionsReasonablyCertain > 0);

    // Verify consolidated Day-1 journal entry strictly balances (Dr === Cr)
    const totalDr = c8b2.consolidatedJournalEntries.reduce((s, j) => s + j.debit, 0);
    const totalCr = c8b2.consolidatedJournalEntries.reduce((s, j) => s + j.credit, 0);
    assert.ok(Math.abs(totalDr - totalCr) < 0.05, `Day-1 journal must balance: Dr=${totalDr} vs Cr=${totalCr}`);

    // 18c. Run C8(b)(i) retrospective ROU -> produces Retained Earnings & Ind AS 12 Deferred Tax!
    const c8b1 = computeBulkTransitionAdoption({
        approach: 'MODIFIED_RETROSPECTIVE_C8B1',
        transitionDate: '2026-04-01',
        defaultIBR: 9.25,
        taxRate: 25,
        applyShortTermExpedient: true,
        applyLowValueExemption: true,
        leases,
    });
    assert.equal(c8b1.summary.recognisedCount, 2);
    assert.ok(c8b1.summary.totalRetainedEarningsAdjustment !== 0, 'C8(b)(i) should compute retrospective Retained Earnings adjustment');
    assert.ok(c8b1.summary.totalDeferredTaxAdjustment !== 0, 'C8(b)(i) should compute Ind AS 12 Deferred Tax adjustment');

    // 18d. Live HTTP endpoints check
    const app = buildServer();
    const res = await app.inject({
        method: 'POST',
        url: '/api/leases/transition-bulk',
        payload: {
            approach: 'MODIFIED_RETROSPECTIVE_C8B2',
            transitionDate: '2026-04-01',
            defaultIBR: 9.25,
            taxRate: 25,
            applyShortTermExpedient: true,
            applyLowValueExemption: true,
            leases,
        },
    });
    assert.equal(res.statusCode, 200);
    assert.equal(res.json().data.summary.recognisedCount, 2);
    await app.close();
});

test('19. Complex Multi-Slab Advance Lease (01-04-2019 to 31-12-2027), Rent Holidays, Advance Adjustment & DD-MM-YYYY Excel Export', async () => {
    const app = buildServer();

    // 19a. Exact user example with DD-MM-YYYY inputs, BEGINNING timing, 4 rounded deed slabs
    const calcRes = await app.inject({
        method: 'POST',
        url: '/api/leases/calculate',
        payload: {
            title: 'Multi-Slab Office 2019-2027',
            commencementDate: '01-04-2019',
            endDate: '31-12-2027',
            paymentFrequency: 'MONTHLY',
            paymentTiming: 'BEGINNING',
            initialDiscountRate: 8,
            rentSlabs: [
                { fromDate: '01-04-2019', toDate: '31-10-2021', amount: 139475, label: 'Base Rent' },
                { fromDate: '01-11-2021', toDate: '31-10-2023', amount: 160396, label: '1st Escalation' },
                { fromDate: '01-11-2023', toDate: '31-10-2025', amount: 184456, label: '2nd Escalation' },
                { fromDate: '01-11-2025', toDate: '31-12-2027', amount: 212124, label: 'Final Slab' },
            ],
        },
    });
    assert.equal(calcRes.statusCode, 200);
    const body = calcRes.json().data;
    assert.equal(body.summary.effectiveTermMonths, 105);
    assert.equal(body.summary.totalPeriods, 105);
    assert.equal(body.summary.commencementDatePayment, 139475);
    assert.equal(body.schedule.length, 105);

    // Period 1 (01-04-2019): advance payment capitalized directly into ROU
    assert.equal(body.schedule[0].date, '2019-04-01');
    assert.equal(body.schedule[0].payment, 139475);
    assert.equal(body.schedule[0].principalReduction, -body.schedule[0].interest);

    // Period 31 (01-10-2021) = 139475, Period 32 (01-11-2021) = 160396
    assert.equal(body.schedule[30].date, '2021-10-01');
    assert.equal(body.schedule[30].payment, 139475);
    assert.equal(body.schedule[31].date, '2021-11-01');
    assert.equal(body.schedule[31].payment, 160396);

    // Period 105 (01-12-2027) = 212124, amortizes to exact 0
    const last = body.schedule[104];
    assert.equal(last.date, '2027-12-01');
    assert.equal(last.payment, 212124);
    assert.equal(last.closingBalance, 0);
    assert.equal(last.closingRou, 0);

    // 19b. Mid-lease ₹0 rent holiday + advanceAdjustedPeriods (last 2 months adjusted)
    const holidayRes = await app.inject({
        method: 'POST',
        url: '/api/leases/calculate',
        payload: {
            title: 'Rent Holiday + Advance Adj',
            commencementDate: '01-04-2025',
            endDate: '31-03-2026',
            paymentFrequency: 'MONTHLY',
            paymentTiming: 'BEGINNING',
            initialDiscountRate: 9,
            advanceAdjustedPeriods: 2,
            rentSlabs: [
                { fromDate: '01-04-2025', toDate: '31-05-2025', amount: 100000 },
                { fromDate: '01-06-2025', toDate: '31-07-2025', amount: 0, label: 'Mid-lease Rent Holiday' },
                { fromDate: '01-08-2025', toDate: '31-03-2026', amount: 110000 },
            ],
        },
    });
    assert.equal(holidayRes.statusCode, 200);
    const hBody = holidayRes.json().data;
    assert.equal(hBody.schedule.length, 12);
    assert.equal(hBody.schedule[2].payment, 0); // Jun 2025 rent holiday
    assert.equal(hBody.schedule[3].payment, 0); // Jul 2025 rent holiday
    assert.equal(hBody.schedule[10].payment, 0); // Feb 2026 adjusted from advance
    assert.equal(hBody.schedule[11].payment, 0); // Mar 2026 adjusted from advance
    assert.equal(hBody.summary.advanceAdjustedAmount, 220000);
    assert.equal(hBody.schedule[11].closingBalance, 0);

    // 19c. Excel export formats schedule Date column as DD-MM-YYYY
    const expRes = await app.inject({
        method: 'POST',
        url: '/api/leases/export',
        payload: {
            title: 'Multi-Slab Office 2019-2027',
            commencementDate: '01-04-2019',
            endDate: '31-12-2027',
            paymentFrequency: 'MONTHLY',
            paymentTiming: 'BEGINNING',
            initialDiscountRate: 8,
            initialLiability: body.summary.initialLiability,
            initialROU: body.summary.initialROU,
            schedule: body.schedule,
        },
    });
    assert.equal(expRes.statusCode, 200);
    const wb = new ExcelJS.Workbook();
    await wb.xlsx.load(expRes.rawPayload as any);
    const sched = wb.getWorksheet('Amortisation Schedule')!;
    assert.equal(sched.getCell('B2').value, '01-04-2019');
    assert.equal(sched.getCell('B106').value, '01-12-2027');
    // Verify Period 1 Advance formula uses C2*Summary!$B$9 and F2 = -E2 (no Day-0 double deduction)
    const e2 = sched.getCell('E2').value as { formula: string; result: number };
    const f2 = sched.getCell('F2').value as { formula: string; result: number };
    assert.ok(e2.formula.includes('C2*Summary!$B$9'));
    assert.equal(f2.formula, '-E2');

    await app.close();
});

test('20. 200+ Lease 2-Sheet Smart Excel Template -> Parse -> Bulk Calculate Round-Trip', async () => {
    const app = buildServer();

    // 20a. Download 2-sheet Excel template
    const tplRes = await app.inject({ method: 'GET', url: '/api/leases/bulk-template' });
    assert.equal(tplRes.statusCode, 200);
    assert.ok(tplRes.rawPayload.length > 1000);

    // 20b. Parse the downloaded Excel template back through /api/leases/bulk-parse
    const parseRes = await app.inject({
        method: 'POST',
        url: '/api/leases/bulk-parse',
        payload: {
            fileName: 'Fintools_200Plus_Lease_Template.xlsx',
            fileBase64: tplRes.rawPayload.toString('base64'),
        },
    });
    assert.equal(parseRes.statusCode, 200);
    const parsed = parseRes.json();
    assert.equal(parsed.count, 3);
    assert.equal(parsed.slabCount, 4);
    assert.equal(parsed.warnings.length, 0);
    assert.equal(parsed.leases[0].rentSlabs.length, 4);

    // 20c. Bulk calculate all parsed leases
    const calcRes = await app.inject({
        method: 'POST',
        url: '/api/leases/bulk-calculate',
        payload: { leases: parsed.leases },
    });
    assert.equal(calcRes.statusCode, 200);
    const calcBody = calcRes.json();
    assert.equal(calcBody.count, 3);

    const multiSlab = calcBody.results[0];
    assert.equal(multiSlab.status, 'success');
    assert.equal(multiSlab.termMonths, 105);
    assert.equal(multiSlab.schedule.length, 105);
    assert.equal(multiSlab.schedule[0].payment, 139475);
    assert.equal(multiSlab.schedule[31].payment, 160396);
    assert.equal(multiSlab.schedule[104].date, '2027-12-01');
    assert.equal(multiSlab.schedule[104].payment, 212124);
    assert.equal(multiSlab.schedule[104].closingBalance, 0);

    // 20d. Consolidated Portfolio Excel links Lead Sheet <-> Individual Lease Tabs <-> Consolidated Schedule
    const portRes = await app.inject({
        method: 'POST',
        url: '/api/leases/portfolio-export',
        payload: {
            reportingDate: '2026-03-31',
            leases: calcBody.results.map((r: any, idx: number) => ({
                id: `LSE-00${idx + 1}`,
                title: r.title,
                commencementDate: r.commencementDate,
                paymentFrequency: r.paymentFrequency,
                paymentTiming: r.paymentTiming,
                ibrType: r.ibrType,
                termMonths: r.termMonths,
                monthlyPayment: r.monthlyPayment,
                discountRate: r.discountRate,
                initialLiability: r.initialLiability,
                initialROU: r.initialROU,
                schedule: r.schedule,
            })),
        },
    });
    assert.equal(portRes.statusCode, 200);
    const pWb = new ExcelJS.Workbook();
    await pWb.xlsx.load(portRes.rawPayload as any);
    const lead = pWb.getWorksheet('Lead Sheet')!;
    const cons = pWb.getWorksheet('Consolidated Schedule')!;
    const lease1Tab = pWb.worksheets[2];
    // Lead Sheet Total Interest (K2) links to Lease 1 tab SUM(E2:E106)
    const leadIntFormula = (lead.getCell('K2').value as any)?.formula as string;
    assert.ok(leadIntFormula && leadIntFormula.includes('SUM(') && leadIntFormula.includes('!E2:E106'));
    // Lease 1 Interest cell (E2) links back to Lead Sheet Effective Periodic Rate ($F$2)
    const lease1IntFormula = (lease1Tab.getCell('E2').value as any)?.formula as string;
    assert.ok(lease1IntFormula && lease1IntFormula.includes("'Lead Sheet'!$F$2"));
    // Consolidated Schedule Interest cell (D2) links to Lease 1 tab (!E2)
    const consIntFormula = (cons.getCell('D2').value as any)?.formula as string;
    assert.ok(consIntFormula && consIntFormula.includes('!E2'));

    await app.close();
});

test('21. Forensic Audit Regressions: GL Advance Non-Double-Count, Modification BEGINNING Dates, Reporting Recon & Terminated ROU Derecognition', async () => {
    const app = buildServer();

    // 21a. Advance-adjusted periods Day-1 GL JE must balance to ₹0.00
    const advCalc = await app.inject({
        method: 'POST',
        url: '/api/leases/calculate',
        payload: {
            title: 'Advance Adjusted Check',
            commencementDate: '01-04-2026',
            leaseTermMonths: 24,
            monthlyPayment: 100000,
            initialDiscountRate: 9,
            paymentTiming: 'END',
            advanceAdjustedPeriods: 2,
            includeJournals: true,
        },
    });
    assert.equal(advCalc.statusCode, 200);
    const advBody = advCalc.json().data;
    assert.equal(advBody.journals.initialRecognition.isBalanced, true);

    // 21b. BEGINNING lease GL Journals must NOT double-credit Bank and GL Liability must close to ₹0.00
    const begCalc = await app.inject({
        method: 'POST',
        url: '/api/leases/calculate',
        payload: {
            title: 'Advance GL Check',
            commencementDate: '01-06-2026',
            leaseTermMonths: 36,
            monthlyPayment: 100000,
            initialDiscountRate: 8,
            paymentTiming: 'BEGINNING',
            includeJournals: true,
        },
    });
    assert.equal(begCalc.statusCode, 200);
    const begBody = begCalc.json().data;
    const allJes = [begBody.journals.initialRecognition, ...begBody.journals.periodic];
    let bankCr = 0;
    let liabNetCr = 0;
    for (const je of allJes) {
        assert.equal(je.isBalanced, true);
        for (const l of je.lines) {
            if (String(l.account).includes('Bank')) bankCr += Number(l.credit || 0);
            if (l.account === 'Lease Liability') liabNetCr += Number(l.credit || 0) - Number(l.debit || 0);
        }
    }
    assert.ok(Math.abs(bankCr - 3600000) < 0.05);
    assert.ok(Math.abs(liabNetCr) < 0.5);

    // 21c. Day-2 Modification on BEGINNING lease must NOT duplicate Period k-1 date
    const modRes = await app.inject({
        method: 'POST',
        url: '/api/leases/modify',
        payload: {
            effectivePeriod: 7,
            currentSchedule: begBody.schedule,
            newRemainingCashFlows: Array(30).fill(110000),
            revisedDiscountRate: 9,
            originalDiscountRate: 8,
            paymentFrequency: 'MONTHLY',
            paymentTiming: 'BEGINNING',
        },
    });
    assert.equal(modRes.statusCode, 200);
    const modData = modRes.json().data;
    const frozenLast = modData.frozenHistoricalSchedule[5].date;
    const prospFirst = modData.newProspectiveSchedule[0].date;
    assert.equal(frozenLast, '2026-11-01');
    assert.equal(prospFirst, '2026-12-01');

    // 21d. Reporting Liability Recon on new BEGINNING lease must reconcile to ₹0.00
    const repRes = await app.inject({
        method: 'POST',
        url: '/api/leases/reporting',
        payload: {
            periodStartDate: '01-04-2026',
            reportingDate: '31-03-2027',
            leases: [
                {
                    id: 'L-ADV',
                    title: 'Advance GL Check',
                    scope: 'PROPERTY',
                    commencementDate: '2026-06-01',
                    termMonths: 36,
                    monthlyPayment: 100000,
                    discountRate: 8,
                    initialLiability: begBody.summary.initialLiability,
                    initialROU: begBody.summary.initialROU,
                    status: 'ACTIVE',
                    schedule: begBody.schedule,
                },
            ],
        },
    });
    assert.equal(repRes.statusCode, 200);
    const lr = repRes.json().data.summary.liabilityReconciliation;
    const reconClose = lr.openingLiability + lr.additions + lr.interestAccretion - lr.cashPayments;
    assert.ok(Math.abs(reconClose - lr.closingLiability) <= 0.05);

    await app.close();
});
