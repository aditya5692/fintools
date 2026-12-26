import { z } from 'zod';
import { isFlexibleDateString, normalizeDateToIso } from './helpers';

const flexibleIsoDate = z
    .string()
    .refine((v) => isFlexibleDateString(v.trim()), 'Date must be DD-MM-YYYY or YYYY-MM-DD')
    .transform((v) => normalizeDateToIso(v.trim()));

const rentSlabSchema = z.object({
    fromDate: flexibleIsoDate,
    toDate: flexibleIsoDate.optional(),
    amount: z.number().min(0),
    label: z.string().optional(),
});

// Common lease fields shared across endpoints
const leaseBaseSchema = z.object({
    title: z.string().optional().default('Untitled Lease'),
    contractReference: z.string().optional().default(''),
    vendor: z.string().optional(),
    lessee: z.string().optional(),
    lessor: z.string().optional(),
    status: z.string().optional(),
    scope: z.enum(['PROPERTY', 'VEHICLE', 'EQUIPMENT', 'IT', 'LAND', 'OTHER']).optional().default('PROPERTY'),
    currency: z.string().optional().default('INR'),
    functionalCurrency: z.string().optional().default('INR'),
    spotFxRate: z.number().positive().optional().default(1.0),
    leaseTermMonths: z.number().int().positive().optional().default(36),
    monthlyPayment: z.number().min(0).optional().default(0),
    cashFlows: z.array(z.number().min(0)).optional(),
    initialDiscountRate: z.number().min(0).optional().default(5.0),
    commencementDate: flexibleIsoDate.optional(),
    endDate: flexibleIsoDate.optional(),
    possessionDate: flexibleIsoDate.optional(),
    rentSlabs: z.array(rentSlabSchema).optional(),
    advanceAdjustedPeriods: z.number().int().min(0).optional().default(0),
    proRataBrokenPeriods: z.boolean().optional().default(true),
    initialDirectCosts: z.number().min(0).optional().default(0),
    prepaidLeasePayments: z.number().min(0).optional().default(0),
    leaseIncentives: z.number().min(0).optional().default(0),
    restorationCosts: z.number().min(0).optional().default(0),
    restorationDiscountRate: z.number().min(0).optional(),
    securityDeposit: z.number().min(0).optional().default(0),
    securityDepositRate: z.number().min(0).optional(),
    paymentFrequency: z.enum(['MONTHLY', 'QUARTERLY', 'SEMI_ANNUAL', 'ANNUAL']).optional().default('MONTHLY'),
    paymentTiming: z.enum(['END', 'BEGINNING', 'MID', 'CUSTOM']).optional().default('END'),
    paymentDayOfMonth: z.number().int().min(1).max(31).optional(),
    ibrType: z.enum(['ANNUALISED', 'PERIOD_SPECIFIC']).optional().default('ANNUALISED'),
    dayCountConvention: z.enum(['ACTUAL_365', 'ACTUAL_360', '30_360']).optional().default('ACTUAL_365'),
    // Escalations & components
    rentFreePeriods: z.number().int().min(0).optional().default(0),
    escalationRate: z.number().optional().default(0),
    escalationFrequencyMonths: z.number().int().positive().optional().default(12),
    escalationFixedAmount: z.number().optional().default(0),
    nonLeaseComponent: z.number().min(0).optional().default(0),
    combineNonLeaseComponents: z.boolean().optional().default(false),
    nonRecoverableGstRate: z.number().min(0).max(100).optional().default(0),
    // Options & exemptions
    extensionMonths: z.number().int().min(0).optional().default(0),
    extensionReasonablyCertain: z.boolean().optional().default(false),
    purchaseOptionPrice: z.number().min(0).optional().default(0),
    purchaseOptionReasonablyCertain: z.boolean().optional().default(false),
    ownershipTransfers: z.boolean().optional().default(false),
    underlyingAssetUsefulLifeMonths: z.number().int().positive().optional(),
    residualValueGuarantee: z.number().min(0).optional().default(0),
    terminationPenalty: z.number().min(0).optional().default(0),
    terminationOptionReasonablyCertain: z.boolean().optional().default(false),
    applyShortTermExemption: z.boolean().optional().default(false),
    applyLowValueExemption: z.boolean().optional().default(false),
    underlyingAssetNewValue: z.number().min(0).optional(),
    // Optional extras
    includeCalendarAccruals: z.boolean().optional().default(false),
    includeJournals: z.boolean().optional().default(false),
    recoverableGstRate: z.number().min(0).max(100).optional().default(0),
    tdsRate194I: z.number().min(0).max(100).optional().default(0),
});

export const calculateSchema = z.object({ body: leaseBaseSchema });
export type CalculateBody = z.infer<typeof calculateSchema>['body'];

