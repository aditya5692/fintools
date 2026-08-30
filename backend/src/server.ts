import Fastify from 'fastify';
import cors from '@fastify/cors';
import { generateAmortizationSchedule } from './engine/amortization';
import { calculatePresentValue, calculateInitialROU, calculateSecurityDepositUnwinding } from './engine/leaseMath';
import { generateLeaseExcel, generatePortfolioExcel } from './engine/excelExport';
import { processLeaseModification } from './engine/modification';
import { generateReportingSnapshot } from './engine/reporting';
import { computeModifiedRetrospective, computeFullRetrospective } from './engine/transition';
import Decimal from 'decimal.js';

const server = Fastify({ logger: true });

// Enable CORS for Flutter web/app to connect
server.register(cors, { origin: '*' });

// POST: Calculate lease schedule (returns JSON)
server.post('/api/leases/calculate', async (request, reply) => {
    const body = request.body as any;

    const title = body.title || 'Untitled Lease';
    const termMonths = body.leaseTermMonths || 36;
    const monthlyPayment = body.monthlyPayment || 0;
    const discountRate = body.initialDiscountRate || 5.0;
    const commencementDate = body.commencementDate || new Date().toISOString().split('T')[0];

    const initialDirectCosts = Number(body.initialDirectCosts) || 0;
    const leaseIncentives = Number(body.leaseIncentives) || 0;
    const restorationCosts = Number(body.restorationCosts) || 0;
    const securityDeposit = Number(body.securityDeposit) || 0;

    const freqMap: Record<string, number> = { 'MONTHLY': 12, 'QUARTERLY': 4, 'SEMI_ANNUAL': 2, 'ANNUAL': 1 };
    const paymentFrequency = body.paymentFrequency || 'MONTHLY';
    const periodsPerYear = freqMap[paymentFrequency] || 12;
    const paymentTiming = body.paymentTiming || 'END';
    const ibrType = body.ibrType || 'ANNUALISED';

    const cashFlows = Array(termMonths).fill(monthlyPayment);
    const initialLiability = calculatePresentValue(cashFlows, discountRate, periodsPerYear, paymentTiming, ibrType);
    const sdUnwinding = calculateSecurityDepositUnwinding(securityDeposit, discountRate, termMonths, periodsPerYear);

    const initialRou = calculateInitialROU(initialLiability, initialDirectCosts, sdUnwinding.prepaidRent.toNumber(), leaseIncentives, restorationCosts);
    const rawSchedule = generateAmortizationSchedule(initialLiability, initialRou, cashFlows, discountRate, periodsPerYear, commencementDate, paymentTiming, ibrType);

    // Map internal Decimal-based AmortizationRow to plain JSON for frontend & Excel
    const schedule = rawSchedule.map(row => ({
        period: row.period,
        date: row.date,
        openingBalance: row.openingLiability.toNumber(),
        payment: row.payment.toNumber(),
        interest: row.interestExpense.toNumber(),
        closingBalance: row.closingLiability.toNumber(),
        openingRou: row.openingRou.toNumber(),
        depreciation: row.depreciationExpense.toNumber(),
        closingRou: row.closingRou.toNumber(),
    }));

    return reply.send({
        status: 'success',
        data: {
            title,
            summary: {
                initialLiability: initialLiability.toNumber(),
                initialROU: initialRou.toNumber(),
            },
            schedule
        }
    });
});

