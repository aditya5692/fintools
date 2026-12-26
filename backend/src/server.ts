import 'dotenv/config';
import fs from 'fs';
import os from 'os';
import path from 'path';
import Fastify from 'fastify';
import cors from '@fastify/cors';
import rateLimit from '@fastify/rate-limit';
import fastifyStatic from '@fastify/static';

import { authenticate, requireRole, syncFirebaseCustomClaims } from './auth';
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
    const instanceId =
        process.env.INSTANCE_ID ||
        process.env.RENDER_INSTANCE_ID ||
        `${os.hostname()}-${process.pid}`;
    let isShuttingDown = false;

    // trustProxy: true ensures real client IP behind Nginx / Render / AWS ALB / Cloudflare
    // 50 MiB bodyLimit prevents HTTP 413 on large 500–5,000 lease portfolio payloads
    const server = Fastify({
        logger: true,
        trustProxy: true,
        bodyLimit: 50 * 1024 * 1024,
        keepAliveTimeout: 65000, // Slightly higher than AWS ALB / Nginx 60s idle timeout
    });

    // Attach replica & request tracing headers for load-balancer diagnostics
    server.addHook('onSend', async (request, reply, payload) => {
        reply.header('X-Instance-Id', instanceId);
        reply.header('X-Request-Id', request.id);
        return payload;
    });

    // Expose graceful shutdown flag so SIGTERM marks /api/ready as 503 before closing
    (server as any).markShuttingDown = () => {
        isShuttingDown = true;
    };

    // Preserve exact raw JSON bytes on Razorpay webhooks for strict HMAC verification
    server.addContentTypeParser('application/json', { parseAs: 'buffer' }, (req, body, done) => {
        const raw = body.toString('utf8');
        (req as any).rawBody = raw;
        if (!raw || !raw.trim()) {
            done(null, {});
            return;
        }
        try {
            done(null, JSON.parse(raw));
        } catch (err: any) {
            err.statusCode = 400;
            done(err, undefined);
        }
    });

    const corsOrigin = process.env.CORS_ORIGIN || '*';
    server.register(cors, { origin: corsOrigin === '*' ? '*' : corsOrigin.split(',') });

    server.register(rateLimit, {
        max: 200,
        timeWindow: '1 minute',
    });

    // Helper: load a tenant's persisted leases from PostgreSQL in Reporting/Export format
    async function loadTenantLeasesForReporting(tenantId: string) {
        const db = getTenantScopedClient(tenantId);
        const dbLeases = await db.lease.findMany({
            include: {
                events: {
                    orderBy: { recordedAt: 'asc' },
                    include: { schedules: { where: { isActive: true }, orderBy: { periodNumber: 'asc' } } },
                },
            },
            orderBy: { createdAt: 'desc' },
        });
        return dbLeases.map((l: any) => {
            const latestEvent = l.events?.length ? l.events[l.events.length - 1] : null;
            const sched = (latestEvent?.schedules ?? []).map((s: any) => ({
                period: s.periodNumber,
                date: s.periodEnd instanceof Date ? s.periodEnd.toISOString().split('T')[0] : String(s.periodEnd).slice(0, 10),
                openingBalance: Number(s.openingLiability),
                payment: Number(s.payment),
                interest: Number(s.interestExpense),
                principalReduction: Number(s.principalReduction),
                closingBalance: Number(s.closingLiability),
                openingRou: Number(s.openingRou),
                depreciation: Number(s.depreciationExpense),
                closingRou: Number(s.closingRou),
                ...(s.exchangeDifference != null ? { exchangeDifference: Number(s.exchangeDifference) } : {}),
                ...(s.isTerminationRow ? { isTerminationRow: true } : {}),
                ...(s.isExemptExpense ? { isExemptExpense: true, straightLineExpense: s.straightLineExpense != null ? Number(s.straightLineExpense) : undefined } : {}),
            }));
            let modHist: any[] = [];
            if (l.modificationHistoryJson) {
                try { modHist = JSON.parse(l.modificationHistoryJson); } catch { modHist = []; }
            }
            return {
                id: l.id,
                title: l.title,
                scope: l.scope,
                status: l.status,
                termMonths: l.termMonths,
                monthlyPayment: Number(l.basePeriodicPayment),
                discountRate: Number(l.initialDiscountRate),
                initialLiability: Number(l.initialLiability),
                initialROU: Number(l.initialRou),
                commencementDate: l.commencementDate instanceof Date ? l.commencementDate.toISOString().split('T')[0] : String(l.commencementDate).slice(0, 10),
                endDate: l.endDate instanceof Date ? l.endDate.toISOString().split('T')[0] : String(l.endDate).slice(0, 10),
                paymentFrequency: l.paymentFrequency,
                paymentTiming: l.paymentTiming,
                paymentDayOfMonth: l.paymentDayOfMonth ?? undefined,
                ibrType: l.ibrType,
                vendor: l.vendor ?? undefined,
                securityDeposit: l.securityDeposit != null ? Number(l.securityDeposit) : 0,
                initialDirectCosts: l.initialDirectCosts != null ? Number(l.initialDirectCosts) : 0,
                prepaidLeasePayments: l.prepaidLeasePayments != null ? Number(l.prepaidLeasePayments) : 0,
                leaseIncentives: l.leaseIncentives != null ? Number(l.leaseIncentives) : 0,
                restorationCosts: l.restorationCosts != null ? Number(l.restorationCosts) : 0,
                isExempt: Boolean(l.isExempt),
                exemptionType: l.exemptionType || 'NONE',
                terminationDate: l.terminationDate instanceof Date ? l.terminationDate.toISOString().split('T')[0] : undefined,
                terminationReason: l.terminationReason ?? undefined,
                terminationGainLoss: l.terminationGainLoss != null ? Number(l.terminationGainLoss) : undefined,
                modificationHistory: modHist,
                schedule: sched,
            };
        });
    }

    // ─── Liveness & Load-Balancer Readiness Probes ───────────────────────────
    server.get('/api/health', async () => ({
        status: 'ok',
        instanceId,
        pid: process.pid,
        uptimeSeconds: Math.round(process.uptime()),
        memoryRssMb: Math.round((process.memoryUsage().rss / 1024 / 1024) * 10) / 10,
        standards: ['Ind AS 116', 'IFRS 16', 'Ind AS 118', 'IFRS 18', 'Ind AS 109', 'Ind AS 37', 'Ind AS 12', 'Ind AS 21', 'Ind AS 101'],
        amendments: ['IFRS 18 / Ind AS 118 Presentation & MPM Disclosures (FY 2026-27 Comparatives)', 'IFRS 16 / Ind AS 116 2024 Sale & Leaseback Variable Payments Amendment', 'Ind AS 12 / IAS 12 Single Transaction Deferred Tax'],
        timestamp: new Date().toISOString(),
    }));

    server.get('/api/ready', async (_request, reply) => {
        if (isShuttingDown) {
            return reply.status(503).send({
                status: 'draining',
                instanceId,
                message: 'Instance is shutting down gracefully — stop routing traffic here.',
            });
        }
        let dbStatus: 'connected' | 'not_configured' | 'degraded' = 'not_configured';
        if (process.env.DATABASE_URL) {
            try {
                await Promise.race([
                    prisma.$queryRaw`SELECT 1`,
                    new Promise((_, reject) => setTimeout(() => reject(new Error('DB ping timeout')), 2000)),
                ]);
                dbStatus = 'connected';
            } catch {
                dbStatus = 'degraded';
                if (process.env.NODE_ENV === 'production') {
                    return reply.status(503).send({
                        status: 'not_ready',
                        instanceId,
                        database: dbStatus,
                        timestamp: new Date().toISOString(),
                    });
                }
            }
        }
        return reply.send({
            status: 'ready',
            instanceId,
            database: dbStatus,
            timestamp: new Date().toISOString(),
        });
    });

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
            applyShortTermExemption: parsed.applyShortTermExemption,
            applyLowValueExemption: parsed.applyLowValueExemption,
            hasPurchaseOption: parsed.purchaseOptionPrice > 0 || parsed.purchaseOptionReasonablyCertain,
            underlyingAssetNewValueUsd: parsed.underlyingAssetNewValue,
        });

        const usefulLifePeriods =
            (parsed.ownershipTransfers || parsed.purchaseOptionReasonablyCertain) && parsed.underlyingAssetUsefulLifeMonths
                ? computeTotalPeriods(parsed.underlyingAssetUsefulLifeMonths, periodsPerYear)
                : undefined;

        if (!schedule.length) {
            initialLiabilityVal = initComputed.initialLiability.toNumber();
            initialRouVal = initComputed.initialRou.toNumber();
            schedule = generateAmortizationSchedule(
                initComputed.initialLiability, initComputed.initialRou, cashFlows, discountRate,
                periodsPerYear, commencementDate, paymentTiming, ibrType,
                {
                    paymentDayOfMonth,
                    usefulLifePeriods,
                    commencementPaymentExcludedFromLiability: paymentTiming === 'BEGINNING',
                    isExempt: initComputed.isExempt,
                    periodStartDates: cfDetail.periodStartDates,
                }
            ).map(serializeScheduleRow);
        }

        const excelBuffer = await generateLeaseExcel({
            title,
            termMonths: cfDetail.effectiveTermMonths,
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
            isExempt: body.isExempt ?? initComputed.isExempt,
            exemptionType: body.exemptionType || initComputed.exemptionType,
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
                    init.initialLiability, init.initialRou, cashFlows, discountRate,
                    periodsPerYear, commencementDate, paymentTiming, ibrType,
                    {
                        paymentDayOfMonth,
                        usefulLifePeriods,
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
                    ...(lease.lessee ? { lessee: lease.lessee } : {}),
                    scope: parsed.scope,
                    currency: parsed.currency,
                    commencementDate,
                    ...(parsed.possessionDate ? { possessionDate: parsed.possessionDate } : {}),
                    ...(parsed.endDate ? { endDate: parsed.endDate } : {}),
                    paymentFrequency: parsed.paymentFrequency,
                    paymentTiming,
                    ...(paymentDayOfMonth != null ? { paymentDayOfMonth } : {}),
                    ibrType,
                    rentScheduleMode: lease.rentScheduleMode || (parsed.rentSlabs && parsed.rentSlabs.length > 0 ? 'CUSTOM_SLABS' : (parsed.escalationRate > 0 ? 'PERCENT_ESCALATION' : 'FIXED')),
                    termMonths: effectiveTermMonths,
                    monthlyPayment,
                    discountRate,
                    escalationRate: parsed.escalationRate,
                    escalationFrequencyMonths: parsed.escalationFrequencyMonths,
                    rentFreePeriods: parsed.rentFreePeriods,
                    securityDeposit,
                    securityDepositRate,
                    prepaidLeasePayments: effectivePrepaid,
                    initialDirectCosts,
                    leaseIncentives,
                    restorationCosts,
                    restorationDiscountRate,
                    advanceAdjustedPeriods: parsed.advanceAdjustedPeriods,
                    nonLeaseComponent: parsed.nonLeaseComponent,
                    combineNonLeaseComponents: parsed.combineNonLeaseComponents,
                    nonRecoverableGstRate: parsed.nonRecoverableGstRate,
                    recoverableGstRate: Number(lease.recoverableGstRate) || 0,
                    tdsRate194I: Number(lease.tdsRate194I) || 0,
                    extensionMonths,
                    extensionReasonablyCertain,
                    purchaseOptionPrice,
                    purchaseOptionReasonablyCertain,
                    ownershipTransfers,
                    ...(underlyingAssetUsefulLifeMonths != null ? { usefulLifeMonths: underlyingAssetUsefulLifeMonths } : {}),
                    residualValueGuarantee,
                    applyShortTermExemption,
                    applyLowValueExemption,
                    ...(parsed.rentSlabs && parsed.rentSlabs.length > 0 ? { rentSlabs: parsed.rentSlabs } : {}),
                    isExempt: init.isExempt,
                    exemptionType: init.exemptionType,
                    initialLiability: init.initialLiability.toNumber(),
                    initialROU: init.initialRou.toNumber(),
                    schedule,
                    securityDepositSchedule: init.securityDepositSchedule.map(r => ({
                        period: r.period,
                        date: r.date,
                        openingAsset: r.openingAsset.toNumber(),
                        interestIncome: r.interestIncome.toNumber(),
                        closingAsset: r.closingAsset.toNumber(),
                    })),
                    restorationSchedule: init.restorationSchedule.map(r => ({
                        period: r.period,
                        date: r.date,
                        openingProvision: r.openingProvision.toNumber(),
                        financeCost: r.financeCost.toNumber(),
                        closingProvision: r.closingProvision.toNumber(),
                    })),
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
            const { reportingDate, periodStartDate, taxRate, companyName, cinNumber, source, leases: payloadLeases } = parsedZod.data.body;
            const leases = (source === 'database' || (!payloadLeases.length && source !== 'payload'))
                ? await loadTenantLeasesForReporting(request.user!.tenantId)
                : payloadLeases;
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
            const source = parsedZod.data.body.source;
            const leases = source === 'database'
                ? await loadTenantLeasesForReporting(request.user!.tenantId)
                : parsedZod.data.body.leases;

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
            const query = (request.query ?? {}) as { page?: string; limit?: string; includeSchedules?: string; status?: string; scope?: string };
            const includeSchedules = query.includeSchedules !== 'false';
            const page = query.page ? Math.max(1, parseInt(query.page, 10) || 1) : undefined;
            const limit = query.limit ? Math.min(500, Math.max(1, parseInt(query.limit, 10) || 50)) : undefined;
            const where: Record<string, any> = {};
            if (query.status) where.status = query.status;
            if (query.scope) where.scope = query.scope;

            const db = getTenantScopedClient(request.user!.tenantId);
            const [leases, total] = await Promise.all([
                db.lease.findMany({
                    where,
                    ...(page && limit ? { skip: (page - 1) * limit, take: limit } : {}),
                    include: includeSchedules
                        ? {
                            events: {
                                orderBy: { recordedAt: 'asc' },
                                include: { schedules: { where: { isActive: true }, orderBy: { periodNumber: 'asc' } } },
                            },
                        }
                        : undefined,
                    orderBy: { createdAt: 'desc' },
                }),
                db.lease.count({ where }),
            ]);
            return reply.send({ status: 'success', data: leases, total, ...(page && limit ? { page, limit } : {}) });
        } catch (e: any) {
            return reply.status(503).send({ status: 'error', message: 'Database unavailable', detail: e.message });
        }
    });

    // Lazy-load active amortization schedule for a single lease (enterprise scalability)
    server.get('/api/leases/:id/schedule', { preHandler: [authenticate] }, async (request, reply) => {
        try {
            const { id } = request.params as { id: string };
            const db = getTenantScopedClient(request.user!.tenantId);
            const lease = await db.lease.findFirst({
                where: { id },
                include: {
                    events: {
                        orderBy: { recordedAt: 'asc' },
                        include: { schedules: { where: { isActive: true }, orderBy: { periodNumber: 'asc' } } },
                    },
                },
            });
            if (!lease) {
                return reply.status(404).send({ status: 'error', message: 'Lease not found' });
            }
            const latestEvent = lease.events.length ? lease.events[lease.events.length - 1] : null;
            const schedule = (latestEvent?.schedules ?? []).map((s: any) => ({
                period: s.periodNumber,
                date: s.periodEnd.toISOString().split('T')[0],
                openingBalance: Number(s.openingLiability),
                payment: Number(s.payment),
                interest: Number(s.interestExpense),
                principalReduction: Number(s.principalReduction),
                closingBalance: Number(s.closingLiability),
                openingRou: Number(s.openingRou),
                depreciation: Number(s.depreciationExpense),
                closingRou: Number(s.closingRou),
                ...(s.exchangeDifference != null ? { exchangeDifference: Number(s.exchangeDifference) } : {}),
                ...(s.isTerminationRow ? { isTerminationRow: true } : {}),
                ...(s.isExemptExpense ? { isExemptExpense: true, straightLineExpense: s.straightLineExpense != null ? Number(s.straightLineExpense) : undefined } : {}),
            }));
            return reply.send({ status: 'success', leaseId: id, schedule });
        } catch (e: any) {
            return reply.status(503).send({ status: 'error', message: 'Database unavailable', detail: e.message });
        }
    });

    // Helper: prepare a Prisma Lease create payload (preserves transitioned/migrated schedules when provided)
    function buildLeaseCreatePayload(tenantId: string, userUid: string, rawBody: Record<string, any>, validatedBody: Record<string, any>) {
        const parsed = parseLeaseInput(validatedBody);
        const commDate = parseIsoDateUTC(parsed.commencementDate);
        const preserveProvided = Boolean(
            (rawBody.transitionApproach || rawBody.preserveProvidedSchedule === true) &&
            Array.isArray(rawBody.schedule) &&
            rawBody.schedule.length > 0 &&
            rawBody.initialLiability != null &&
            rawBody.initialROU != null
        );

        let effectiveTermMonths = parsed.termMonths;
        let initialLiabilityNum = Number(rawBody.initialLiability) || 0;
        let initialRouNum = Number(rawBody.initialROU) || 0;
        let isExemptVal = Boolean(rawBody.isExempt);
        let exemptionTypeVal = String(rawBody.exemptionType || 'NONE');
        let scheduleRowsToPersist: Array<Record<string, any>> = [];
        const monthsPerPeriod = Math.max(1, Math.round(12 / parsed.periodsPerYear));

        if (preserveProvided) {
            scheduleRowsToPersist = rawBody.schedule.map((r: any, idx: number) => ({
                periodNumber: Number(r.period ?? idx + 1),
                periodStart: addMonthsSafe(commDate, monthsPerPeriod * idx),
                periodEnd: r.date ? parseIsoDateUTC(String(r.date)) : addMonthsSafe(commDate, monthsPerPeriod * (idx + 1)),
                openingLiability: Number(r.openingBalance ?? r.openingLiability ?? 0),
                payment: Number(r.payment ?? 0),
                interestExpense: Number(r.interest ?? r.interestExpense ?? 0),
                principalReduction: Number(r.principalReduction ?? Math.max(0, Number(r.payment ?? 0) - Number(r.interest ?? 0))),
                closingLiability: Number(r.closingBalance ?? r.closingLiability ?? 0),
                openingRou: Number(r.openingRou ?? 0),
                depreciationExpense: Number(r.depreciation ?? r.depreciationExpense ?? 0),
                closingRou: Number(r.closingRou ?? 0),
                exchangeDifference: r.exchangeDifference != null ? Number(r.exchangeDifference) : null,
                isTerminationRow: Boolean(r.isTerminationRow),
                isExemptExpense: Boolean(r.isExemptExpense),
                straightLineExpense: r.straightLineExpense != null ? Number(r.straightLineExpense) : null,
            }));
        } else {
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
            effectiveTermMonths = cfDetail.effectiveTermMonths;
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
                hasPurchaseOption: parsed.purchaseOptionPrice > 0 || parsed.purchaseOptionReasonablyCertain,
                underlyingAssetNewValueUsd: parsed.underlyingAssetNewValue,
            });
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
            initialLiabilityNum = initial.initialLiability.toNumber();
            initialRouNum = initial.initialRou.toNumber();
            isExemptVal = initial.isExempt;
            exemptionTypeVal = initial.exemptionType;
            scheduleRowsToPersist = rawSchedule.map((r, idx) => ({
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
                isTerminationRow: false,
                isExemptExpense: Boolean(r.isExemptExpense),
                straightLineExpense: r.straightLineExpense != null ? r.straightLineExpense.toNumber() : null,
            }));
        }

        const endDate = parsed.endDate
            ? parseIsoDateUTC(parsed.endDate)
            : addMonthsSafe(commDate, effectiveTermMonths);
        const transApproach = rawBody.transitionApproach ? String(rawBody.transitionApproach) : null;
        const transDate = rawBody.transitionDate ? parseIsoDateUTC(String(rawBody.transitionDate)) : null;

        return {
            parsed,
            commDate,
            initialLiabilityNum,
            initialRouNum,
            data: {
                tenantId,
                title: parsed.title,
                contractReference: validatedBody.contractReference || `REF-${Date.now()}`,
                vendor: validatedBody.vendor || validatedBody.lessor,
                lessee: validatedBody.lessee || null,
                lessor: validatedBody.lessor || validatedBody.vendor || null,
                currency: parsed.currency,
                functionalCurrency: parsed.functionalCurrency,
                spotFxRate: parsed.spotFxRate,
                status: validatedBody.status || 'ACTIVE',
                approvalStatus: validatedBody.status === 'DRAFT' ? 'DRAFT' : 'PENDING_REVIEW',
                createdBy: userUid,
                updatedBy: userUid,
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
                gstRate: validatedBody.recoverableGstRate ?? null,
                tdsRate: validatedBody.tdsRate194I ?? null,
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
                assetDetailsJson: rawBody.assetDetails && typeof rawBody.assetDetails === 'object' && Object.keys(rawBody.assetDetails).length > 0
                    ? JSON.stringify(rawBody.assetDetails)
                    : null,
                terminationDate: rawBody.terminationDate ? parseIsoDateUTC(String(rawBody.terminationDate)) : null,
                terminationReason: rawBody.terminationReason ? String(rawBody.terminationReason) : null,
                terminationGainLoss: rawBody.terminationGainLoss != null ? Number(rawBody.terminationGainLoss) : null,
                terminationPenalty: rawBody.terminationPenalty != null ? Number(rawBody.terminationPenalty) : null,
                isExempt: isExemptVal,
                exemptionType: exemptionTypeVal,
                initialLiability: initialLiabilityNum,
                initialRou: initialRouNum,
                transitionApproach: transApproach,
                transitionDate: transDate,
                ...(transApproach && transDate
                    ? {
                        transitions: {
                            create: {
                                approach: transApproach,
                                transitionDate: transDate,
                                computedLiability: initialLiabilityNum,
                                computedRouAsset: initialRouNum,
                                retainedEarningsAdjust: Number(rawBody.retainedEarningsAdjust ?? (initialRouNum - initialLiabilityNum)),
                            },
                        },
                    }
                    : {}),
                events: {
                    create: {
                        eventType: transApproach ? 'TRANSITION_RECOGNITION' : 'INITIAL_RECOGNITION',
                        effectiveDate: transDate ?? commDate,
                        revisedDiscountRate: parsed.discountRate,
                        newLiabilityBalance: initialLiabilityNum,
                        schedules: {
                            create: scheduleRowsToPersist as any,
                        },
                    },
                },
            },
        };
    }

    server.post(
        '/api/leases',
        { preHandler: [authenticate, requireRole(['SUPERADMIN', 'ADMIN', 'PREPARER'])] },
        async (request, reply) => {
            const parsedZod = calculateSchema.safeParse({ body: request.body });
            if (!parsedZod.success) {
                return reply.status(400).send({ status: 'error', message: 'Invalid lease payload', issues: parsedZod.error.issues });
            }

            try {
                const tenantId = request.user!.tenantId;
                const db = getTenantScopedClient(tenantId);

                // Enforce server-side plan lease quota
                const [tenantRecord, existingLeaseCount, activeLock] = await Promise.all([
                    prisma.tenant.findUnique({ where: { id: tenantId } }),
                    db.lease.count(),
                    db.periodCloseLock.findFirst({ orderBy: { lockedUntil: 'desc' } }),
                ]);
                const maxLeases = tenantRecord?.maxLeases ?? 25;
                if (existingLeaseCount >= maxLeases) {
                    return reply.status(403).send({
                        status: 'error',
                        message: `Plan limit reached (${maxLeases} leases). Upgrade your subscription to add more leases.`,
                    });
                }

                const rawBody = (request.body ?? {}) as Record<string, any>;
                const prepared = buildLeaseCreatePayload(tenantId, request.user!.uid, rawBody, parsedZod.data.body);

                // ICFR Control: Check Period Close Lock before permitting new lease in locked period
                if (activeLock && prepared.commDate <= activeLock.lockedUntil) {
                    return reply.status(423).send({
                        status: 'error',
                        message: `Period locked until ${activeLock.lockedUntil.toISOString().split('T')[0]}. Cannot create lease commencing in a closed period.`,
                    });
                }

                const created = await db.lease.create({ data: prepared.data as any });

                await db.auditLog.create({
                    data: {
                        tenantId,
                        userId: request.user!.uid,
                        userEmail: request.user!.email,
                        entityType: 'LEASE',
                        entityId: created.id,
                        action: 'CREATE',
                        afterJson: JSON.stringify({
                            title: prepared.parsed.title,
                            initialLiability: prepared.initialLiabilityNum,
                            initialRou: prepared.initialRouNum,
                        }),
                    },
                });

                return reply.status(201).send({ status: 'success', data: created });
            } catch (e: any) {
                return reply.status(503).send({ status: 'error', message: 'Could not persist lease', detail: e.message });
            }
        }
    );

    // Batched Enterprise Bulk Create (prevents N-request bursts against rate limiter)
    server.post(
        '/api/leases/bulk-create',
        { preHandler: [authenticate, requireRole(['SUPERADMIN', 'ADMIN', 'PREPARER'])] },
        async (request, reply) => {
            const body = (request.body ?? {}) as { leases?: Array<Record<string, any>> };
            const incoming = body.leases;
            if (!Array.isArray(incoming) || incoming.length === 0) {
                return reply.status(400).send({ status: 'error', message: 'No leases provided' });
            }
            if (incoming.length > MAX_BULK_LEASES) {
                return reply.status(400).send({ status: 'error', message: `Batch limit exceeded. Max ${MAX_BULK_LEASES} leases per request.` });
            }

            try {
                const tenantId = request.user!.tenantId;
                const db = getTenantScopedClient(tenantId);
                const [tenantRecord, existingLeaseCount, activeLock] = await Promise.all([
                    prisma.tenant.findUnique({ where: { id: tenantId } }),
                    db.lease.count(),
                    db.periodCloseLock.findFirst({ orderBy: { lockedUntil: 'desc' } }),
                ]);
                const maxLeases = tenantRecord?.maxLeases ?? 25;
                if (existingLeaseCount + incoming.length > maxLeases) {
                    return reply.status(403).send({
                        status: 'error',
                        message: `Importing ${incoming.length} leases would exceed your plan limit (${maxLeases}).`,
                    });
                }

                const createdIds: Array<{ clientIndex: number; id: string; title: string }> = [];
                const errors: Array<{ clientIndex: number; title: string; error: string }> = [];

                const CHUNK_SIZE = 25;
                for (let start = 0; start < incoming.length; start += CHUNK_SIZE) {
                    const chunk = incoming.slice(start, start + CHUNK_SIZE);
                    for (let offset = 0; offset < chunk.length; offset++) {
                        const idx = start + offset;
                        const rawItem = chunk[offset] || {};
                        const validated = calculateSchema.safeParse({ body: rawItem });
                        if (!validated.success) {
                            errors.push({
                                clientIndex: idx,
                                title: String(rawItem.title || `Lease ${idx + 1}`),
                                error: validated.error.issues.map(i => i.message).join('; '),
                            });
                            continue;
                        }
                        try {
                            const prepared = buildLeaseCreatePayload(tenantId, request.user!.uid, rawItem, validated.data.body);
                            if (activeLock && prepared.commDate <= activeLock.lockedUntil && !rawItem.transitionApproach) {
                                errors.push({
                                    clientIndex: idx,
                                    title: prepared.parsed.title,
                                    error: `Period locked until ${activeLock.lockedUntil.toISOString().split('T')[0]}`,
                                });
                                continue;
                            }
                            const created = await db.lease.create({ data: prepared.data as any });
                            createdIds.push({ clientIndex: idx, id: created.id, title: created.title });
                        } catch (err: any) {
                            errors.push({
                                clientIndex: idx,
                                title: String(rawItem.title || `Lease ${idx + 1}`),
                                error: err.message,
                            });
                        }
                    }
                }

                if (createdIds.length > 0) {
                    await db.auditLog.create({
                        data: {
                            tenantId,
                            userId: request.user!.uid,
                            userEmail: request.user!.email,
                            entityType: 'LEASE',
                            entityId: `BULK-${Date.now()}`,
                            action: 'CREATE',
                            afterJson: JSON.stringify({ count: createdIds.length, failed: errors.length }),
                        },
                    });
                }

                return reply.status(201).send({
                    status: 'success',
                    createdCount: createdIds.length,
                    failedCount: errors.length,
                    created: createdIds,
                    errors,
                });
            } catch (e: any) {
                return reply.status(503).send({ status: 'error', message: 'Bulk persistence failed', detail: e.message });
            }
        }
    );

    // Update / Persist Edits, Modifications & Terminations on an Existing Lease
    server.put(
        '/api/leases/:id',
        { preHandler: [authenticate, requireRole(['SUPERADMIN', 'ADMIN', 'PREPARER'])] },
        async (request, reply) => {
            try {
                const { id } = request.params as { id: string };
                const body = (request.body ?? {}) as Record<string, any>;
                const db = getTenantScopedClient(request.user!.tenantId);
                const existing = await db.lease.findFirst({ where: { id } });
                if (!existing) {
                    return reply.status(404).send({ status: 'error', message: 'Lease not found' });
                }

                // Enforce ICFR Period Close Lock even if effectiveDate is omitted
                const activeLock = await db.periodCloseLock.findFirst({ orderBy: { lockedUntil: 'desc' } });
                if (activeLock) {
                    const checkDateStr = body.effectiveDate || body.terminationDate || body.commencementDate;
                    const checkDate = checkDateStr ? parseIsoDateUTC(String(checkDateStr)) : existing.commencementDate;
                    if (checkDate <= activeLock.lockedUntil) {
                        return reply.status(423).send({
                            status: 'error',
                            message: `Period locked until ${activeLock.lockedUntil.toISOString().split('T')[0]}. Cannot modify or terminate inside a closed period.`,
                        });
                    }
                }

                const commDate = body.commencementDate ? parseIsoDateUTC(String(body.commencementDate)) : existing.commencementDate;
                const endDate = body.endDate ? parseIsoDateUTC(String(body.endDate)) : existing.endDate;
                // NOTE: approvalStatus / approvedBy / approvedAt are intentionally excluded here so Maker-Checker can ONLY run via POST /api/leases/:id/approve
                const updateData: Record<string, any> = {
                    updatedBy: request.user!.uid,
                    ...(body.title != null ? { title: String(body.title) } : {}),
                    ...(body.contractReference != null ? { contractReference: String(body.contractReference) } : {}),
                    ...(body.vendor != null ? { vendor: String(body.vendor) } : {}),
                    ...(body.lessee != null ? { lessee: String(body.lessee) } : {}),
                    ...(body.lessor != null ? { lessor: String(body.lessor) } : {}),
                    ...(body.scope != null ? { scope: String(body.scope) } : {}),
                    ...(body.status != null ? { status: String(body.status) } : {}),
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
                    ...(body.assetDetails && typeof body.assetDetails === 'object' ? { assetDetailsJson: JSON.stringify(body.assetDetails) } : {}),
                    ...(body.terminationDate !== undefined ? { terminationDate: body.terminationDate ? parseIsoDateUTC(String(body.terminationDate)) : null } : {}),
                    ...(body.terminationReason !== undefined ? { terminationReason: body.terminationReason ? String(body.terminationReason) : null } : {}),
                    ...(body.terminationGainLoss !== undefined ? { terminationGainLoss: body.terminationGainLoss != null ? Number(body.terminationGainLoss) : null } : {}),
                    ...(body.terminationPenalty !== undefined ? { terminationPenalty: body.terminationPenalty != null ? Number(body.terminationPenalty) : null } : {}),
                    ...(body.isExempt != null ? { isExempt: Boolean(body.isExempt) } : {}),
                    ...(body.exemptionType != null ? { exemptionType: String(body.exemptionType) } : {}),
                    ...(body.initialLiability != null ? { initialLiability: Number(body.initialLiability) } : {}),
                    ...(body.initialROU != null ? { initialRou: Number(body.initialROU) } : {}),
                };

                // Re-require Maker-Checker review when an approved lease is materially modified
                if (existing.approvalStatus === 'APPROVED' && (body.status === 'MODIFIED' || body.status === 'TERMINATED')) {
                    updateData.approvalStatus = 'PENDING_REVIEW';
                }

                const updated = await db.lease.update({
                    where: { id },
                    data: updateData,
                });

                if (Array.isArray(body.schedule) && body.schedule.length > 0) {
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
                                    principalReduction: Number(r.principalReduction ?? Math.max(0, (Number(r.payment ?? 0)) - (Number(r.interest ?? 0)))),
                                    closingLiability: Number(r.closingBalance ?? r.closingLiability ?? 0),
                                    openingRou: Number(r.openingRou ?? 0),
                                    depreciationExpense: Number(r.depreciation ?? r.depreciationExpense ?? 0),
                                    closingRou: Number(r.closingRou ?? 0),
                                    exchangeDifference: r.exchangeDifference != null ? Number(r.exchangeDifference) : null,
                                    isTerminationRow: Boolean(r.isTerminationRow),
                                    isExemptExpense: Boolean(r.isExemptExpense),
                                    straightLineExpense: r.straightLineExpense != null ? Number(r.straightLineExpense) : null,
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
        }
    );

    // Maker-Checker Lease Approval (ICFR with self-approval & status guards)
    server.post(
        '/api/leases/:id/approve',
        { preHandler: [authenticate, requireRole(['SUPERADMIN', 'ADMIN', 'REVIEWER'])] },
        async (request, reply) => {
            try {
                const { id } = request.params as { id: string };
                const db = getTenantScopedClient(request.user!.tenantId);
                const existing = await db.lease.findFirst({ where: { id } });
                if (!existing) {
                    return reply.status(404).send({ status: 'error', message: 'Lease not found' });
                }
                if (existing.status === 'DRAFT' || existing.status === 'TERMINATED') {
                    return reply.status(400).send({
                        status: 'error',
                        message: `Cannot approve a ${existing.status} lease. Submit active leases for Maker-Checker review.`,
                    });
                }
                // Segregation of Duties: block self-approval in multi-user production workspaces
                const isProdMultiUser = request.user!.uid !== 'dev-user' && request.user!.role !== 'SUPERADMIN';
                if (isProdMultiUser && existing.createdBy && existing.createdBy === request.user!.uid) {
                    return reply.status(403).send({
                        status: 'error',
                        message: 'ICFR Segregation of Duties: The preparer who created this lease cannot approve it.',
                    });
                }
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

    // ICFR Period Close Lock — List & Create
    server.get('/api/period-locks', { preHandler: [authenticate] }, async (request, reply) => {
        try {
            const db = getTenantScopedClient(request.user!.tenantId);
            const locks = await db.periodCloseLock.findMany({
                orderBy: { lockedUntil: 'desc' },
                take: 25,
            });
            return reply.send({
                status: 'success',
                activeLock: locks[0] ?? null,
                locks,
            });
        } catch (e: any) {
            return reply.status(503).send({ status: 'error', message: e.message });
        }
    });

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

    // Delete Lease (with ICFR Period Lock & RBAC check)
    server.delete(
        '/api/leases/:id',
        { preHandler: [authenticate, requireRole(['SUPERADMIN', 'ADMIN', 'PREPARER'])] },
        async (request, reply) => {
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

    // ─── 12B. PostgreSQL Workspace Users & Identity (/api/me, /api/users) ────
    server.get('/api/me', { preHandler: [authenticate] }, async (request, reply) => {
        const tenantId = request.user!.tenantId;
        try {
            const db = getTenantScopedClient(tenantId);
            const [tenant, dbUser] = await Promise.all([
                prisma.tenant.findUnique({ where: { id: tenantId } }),
                db.user.findFirst({
                    where: request.user!.email
                        ? { OR: [{ ssoId: request.user!.uid }, { email: request.user!.email.toLowerCase() }] }
                        : { ssoId: request.user!.uid },
                }),
            ]);
            return reply.send({
                status: 'success',
                user: {
                    uid: request.user!.uid,
                    email: dbUser?.email || request.user!.email,
                    fullName: dbUser?.fullName || 'Workspace User',
                    role: dbUser?.role || request.user!.role,
                    status: dbUser?.status || 'Active',
                    tenantId,
                    planTier: tenant?.subscriptionTier || 'STARTER',
                    maxLeases: tenant?.maxLeases ?? 25,
                    maxUsers: tenant?.maxUsers ?? 3,
                },
            });
        } catch {
            return reply.send({
                status: 'success',
                user: {
                    uid: request.user!.uid,
                    email: request.user!.email,
                    fullName: 'Workspace Admin',
                    role: request.user!.role,
                    status: 'Active',
                    tenantId,
                    planTier: 'STARTER',
                    maxLeases: 25,
                    maxUsers: 3,
                },
            });
        }
    });

    server.get(
        '/api/users',
        { preHandler: [authenticate, requireRole(['SUPERADMIN', 'ADMIN'])] },
        async (request, reply) => {
            try {
                const db = getTenantScopedClient(request.user!.tenantId);
                const users = await db.user.findMany({ orderBy: { createdAt: 'asc' } });
                return reply.send({ status: 'success', data: users });
            } catch (e: any) {
                return reply.status(503).send({ status: 'error', message: e.message });
            }
        }
    );

    server.post(
        '/api/users',
        { preHandler: [authenticate, requireRole(['SUPERADMIN', 'ADMIN'])] },
        async (request, reply) => {
            const body = (request.body ?? {}) as Record<string, any>;
            const email = String(body.email || '').trim().toLowerCase();
            const fullName = String(body.fullName || body.name || 'Team Member').trim().slice(0, 120);
            const requestedRole = String(body.role || 'VIEWER').trim().toUpperCase();
            const allowedRoles = ['ADMIN', 'PREPARER', 'REVIEWER', 'AUDITOR', 'VIEWER'];
            if (!email || !email.includes('@')) {
                return reply.status(400).send({ status: 'error', message: 'Valid email address is required' });
            }
            if (!allowedRoles.includes(requestedRole)) {
                return reply.status(400).send({ status: 'error', message: `Invalid role. Allowed: ${allowedRoles.join(', ')}` });
            }

            try {
                const tenantId = request.user!.tenantId;
                const db = getTenantScopedClient(tenantId);
                const [tenant, currentUsersCount] = await Promise.all([
                    prisma.tenant.findUnique({ where: { id: tenantId } }),
                    db.user.count(),
                ]);
                const maxUsers = tenant?.maxUsers ?? 3;
                if (currentUsersCount >= maxUsers) {
                    return reply.status(403).send({
                        status: 'error',
                        message: `Seat limit reached (${maxUsers} users). Upgrade your plan to invite more team members.`,
                    });
                }

                const created = await db.user.create({
                    data: {
                        tenantId,
                        email,
                        fullName,
                        role: requestedRole,
                        status: 'Invited',
                        department: String(body.department || 'Finance').slice(0, 80),
                        jobTitle: body.jobTitle ? String(body.jobTitle).slice(0, 80) : null,
                        invitedBy: request.user!.uid,
                    },
                });
                await db.auditLog.create({
                    data: {
                        tenantId,
                        userId: request.user!.uid,
                        userEmail: request.user!.email,
                        entityType: 'USER',
                        entityId: created.id,
                        action: 'CREATE',
                        afterJson: JSON.stringify({ email, role: requestedRole }),
                    },
                });
                return reply.status(201).send({ status: 'success', data: created });
            } catch (e: any) {
                return reply.status(400).send({ status: 'error', message: e.message });
            }
        }
    );

    server.put(
        '/api/users/:id',
        { preHandler: [authenticate, requireRole(['SUPERADMIN', 'ADMIN'])] },
        async (request, reply) => {
            const { id } = request.params as { id: string };
            const body = (request.body ?? {}) as Record<string, any>;
            try {
                const tenantId = request.user!.tenantId;
                const db = getTenantScopedClient(tenantId);
                const existing = await db.user.findFirst({ where: { id } });
                if (!existing) {
                    return reply.status(404).send({ status: 'error', message: 'User not found' });
                }
                const nextRole = body.role ? String(body.role).trim().toUpperCase() : existing.role;
                const nextStatus = body.status ? String(body.status).trim() : existing.status;

                // Protect against removing or suspending the last active workspace admin
                if (existing.role === 'ADMIN' && (nextRole !== 'ADMIN' || nextStatus !== 'Active')) {
                    const otherAdmins = await db.user.count({
                        where: { role: 'ADMIN', status: 'Active', NOT: { id } },
                    });
                    if (otherAdmins === 0) {
                        return reply.status(400).send({
                            status: 'error',
                            message: 'Cannot demote or suspend the last active Workspace Admin.',
                        });
                    }
                }

                const updated = await db.user.update({
                    where: { id },
                    data: {
                        ...(body.fullName != null ? { fullName: String(body.fullName).slice(0, 120) } : {}),
                        role: nextRole,
                        status: nextStatus,
                        ...(body.department != null ? { department: String(body.department).slice(0, 80) } : {}),
                        ...(body.jobTitle !== undefined ? { jobTitle: body.jobTitle ? String(body.jobTitle).slice(0, 80) : null } : {}),
                    },
                });
                if (updated.ssoId) {
                    await syncFirebaseCustomClaims(updated.ssoId, tenantId, updated.role);
                }
                return reply.send({ status: 'success', data: updated });
            } catch (e: any) {
                return reply.status(400).send({ status: 'error', message: e.message });
            }
        }
    );

    server.delete(
        '/api/users/:id',
        { preHandler: [authenticate, requireRole(['SUPERADMIN', 'ADMIN'])] },
        async (request, reply) => {
            const { id } = request.params as { id: string };
            try {
                const db = getTenantScopedClient(request.user!.tenantId);
                const existing = await db.user.findFirst({ where: { id } });
                if (!existing) {
                    return reply.status(404).send({ status: 'error', message: 'User not found' });
                }
                if (existing.role === 'ADMIN') {
                    const otherAdmins = await db.user.count({
                        where: { role: 'ADMIN', NOT: { id } },
                    });
                    if (otherAdmins === 0) {
                        return reply.status(400).send({ status: 'error', message: 'Cannot delete the last Workspace Admin.' });
                    }
                }
                await db.user.delete({ where: { id } });
                return reply.send({ status: 'success', id });
            } catch (e: any) {
                return reply.status(400).send({ status: 'error', message: e.message });
            }
        }
    );

    // ─── 13. Tenant & Workspace Profile Persistence ──────────────────────────
    const localProfileFallback = new Map<string, Record<string, any>>();
    const localLeadsFallback: Array<Record<string, any>> = [];
    const pendingBillingOrders = new Map<string, { tenantId: string; planTier: PlanTierKey; billingCycle: BillingCycleKey; totalAmountInr: number }>();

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

    server.put(
        '/api/profile',
        { preHandler: [authenticate, requireRole(['SUPERADMIN', 'ADMIN'])] },
        async (request, reply) => {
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

    server.post(
        '/api/billing/create-order',
        { preHandler: [authenticate, requireRole(['SUPERADMIN', 'ADMIN'])] },
        async (request, reply) => {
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
                const tenantId = request.user!.tenantId;
                const receipt = `FT-${Date.now()}`;
                const order = await createRazorpayOrder({
                    amountPaise: pricing.totalAmountPaise,
                    receipt,
                    notes: {
                        tenantId,
                        planTier: tier,
                        billingCycle: cycle,
                    },
                });
                // Record authoritative server-side order metadata so verify-payment cannot be price-manipulated
                pendingBillingOrders.set(order.id, {
                    tenantId,
                    planTier: tier,
                    billingCycle: cycle,
                    totalAmountInr: pricing.totalAmountInr,
                });
                try {
                    const db = getTenantScopedClient(tenantId);
                    await db.billingInvoice.create({
                        data: {
                            tenantId,
                            invoiceNumber: `FT-ORD-${Date.now()}-${String(Math.floor(Math.random() * 999)).padStart(3, '0')}`,
                            planTier: tier,
                            billingCycle: cycle,
                            description: pricing.description,
                            baseAmountInr: pricing.baseAmountInr,
                            gstAmountInr: pricing.gstAmountInr,
                            totalAmountInr: pricing.totalAmountInr,
                            status: 'PENDING',
                            razorpayOrderId: order.id,
                        },
                    });
                } catch {
                    // Memory map remains authoritative fallback if DB unavailable
                }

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
        }
    );

    server.post(
        '/api/billing/verify-payment',
        { preHandler: [authenticate, requireRole(['SUPERADMIN', 'ADMIN'])] },
        async (request, reply) => {
            const body = (request.body || {}) as {
                razorpayOrderId?: string;
                razorpayPaymentId?: string;
                razorpaySignature?: string;
                planTier?: string;
                billingCycle?: string;
            };
            const secret = process.env.RAZORPAY_KEY_SECRET || '';
            const orderId = String(body.razorpayOrderId || '').trim();
            const paymentId = String(body.razorpayPaymentId || '').trim();

            if (
                !verifyRazorpayPaymentSignature(
                    orderId,
                    paymentId,
                    body.razorpaySignature || '',
                    secret
                )
            ) {
                return reply.status(400).send({ status: 'error', error: 'Invalid Razorpay HMAC payment signature' });
            }

            const tenantId = request.user!.tenantId;
            try {
                const db = getTenantScopedClient(tenantId);

                // Idempotency guard: if this paymentId was already verified, return the existing invoice
                const alreadyPaid = await db.billingInvoice.findFirst({
                    where: { razorpayPaymentId: paymentId, status: 'PAID' },
                });
                if (alreadyPaid) {
                    return reply.send({ status: 'success', idempotent: true, invoice: alreadyPaid, planTier: alreadyPaid.planTier });
                }

                // Resolve authoritative tier & cycle from server-stored order (NEVER trust client-supplied tier)
                const pendingDbOrder = await db.billingInvoice.findFirst({
                    where: { razorpayOrderId: orderId, status: 'PENDING' },
                });
                const memOrder = pendingBillingOrders.get(orderId);
                if (memOrder && memOrder.tenantId !== tenantId) {
                    return reply.status(403).send({ status: 'error', error: 'Order does not belong to this workspace' });
                }
                const authoritativeTier = (pendingDbOrder?.planTier || memOrder?.planTier || '') as PlanTierKey;
                const authoritativeCycle = (pendingDbOrder?.billingCycle || memOrder?.billingCycle || '') as BillingCycleKey;

                if (!authoritativeTier || !PLAN_CATALOG[authoritativeTier] || (authoritativeCycle !== 'MONTHLY' && authoritativeCycle !== 'ANNUAL')) {
                    return reply.status(400).send({
                        status: 'error',
                        error: 'Order not found or expired on server. Please initiate checkout again.',
                    });
                }

                const pricing = computePlanPricing(authoritativeTier, authoritativeCycle);
                const now = new Date();
                const periodEnd = new Date(now.getTime() + (authoritativeCycle === 'ANNUAL' ? 365 : 30) * 86400000);
                const invoiceNumber = `FT-INV-${now.getFullYear()}-${String(Date.now()).slice(-6)}`;

                await prisma.tenant.upsert({
                    where: { id: tenantId },
                    update: {
                        subscriptionTier: authoritativeTier,
                        maxLeases: pricing.plan.maxLeases,
                        maxUsers: pricing.plan.maxUsers,
                    },
                    create: {
                        id: tenantId,
                        name: 'Workspace Organisation',
                        subscriptionTier: authoritativeTier,
                        maxLeases: pricing.plan.maxLeases,
                        maxUsers: pricing.plan.maxUsers,
                    },
                });
                // Deactivate prior active/trial subscriptions before activating the new one
                await db.subscription.updateMany({
                    where: { status: { in: ['ACTIVE', 'TRIAL'] } },
                    data: { status: 'SUPERSEDED' },
                });
                await db.subscription.create({
                    data: {
                        tenantId,
                        planTier: authoritativeTier,
                        billingCycle: authoritativeCycle,
                        status: 'ACTIVE',
                        mrr: pricing.mrrInr,
                        razorpayOrderId: orderId,
                        razorpayPaymentId: paymentId,
                        startDate: now,
                        endDate: periodEnd,
                    },
                });
                const invoice = pendingDbOrder
                    ? await db.billingInvoice.update({
                        where: { id: pendingDbOrder.id },
                        data: {
                            invoiceNumber,
                            status: 'PAID',
                            razorpayPaymentId: paymentId,
                        },
                    })
                    : await db.billingInvoice.create({
                        data: {
                            tenantId,
                            invoiceNumber,
                            planTier: authoritativeTier,
                            billingCycle: authoritativeCycle,
                            description: pricing.description,
                            baseAmountInr: pricing.baseAmountInr,
                            gstAmountInr: pricing.gstAmountInr,
                            totalAmountInr: pricing.totalAmountInr,
                            status: 'PAID',
                            razorpayOrderId: orderId,
                            razorpayPaymentId: paymentId,
                        },
                    });
                pendingBillingOrders.delete(orderId);
                return reply.send({ status: 'success', invoice, planTier: authoritativeTier });
            } catch (e: any) {
                return reply.status(503).send({ status: 'error', error: e.message });
            }
        }
    );

    server.post('/api/billing/webhook', async (request, reply) => {
        const webhookSecret = process.env.RAZORPAY_WEBHOOK_SECRET || '';
        const sig = String(request.headers['x-razorpay-signature'] || '');
        const rawPayload = String((request as any).rawBody ?? JSON.stringify(request.body || {}));
        if (!verifyRazorpayWebhookSignature(rawPayload, sig, webhookSecret)) {
            return reply.status(401).send({ status: 'error', error: 'Invalid webhook signature' });
        }
        const eventBody = (request.body ?? {}) as Record<string, any>;
        const eventName = String(eventBody.event || '');
        try {
            if (eventName === 'payment.failed') {
                const orderId = eventBody?.payload?.payment?.entity?.order_id;
                if (orderId) {
                    await prisma.billingInvoice.updateMany({
                        where: { razorpayOrderId: String(orderId), status: 'PENDING' },
                        data: { status: 'FAILED' },
                    });
                }
            } else if (eventName === 'refund.processed') {
                const paymentId = eventBody?.payload?.refund?.entity?.payment_id;
                if (paymentId) {
                    await prisma.billingInvoice.updateMany({
                        where: { razorpayPaymentId: String(paymentId) },
                        data: { status: 'REFUNDED' },
                    });
                }
            }
        } catch {
            // Acknowledge webhook cleanly to prevent retry storms
        }
        return reply.send({ status: 'received', event: eventName });
    });

    server.post(
        '/api/billing/cancel',
        { preHandler: [authenticate, requireRole(['SUPERADMIN', 'ADMIN'])] },
        async (request, reply) => {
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
        }
    );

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
        { preHandler: [authenticate, requireRole(['SUPERADMIN'])] },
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

        // Zero-downtime graceful shutdown for load-balanced replicas (Render / K8s / Nginx / PM2)
        const shutdown = async (signal: string) => {
            server.log.info({ signal }, 'Received shutdown signal — marking instance draining');
            if (typeof (server as any).markShuttingDown === 'function') {
                (server as any).markShuttingDown();
            }
            const drainMs = Math.max(0, parseInt(process.env.SHUTDOWN_DRAIN_MS || '0', 10) || 0);
            if (drainMs > 0) {
                await new Promise((r) => setTimeout(r, drainMs));
            }
            try {
                await server.close();
                await prisma.$disconnect();
                process.exit(0);
            } catch (err) {
                server.log.error(err, 'Error during graceful shutdown');
                process.exit(1);
            }
        };
        process.once('SIGTERM', () => void shutdown('SIGTERM'));
        process.once('SIGINT', () => void shutdown('SIGINT'));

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