export const exportSchema = z.object({
    body: leaseBaseSchema.extend({
        schedule: z.array(z.any()).optional(),
        initialLiability: z.number().optional(),
        initialROU: z.number().optional(),
        status: z.string().optional(),
        terminationDate: flexibleIsoDate.optional(),
        terminationReason: z.string().optional(),
        terminationGainLoss: z.number().optional(),
        periodStartDate: z.union([z.literal('ALL'), flexibleIsoDate]).optional(),
        reportingDate: flexibleIsoDate.optional(),
        taxRate: z.number().min(0).max(100).optional(),
        modificationHistory: z.array(z.any()).optional(),
    }),
});

export const bulkCalculateSchema = z.object({
    body: z.object({
        leases: z.array(leaseBaseSchema.extend({
            modificationEffectivePeriod: z.number().optional(),
            revisedMonthlyPayment: z.number().optional(),
            revisedDiscountRate: z.number().optional(),
            scopeDecreasePercentage: z.number().min(0).max(1).optional(),
            decreaseInScopePercentage: z.number().min(0).max(1).optional(),
            impairmentAmount: z.number().min(0).optional(),
        })).max(500, 'Maximum 500 leases per bulk request'),
    }),
});

export const modifySchema = z.object({
    body: z.object({
        effectivePeriod: z.number().int().min(2),
        currentSchedule: z.array(z.any()),
        newRemainingCashFlows: z.array(z.number()),
        revisedDiscountRate: z.number().min(0),
        originalDiscountRate: z.number().min(0).optional(),
        modificationType: z.enum([
            'MODIFICATION_REVISED_IBR',
            'REMEASUREMENT_UNCHANGED_IBR',
            'SEPARATE_LEASE',
            'IMPAIRMENT_ONLY',
            'FULL_TERMINATION',
        ]).optional().default('MODIFICATION_REVISED_IBR'),
        scopeDecreaseMethod: z.enum(['PROPORTIONAL_ROU', 'LIABILITY_PROPORTION']).optional().default('PROPORTIONAL_ROU'),
        paymentFrequency: z.enum(['MONTHLY', 'QUARTERLY', 'SEMI_ANNUAL', 'ANNUAL']).optional(),
        scopeDecreasePercentage: z.number().min(0).max(1).optional().default(0),
        spaceDecreasePercentage: z.number().min(0).max(1).optional(),
        timeDecreasePercentage: z.number().min(0).max(1).optional(),
        terminationPenalty: z.number().min(0).optional().default(0),
        impairmentAmount: z.number().min(0).optional().default(0),
        paymentTiming: z.enum(['END', 'BEGINNING', 'MID', 'CUSTOM']).optional().default('END'),
        paymentDayOfMonth: z.number().int().min(1).max(31).optional(),
        ibrType: z.enum(['ANNUALISED', 'PERIOD_SPECIFIC']).optional().default('ANNUALISED'),
        separateLeaseCashFlows: z.array(z.number()).optional(),
        separateLeaseDiscountRate: z.number().min(0).optional(),
    }),
});

export const portfolioExportSchema = z.object({
    body: z.object({
        reportingDate: flexibleIsoDate,
        periodStartDate: z.union([z.literal('ALL'), flexibleIsoDate]).optional(),
        taxRate: z.number().min(0).max(100).optional().default(25.0),
        companyName: z.string().optional(),
        cinNumber: z.string().optional(),
        source: z.enum(['payload', 'database']).optional().default('payload'),
        leases: z.array(z.any()).max(5000, 'Maximum 5,000 leases for portfolio export').optional().default([]),
    }),
});

export const reportingSchema = z.object({
    body: z.object({
        reportingDate: flexibleIsoDate.optional(),
        periodStartDate: flexibleIsoDate.optional(),
        taxRate: z.number().min(0).max(100).optional().default(25.0),
        source: z.enum(['payload', 'database']).optional().default('payload'),
        leases: z.array(z.any()).optional().default([]),
    }),
});