// POST: Export lease schedule as Excel with linked formulas
server.post('/api/leases/export', async (request, reply) => {
    const body = request.body as any;

    const title = body.title || 'Untitled Lease';
    const termMonths = body.leaseTermMonths || 36;
    const monthlyPayment = body.monthlyPayment || 0;
    const discountRate = body.initialDiscountRate || 5.0;
    const commencementDate = body.commencementDate || new Date().toISOString().split('T')[0];

    const initialDirectCosts = Number(body.initialDirectCosts) || 0;
    const leaseIncentives = Number(body.leaseIncentives) || 0;
    const restorationCosts = Number(body.restorationCosts) || 0;
    const securityDeposit = Number(body.securityDeposit) || 0;

    const freqMap: Record<string, number> = { 'MONTHLY': 12, 'QUARTERLY': 4, 'SEMI_ANNUAL': 2, 'ANNUAL': 1 };
    const paymentFrequency = body.paymentFrequency || 'MONTHLY';
    const periodsPerYear = freqMap[paymentFrequency] || 12;
    const paymentTiming = body.paymentTiming || 'END';
    const ibrType = body.ibrType || 'ANNUALISED';

    let schedule = body.schedule || [];
    let initialLiabilityVal = Number(body.initialLiability) || 0;
    let initialRouVal = Number(body.initialROU) || 0;

    if (!schedule.length) {
        const cashFlows = Array(termMonths).fill(monthlyPayment);
        const l = calculatePresentValue(cashFlows, discountRate, periodsPerYear, paymentTiming, ibrType);
        initialLiabilityVal = l.toNumber();

        const sdUnwinding = calculateSecurityDepositUnwinding(securityDeposit, discountRate, termMonths, periodsPerYear);
        const rou = calculateInitialROU(l, initialDirectCosts, sdUnwinding.prepaidRent.toNumber(), leaseIncentives, restorationCosts);
        initialRouVal = rou.toNumber();

        const rawSchedule = generateAmortizationSchedule(l, rou, cashFlows, discountRate, periodsPerYear, commencementDate, paymentTiming, ibrType);
        schedule = rawSchedule.map(row => ({
            period: row.period,
            date: row.date,
            openingBalance: row.openingLiability.toNumber(),
            payment: row.payment.toNumber(),
            interest: row.interestExpense.toNumber(),
            closingBalance: row.closingLiability.toNumber(),
            openingRou: row.openingRou.toNumber(),
            depreciation: row.depreciationExpense.toNumber(),
            closingRou: row.closingRou.toNumber(),
        }));
    }

    const sdUnwindingExport = calculateSecurityDepositUnwinding(securityDeposit, discountRate, termMonths, periodsPerYear);

    const excelBuffer = await generateLeaseExcel({
        title,
        termMonths,
        monthlyPayment,
        discountRate,
        initialLiability: initialLiabilityVal,
        initialROU: initialRouVal,
        schedule,
        paymentFrequency,
        initialDirectCosts,
        leaseIncentives,
        restorationCosts,
        securityDeposit,
        prepaidRent: sdUnwindingExport.prepaidRent.toNumber(),
    });

    reply.header('Content-Type', 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet');
    reply.header('Content-Disposition', `attachment; filename="${title.replace(/\s+/g, '_')}_Schedule.xlsx"`);
    return reply.send(excelBuffer);
});

// POST: Bulk calculate — accepts array of leases from uploaded Excel
const MAX_BULK_LEASES = 500;
server.post('/api/leases/bulk-calculate', async (request, reply) => {
    const body = request.body as any;
    const leases = body.leases as any[];

    if (!Array.isArray(leases) || leases.length === 0) {
        return reply.status(400).send({ status: 'error', message: 'No leases provided' });
    }
    if (leases.length > MAX_BULK_LEASES) {
        return reply.status(400).send({ status: 'error', message: `Batch limit exceeded. Maximum ${MAX_BULK_LEASES} leases per request.` });
    }

    const results = leases.map((lease: any, index: number) => {
        try {
            const title = lease.title || `Lease ${index + 1}`;
            const termMonths = Number(lease.leaseTermMonths) || 36;
            const monthlyPayment = Number(lease.monthlyPayment) || 0;
            const discountRate = Number(lease.initialDiscountRate) || 5.0;
            const commencementDate = lease.commencementDate || new Date().toISOString().split('T')[0];

            const initialDirectCosts = Number(lease.initialDirectCosts) || 0;
            const leaseIncentives = Number(lease.leaseIncentives) || 0;
            const restorationCosts = Number(lease.restorationCosts) || 0;
            const securityDeposit = Number(lease.securityDeposit) || 0;

            const freqMap: Record<string, number> = { 'MONTHLY': 12, 'QUARTERLY': 4, 'SEMI_ANNUAL': 2, 'ANNUAL': 1 };
            const paymentFrequency = lease.paymentFrequency || 'MONTHLY';
            const periodsPerYear = freqMap[paymentFrequency] || 12;
            const paymentTiming = lease.paymentTiming || 'END';
            const ibrType = lease.ibrType || 'ANNUALISED';

            const cashFlows = Array(termMonths).fill(monthlyPayment);
            const initialLiability = calculatePresentValue(cashFlows, discountRate, periodsPerYear, paymentTiming, ibrType);
            const sdUnwinding = calculateSecurityDepositUnwinding(securityDeposit, discountRate, termMonths, periodsPerYear);

            const initialRou = calculateInitialROU(initialLiability, initialDirectCosts, sdUnwinding.prepaidRent.toNumber(), leaseIncentives, restorationCosts);
            let rawSchedule = generateAmortizationSchedule(initialLiability, initialRou, cashFlows, discountRate, periodsPerYear, commencementDate, paymentTiming, ibrType);
            let schedule = rawSchedule.map(row => ({
                period: row.period,
                date: row.date,
                openingBalance: row.openingLiability.toNumber(),
                payment: row.payment.toNumber(),
                interest: row.interestExpense.toNumber(),
                closingBalance: row.closingLiability.toNumber(),
                openingRou: row.openingRou.toNumber(),
                depreciation: row.depreciationExpense.toNumber(),
                closingRou: row.closingRou.toNumber(),
            }));

            let modificationHistory: any = null;

            // Optional Modification Processing for Bulk Upload inline
            const modificationEffectivePeriod = Number(lease.modificationEffectivePeriod);
            if (!isNaN(modificationEffectivePeriod) && modificationEffectivePeriod > 0) {
                const revisedMonthlyPayment = Number(lease.revisedMonthlyPayment) || monthlyPayment;
                const revisedDiscountRate = Number(lease.revisedDiscountRate) || discountRate;
                const decreaseInScopePercentage = Number(lease.decreaseInScopePercentage) || 0;
                const impairmentAmount = Number(lease.impairmentAmount) || 0;

                const remainingTerm = cashFlows.length - modificationEffectivePeriod + 1;
                const newRemainingCashFlows = Array(remainingTerm).fill(revisedMonthlyPayment);

                const typedCurrentSchedule = schedule.map((r: any) => ({
                    period: r.period,
                    date: r.date ?? '',
                    openingLiability: new Decimal(r.openingBalance),
                    openingRou: new Decimal(r.openingRou ?? r.openingBalance),
                    payment: new Decimal(r.payment),
                    interestExpense: new Decimal(r.interest),
                    principalReduction: new Decimal(r.payment).minus(new Decimal(r.interest)),
                    depreciationExpense: new Decimal(r.depreciation ?? 0),
                    closingLiability: new Decimal(r.closingBalance),
                    closingRou: new Decimal(r.closingRou ?? r.closingBalance),
                }));

                const modResult = processLeaseModification(
                    modificationEffectivePeriod,
                    typedCurrentSchedule,
                    newRemainingCashFlows,
                    revisedDiscountRate,
                    periodsPerYear,
                    decreaseInScopePercentage,
                    impairmentAmount
                );

                const combinedSchedule = [
                    ...modResult.frozenHistoricalSchedule,
                    ...modResult.newProspectiveSchedule
                ];

                schedule = combinedSchedule.map(row => ({
                    period: row.period,
                    date: row.date,
                    openingBalance: row.openingLiability.toNumber(),
                    payment: row.payment.toNumber(),
                    interest: row.interestExpense.toNumber(),
                    closingBalance: row.closingLiability.toNumber(),
                    openingRou: row.openingRou.toNumber(),
                    depreciation: row.depreciationExpense.toNumber(),
                    closingRou: row.closingRou.toNumber(),
                }));

                modificationHistory = [{
                    effectivePeriod: modificationEffectivePeriod,
                    previousLiability: modResult.preModificationLiability.toNumber(),
                    newLiability: modResult.newLiability.toNumber(),
                    rouAdjustment: modResult.rouAdjustment.toNumber(),
                    previousIBR: discountRate,
                    newIBR: revisedDiscountRate,
                    reason: 'Bulk CSV Import Modification'
                }];
            }

            return {
                status: 'success',
                title,
                termMonths,
                monthlyPayment,
                discountRate,
                initialLiability: initialLiability.toNumber(),
                initialROU: initialRou.toNumber(),
                schedule,
                ...(modificationHistory ? { modificationHistory } : {}),
            };
        } catch (e: any) {
            return { status: 'error', title: lease.title || `Lease ${index + 1}`, error: e.message };
        }
    });

    return reply.send({ status: 'success', count: results.length, results });
});
// POST: Modify an existing lease
server.post('/api/leases/modify', async (request, reply) => {
    const body = request.body as any;
    try {
        const { effectivePeriod, currentSchedule, newRemainingCashFlows, revisedDiscountRate, paymentFrequency, scopeDecreasePercentage, impairmentAmount } = body;

        const freqMap: Record<string, number> = { 'MONTHLY': 12, 'QUARTERLY': 4, 'SEMI_ANNUAL': 2, 'ANNUAL': 1 };
        const periodsPerYear = paymentFrequency ? freqMap[paymentFrequency] || 12 : 12;
        const scopeDecrease = Number(scopeDecreasePercentage) || 0;
        const impairment = Number(impairmentAmount) || 0;

        // Convert internal raw plain JSON schedule (where values are numbers) to AmortizationRow (string/Decimal compatible)
        const typedCurrentSchedule: any[] = currentSchedule.map((r: any) => ({
            period: r.period,
            date: r.date ?? '',
            openingLiability: new Decimal(r.openingBalance),
            openingRou: new Decimal(r.openingRou ?? r.openingBalance),
            payment: new Decimal(r.payment),
            interestExpense: new Decimal(r.interest),
            principalReduction: new Decimal(r.payment).minus(new Decimal(r.interest)),
            depreciationExpense: new Decimal(r.depreciation ?? 0),
            closingLiability: new Decimal(r.closingBalance),
            closingRou: new Decimal(r.closingRou ?? r.closingBalance),
        }));

        const modResult = processLeaseModification(
            effectivePeriod,
            typedCurrentSchedule,
            newRemainingCashFlows,
            revisedDiscountRate,
            periodsPerYear,
            scopeDecrease,
            impairment
        );

        // Serialize back
        const serializeRow = (row: any) => ({
            period: row.period,
            date: row.date,
            openingBalance: row.openingLiability.toNumber(),
            payment: row.payment.toNumber(),
            interest: row.interestExpense.toNumber(),
            closingBalance: row.closingLiability.toNumber(),
            openingRou: row.openingRou.toNumber(),
            depreciation: row.depreciationExpense.toNumber(),
            closingRou: row.closingRou.toNumber(),
        });

        return reply.send({
            status: 'success',
            data: {
                preModificationLiability: modResult.preModificationLiability.toNumber(),
                preModificationRou: modResult.preModificationRou.toNumber(),
                newLiability: modResult.newLiability.toNumber(),
                newRou: modResult.newRou.toNumber(),
                rouAdjustment: modResult.rouAdjustment.toNumber(),
                liabilityDerecognized: modResult.liabilityDerecognized.toNumber(),
                rouDerecognized: modResult.rouDerecognized.toNumber(),
                gainLossOnTermination: modResult.gainLossOnTermination.toNumber(),
                impairmentLoss: modResult.impairmentLoss.toNumber(),
                frozenHistoricalSchedule: modResult.frozenHistoricalSchedule.map(serializeRow),
                newProspectiveSchedule: modResult.newProspectiveSchedule.map(serializeRow),
            }
        });
    } catch (e: any) {
        return reply.status(400).send({ status: 'error', error: e.message });
    }
});

// POST: Export portfolio Lead Sheet (merged excel file)
server.post('/api/leases/portfolio-export', async (request, reply) => {
    const body = request.body as any;
    try {
        const reportingDate = body.reportingDate || new Date().toISOString();
        const leases = body.leases || [];

        const buffer = await generatePortfolioExcel({
            reportingDate,
            leases
        });

        reply.header('Content-Type', 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet');
        reply.header('Content-Disposition', `attachment; filename="Portfolio_Lead_Sheet.xlsx"`);
        return reply.send(buffer);
    } catch (e: any) {
        return reply.status(500).send({ status: 'error', error: e.message });
    }
});

// POST: Generate reporting snapshot at a given date
server.post('/api/leases/reporting', async (request, reply) => {
    const body = request.body as any;
    try {
        const reportingDate = body.reportingDate || new Date().toISOString().split('T')[0];
        const globalTaxRate = body.taxRate != null ? Number(body.taxRate) : 25.0;
        const leases = body.leases || [];

        const mappedLeases = leases.map((l: any) => ({
            ...l,
            taxRate: globalTaxRate
        }));

        const result = generateReportingSnapshot(reportingDate, mappedLeases);

        return reply.send({ status: 'success', data: result });
    } catch (e: any) {
        return reply.status(400).send({ status: 'error', error: e.message });
    }
});

// POST: Compute IndAS/IFRS 16 transition
server.post('/api/leases/transition', async (request, reply) => {
    const body = request.body as any;
    try {
        const approach = body.approach || 'MODIFIED_RETROSPECTIVE';

        let result;
        if (approach === 'FULL_RETROSPECTIVE') {
            result = computeFullRetrospective({
                originalStartDate: body.originalStartDate,
                transitionDate: body.transitionDate,
                fullCashFlows: body.fullCashFlows || [],
                originalIBR: body.originalIBR || body.ibr || 5.0,
                periodsPerYear: body.periodsPerYear || 12,
            });
        } else {
            result = computeModifiedRetrospective({
                transitionDate: body.transitionDate,
                remainingPayments: body.remainingPayments || [],
                ibr: body.ibr || 5.0,
                remainingTerm: body.remainingTerm || body.remainingPayments?.length || 36,
                prepaidAccrued: body.prepaidAccrued || 0,
                initialDirectCosts: body.initialDirectCosts || 0,
                leaseIncentives: body.leaseIncentives || 0,
                restorationCosts: body.restorationCosts || 0,
            });
        }

        // Serialize Decimal fields to numbers
        return reply.send({
            status: 'success',
            data: {
                approach: result.approach,
                transitionDate: result.transitionDate,
                leaseLiability: result.leaseLiability.toNumber(),
                rouAsset: result.rouAsset.toNumber(),
                retainedEarningsAdjustment: result.retainedEarningsAdjustment.toNumber(),
                journalEntries: result.journalEntries,
                openingScheduleRow: result.openingScheduleRow ? {
                    period: result.openingScheduleRow.period,
                    openingLiability: result.openingScheduleRow.openingLiability.toNumber(),
                    payment: result.openingScheduleRow.payment.toNumber(),
                    interest: result.openingScheduleRow.interestExpense.toNumber(),
                    closingLiability: result.openingScheduleRow.closingLiability.toNumber(),
                    openingRou: result.openingScheduleRow.openingRou.toNumber(),
                    depreciation: result.openingScheduleRow.depreciationExpense.toNumber(),
                    closingRou: result.openingScheduleRow.closingRou.toNumber(),
                } : null,
                prospectiveSchedule: result.prospectiveSchedule.map(row => ({
                    period: row.period,
                    date: row.date,
                    openingBalance: row.openingLiability.toNumber(),
                    payment: row.payment.toNumber(),
                    interest: row.interestExpense.toNumber(),
                    closingBalance: row.closingLiability.toNumber(),
                    openingRou: row.openingRou.toNumber(),
                    depreciation: row.depreciationExpense.toNumber(),
                    closingRou: row.closingRou.toNumber(),
                })),
            }
        });
    } catch (e: any) {
        return reply.status(400).send({ status: 'error', error: e.message });
    }
});

import path from 'path';
import fastifyStatic from '@fastify/static';

const start = async () => {
    try {
        const port = parseInt(process.env.PORT || '3000');

        // Serve static frontend files from 'public' directory
        server.register(fastifyStatic, {
            root: path.join(__dirname, '..', 'public'), // points to backend/public
            prefix: '/', // Serve at root
            wildcard: false // Handle client-side routing separately if needed
        });

        // Catch-all route for Flutter Web client-side routing
        server.setNotFoundHandler((request, reply) => {
            if (request.url.startsWith('/api/')) {
                reply.code(404).send({ error: 'Not Found' });
            } else {
                reply.sendFile('index.html');
            }
        });

        await server.listen({ port, host: '0.0.0.0' });
        console.log(`🚀 Fintools Engine running on http://0.0.0.0:${port}`);
    } catch (err) {
        server.log.error(err);
        process.exit(1);
    }
};

start();
