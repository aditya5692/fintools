import 'dotenv/config';
import fs from 'fs';
import path from 'path';
import Fastify from 'fastify';
import cors from '@fastify/cors';
import rateLimit from '@fastify/rate-limit';
import fastifyStatic from '@fastify/static';

import { authenticate, requireRole } from './auth';
import { getTenantScopedClient, prisma } from './tenant';
import {
    PLAN_CATALOG,
    PlanTierKey,
    BillingCycleKey,
    computePlanPricing,
    isRazorpayConfigured,
    createRazorpayOrder,
    verifyRazorpayPaymentSignature,
    verifyRazorpayWebhookSignature,
} from './billing';
import {
    FREQ_MAP,
    parseLeaseInput,
    buildLeaseCashFlows,
    buildLeaseCashFlowsDetailed,
    computeTotalPeriods,
    addMonthsSafe,
    parseIsoDateUTC,
    serializeScheduleRow,
    deserializeScheduleRow,
} from './helpers';
import {
    calculateSchema,
    exportSchema,
    modifySchema,
    portfolioExportSchema,
    reportingSchema,
    transitionSchema,
    bulkMigrationSchema,
    bulkAdoptionSchema,
    fxTranslateSchema,
    subleaseSchema,
    saleLeasebackSchema,
    lessorSchema,
    periodLockSchema,
} from './validation';
import {
    generateAmortizationSchedule,
    generateCalendarMonthlyAccrualSchedule,
} from './engine/amortization';
import {
    calculateInitialMeasurement,
    calculateSecurityDepositUnwinding,
} from './engine/leaseMath';
import { generateLeaseExcel, generatePortfolioExcel } from './engine/excelExport';
import { processLeaseModification } from './engine/modification';
import { generateReportingSnapshot } from './engine/reporting';
import {
    computeModifiedRetrospective,
    computeModifiedRetrospectiveC8b1,
    computeFullRetrospective,
    computeMidStreamCutover,
    computeBulkMidStreamMigration,
} from './engine/transition';
import {
    generateMigrationTemplateExcel,
    parseMigrationSpreadsheet,
} from './engine/migrationWorkbook';
import {
    generateBulkLeaseTemplateExcel,
    parseBulkLeaseWorkbook,
} from './engine/bulkLeaseWorkbook';
import {
    computeBulkTransitionAdoption,
    generateAdoptionTemplateExcel,
    parseAdoptionSpreadsheet,
} from './engine/bulkAdoption';
import {
    translateScheduleWithFX,
    generateInitialRecognitionJournal,
    generatePeriodicJournals,
} from './engine/fxAndJournals';
import {
    computeSubleaseAccounting,
    computeSaleAndLeaseback,
    computeLessorAccounting,
} from './engine/advancedLeases';