export const transitionSchema = z.object({
    body: z.object({
        approach: z.enum([
            'MODIFIED_RETROSPECTIVE',
            'MODIFIED_RETROSPECTIVE_C8B2',
            'MODIFIED_RETROSPECTIVE_C8B1',
            'FULL_RETROSPECTIVE',
            'IND_AS_101_IPO',
            'MID_STREAM_CUTOVER',
        ]).optional().default('MODIFIED_RETROSPECTIVE_C8B2'),
        transitionDate: flexibleIsoDate,
        originalStartDate: flexibleIsoDate.optional(),
        remainingPayments: z.array(z.number()).optional(),
        fullCashFlows: z.array(z.number()).optional(),
        ibr: z.number().min(0).optional(),
        originalIBR: z.number().min(0).optional(),
        remainingTerm: z.number().int().positive().optional(),
        prepaidAccrued: z.number().optional().default(0),
        onerousLeaseProvision: z.number().min(0).optional().default(0),
        initialDirectCosts: z.number().min(0).optional().default(0),
        leaseIncentives: z.number().min(0).optional().default(0),
        restorationCosts: z.number().min(0).optional().default(0),
        restorationDiscountRate: z.number().min(0).optional(),
        carryingLiability: z.number().min(0).optional(),
        carryingRou: z.number().min(0).optional(),
        taxRate: z.number().min(0).max(100).optional().default(25.0),
        periodsPerYear: z.number().int().positive().optional().default(12),
        paymentTiming: z.enum(['END', 'BEGINNING', 'MID', 'CUSTOM']).optional().default('END'),
        ibrType: z.enum(['ANNUALISED', 'PERIOD_SPECIFIC']).optional().default('ANNUALISED'),
    }),
});

export const bulkMigrationSchema = z.object({
    body: z.object({
        cutoverDate: flexibleIsoDate,
        targetTotalLiability: z.number().min(0).nullable().optional(),
        targetTotalRou: z.number().min(0).nullable().optional(),
        reconciliationMode: z
            .enum(['PRO_RATA_RECONCILE', 'COMPUTED_ONLY'])
            .optional()
            .default('PRO_RATA_RECONCILE'),
        taxRate: z.number().min(0).max(100).optional().default(25.0),
        leases: z
            .array(
                z.object({
                    id: z.string().optional(),
                    title: z.string().min(1),
                    contractReference: z.string().optional(),
                    vendor: z.string().optional(),
                    scope: z.string().optional().default('PROPERTY'),
                    currency: z.string().optional().default('INR'),
                    originalStartDate: z.string().optional(),
                    originalTermMonths: z.number().int().positive().optional(),
                    remainingTermMonths: z.number().int().positive(),
                    periodicPayment: z.number().min(0),
                    paymentFrequency: z
                        .enum(['MONTHLY', 'QUARTERLY', 'SEMI_ANNUAL', 'ANNUAL'])
                        .optional()
                        .default('MONTHLY'),
                    paymentTiming: z
                        .enum(['END', 'BEGINNING', 'MID'])
                        .optional()
                        .default('END'),
                    historicalIBR: z.number().min(0).max(100),
                    ibrType: z
                        .enum(['ANNUALISED', 'PERIOD_SPECIFIC'])
                        .optional()
                        .default('ANNUALISED'),
                    escalationRate: z.number().min(0).max(100).optional().default(0),
                    escalationFrequencyMonths: z.number().int().positive().optional().default(12),
                    rentFreePeriods: z.number().int().min(0).optional().default(0),
                    nonLeaseComponent: z.number().min(0).optional().default(0),
                    combineNonLeaseComponents: z.boolean().optional().default(true),
                    nonRecoverableGstRate: z.number().min(0).max(100).optional().default(0),
                    securityDeposit: z.number().min(0).optional().default(0),
                    securityDepositRate: z.number().min(0).max(100).optional(),
                    restorationCosts: z.number().min(0).optional().default(0),
                    restorationDiscountRate: z.number().min(0).max(100).optional(),
                    purchaseOptionPrice: z.number().min(0).optional().default(0),
                    purchaseOptionReasonablyCertain: z.boolean().optional().default(false),
                    residualValueGuarantee: z.number().min(0).optional().default(0),
                    carryingLiability: z.number().min(0).nullable().optional(),
                    carryingRou: z.number().min(0).nullable().optional(),
                })
            )
            .min(1)
            .max(500),
    }),
});

