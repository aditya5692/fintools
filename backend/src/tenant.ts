import { PrismaClient } from '@prisma/client';

export const prisma = new PrismaClient();

/**
 * Creates a tenant-scoped Prisma client extension.
 * Automatically injects `tenantId` on direct tenant-owned models
 * and scopes child models (`LeaseEvent`, `TransitionRecord`) via their parent `lease`.
 */
export function getTenantScopedClient(tenantId: string) {
    if (!tenantId) {
        throw new Error('tenantId must be provided to create a scoped client.');
    }

    const directTenantModels = new Set([
        'User',
        'Subscription',
        'BillingInvoice',
        'Lease',
        'PeriodCloseLock',
        'AuditLog',
    ]);
    const leaseChildModels = new Set(['LeaseEvent', 'TransitionRecord']);
    const leaseEventChildModels = new Set(['AmortizationSchedule', 'CashFlowInput']);

    const readFilterOps = new Set([
        'findUnique',
        'findFirst',
        'findMany',
        'update',
        'updateMany',
        'delete',
        'deleteMany',
        'count',
        'aggregate',
        'groupBy',
        'findUniqueOrThrow',
        'findFirstOrThrow',
    ]);

    return prisma.$extends({
        query: {
            $allModels: {
                async $allOperations({ model, operation, args, query }) {
                    if (directTenantModels.has(model)) {
                        if (readFilterOps.has(operation)) {
                            (args as any).where = { ...(args as any).where, tenantId };
                            // Prevent cross-tenant reassignment via update/updateMany payloads
                            if ((operation === 'update' || operation === 'updateMany') && (args as any).data) {
                                const cleanData = { ...(args as any).data };
                                delete cleanData.tenantId;
                                (args as any).data = cleanData;
                            }
                        } else if (operation === 'create' || operation === 'createMany') {
                            if (Array.isArray((args as any).data)) {
                                (args as any).data = (args as any).data.map((item: any) => ({ ...item, tenantId }));
                            } else {
                                (args as any).data = { ...(args as any).data, tenantId };
                            }
                        } else if (operation === 'upsert') {
                            (args as any).where = { ...(args as any).where, tenantId };
                            (args as any).create = { ...(args as any).create, tenantId };
                            if ((args as any).update) {
                                const cleanUpdate = { ...(args as any).update };
                                delete cleanUpdate.tenantId;
                                (args as any).update = cleanUpdate;
                            }
                        }
                    } else if (leaseChildModels.has(model)) {
                        if (readFilterOps.has(operation)) {
                            (args as any).where = {
                                ...(args as any).where,
                                lease: { ...(args as any).where?.lease, tenantId },
                            };
                        }
                    } else if (leaseEventChildModels.has(model)) {
                        if (readFilterOps.has(operation)) {
                            (args as any).where = {
                                ...(args as any).where,
                                event: {
                                    ...(args as any).where?.event,
                                    lease: { ...(args as any).where?.event?.lease, tenantId },
                                },
                            };
                        }
                    }

                    return query(args);
                },
            },
        },
    });
}