export function buildServer() {
    const server = Fastify({ logger: true });

    const corsOrigin = process.env.CORS_ORIGIN || '*';
    server.register(cors, { origin: corsOrigin === '*' ? '*' : corsOrigin.split(',') });

    server.register(rateLimit, {
        max: 200,
        timeWindow: '1 minute',
    });

    // ─── Health Check ────────────────────────────────────────────────────────
    server.get('/api/health', async () => ({
        status: 'ok',
        standards: ['Ind AS 116', 'IFRS 16', 'Ind AS 109', 'Ind AS 37', 'Ind AS 12', 'Ind AS 21', 'Ind AS 101'],
        amendments: ['IFRS 16 / Ind AS 116 2024 Sale & Leaseback Variable Payments Amendment', 'Ind AS 12 / IAS 12 Single Transaction Deferred Tax'],
        timestamp: new Date().toISOString(),
    }));

    // ─── 1. Single Lease Calculation (Ind AS 116.22–28 + 109 + 37) ───────────
    server.post('/api/leases/calculate', { preHandler: [authenticate] }, async (request, reply) => {
        const parsedZod = calculateSchema.safeParse({ body: request.body });
        if (!parsedZod.success) {
            return reply.status(400).send({
                status: 'error',
                message: 'Invalid lease parameters',
                issues: parsedZod.error.issues,
            });
        }

        const reqBody = parsedZod.data.body;
        const parsed = parseLeaseInput(reqBody);
        const {
            title, termMonths, monthlyPayment, discountRate, commencementDate,
            initialDirectCosts, prepaidLeasePayments, leaseIncentives,
            restorationCosts, restorationDiscountRate,
            securityDeposit, securityDepositRate,
            periodsPerYear, paymentTiming, paymentDayOfMonth, ibrType, dayCountConvention,
            extensionMonths, extensionReasonablyCertain,
            purchaseOptionPrice, purchaseOptionReasonablyCertain,
            ownershipTransfers, underlyingAssetUsefulLifeMonths,
            residualValueGuarantee, terminationPenalty, terminationOptionReasonablyCertain,
            applyShortTermExemption, applyLowValueExemption, underlyingAssetNewValue,
        } = parsed;

        const cfDetail = buildLeaseCashFlowsDetailed({
            termMonths,
            basePayment: monthlyPayment,
            periodsPerYear,
            commencementDate,
            endDate: parsed.endDate,
            rentSlabs: parsed.rentSlabs,
            advanceAdjustedPeriods: parsed.advanceAdjustedPeriods,
            proRataBrokenPeriods: parsed.proRataBrokenPeriods,
            explicitCashFlows: parsed.cashFlows,
            rentFreePeriods: parsed.rentFreePeriods,
            escalationRate: parsed.escalationRate,
            escalationFrequencyMonths: parsed.escalationFrequencyMonths,
            escalationFixedAmount: parsed.escalationFixedAmount,
            nonLeaseComponent: parsed.nonLeaseComponent,
            combineNonLeaseComponents: parsed.combineNonLeaseComponents,
            nonRecoverableGstRate: parsed.nonRecoverableGstRate,
            purchaseOptionPrice,
            purchaseOptionReasonablyCertain,
            residualValueGuarantee,
            terminationPenalty,
            terminationOptionReasonablyCertain,
            extensionMonths,
            extensionReasonablyCertain,
        });
        const cashFlows = cfDetail.flows;
        const effectivePrepaid = prepaidLeasePayments > 0 ? prepaidLeasePayments : cfDetail.advanceAdjustedAmount;

        const effectiveTermMonths = cfDetail.effectiveTermMonths;

        const initial = calculateInitialMeasurement({
            cashFlows,
            effectiveTermMonths,
            annualDiscountRate: discountRate,
            periodsPerYear,
            commencementDate,
            paymentTiming,
            paymentDayOfMonth,
            ibrType,
            initialDirectCosts,
            prepaidLeasePayments: effectivePrepaid,
            leaseIncentives,
            restorationFutureCost: restorationCosts,
            restorationDiscountRate,
            securityDepositNominal: securityDeposit,
            securityDepositMarketRate: securityDepositRate,
            applyShortTermExemption,
            applyLowValueExemption,
            hasPurchaseOption: purchaseOptionPrice > 0 || purchaseOptionReasonablyCertain,
            underlyingAssetNewValueUsd: underlyingAssetNewValue,
        });

        const usefulLifePeriods =
            (ownershipTransfers || purchaseOptionReasonablyCertain) && underlyingAssetUsefulLifeMonths
                ? computeTotalPeriods(underlyingAssetUsefulLifeMonths, periodsPerYear)
                : undefined;

        const rawSchedule = generateAmortizationSchedule(
            initial.initialLiability,
            initial.initialRou,
            cashFlows,
            discountRate,
            periodsPerYear,
            commencementDate,
            paymentTiming,
            ibrType,
            {
                paymentDayOfMonth,
                usefulLifePeriods,
                commencementPaymentExcludedFromLiability: paymentTiming === 'BEGINNING',
                isExempt: initial.isExempt,
                periodStartDates: cfDetail.periodStartDates,
            }
        );

        const calendarAccruals = reqBody.includeCalendarAccruals && !initial.isExempt
            ? generateCalendarMonthlyAccrualSchedule(
                initial.initialLiability,
                initial.initialRou,
                cashFlows,
                discountRate,
                periodsPerYear,
                commencementDate,
                paymentTiming,
                dayCountConvention
            ).map(r => ({
                month: r.month,
                periodStart: r.periodStart,
                periodEnd: r.periodEnd,
                daysInSlice: r.daysInSlice,
                openingLiability: r.openingLiability.toNumber(),
                payment: r.payment.toNumber(),
                accruedInterest: r.accruedInterest.toNumber(),
                closingLiability: r.closingLiability.toNumber(),
                openingRou: r.openingRou.toNumber(),
                depreciation: r.depreciation.toNumber(),
                closingRou: r.closingRou.toNumber(),
            }))
            : undefined;

        const journals = reqBody.includeJournals && !initial.isExempt
            ? {
                initialRecognition: generateInitialRecognitionJournal({
                    contractTitle: title,
                    commencementDate,
                    initialLiability: initial.initialLiability.toNumber(),
                    initialRou: initial.initialRou.toNumber(),
                    commencementDatePayment: initial.commencementDatePayment.toNumber(),
                    prepaidLeasePayments: effectivePrepaid,
                    initialDirectCosts,
                    leaseIncentives,
                    securityDepositNominal: securityDeposit,
                    securityDepositPV: initial.securityDepositPV.toNumber(),
                    restorationProvisionPV: initial.restorationProvisionPV.toNumber(),
                }),
                periodic: generatePeriodicJournals({
                    contractTitle: title,
                    schedule: rawSchedule,
                    securityDepositSchedule: initial.securityDepositSchedule,
                    restorationSchedule: initial.restorationSchedule,
                    recoverableGstRate: reqBody.recoverableGstRate,
                    tdsRate194I: reqBody.tdsRate194I,
                }),
            }
            : undefined;

        return reply.send({
            status: 'success',
            data: {
                title,
                summary: {
                    isExempt: initial.isExempt,
                    exemptionType: initial.exemptionType,
                    exemptionReason: initial.exemptionReason,
                    effectiveTermMonths,
                    totalPeriods: cashFlows.length,
                    commencementDatePayment: initial.commencementDatePayment.toNumber(),
                    advanceAdjustedAmount: cfDetail.advanceAdjustedAmount,
                    endDate: parsed.endDate,
                    initialLiability: initial.initialLiability.toNumber(),
                    initialROU: initial.initialRou.toNumber(),
                    securityDepositPV: initial.securityDepositPV.toNumber(),
                    securityDepositPrepaidRent: initial.securityDepositPrepaid.toNumber(),
                    restorationProvisionPV: initial.restorationProvisionPV.toNumber(),
                },
                schedule: rawSchedule.map(serializeScheduleRow),
                securityDepositSchedule: initial.securityDepositSchedule.map(r => ({
                    period: r.period,
                    date: r.date,
                    openingAsset: r.openingAsset.toNumber(),
                    interestIncome: r.interestIncome.toNumber(),
                    closingAsset: r.closingAsset.toNumber(),
                })),
                restorationSchedule: initial.restorationSchedule.map(r => ({
                    period: r.period,
                    date: r.date,
                    openingProvision: r.openingProvision.toNumber(),
                    financeCost: r.financeCost.toNumber(),
                    closingProvision: r.closingProvision.toNumber(),
                })),
                ...(calendarAccruals ? { calendarAccruals } : {}),
                ...(journals ? { journals } : {}),
            },
        });
    });

    // ─── 2. Single Lease Excel Export (Formula-Trace Verified) ───────────────
    server.post('/api/leases/export', { preHandler: [authenticate] }, async (request, reply) => {
        const parsedZod = exportSchema.safeParse({ body: request.body });
        if (!parsedZod.success) {
            return reply.status(400).send({ status: 'error', message: 'Invalid export request', issues: parsedZod.error.issues });
        }

        const body = request.body as any;
        const parsed = parseLeaseInput(parsedZod.data.body);
        const {
            title, termMonths, monthlyPayment, discountRate, commencementDate,
            initialDirectCosts, prepaidLeasePayments, leaseIncentives, restorationCosts,
            securityDeposit, securityDepositRate,
            paymentFrequency, periodsPerYear, paymentTiming, paymentDayOfMonth, ibrType,
        } = parsed;

        const cfDetail = buildLeaseCashFlowsDetailed({
            termMonths,
            basePayment: monthlyPayment,
            periodsPerYear,
            commencementDate,
            endDate: parsed.endDate,
            rentSlabs: parsed.rentSlabs,
            advanceAdjustedPeriods: parsed.advanceAdjustedPeriods,
            proRataBrokenPeriods: parsed.proRataBrokenPeriods,
            explicitCashFlows: parsed.cashFlows,
            rentFreePeriods: parsed.rentFreePeriods,
            escalationRate: parsed.escalationRate,
            escalationFrequencyMonths: parsed.escalationFrequencyMonths,
        });
        const cashFlows = cfDetail.flows;
        const effectivePrepaid = prepaidLeasePayments > 0 ? prepaidLeasePayments : cfDetail.advanceAdjustedAmount;

        let schedule = body.schedule || [];
        let initialLiabilityVal = Number(body.initialLiability) || 0;
        let initialRouVal = Number(body.initialROU) || 0;
        const initComputed = calculateInitialMeasurement({
            cashFlows,
            effectiveTermMonths: cfDetail.effectiveTermMonths,
            annualDiscountRate: discountRate,
            periodsPerYear,
            commencementDate,
            paymentTiming,
            paymentDayOfMonth,
            ibrType,
            initialDirectCosts,
            prepaidLeasePayments: effectivePrepaid,
            leaseIncentives,
            restorationFutureCost: restorationCosts,
            restorationDiscountRate: parsed.restorationDiscountRate,
            securityDepositNominal: securityDeposit,
            securityDepositMarketRate: securityDepositRate,
        });

        if (!schedule.length) {
            initialLiabilityVal = initComputed.initialLiability.toNumber();
            initialRouVal = initComputed.initialRou.toNumber();
            schedule = generateAmortizationSchedule(
                initComputed.initialLiability, initComputed.initialRou, cashFlows, discountRate,
                periodsPerYear, commencementDate, paymentTiming, ibrType,
                {
                    paymentDayOfMonth,
                    commencementPaymentExcludedFromLiability: paymentTiming === 'BEGINNING',
                    periodStartDates: cfDetail.periodStartDates,
                }
            ).map(serializeScheduleRow);
        }

        const excelBuffer = await generateLeaseExcel({
            title,
            termMonths,
            monthlyPayment,
            discountRate,
            initialLiability: initialLiabilityVal,
            initialROU: initialRouVal,
            schedule,
            paymentFrequency,
            paymentTiming,
            paymentDayOfMonth,
            ibrType,
            initialDirectCosts,
            leaseIncentives,
            restorationCosts: initComputed.restorationProvisionPV.toNumber(),
            securityDeposit,
            prepaidRent: initComputed.securityDepositPrepaid.toNumber(),
            prepaidLeasePayments: effectivePrepaid,
            commencementDatePayment: initComputed.commencementDatePayment.toNumber(),
            status: body.status,
            terminationDate: body.terminationDate,
            terminationReason: body.terminationReason,
            terminationGainLoss: body.terminationGainLoss,
            periodStartDate: body.periodStartDate,
            reportingDate: body.reportingDate,
            taxRate: body.taxRate,
            modificationHistory: Array.isArray(body.modificationHistory) ? body.modificationHistory : [],
        });

        const outBuf = Buffer.from(excelBuffer);
        reply.header('Content-Type', 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet');
        reply.header('Content-Disposition', `attachment; filename="${title.replace(/[^a-zA-Z0-9_-]/g, '_')}_Schedule.xlsx"`);
        reply.header('Content-Length', outBuf.length);
        return reply.send(outBuf);
    });

    // ─── 3. Bulk Calculate Leases + 2-Sheet Smart Excel Template & Parser ────
    server.get('/api/leases/bulk-template', { preHandler: [authenticate] }, async (_request, reply) => {
        try {
            const buf = await generateBulkLeaseTemplateExcel();
            reply
                .header('Content-Type', 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet')
                .header('Content-Disposition', 'attachment; filename="Fintools_200Plus_Lease_Template.xlsx"')
                .header('Content-Length', buf.length)
                .header('Cache-Control', 'no-store');
            return reply.send(buf);
        } catch (e: any) {
            return reply.status(500).send({ status: 'error', error: e.message });
        }
    });

    server.post('/api/leases/bulk-parse', { preHandler: [authenticate] }, async (request, reply) => {
        try {
            const body = (request.body ?? {}) as {
                fileName?: string;
                fileBase64?: string;
                csvText?: string;
            };
            const parsed = await parseBulkLeaseWorkbook(
                body.fileName || 'leases.xlsx',
                body.fileBase64,
                body.csvText
            );
            return reply.send({
                status: 'success',
                count: parsed.leases.length,
                slabCount: parsed.slabCount,
                warnings: parsed.warnings,
                leases: parsed.leases,
            });
        } catch (e: any) {
            return reply.status(400).send({ status: 'error', error: e.message });
        }
    });

    const MAX_BULK_LEASES = 500;
    server.post('/api/leases/bulk-calculate', { preHandler: [authenticate] }, async (request, reply) => {
        const body = request.body as any;
        const leases = body?.leases;

        if (!Array.isArray(leases) || leases.length === 0) {
            return reply.status(400).send({ status: 'error', message: 'No leases provided' });
        }
        if (leases.length > MAX_BULK_LEASES) {
            return reply.status(400).send({ status: 'error', message: `Batch limit exceeded. Maximum ${MAX_BULK_LEASES} leases per request.` });
        }

        const results = leases.map((lease: any, index: number) => {
            try {
                const parsed = parseLeaseInput(lease, index);
                const {
                    title, termMonths, monthlyPayment, discountRate, commencementDate,
                    initialDirectCosts, prepaidLeasePayments, leaseIncentives,
                    restorationCosts, restorationDiscountRate,
                    securityDeposit, securityDepositRate,
                    periodsPerYear, paymentTiming, paymentDayOfMonth, ibrType,
                    extensionMonths, extensionReasonablyCertain,
                } = parsed;

                const cfDetail = buildLeaseCashFlowsDetailed({
                    termMonths,
                    basePayment: monthlyPayment,
                    periodsPerYear,
                    commencementDate,
                    endDate: parsed.endDate,
                    rentSlabs: parsed.rentSlabs,
                    advanceAdjustedPeriods: parsed.advanceAdjustedPeriods,
                    proRataBrokenPeriods: parsed.proRataBrokenPeriods,
                    explicitCashFlows: parsed.cashFlows,
                    rentFreePeriods: parsed.rentFreePeriods,
                    escalationRate: parsed.escalationRate,
                    escalationFrequencyMonths: parsed.escalationFrequencyMonths,
                    extensionMonths,
                    extensionReasonablyCertain,
                });
                const cashFlows = cfDetail.flows;
                const effectivePrepaid = prepaidLeasePayments > 0 ? prepaidLeasePayments : cfDetail.advanceAdjustedAmount;

                const effectiveTermMonths = cfDetail.effectiveTermMonths;
                const init = calculateInitialMeasurement({
                    cashFlows,
                    effectiveTermMonths,
                    annualDiscountRate: discountRate,
                    periodsPerYear,
                    commencementDate,
                    paymentTiming,
                    paymentDayOfMonth,
                    ibrType,
                    initialDirectCosts,
                    prepaidLeasePayments: effectivePrepaid,
                    leaseIncentives,
                    restorationFutureCost: restorationCosts,
                    restorationDiscountRate,
                    securityDepositNominal: securityDeposit,
                    securityDepositMarketRate: securityDepositRate,
                    applyShortTermExemption: parsed.applyShortTermExemption,
                    applyLowValueExemption: parsed.applyLowValueExemption,
                });

                const rawSchedule = generateAmortizationSchedule(
                    init.initialLiability, init.initialRou, cashFlows, discountRate,
                    periodsPerYear, commencementDate, paymentTiming, ibrType,
                    {
                        paymentDayOfMonth,
                        commencementPaymentExcludedFromLiability: paymentTiming === 'BEGINNING',
                        isExempt: init.isExempt,
                        periodStartDates: cfDetail.periodStartDates,
                    }
                );
                let schedule = rawSchedule.map(serializeScheduleRow);
                let modificationHistory: any = null;

                const modificationEffectivePeriod = Number(lease.modificationEffectivePeriod);
                if (!init.isExempt && !isNaN(modificationEffectivePeriod) && modificationEffectivePeriod > 1) {
                    const revisedMonthlyPayment = Number(lease.revisedMonthlyPayment) || monthlyPayment;
                    const revisedDiscountRate = Number(lease.revisedDiscountRate) || discountRate;
                    const scopeDecrease = Number(lease.scopeDecreasePercentage ?? lease.decreaseInScopePercentage) || 0;
                    const impairmentAmount = Number(lease.impairmentAmount) || 0;

                    const remainingTerm = Math.max(0, cashFlows.length - modificationEffectivePeriod + 1);
                    const newRemainingCashFlows = Array(remainingTerm).fill(revisedMonthlyPayment);
                    const typedCurrentSchedule = schedule.map(deserializeScheduleRow);

                    const modResult = processLeaseModification(
                        modificationEffectivePeriod,
                        typedCurrentSchedule,
                        newRemainingCashFlows,
                        revisedDiscountRate,
                        periodsPerYear,
                        scopeDecrease,
                        impairmentAmount,
                        paymentTiming,
                        ibrType,
                        { originalDiscountRate: discountRate, paymentDayOfMonth }
                    );

                    schedule = [
                        ...modResult.frozenHistoricalSchedule,
                        ...modResult.newProspectiveSchedule,
                    ].map(serializeScheduleRow);

                    modificationHistory = [{
                        effectivePeriod: modificationEffectivePeriod,
                        previousLiability: modResult.preModificationLiability.toNumber(),
                        newLiability: modResult.newLiability.toNumber(),
                        rouAdjustment: modResult.rouAdjustment.toNumber(),
                        gainLossOnTermination: modResult.gainLossOnTermination.toNumber(),
                        gainLossOnRouFloor: modResult.gainLossOnRouFloor.toNumber(),
                        totalGainLossPnl: modResult.totalGainLossPnl.toNumber(),
                        previousIBR: discountRate,
                        newIBR: modResult.discountRateApplied,
                        reason: 'Bulk CSV Import Modification',
                    }];
                }

                return {
                    status: 'success',
                    title,
                    contractReference: lease.contractReference || lease.leaseId || '',
                    vendor: lease.vendor || '',
                    scope: parsed.scope,
                    commencementDate,
                    ...(parsed.endDate ? { endDate: parsed.endDate } : {}),
                    paymentFrequency: parsed.paymentFrequency,
                    paymentTiming,
                    ibrType,
                    termMonths: effectiveTermMonths,
                    monthlyPayment,
                    discountRate,
                    securityDeposit,
                    initialDirectCosts,
                    leaseIncentives,
                    restorationCosts,
                    advanceAdjustedPeriods: parsed.advanceAdjustedPeriods,
                    ...(parsed.rentSlabs && parsed.rentSlabs.length > 0 ? { rentSlabs: parsed.rentSlabs } : {}),
                    isExempt: init.isExempt,
                    exemptionType: init.exemptionType,
                    initialLiability: init.initialLiability.toNumber(),
                    initialROU: init.initialRou.toNumber(),
                    schedule,
                    ...(modificationHistory ? { modificationHistory } : {}),
                };
            } catch (e: any) {
                return { status: 'error', title: lease?.title || `Lease ${index + 1}`, error: e.message };
            }
        });

        return reply.send({ status: 'success', count: results.length, results });
    });

    // ─── 4. Day-2 Lease Modifications, Remeasurements, Impairment & Termination
    server.post('/api/leases/modify', { preHandler: [authenticate] }, async (request, reply) => {
        const body = request.body as any;
        try {
            const normalizedBody = {
                ...body,
                scopeDecreasePercentage: body?.scopeDecreasePercentage ?? body?.decreaseInScopePercentage ?? 0,
            };

            const parsedZod = modifySchema.safeParse({ body: normalizedBody });
            if (!parsedZod.success) {
                return reply.status(400).send({
                    status: 'error',
                    message: 'Invalid modification payload',
                    issues: parsedZod.error.issues,
                });
            }

            const d = parsedZod.data.body;
            const periodsPerYear = d.paymentFrequency ? FREQ_MAP[d.paymentFrequency] || 12 : 12;
            const typedCurrentSchedule = d.currentSchedule.map(deserializeScheduleRow);

            const modResult = processLeaseModification(
                d.effectivePeriod,
                typedCurrentSchedule,
                d.newRemainingCashFlows,
                d.revisedDiscountRate,
                periodsPerYear,
                d.scopeDecreasePercentage,
                d.impairmentAmount,
                d.paymentTiming,
                d.ibrType,
                {
                    modificationType: d.modificationType,
                    originalDiscountRate: d.originalDiscountRate,
                    scopeDecreaseMethod: d.scopeDecreaseMethod,
                    spaceDecreasePercentage: d.spaceDecreasePercentage,
                    timeDecreasePercentage: d.timeDecreasePercentage,
                    terminationPenalty: d.terminationPenalty,
                    separateLeaseCashFlows: d.separateLeaseCashFlows,
                    separateLeaseDiscountRate: d.separateLeaseDiscountRate,
                    paymentDayOfMonth: d.paymentDayOfMonth,
                }
            );

            return reply.send({
                status: 'success',
                data: {
                    modificationType: modResult.modificationType,
                    discountRateApplied: modResult.discountRateApplied,
                    preModificationLiability: modResult.preModificationLiability.toNumber(),
                    preModificationRou: modResult.preModificationRou.toNumber(),
                    newLiability: modResult.newLiability.toNumber(),
                    newRou: modResult.newRou.toNumber(),
                    liabilityAdjustment: modResult.liabilityAdjustment.toNumber(),
                    rouAdjustment: modResult.rouAdjustment.toNumber(),
                    liabilityDerecognized: modResult.liabilityDerecognized.toNumber(),
                    rouDerecognized: modResult.rouDerecognized.toNumber(),
                    gainLossOnTermination: modResult.gainLossOnTermination.toNumber(),
                    gainLossOnRouFloor: modResult.gainLossOnRouFloor.toNumber(),
                    totalGainLossPnl: modResult.totalGainLossPnl.toNumber(),
                    impairmentLoss: modResult.impairmentLoss.toNumber(),
                    terminationPenalty: modResult.terminationPenalty.toNumber(),
                    journalEntries: modResult.journalEntries,
                    frozenHistoricalSchedule: modResult.frozenHistoricalSchedule.map(serializeScheduleRow),
                    newProspectiveSchedule: modResult.newProspectiveSchedule.map(serializeScheduleRow),
                    ...(modResult.separateLeaseSchedule
                        ? { separateLeaseSchedule: modResult.separateLeaseSchedule.map(serializeScheduleRow) }
                        : {}),
                },
            });
        } catch (e: any) {
            return reply.status(400).send({ status: 'error', error: e.message });
        }
    });

    // ─── 5. Portfolio Lead Sheet Excel Export ────────────────────────────────
    server.post('/api/leases/portfolio-export', { preHandler: [authenticate] }, async (request, reply) => {
        const parsedZod = portfolioExportSchema.safeParse({ body: request.body });
        if (!parsedZod.success) {
            return reply.status(400).send({ status: 'error', message: 'Invalid portfolio export payload', issues: parsedZod.error.issues });
        }

        try {
            const { reportingDate, periodStartDate, taxRate, companyName, cinNumber, leases } = parsedZod.data.body;
            const buffer = await generatePortfolioExcel({ reportingDate, periodStartDate, taxRate, companyName, cinNumber, leases });
            const outBuf = Buffer.from(buffer);
            reply.header('Content-Type', 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet');
            reply.header('Content-Disposition', 'attachment; filename="Portfolio_Lead_Sheet.xlsx"');
            reply.header('Content-Length', outBuf.length);
            return reply.send(outBuf);
        } catch (e: any) {
            return reply.status(500).send({ status: 'error', error: e.message });
        }
    });

    // ─── 6. Statutory Reporting & Disclosures (Ind AS 116 / Schedule III / 12)
    server.post('/api/leases/reporting', { preHandler: [authenticate] }, async (request, reply) => {
        const parsedZod = reportingSchema.safeParse({ body: request.body });
        if (!parsedZod.success) {
            return reply.status(400).send({ status: 'error', message: 'Invalid reporting request', issues: parsedZod.error.issues });
        }

        try {
            const reportingDate = parsedZod.data.body.reportingDate || new Date().toISOString().split('T')[0];
            const periodStartDate = parsedZod.data.body.periodStartDate;
            const globalTaxRate = parsedZod.data.body.taxRate;
            const leases = parsedZod.data.body.leases;

            const mappedLeases = leases.map((l: any) => ({
                ...l,
                taxRate: l.taxRate != null ? Number(l.taxRate) : globalTaxRate,
            }));

            const result = generateReportingSnapshot(reportingDate, mappedLeases, periodStartDate);
            return reply.send({ status: 'success', data: result });
        } catch (e: any) {
            return reply.status(400).send({ status: 'error', error: e.message });
        }
    });

    // ─── 7. Ind AS 116 / Ind AS 101 Transitions & Mid-Stream Cutover ─────────
    server.post('/api/leases/transition', { preHandler: [authenticate] }, async (request, reply) => {
        const parsedZod = transitionSchema.safeParse({ body: request.body });
        if (!parsedZod.success) {
            return reply.status(400).send({ status: 'error', message: 'Invalid transition request', issues: parsedZod.error.issues });
        }

        try {
            const body = parsedZod.data.body;
            let result;

            if (body.approach === 'FULL_RETROSPECTIVE') {
                result = computeFullRetrospective({
                    originalStartDate: body.originalStartDate || body.transitionDate,
                    transitionDate: body.transitionDate,
                    fullCashFlows: body.fullCashFlows || [],
                    originalIBR: body.originalIBR ?? body.ibr ?? 5.0,
                    taxRate: body.taxRate,
                    periodsPerYear: body.periodsPerYear,
                    paymentTiming: body.paymentTiming,
                    ibrType: body.ibrType,
                });
            } else if (body.approach === 'MODIFIED_RETROSPECTIVE_C8B1') {
                result = computeModifiedRetrospectiveC8b1({
                    originalStartDate: body.originalStartDate,
                    transitionDate: body.transitionDate,
                    fullCashFlows: body.fullCashFlows || [],
                    remainingPayments: body.remainingPayments || [],
                    ibr: body.ibr ?? 5.0,
                    remainingTerm: body.remainingTerm || body.fullCashFlows?.length || 36,
                    taxRate: body.taxRate,
                    periodsPerYear: body.periodsPerYear,
                    paymentTiming: body.paymentTiming,
                    ibrType: body.ibrType,
                });
            } else if (body.approach === 'MID_STREAM_CUTOVER') {
                result = computeMidStreamCutover({
                    cutoverDate: body.transitionDate,
                    carryingLiability: body.carryingLiability ?? 0,
                    carryingRou: body.carryingRou ?? 0,
                    remainingPayments: body.remainingPayments || [],
                    historicalIBR: body.originalIBR ?? body.ibr ?? 5.0,
                    periodsPerYear: body.periodsPerYear,
                    paymentTiming: body.paymentTiming,
                    ibrType: body.ibrType,
                });
            } else {
                result = computeModifiedRetrospective(
                    {
                        transitionDate: body.transitionDate,
                        remainingPayments: body.remainingPayments || [],
                        ibr: body.ibr ?? 5.0,
                        remainingTerm: body.remainingTerm || body.remainingPayments?.length || 36,
                        prepaidAccrued: body.prepaidAccrued,
                        onerousLeaseProvision: body.onerousLeaseProvision,
                        initialDirectCosts: body.initialDirectCosts,
                        leaseIncentives: body.leaseIncentives,
                        restorationCosts: body.restorationCosts,
                        restorationDiscountRate: body.restorationDiscountRate,
                        taxRate: body.taxRate,
                        periodsPerYear: body.periodsPerYear,
                        paymentTiming: body.paymentTiming,
                        ibrType: body.ibrType,
                    },
                    body.approach
                );
            }

            return reply.send({
                status: 'success',
                data: {
                    approach: result.approach,
                    transitionDate: result.transitionDate,
                    leaseLiability: result.leaseLiability.toNumber(),
                    rouAsset: result.rouAsset.toNumber(),
                    retainedEarningsAdjustment: result.retainedEarningsAdjustment.toNumber(),
                    deferredTaxOnRetainedEarnings: result.deferredTaxOnRetainedEarnings.toNumber(),
                    netRetainedEarningsImpact: result.netRetainedEarningsImpact.toNumber(),
                    journalEntries: result.journalEntries,
                    ...(result.c12Reconciliation ? { c12Reconciliation: result.c12Reconciliation } : {}),
                    openingScheduleRow: result.openingScheduleRow ? serializeScheduleRow(result.openingScheduleRow) : null,
                    prospectiveSchedule: result.prospectiveSchedule.map(serializeScheduleRow),
                },
            });
        } catch (e: any) {
            return reply.status(400).send({ status: 'error', error: e.message });
        }
    });

    // ─── 7B. Bulk Mid-Stream Portfolio Migration (Excel/CSV + Balance-Sheet Reconciliation) ──
    server.get('/api/leases/migration-template', { preHandler: [authenticate] }, async (_request, reply) => {
        try {
            const buf = await generateMigrationTemplateExcel();
            reply
                .header('Content-Type', 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet')
                .header('Content-Disposition', 'attachment; filename="Fintools_Portfolio_Migration_Template.xlsx"')
                .header('Content-Length', buf.length)
                .header('Cache-Control', 'no-store');
            return reply.send(buf);
        } catch (e: any) {
            return reply.status(500).send({ status: 'error', error: e.message });
        }
    });

    server.post('/api/leases/migration-parse', { preHandler: [authenticate] }, async (request, reply) => {
        try {
            const body = (request.body ?? {}) as {
                fileName?: string;
                fileBase64?: string;
                csvText?: string;
            };
            const leases = await parseMigrationSpreadsheet(
                body.fileName || 'migration.csv',
                body.fileBase64,
                body.csvText
            );
            return reply.send({ status: 'success', count: leases.length, leases });
        } catch (e: any) {
            return reply.status(400).send({ status: 'error', error: e.message });
        }
    });

    server.post('/api/leases/migration-reconcile', { preHandler: [authenticate] }, async (request, reply) => {
        const parsedZod = bulkMigrationSchema.safeParse({ body: request.body });
        if (!parsedZod.success) {
            return reply.status(400).send({
                status: 'error',
                message: 'Invalid bulk migration payload',
                issues: parsedZod.error.issues,
            });
        }
        try {
            const result = computeBulkMidStreamMigration(parsedZod.data.body);
            return reply.send({
                status: 'success',
                data: {
                    cutoverDate: result.cutoverDate,
                    reconciliationMode: result.reconciliationMode,
                    summary: result.summary,
                    consolidatedJournalEntries: result.consolidatedJournalEntries,
                    leases: result.leases.map((l) => ({
                        ...l,
                        prospectiveSchedule: l.prospectiveSchedule.map(serializeScheduleRow),
                    })),
                },
            });
        } catch (e: any) {
            return reply.status(400).send({ status: 'error', error: e.message });
        }
    });

    // ─── 7C. Bulk First-Time Adoption Studio (C8(b)(ii), C8(b)(i), Full Retro C3 + C12 Bridge) ──
    server.get('/api/leases/adoption-template', { preHandler: [authenticate] }, async (request, reply) => {
        try {
            const q = (request.query ?? {}) as { approach?: string };
            const approach = q.approach || 'c8b2';
            const buf = await generateAdoptionTemplateExcel(approach);
            reply
                .header('Content-Type', 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet')
                .header('Content-Disposition', `attachment; filename="Fintools_First_Time_Adoption_${approach}.xlsx"`)
                .header('Content-Length', buf.length)
                .header('Cache-Control', 'no-store');
            return reply.send(buf);
        } catch (e: any) {
            return reply.status(500).send({ status: 'error', error: e.message });
        }
    });

    server.post('/api/leases/adoption-parse', { preHandler: [authenticate] }, async (request, reply) => {
        try {
            const body = (request.body ?? {}) as {
                fileName?: string;
                fileBase64?: string;
                csvText?: string;
            };
            const leases = await parseAdoptionSpreadsheet(
                body.fileName || 'adoption.csv',
                body.fileBase64,
                body.csvText
            );
            return reply.send({ status: 'success', count: leases.length, leases });
        } catch (e: any) {
            return reply.status(400).send({ status: 'error', error: e.message });
        }
    });

    server.post('/api/leases/transition-bulk', { preHandler: [authenticate] }, async (request, reply) => {
        const parsedZod = bulkAdoptionSchema.safeParse({ body: request.body });
        if (!parsedZod.success) {
            return reply.status(400).send({
                status: 'error',
                message: 'Invalid first-time adoption payload',
                issues: parsedZod.error.issues,
            });
        }
        try {
            const body = parsedZod.data.body;
            const result = computeBulkTransitionAdoption({
                ...body,
                leases: body.leases.map((l) => ({
                    ...l,
                    ibr: l.ibr ?? undefined,
                    originalIBR: l.originalIBR ?? undefined,
                })),
            });
            return reply.send({
                status: 'success',
                data: {
                    approach: result.approach,
                    transitionDate: result.transitionDate,
                    expedientsApplied: result.expedientsApplied,
                    summary: result.summary,
                    c12Reconciliation: result.c12Reconciliation,
                    consolidatedJournalEntries: result.consolidatedJournalEntries,
                    leases: result.leases.map((l) => ({
                        ...l,
                        prospectiveSchedule: l.prospectiveSchedule.map(serializeScheduleRow),
                    })),
                },
            });
        } catch (e: any) {
            return reply.status(400).send({ status: 'error', error: e.message });
        }
    });

    // ─── 8. Ind AS 21 / IAS 21 Multi-Currency FX Translation ─────────────────
    server.post('/api/leases/fx-translate', { preHandler: [authenticate] }, async (request, reply) => {
        const parsedZod = fxTranslateSchema.safeParse({ body: request.body });
        if (!parsedZod.success) {
            return reply.status(400).send({ status: 'error', message: 'Invalid FX translation payload', issues: parsedZod.error.issues });
        }

        const { schedule, commencementFxRate, fxRates } = parsedZod.data.body;
        const typedSchedule = schedule.map(deserializeScheduleRow);
        const fxResult = translateScheduleWithFX(typedSchedule, commencementFxRate, fxRates);

        return reply.send({
            status: 'success',
            data: {
                commencementFxRate,
                totalFxGainLossFC: fxResult.totalFxGainLossFC.toNumber(),
                rows: fxResult.rows.map(r => ({
                    period: r.period,
                    date: r.date,
                    openingLiabilityFC: r.openingLiabilityFC.toNumber(),
                    paymentFC: r.paymentFC.toNumber(),
                    interestExpenseFC: r.interestExpenseFC.toNumber(),
                    fxGainLossPnlFC: r.fxGainLossPnlFC.toNumber(),
                    closingLiabilityFC: r.closingLiabilityFC.toNumber(),
                    openingRouFC: r.openingRouFC.toNumber(),
                    depreciationExpenseFC: r.depreciationExpenseFC.toNumber(),
                    closingRouFC: r.closingRouFC.toNumber(),
                    closingFxRate: r.closingFxRate,
                })),
            },
        });
    });

    // ─── 9. Sublease Accounting (Ind AS 116.B58) ─────────────────────────────
    server.post('/api/leases/sublease', { preHandler: [authenticate] }, async (request, reply) => {
        const parsedZod = subleaseSchema.safeParse({ body: request.body });
        if (!parsedZod.success) {
            return reply.status(400).send({ status: 'error', message: 'Invalid sublease payload', issues: parsedZod.error.issues });
        }

        const res = computeSubleaseAccounting(parsedZod.data.body);
        return reply.send({
            status: 'success',
            data: {
                classification: res.classification,
                classificationReason: res.classificationReason,
                discountRateUsed: res.discountRateUsed,
                rouDerecognized: res.rouDerecognized.toNumber(),
                netInvestmentInSublease: res.netInvestmentInSublease.toNumber(),
                gainLossOnSublease: res.gainLossOnSublease.toNumber(),
                ...(res.straightLineSubleaseIncomePerPeriod
                    ? { straightLineSubleaseIncomePerPeriod: res.straightLineSubleaseIncomePerPeriod.toNumber() }
                    : {}),
                journalEntries: res.journalEntries,
                receivableSchedule: res.receivableSchedule.map(r => ({
                    period: r.period,
                    date: r.date,
                    openingReceivable: r.openingReceivable.toNumber(),
                    receipt: r.receipt.toNumber(),
                    financeIncome: r.financeIncome.toNumber(),
                    closingReceivable: r.closingReceivable.toNumber(),
                })),
            },
        });
    });

    // ─── 10. Sale & Leaseback + 2024 Amendment (Ind AS 116.98–102A) ──────────
    server.post('/api/leases/sale-leaseback', { preHandler: [authenticate] }, async (request, reply) => {
        const parsedZod = saleLeasebackSchema.safeParse({ body: request.body });
        if (!parsedZod.success) {
            return reply.status(400).send({ status: 'error', message: 'Invalid sale & leaseback payload', issues: parsedZod.error.issues });
        }

        const res = computeSaleAndLeaseback(parsedZod.data.body);
        return reply.send({
            status: 'success',
            data: {
                accountingTreatment: res.accountingTreatment,
                offMarketAdjustmentType: res.offMarketAdjustmentType,
                offMarketAdjustmentAmount: res.offMarketAdjustmentAmount.toNumber(),
                pvOfLeasebackPayments: res.pvOfLeasebackPayments.toNumber(),
                leaseLiabilityRecognized: res.leaseLiabilityRecognized.toNumber(),
                additionalFinancingLiability: res.additionalFinancingLiability.toNumber(),
                rouAssetRecognized: res.rouAssetRecognized.toNumber(),
                totalEconomicGainLoss: res.totalEconomicGainLoss.toNumber(),
                gainLossRecognizedImmediately: res.gainLossRecognizedImmediately.toNumber(),
                gainDeferredInRou: res.gainDeferredInRou.toNumber(),
                amendment2024Applied: res.amendment2024Applied,
                ...(res.variablePaymentVariances ? { variablePaymentVariances: res.variablePaymentVariances } : {}),
                journalEntries: res.journalEntries,
                leasebackSchedule: res.leasebackSchedule.map(serializeScheduleRow),
            },
        });
    });

    // ─── 11. Lessor Accounting (Ind AS 116.61–97) ────────────────────────────
    server.post('/api/leases/lessor', { preHandler: [authenticate] }, async (request, reply) => {
        const parsedZod = lessorSchema.safeParse({ body: request.body });
        if (!parsedZod.success) {
            return reply.status(400).send({ status: 'error', message: 'Invalid lessor lease payload', issues: parsedZod.error.issues });
        }

        const res = computeLessorAccounting(parsedZod.data.body);
        return reply.send({
            status: 'success',
            data: {
                classification: res.classification,
                triggeredCriteria: res.triggeredCriteria,
                grossInvestmentInLease: res.grossInvestmentInLease.toNumber(),
                netInvestmentInLease: res.netInvestmentInLease.toNumber(),
                unearnedFinanceIncome: res.unearnedFinanceIncome.toNumber(),
                ...(res.sellingProfitLoss != null ? { sellingProfitLoss: res.sellingProfitLoss.toNumber() } : {}),
                ...(res.straightLineRentalIncomePerPeriod
                    ? { straightLineRentalIncomePerPeriod: res.straightLineRentalIncomePerPeriod.toNumber() }
                    : {}),
                journalEntries: res.journalEntries,
                financeSchedule: res.financeSchedule.map(r => ({
                    period: r.period,
                    date: r.date,
                    openingReceivable: r.openingReceivable.toNumber(),
                    receipt: r.receipt.toNumber(),
                    financeIncome: r.financeIncome.toNumber(),
                    closingReceivable: r.closingReceivable.toNumber(),
                })),
            },
        });
    });

    // ─── 12. Prisma Persistent Lease Register + ICFR Controls ────────────────
    server.get('/api/leases', { preHandler: [authenticate] }, async (request, reply) => {
        try {
            const db = getTenantScopedClient(request.user!.tenantId);
            const leases = await db.lease.findMany({
                include: {
                    events: {
                        orderBy: { recordedAt: 'asc' },
                        include: { schedules: { where: { isActive: true }, orderBy: { periodNumber: 'asc' } } },
                    },
                },
                orderBy: { createdAt: 'desc' },
            });
            return reply.send({ status: 'success', data: leases });
        } catch (e: any) {
            return reply.status(503).send({ status: 'error', message: 'Database unavailable', detail: e.message });
        }
    });

    server.post('/api/leases', { preHandler: [authenticate] }, async (request, reply) => {
        const parsedZod = calculateSchema.safeParse({ body: request.body });
        if (!parsedZod.success) {
            return reply.status(400).send({ status: 'error', message: 'Invalid lease payload', issues: parsedZod.error.issues });
        }

        try {
            const db = getTenantScopedClient(request.user!.tenantId);
            const parsed = parseLeaseInput(parsedZod.data.body);
            const commDate = parseIsoDateUTC(parsed.commencementDate);

            // ICFR Control: Check Period Close Lock before permitting new lease in locked period
            const activeLock = await db.periodCloseLock.findFirst({
                orderBy: { lockedUntil: 'desc' },
            });
            if (activeLock && commDate <= activeLock.lockedUntil) {
                return reply.status(423).send({
                    status: 'error',
                    message: `Period locked until ${activeLock.lockedUntil.toISOString().split('T')[0]}. Cannot create lease commencing in a closed period.`,
                });
            }

            const cfDetail = buildLeaseCashFlowsDetailed({
                termMonths: parsed.termMonths,
                basePayment: parsed.monthlyPayment,
                periodsPerYear: parsed.periodsPerYear,
                commencementDate: parsed.commencementDate,
                endDate: parsed.endDate,
                rentSlabs: parsed.rentSlabs,
                advanceAdjustedPeriods: parsed.advanceAdjustedPeriods,
                proRataBrokenPeriods: parsed.proRataBrokenPeriods,
                explicitCashFlows: parsed.cashFlows,
                rentFreePeriods: parsed.rentFreePeriods,
                escalationRate: parsed.escalationRate,
                escalationFrequencyMonths: parsed.escalationFrequencyMonths,
                escalationFixedAmount: parsed.escalationFixedAmount,
                nonLeaseComponent: parsed.nonLeaseComponent,
                combineNonLeaseComponents: parsed.combineNonLeaseComponents,
                nonRecoverableGstRate: parsed.nonRecoverableGstRate,
                purchaseOptionPrice: parsed.purchaseOptionPrice,
                purchaseOptionReasonablyCertain: parsed.purchaseOptionReasonablyCertain,
                residualValueGuarantee: parsed.residualValueGuarantee,
                terminationPenalty: parsed.terminationPenalty,
                terminationOptionReasonablyCertain: parsed.terminationOptionReasonablyCertain,
                extensionMonths: parsed.extensionMonths,
                extensionReasonablyCertain: parsed.extensionReasonablyCertain,
            });
            const cashFlows = cfDetail.flows;
            const effectiveTermMonths = cfDetail.effectiveTermMonths;
            const effectivePrepaid = parsed.prepaidLeasePayments > 0 ? parsed.prepaidLeasePayments : cfDetail.advanceAdjustedAmount;

            const initial = calculateInitialMeasurement({
                cashFlows,
                effectiveTermMonths,
                annualDiscountRate: parsed.discountRate,
                periodsPerYear: parsed.periodsPerYear,
                commencementDate: parsed.commencementDate,
                paymentTiming: parsed.paymentTiming,
                paymentDayOfMonth: parsed.paymentDayOfMonth,
                ibrType: parsed.ibrType,
                initialDirectCosts: parsed.initialDirectCosts,
                prepaidLeasePayments: effectivePrepaid,
                leaseIncentives: parsed.leaseIncentives,
                restorationFutureCost: parsed.restorationCosts,
                restorationDiscountRate: parsed.restorationDiscountRate,
                securityDepositNominal: parsed.securityDeposit,
                securityDepositMarketRate: parsed.securityDepositRate,
                applyShortTermExemption: parsed.applyShortTermExemption,
                applyLowValueExemption: parsed.applyLowValueExemption,
                underlyingAssetNewValueUsd: parsed.underlyingAssetNewValue,
            });

            const monthsPerPeriod = Math.max(1, Math.round(12 / parsed.periodsPerYear));
            const usefulLifePeriods = (parsed.ownershipTransfers || parsed.purchaseOptionReasonablyCertain) && parsed.underlyingAssetUsefulLifeMonths
                ? Math.max(1, Math.round(parsed.underlyingAssetUsefulLifeMonths / monthsPerPeriod))
                : undefined;

            const rawSchedule = generateAmortizationSchedule(
                initial.initialLiability, initial.initialRou, cashFlows, parsed.discountRate,
                parsed.periodsPerYear, parsed.commencementDate, parsed.paymentTiming, parsed.ibrType,
                {
                    paymentDayOfMonth: parsed.paymentDayOfMonth,
                    usefulLifePeriods,
                    commencementPaymentExcludedFromLiability: parsed.paymentTiming === 'BEGINNING',
                    isExempt: initial.isExempt,
                    periodStartDates: cfDetail.periodStartDates,
                }
            );

            const endDate = parsed.endDate
                ? parseIsoDateUTC(parsed.endDate)
                : addMonthsSafe(commDate, effectiveTermMonths);
            const rawBody = (request.body ?? {}) as Record<string, any>;
            const created = await db.lease.create({
                data: {
                    tenantId: request.user!.tenantId,
                    title: parsed.title,
                    contractReference: parsedZod.data.body.contractReference || `REF-${Date.now()}`,
                    vendor: parsedZod.data.body.vendor || parsedZod.data.body.lessor,
                    lessee: parsedZod.data.body.lessee || null,
                    lessor: parsedZod.data.body.lessor || parsedZod.data.body.vendor || null,
                    currency: parsed.currency,
                    functionalCurrency: parsed.functionalCurrency,
                    spotFxRate: parsed.spotFxRate,
                    status: parsedZod.data.body.status || 'ACTIVE',
                    approvalStatus: parsedZod.data.body.status === 'DRAFT' ? 'DRAFT' : 'PENDING_REVIEW',
                    initialDiscountRate: parsed.discountRate,
                    commencementDate: commDate,
                    possessionDate: parsed.possessionDate ? parseIsoDateUTC(parsed.possessionDate) : null,
                    endDate,
                    termMonths: effectiveTermMonths,
                    basePeriodicPayment: parsed.monthlyPayment,
                    scope: parsed.scope,
                    paymentFrequency: parsed.paymentFrequency,
                    paymentTiming: parsed.paymentTiming,
                    paymentDayOfMonth: parsed.paymentDayOfMonth,
                    ibrType: parsed.ibrType,
                    dayCountConvention: parsed.dayCountConvention,
                    securityDeposit: parsed.securityDeposit,
                    securityDepositRate: parsed.securityDepositRate,
                    prepaidLeasePayments: parsed.prepaidLeasePayments,
                    initialDirectCosts: parsed.initialDirectCosts,
                    leaseIncentives: parsed.leaseIncentives,
                    restorationCosts: parsed.restorationCosts,
                    restorationDiscountRate: parsed.restorationDiscountRate,
                    rentFreePeriods: parsed.rentFreePeriods,
                    escalationRate: parsed.escalationRate,
                    escalationFrequencyMonths: parsed.escalationFrequencyMonths,
                    nonLeaseComponent: parsed.nonLeaseComponent,
                    combineNonLeaseComponents: parsed.combineNonLeaseComponents,
                    nonRecoverableGstRate: parsed.nonRecoverableGstRate,
                    gstRate: parsedZod.data.body.recoverableGstRate ?? null,
                    tdsRate: parsedZod.data.body.tdsRate194I ?? null,
                    extensionMonths: parsed.extensionMonths,
                    extensionReasonablyCertain: parsed.extensionReasonablyCertain,
                    purchaseOptionPrice: parsed.purchaseOptionPrice,
                    purchaseOptionReasonablyCertain: parsed.purchaseOptionReasonablyCertain,
                    ownershipTransfers: parsed.ownershipTransfers,
                    usefulLifeMonths: parsed.underlyingAssetUsefulLifeMonths ?? null,
                    residualValueGuarantee: parsed.residualValueGuarantee,
                    advanceAdjustedPeriods: parsed.advanceAdjustedPeriods ?? 0,
                    proRataBrokenPeriods: parsed.proRataBrokenPeriods ?? true,
                    rentSlabsJson: parsed.rentSlabs && parsed.rentSlabs.length > 0 ? JSON.stringify(parsed.rentSlabs) : null,
                    modificationHistoryJson: Array.isArray(rawBody.modificationHistory) && rawBody.modificationHistory.length > 0
                        ? JSON.stringify(rawBody.modificationHistory)
                        : null,
                    isExempt: initial.isExempt,
                    exemptionType: initial.exemptionType,
                    initialLiability: initial.initialLiability.toNumber(),
                    initialRou: initial.initialRou.toNumber(),
                    events: {
                        create: {
                            eventType: 'INITIAL_RECOGNITION',
                            effectiveDate: commDate,
                            revisedDiscountRate: parsed.discountRate,
                            newLiabilityBalance: initial.initialLiability.toNumber(),
                            schedules: {
                                create: rawSchedule.map((r, idx) => ({
                                    periodNumber: r.period,
                                    periodStart: cfDetail.periodStartDates?.[idx]
                                        ? parseIsoDateUTC(cfDetail.periodStartDates[idx])
                                        : addMonthsSafe(commDate, monthsPerPeriod * idx),
                                    periodEnd: parseIsoDateUTC(r.date),
                                    openingLiability: r.openingLiability.toNumber(),
                                    payment: r.payment.toNumber(),
                                    interestExpense: r.interestExpense.toNumber(),
                                    principalReduction: r.principalReduction.toNumber(),
                                    closingLiability: r.closingLiability.toNumber(),
                                    openingRou: r.openingRou.toNumber(),
                                    depreciationExpense: r.depreciationExpense.toNumber(),
                                    closingRou: r.closingRou.toNumber(),
                                })),
                            },
                        },
                    },
                },
            });

            await db.auditLog.create({
                data: {
                    tenantId: request.user!.tenantId,
                    userId: request.user!.uid,
                    userEmail: request.user!.email,
                    entityType: 'LEASE',
                    entityId: created.id,
                    action: 'CREATE',
                    afterJson: JSON.stringify({ title: parsed.title, initialLiability: initial.initialLiability.toNumber(), initialRou: initial.initialRou.toNumber() }),
                },
            });

            return reply.status(201).send({ status: 'success', data: created });
        } catch (e: any) {
            return reply.status(503).send({ status: 'error', message: 'Could not persist lease', detail: e.message });
        }
    });

    // Update / Persist Edits, Modifications & Terminations on an Existing Lease
    server.put('/api/leases/:id', { preHandler: [authenticate] }, async (request, reply) => {
        try {
            const { id } = request.params as { id: string };
            const body = (request.body ?? {}) as Record<string, any>;
            const db = getTenantScopedClient(request.user!.tenantId);
            const existing = await db.lease.findFirst({ where: { id } });
            if (!existing) {
                return reply.status(404).send({ status: 'error', message: 'Lease not found' });
            }

            const activeLock = await db.periodCloseLock.findFirst({ orderBy: { lockedUntil: 'desc' } });
            if (activeLock && body.effectiveDate) {
                const effDate = parseIsoDateUTC(String(body.effectiveDate));
                if (effDate <= activeLock.lockedUntil) {
                    return reply.status(423).send({
                        status: 'error',
                        message: `Period locked until ${activeLock.lockedUntil.toISOString().split('T')[0]}. Cannot modify or terminate inside a closed period.`,
                    });
                }
            }

            const commDate = body.commencementDate ? parseIsoDateUTC(String(body.commencementDate)) : existing.commencementDate;
            const endDate = body.endDate ? parseIsoDateUTC(String(body.endDate)) : existing.endDate;
            const updateData: Record<string, any> = {
                ...(body.title != null ? { title: String(body.title) } : {}),
                ...(body.contractReference != null ? { contractReference: String(body.contractReference) } : {}),
                ...(body.vendor != null ? { vendor: String(body.vendor) } : {}),
                ...(body.lessee != null ? { lessee: String(body.lessee) } : {}),
                ...(body.lessor != null ? { lessor: String(body.lessor) } : {}),
                ...(body.scope != null ? { scope: String(body.scope) } : {}),
                ...(body.status != null ? { status: String(body.status) } : {}),
                ...(body.approvalStatus != null ? { approvalStatus: String(body.approvalStatus) } : {}),
                ...(body.currency != null ? { currency: String(body.currency) } : {}),
                ...(body.initialDiscountRate != null ? { initialDiscountRate: Number(body.initialDiscountRate) } : {}),
                commencementDate: commDate,
                endDate,
                ...(body.possessionDate !== undefined
                    ? { possessionDate: body.possessionDate ? parseIsoDateUTC(String(body.possessionDate)) : null }
                    : {}),
                ...(body.leaseTermMonths != null ? { termMonths: Number(body.leaseTermMonths) } : {}),
                ...(body.monthlyPayment != null ? { basePeriodicPayment: Number(body.monthlyPayment) } : {}),
                ...(body.paymentFrequency != null ? { paymentFrequency: String(body.paymentFrequency) } : {}),
                ...(body.paymentTiming != null ? { paymentTiming: String(body.paymentTiming) } : {}),
                ...(body.paymentDayOfMonth !== undefined ? { paymentDayOfMonth: body.paymentDayOfMonth != null ? Number(body.paymentDayOfMonth) : null } : {}),
                ...(body.ibrType != null ? { ibrType: String(body.ibrType) } : {}),
                ...(body.securityDeposit != null ? { securityDeposit: Number(body.securityDeposit) } : {}),
                ...(body.securityDepositRate != null ? { securityDepositRate: Number(body.securityDepositRate) } : {}),
                ...(body.prepaidLeasePayments != null ? { prepaidLeasePayments: Number(body.prepaidLeasePayments) } : {}),
                ...(body.initialDirectCosts != null ? { initialDirectCosts: Number(body.initialDirectCosts) } : {}),
                ...(body.leaseIncentives != null ? { leaseIncentives: Number(body.leaseIncentives) } : {}),
                ...(body.restorationCosts != null ? { restorationCosts: Number(body.restorationCosts) } : {}),
                ...(body.restorationDiscountRate != null ? { restorationDiscountRate: Number(body.restorationDiscountRate) } : {}),
                ...(body.rentFreePeriods != null ? { rentFreePeriods: Number(body.rentFreePeriods) } : {}),
                ...(body.escalationRate != null ? { escalationRate: Number(body.escalationRate) } : {}),
                ...(body.escalationFrequencyMonths != null ? { escalationFrequencyMonths: Number(body.escalationFrequencyMonths) } : {}),
                ...(body.nonLeaseComponent != null ? { nonLeaseComponent: Number(body.nonLeaseComponent) } : {}),
                ...(body.combineNonLeaseComponents != null ? { combineNonLeaseComponents: Boolean(body.combineNonLeaseComponents) } : {}),
                ...(body.nonRecoverableGstRate != null ? { nonRecoverableGstRate: Number(body.nonRecoverableGstRate) } : {}),
                ...(body.recoverableGstRate != null ? { gstRate: Number(body.recoverableGstRate) } : {}),
                ...(body.tdsRate194I != null ? { tdsRate: Number(body.tdsRate194I) } : {}),
                ...(body.extensionMonths != null ? { extensionMonths: Number(body.extensionMonths) } : {}),
                ...(body.extensionReasonablyCertain != null ? { extensionReasonablyCertain: Boolean(body.extensionReasonablyCertain) } : {}),
                ...(body.purchaseOptionPrice != null ? { purchaseOptionPrice: Number(body.purchaseOptionPrice) } : {}),
                ...(body.purchaseOptionReasonablyCertain != null ? { purchaseOptionReasonablyCertain: Boolean(body.purchaseOptionReasonablyCertain) } : {}),
                ...(body.ownershipTransfers != null ? { ownershipTransfers: Boolean(body.ownershipTransfers) } : {}),
                ...(body.underlyingAssetUsefulLifeMonths !== undefined
                    ? { usefulLifeMonths: body.underlyingAssetUsefulLifeMonths != null ? Number(body.underlyingAssetUsefulLifeMonths) : null }
                    : {}),
                ...(body.residualValueGuarantee != null ? { residualValueGuarantee: Number(body.residualValueGuarantee) } : {}),
                ...(body.advanceAdjustedPeriods != null ? { advanceAdjustedPeriods: Number(body.advanceAdjustedPeriods) } : {}),
                ...(body.proRataBrokenPeriods != null ? { proRataBrokenPeriods: Boolean(body.proRataBrokenPeriods) } : {}),
                ...(Array.isArray(body.rentSlabs) ? { rentSlabsJson: body.rentSlabs.length > 0 ? JSON.stringify(body.rentSlabs) : null } : {}),
                ...(Array.isArray(body.modificationHistory) ? { modificationHistoryJson: body.modificationHistory.length > 0 ? JSON.stringify(body.modificationHistory) : null } : {}),
                ...(body.isExempt != null ? { isExempt: Boolean(body.isExempt) } : {}),
                ...(body.exemptionType != null ? { exemptionType: String(body.exemptionType) } : {}),
                ...(body.initialLiability != null ? { initialLiability: Number(body.initialLiability) } : {}),
                ...(body.initialROU != null ? { initialRou: Number(body.initialROU) } : {}),
            };

            const updated = await db.lease.update({
                where: { id },
                data: updateData,
            });

            if (Array.isArray(body.schedule) && body.schedule.length > 0) {
                // Deactivate previous active schedule rows and persist the latest event snapshot
                await prisma.amortizationSchedule.updateMany({
                    where: { event: { leaseId: id }, isActive: true },
                    data: { isActive: false },
                });
                const eventType = body.status === 'TERMINATED'
                    ? 'TERMINATION'
                    : body.status === 'MODIFIED'
                        ? 'MODIFICATION'
                        : 'INITIAL_RECOGNITION';
                const freq = String(body.paymentFrequency || existing.paymentFrequency || 'MONTHLY');
                const mpp = Math.max(1, Math.round(12 / (FREQ_MAP[freq] || 12)));
                await prisma.leaseEvent.create({
                    data: {
                        leaseId: id,
                        eventType,
                        effectiveDate: body.effectiveDate ? parseIsoDateUTC(String(body.effectiveDate)) : new Date(),
                        revisedDiscountRate: Number(body.initialDiscountRate ?? existing.initialDiscountRate),
                        newLiabilityBalance: Number(body.initialLiability ?? existing.initialLiability),
                        schedules: {
                            create: body.schedule.map((r: any, idx: number) => ({
                                periodNumber: Number(r.period ?? idx + 1),
                                periodStart: addMonthsSafe(commDate, mpp * idx),
                                periodEnd: r.date ? parseIsoDateUTC(String(r.date)) : addMonthsSafe(commDate, mpp * (idx + 1)),
                                openingLiability: Number(r.openingBalance ?? r.openingLiability ?? 0),
                                payment: Number(r.payment ?? 0),
                                interestExpense: Number(r.interest ?? r.interestExpense ?? 0),
                                principalReduction: Number(r.principalReduction ?? ((Number(r.payment ?? 0)) - (Number(r.interest ?? 0)))),
                                closingLiability: Number(r.closingBalance ?? r.closingLiability ?? 0),
                                openingRou: Number(r.openingRou ?? 0),
                                depreciationExpense: Number(r.depreciation ?? r.depreciationExpense ?? 0),
                                closingRou: Number(r.closingRou ?? 0),
                                isActive: true,
                            })),
                        },
                    },
                });
            }

            await db.auditLog.create({
                data: {
                    tenantId: request.user!.tenantId,
                    userId: request.user!.uid,
                    userEmail: request.user!.email,
                    entityType: 'LEASE',
                    entityId: id,
                    action: body.status === 'TERMINATED' ? 'TERMINATE' : body.status === 'MODIFIED' ? 'MODIFY' : 'UPDATE',
                    afterJson: JSON.stringify({ status: updated.status, title: updated.title }),
                },
            });

            return reply.send({ status: 'success', data: updated });
        } catch (e: any) {
            return reply.status(503).send({ status: 'error', message: 'Could not update lease', detail: e.message });
        }
    });

    // Maker-Checker Lease Approval (ICFR)
    server.post(
        '/api/leases/:id/approve',
        { preHandler: [authenticate, requireRole(['SUPERADMIN', 'ADMIN', 'REVIEWER'])] },
        async (request, reply) => {
            try {
                const { id } = request.params as { id: string };
                const db = getTenantScopedClient(request.user!.tenantId);
                const updated = await db.lease.update({
                    where: { id },
                    data: {
                        approvalStatus: 'APPROVED',
                        approvedBy: request.user!.uid,
                        approvedAt: new Date(),
                    },
                });
                await db.auditLog.create({
                    data: {
                        tenantId: request.user!.tenantId,
                        userId: request.user!.uid,
                        userEmail: request.user!.email,
                        entityType: 'LEASE',
                        entityId: id,
                        action: 'APPROVE',
                        afterJson: JSON.stringify({ approvalStatus: 'APPROVED' }),
                    },
                });
                return reply.send({ status: 'success', data: updated });
            } catch (e: any) {
                return reply.status(400).send({ status: 'error', message: e.message });
            }
        }
    );

    // ICFR Period Close Lock
    server.post(
        '/api/period-locks',
        { preHandler: [authenticate, requireRole(['SUPERADMIN', 'ADMIN'])] },
        async (request, reply) => {
            const parsedZod = periodLockSchema.safeParse({ body: request.body });
            if (!parsedZod.success) {
                return reply.status(400).send({ status: 'error', issues: parsedZod.error.issues });
            }
            try {
                const db = getTenantScopedClient(request.user!.tenantId);
                const lock = await db.periodCloseLock.create({
                    data: {
                        tenantId: request.user!.tenantId,
                        lockedUntil: parseIsoDateUTC(parsedZod.data.body.lockedUntil),
                        lockedBy: request.user!.uid,
                        reason: parsedZod.data.body.reason,
                    },
                });
                return reply.status(201).send({ status: 'success', data: lock });
            } catch (e: any) {
                return reply.status(503).send({ status: 'error', message: e.message });
            }
        }
    );

    // Delete Lease (with ICFR Period Lock check)
    server.delete('/api/leases/:id', { preHandler: [authenticate] }, async (request, reply) => {
        try {
            const { id } = request.params as { id: string };
            const db = getTenantScopedClient(request.user!.tenantId);
            const existing = await db.lease.findFirst({ where: { id } });
            if (!existing) {
                return reply.status(404).send({ status: 'error', message: 'Lease not found' });
            }
            const activeLock = await db.periodCloseLock.findFirst({ orderBy: { lockedUntil: 'desc' } });
            if (activeLock && existing.commencementDate <= activeLock.lockedUntil) {
                return reply.status(423).send({
                    status: 'error',
                    message: `Lease falls within locked period (<= ${activeLock.lockedUntil.toISOString().split('T')[0]}). Terminate via modification instead.`,
                });
            }
            await db.lease.delete({ where: { id } });
            await db.auditLog.create({
                data: {
                    tenantId: request.user!.tenantId,
                    userId: request.user!.uid,
                    userEmail: request.user!.email,
                    entityType: 'LEASE',
                    entityId: id,
                    action: 'DELETE',
                    beforeJson: JSON.stringify({ title: existing.title }),
                },
            });
            return reply.send({ status: 'success', id });
        } catch (e: any) {
            return reply.status(503).send({ status: 'error', message: e.message });
        }
    });

    // ─── 13. Tenant & Workspace Profile Persistence ──────────────────────────
    const localProfileFallback = new Map<string, Record<string, any>>();
    const localLeadsFallback: Array<Record<string, any>> = [];

    server.get('/api/profile', { preHandler: [authenticate] }, async (request, reply) => {
        const tenantId = request.user!.tenantId;
        try {
            const tenant = await prisma.tenant.findUnique({ where: { id: tenantId } });
            const user = await prisma.user.findFirst({ where: { tenantId, email: request.user!.email } });
            if (tenant) {
                return reply.send({
                    status: 'success',
                    profile: {
                        fullName: user?.fullName || 'Workspace Admin',
                        email: user?.email || request.user!.email || '',
                        companyName: tenant.name,
                        cinNumber: tenant.cinNumber || '',
                        gstin: tenant.gstin || '',
                        registeredAddress: tenant.registeredAddress || '',
                        industry: tenant.industry,
                        companySize: tenant.companySize,
                        country: tenant.country,
                        currency: tenant.currency,
                        accountingStandard: tenant.accountingStandard,
                        dateFormat: tenant.dateFormat,
                        financialYearStart: tenant.financialYearStart,
                        leaseOutputPeriod: tenant.leaseOutputPeriod,
                        twoFactorEnabled: tenant.twoFactorEnabled,
                        planType: tenant.subscriptionTier,
                    },
                });
            }
        } catch {
            // Fall through to local fallback when DB is offline in local dev
        }
        return reply.send({
            status: 'success',
            profile: localProfileFallback.get(tenantId) || null,
        });
    });

    server.put('/api/profile', { preHandler: [authenticate] }, async (request, reply) => {
        const tenantId = request.user!.tenantId;
        const body = (request.body || {}) as Record<string, any>;
        const sanitized = {
            fullName: String(body.fullName || 'Workspace Admin').slice(0, 120),
            email: String(body.email || request.user!.email || '').slice(0, 160),
            companyName: String(body.companyName || 'My Organisation').slice(0, 180),
            cinNumber: String(body.cinNumber || '').slice(0, 40),
            gstin: String(body.gstin || '').slice(0, 30),
            registeredAddress: String(body.registeredAddress || '').slice(0, 300),
            industry: String(body.industry || 'Technology').slice(0, 80),
            companySize: String(body.companySize || '51 - 250 Employees').slice(0, 80),
            country: String(body.country || 'India').slice(0, 80),
            currency: String(body.currency || 'INR').slice(0, 10),
            accountingStandard: String(body.accountingStandard || 'Ind AS 116').slice(0, 30),
            dateFormat: String(body.dateFormat || 'DD/MM/YYYY').slice(0, 20),
            financialYearStart: String(body.financialYearStart || 'April 1').slice(0, 30),
            leaseOutputPeriod: String(body.leaseOutputPeriod || 'Monthly').slice(0, 30),
            twoFactorEnabled: Boolean(body.twoFactorEnabled),
        };
        localProfileFallback.set(tenantId, sanitized);

        try {
            await prisma.tenant.upsert({
                where: { id: tenantId },
                update: {
                    name: sanitized.companyName,
                    cinNumber: sanitized.cinNumber || null,
                    gstin: sanitized.gstin || null,
                    registeredAddress: sanitized.registeredAddress || null,
                    industry: sanitized.industry,
                    companySize: sanitized.companySize,
                    country: sanitized.country,
                    currency: sanitized.currency,
                    accountingStandard: sanitized.accountingStandard,
                    dateFormat: sanitized.dateFormat,
                    financialYearStart: sanitized.financialYearStart,
                    leaseOutputPeriod: sanitized.leaseOutputPeriod,
                    twoFactorEnabled: sanitized.twoFactorEnabled,
                },
                create: {
                    id: tenantId,
                    name: sanitized.companyName,
                    cinNumber: sanitized.cinNumber || null,
                    gstin: sanitized.gstin || null,
                    registeredAddress: sanitized.registeredAddress || null,
                    industry: sanitized.industry,
                    companySize: sanitized.companySize,
                    country: sanitized.country,
                    currency: sanitized.currency,
                    accountingStandard: sanitized.accountingStandard,
                    dateFormat: sanitized.dateFormat,
                    financialYearStart: sanitized.financialYearStart,
                    leaseOutputPeriod: sanitized.leaseOutputPeriod,
                    twoFactorEnabled: sanitized.twoFactorEnabled,
                },
            });
            return reply.send({ status: 'success', persisted: 'database', profile: sanitized });
        } catch {
            return reply.send({ status: 'success', persisted: 'memory_fallback', profile: sanitized });
        }
    });

    // ─── 14. Unified Razorpay Billing & GST Subscription APIs ────────────────
    server.get('/api/billing/plans', async (_request, reply) => {
        return reply.send({
            status: 'success',
            gstRatePercent: 18,
            razorpayConfigured: isRazorpayConfigured(),
            plans: Object.values(PLAN_CATALOG),
        });
    });

    server.get('/api/billing/subscription', { preHandler: [authenticate] }, async (request, reply) => {
        const tenantId = request.user!.tenantId;
        try {
            const db = getTenantScopedClient(tenantId);
            const [latestSub, invoices] = await Promise.all([
                db.subscription.findFirst({ orderBy: { createdAt: 'desc' } }),
                db.billingInvoice.findMany({ orderBy: { createdAt: 'desc' }, take: 25 }),
            ]);
            return reply.send({
                status: 'success',
                razorpayConfigured: isRazorpayConfigured(),
                subscription: latestSub
                    ? {
                        planTier: latestSub.planTier,
                        billingCycle: latestSub.billingCycle,
                        status: latestSub.status,
                        currentPeriodEnd: latestSub.endDate.toISOString(),
                    }
                    : {
                        planTier: 'STARTER',
                        billingCycle: 'ANNUAL',
                        status: 'TRIAL',
                        currentPeriodEnd: new Date(Date.now() + 14 * 86400000).toISOString(),
                    },
                invoices,
            });
        } catch {
            return reply.send({
                status: 'success',
                razorpayConfigured: isRazorpayConfigured(),
                subscription: {
                    planTier: 'STARTER',
                    billingCycle: 'ANNUAL',
                    status: 'TRIAL',
                    currentPeriodEnd: new Date(Date.now() + 14 * 86400000).toISOString(),
                },
                invoices: [],
            });
        }
    });

    server.post('/api/billing/create-order', { preHandler: [authenticate] }, async (request, reply) => {
        const body = (request.body || {}) as { planTier?: string; billingCycle?: string };
        const tier = (body.planTier || 'PROFESSIONAL').toUpperCase() as PlanTierKey;
        const cycle = (body.billingCycle || 'ANNUAL').toUpperCase() as BillingCycleKey;

        if (!PLAN_CATALOG[tier] || (cycle !== 'MONTHLY' && cycle !== 'ANNUAL')) {
            return reply.status(400).send({ status: 'error', error: 'Invalid planTier or billingCycle' });
        }

        const pricing = computePlanPricing(tier, cycle);

        if (!isRazorpayConfigured()) {
            return reply.send({
                status: 'pending_gateway',
                razorpayConfigured: false,
                message: `Order summary prepared for ${pricing.plan.name} (${cycle}). Razorpay merchant keys are not yet configured on this server.`,
                baseAmountInr: pricing.baseAmountInr,
                gstAmountInr: pricing.gstAmountInr,
                totalAmountInr: pricing.totalAmountInr,
            });
        }

        try {
            const receipt = `FT-${Date.now()}`;
            const order = await createRazorpayOrder({
                amountPaise: pricing.totalAmountPaise,
                receipt,
                notes: {
                    tenantId: request.user!.tenantId,
                    planTier: tier,
                    billingCycle: cycle,
                },
            });
            return reply.send({
                status: 'success',
                razorpayConfigured: true,
                keyId: process.env.RAZORPAY_KEY_ID,
                orderId: order.id,
                baseAmountInr: pricing.baseAmountInr,
                gstAmountInr: pricing.gstAmountInr,
                totalAmountInr: pricing.totalAmountInr,
                message: 'Razorpay order created. Complete payment to activate your plan immediately.',
            });
        } catch (e: any) {
            return reply.status(502).send({ status: 'error', error: e.message });
        }
    });

    server.post('/api/billing/verify-payment', { preHandler: [authenticate] }, async (request, reply) => {
        const body = (request.body || {}) as {
            razorpayOrderId?: string;
            razorpayPaymentId?: string;
            razorpaySignature?: string;
            planTier?: string;
            billingCycle?: string;
        };
        const secret = process.env.RAZORPAY_KEY_SECRET || '';
        const tier = (body.planTier || 'PROFESSIONAL').toUpperCase() as PlanTierKey;
        const cycle = (body.billingCycle || 'ANNUAL').toUpperCase() as BillingCycleKey;

        if (!PLAN_CATALOG[tier]) {
            return reply.status(400).send({ status: 'error', error: 'Invalid planTier' });
        }
        if (
            !verifyRazorpayPaymentSignature(
                body.razorpayOrderId || '',
                body.razorpayPaymentId || '',
                body.razorpaySignature || '',
                secret
            )
        ) {
            return reply.status(400).send({ status: 'error', error: 'Invalid Razorpay HMAC payment signature' });
        }

        const pricing = computePlanPricing(tier, cycle);
        const now = new Date();
        const periodEnd = new Date(now.getTime() + (cycle === 'ANNUAL' ? 365 : 30) * 86400000);
        const invoiceNumber = `FT-INV-${now.getFullYear()}-${String(Date.now()).slice(-6)}`;
        const tenantId = request.user!.tenantId;

        try {
            const db = getTenantScopedClient(tenantId);
            await prisma.tenant.upsert({
                where: { id: tenantId },
                update: { subscriptionTier: tier, maxLeases: pricing.plan.maxLeases },
                create: {
                    id: tenantId,
                    name: 'Workspace Organisation',
                    subscriptionTier: tier,
                    maxLeases: pricing.plan.maxLeases,
                },
            });
            await db.subscription.create({
                data: {
                    tenantId,
                    planTier: tier,
                    billingCycle: cycle,
                    status: 'ACTIVE',
                    mrr: pricing.mrrInr,
                    razorpayOrderId: body.razorpayOrderId,
                    razorpayPaymentId: body.razorpayPaymentId,
                    startDate: now,
                    endDate: periodEnd,
                },
            });
            const invoice = await db.billingInvoice.create({
                data: {
                    tenantId,
                    invoiceNumber,
                    planTier: tier,
                    billingCycle: cycle,
                    description: pricing.description,
                    baseAmountInr: pricing.baseAmountInr,
                    gstAmountInr: pricing.gstAmountInr,
                    totalAmountInr: pricing.totalAmountInr,
                    status: 'PAID',
                    razorpayOrderId: body.razorpayOrderId,
                    razorpayPaymentId: body.razorpayPaymentId,
                },
            });
            return reply.send({ status: 'success', invoice, planTier: tier });
        } catch (e: any) {
            return reply.status(503).send({ status: 'error', error: e.message });
        }
    });

    server.post('/api/billing/webhook', async (request, reply) => {
        const webhookSecret = process.env.RAZORPAY_WEBHOOK_SECRET || '';
        const sig = String(request.headers['x-razorpay-signature'] || '');
        const rawPayload = JSON.stringify(request.body || {});
        if (!verifyRazorpayWebhookSignature(rawPayload, sig, webhookSecret)) {
            return reply.status(401).send({ status: 'error', error: 'Invalid webhook signature' });
        }
        return reply.send({ status: 'received' });
    });

    server.post('/api/billing/cancel', { preHandler: [authenticate] }, async (request, reply) => {
        try {
            const db = getTenantScopedClient(request.user!.tenantId);
            const latest = await db.subscription.findFirst({ orderBy: { createdAt: 'desc' } });
            if (latest) {
                await db.subscription.update({
                    where: { id: latest.id },
                    data: { status: 'CANCELLED' },
                });
            }
        } catch {
            // Non-fatal in local sandbox
        }
        return reply.send({ status: 'success', subscriptionStatus: 'CANCELLED' });
    });

    // ─── 15. Public Demo / Pilot Lead Capture + Live Admin Overview ──────────
    server.post('/api/leads', async (request, reply) => {
        const body = (request.body || {}) as Record<string, any>;
        const name = String(body.name || '').trim().slice(0, 120);
        const email = String(body.email || '').trim().slice(0, 160);
        const company = String(body.company || '').trim().slice(0, 160);

        if (!name || !email.includes('@') || !company) {
            return reply.status(400).send({
                status: 'error',
                error: 'Name, valid work email, and company are required.',
            });
        }

        const leadPayload = {
            name,
            email,
            company,
            phone: String(body.phone || '').trim().slice(0, 30) || null,
            leaseCountBand: String(body.leaseCountBand || '').trim().slice(0, 60) || null,
            notes: String(body.notes || '').trim().slice(0, 500) || null,
            source: String(body.source || 'website').trim().slice(0, 40),
        };

        try {
            const saved = await prisma.demoLead.create({ data: leadPayload });
            return reply.status(201).send({ status: 'success', id: saved.id });
        } catch {
            const fallbackRecord = {
                id: `lead-${Date.now()}`,
                ...leadPayload,
                createdAt: new Date().toISOString(),
            };
            localLeadsFallback.unshift(fallbackRecord);
            return reply.status(201).send({ status: 'success', id: fallbackRecord.id, storage: 'memory_fallback' });
        }
    });

    server.get(
        '/api/admin/overview',
        { preHandler: [authenticate, requireRole(['SUPERADMIN', 'ADMIN'])] },
        async (_request, reply) => {
            try {
                const [tenants, totalLeases, activeSubscriptions, recentLeads] = await Promise.all([
                    prisma.tenant.findMany({
                        take: 50,
                        orderBy: { createdAt: 'desc' },
                        include: { _count: { select: { leases: true } } },
                    }),
                    prisma.lease.count(),
                    prisma.subscription.count({ where: { status: 'ACTIVE' } }),
                    prisma.demoLead.findMany({ take: 25, orderBy: { createdAt: 'desc' } }),
                ]);
                return reply.send({
                    status: 'success',
                    metrics: {
                        totalTenants: tenants.length,
                        totalLeases,
                        activeSubscriptions,
                        totalLeads: recentLeads.length,
                    },
                    tenants: tenants.map((t) => ({
                        id: t.id,
                        name: t.name,
                        accountingStandard: t.accountingStandard,
                        planTier: t.subscriptionTier,
                        leaseCount: t._count.leases,
                    })),
                    recentLeads,
                });
            } catch {
                return reply.send({
                    status: 'success',
                    metrics: {
                        totalTenants: localProfileFallback.size,
                        totalLeases: 0,
                        activeSubscriptions: 0,
                        totalLeads: localLeadsFallback.length,
                    },
                    tenants: Array.from(localProfileFallback.entries()).map(([id, p]) => ({
                        id,
                        name: p.companyName || 'Local Workspace',
                        accountingStandard: p.accountingStandard || 'Ind AS 116',
                        planTier: 'STARTER',
                        leaseCount: 0,
                    })),
                    recentLeads: localLeadsFallback,
                });
            }
        }
    );

    // Serve static frontend files from 'public' directory when built
    const publicDir = path.join(__dirname, '..', 'public');
    if (fs.existsSync(publicDir)) {
        server.register(fastifyStatic, {
            root: publicDir,
            prefix: '/',
            wildcard: false,
        });
    }

    server.setNotFoundHandler((request, reply) => {
        if (request.url.startsWith('/api/') || !fs.existsSync(publicDir)) {
            reply.code(404).send({ error: 'Not Found' });
        } else {
            reply.sendFile('index.html');
        }
    });

    return server;
}

if (require.main === module) {
    const start = async () => {
        const server = buildServer();
        try {
            const port = parseInt(process.env.PORT || '3000', 10);
            await server.listen({ port, host: '0.0.0.0' });
            console.log(`Fintools Ind AS 116 / IFRS 16 Engine running on http://0.0.0.0:${port}`);
        } catch (err) {
            server.log.error(err);
            process.exit(1);
        }
    };
    start();
}