export const bulkAdoptionSchema = z.object({
    body: z.object({
        approach: z
            .enum([
                'MODIFIED_RETROSPECTIVE_C8B2',
                'MODIFIED_RETROSPECTIVE_C8B1',
                'FULL_RETROSPECTIVE',
            ])
            .default('MODIFIED_RETROSPECTIVE_C8B2'),
        transitionDate: flexibleIsoDate,
        defaultIBR: z.number().min(0).max(100).optional().default(9.0),
        taxRate: z.number().min(0).max(100).optional().default(25.0),
        applyShortTermExpedient: z.boolean().optional().default(true),
        applyLowValueExemption: z.boolean().optional().default(true),
        excludeInitialDirectCosts: z.boolean().optional().default(true),
        leases: z
            .array(
                z.object({
                    title: z.string().min(1),
                    contractReference: z.string().optional(),
                    vendor: z.string().optional(),
                    scope: z.string().optional().default('PROPERTY'),
                    currency: z.string().optional().default('INR'),
                    originalStartDate: z.string().optional(),
                    originalTermMonths: z.number().int().positive().optional(),
                    remainingTermMonths: z.number().int().positive(),
                    periodicPayment: z.number().min(0),
                    paymentFrequency: z
                        .enum(['MONTHLY', 'QUARTERLY', 'SEMI_ANNUAL', 'ANNUAL'])
                        .optional()
                        .default('MONTHLY'),
                    paymentTiming: z
                        .enum(['END', 'BEGINNING', 'MID'])
                        .optional()
                        .default('END'),
                    ibr: z.number().min(0).max(100).nullable().optional(),
                    originalIBR: z.number().min(0).max(100).nullable().optional(),
                    ibrType: z
                        .enum(['ANNUALISED', 'PERIOD_SPECIFIC'])
                        .optional()
                        .default('ANNUALISED'),
                    escalationRate: z.number().min(0).max(100).optional().default(0),
                    escalationFrequencyMonths: z.number().int().positive().optional().default(12),
                    rentFreePeriods: z.number().int().min(0).optional().default(0),
                    prepaidAccrued: z.number().optional().default(0),
                    leaseIncentives: z.number().min(0).optional().default(0),
                    onerousLeaseProvision: z.number().min(0).optional().default(0),
                    initialDirectCosts: z.number().min(0).optional().default(0),
                    restorationCosts: z.number().min(0).optional().default(0),
                    securityDeposit: z.number().min(0).optional().default(0),
                    extensionMonths: z.number().int().min(0).optional().default(0),
                    extensionReasonablyCertain: z.boolean().optional().default(false),
                    isLowValueAsset: z.boolean().optional().default(false),
                })
            )
            .min(1)
            .max(500),
    }),
});

export const fxTranslateSchema = z.object({
    body: z.object({
        schedule: z.array(z.any()).min(1),
        commencementFxRate: z.number().positive(),
        fxRates: z.array(z.object({
            period: z.number().int().positive(),
            averageRate: z.number().positive(),
            closingRate: z.number().positive(),
        })),
    }),
});

export const subleaseSchema = z.object({
    body: z.object({
        headLeaseRemainingRou: z.number().min(0),
        headLeaseRemainingTermMonths: z.number().int().positive(),
        headLeaseIbr: z.number().min(0),
        subleaseStartDate: flexibleIsoDate,
        subleaseTermMonths: z.number().int().positive(),
        subleaseCashFlows: z.array(z.number().min(0)).min(1),
        subleaseImplicitRate: z.number().min(0).optional(),
        periodsPerYear: z.number().int().positive().optional().default(12),
        paymentTiming: z.enum(['END', 'BEGINNING']).optional().default('END'),
        subleaseAreaProportion: z.number().gt(0).lte(1).optional().default(1.0),
        initialDirectCosts: z.number().min(0).optional().default(0),
    }),
});

export const saleLeasebackSchema = z.object({
    body: z.object({
        isSaleUnderIndAs115: z.boolean(),
        carryingAmountOfAsset: z.number().min(0),
        fairValueOfAsset: z.number().positive(),
        saleProceeds: z.number().min(0),
        leasebackCashFlows: z.array(z.number().min(0)).min(1),
        hasVariableLeasePayments: z.boolean().optional().default(false),
        actualVariablePayments: z.array(z.number().min(0)).optional(),
        sellerLesseeIbr: z.number().min(0),
        commencementDate: flexibleIsoDate,
        periodsPerYear: z.number().int().positive().optional().default(12),
        paymentTiming: z.enum(['END', 'BEGINNING']).optional().default('END'),
    }),
});

export const lessorSchema = z.object({
    body: z.object({
        assetFairValue: z.number().positive(),
        assetCarryingAmount: z.number().min(0).optional(),
        assetUsefulLifeMonths: z.number().int().positive(),
        leaseTermMonths: z.number().int().positive(),
        leaseReceipts: z.array(z.number().min(0)).min(1),
        unguaranteedResidualValue: z.number().min(0).optional().default(0),
        interestRateImplicitInLease: z.number().min(0),
        initialDirectCosts: z.number().min(0).optional().default(0),
        commencementDate: flexibleIsoDate,
        periodsPerYear: z.number().int().positive().optional().default(12),
        paymentTiming: z.enum(['END', 'BEGINNING']).optional().default('END'),
        ownershipTransfersAtEnd: z.boolean().optional().default(false),
        hasBargainPurchaseOption: z.boolean().optional().default(false),
        isSpecializedAsset: z.boolean().optional().default(false),
    }),
});

export const periodLockSchema = z.object({
    body: z.object({
        lockedUntil: flexibleIsoDate,
        reason: z.string().optional(),
    }),
});
