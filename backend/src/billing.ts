import crypto from 'crypto';

export type PlanTierKey = 'STARTER' | 'PROFESSIONAL' | 'ENTERPRISE';
export type BillingCycleKey = 'MONTHLY' | 'ANNUAL';

export interface PlanCatalogEntry {
    tier: PlanTierKey;
    name: string;
    monthlyPriceInr: number;
    annualMonthlyPriceInr: number; // per month when billed annually
    maxLeases: number;
    maxUsers: number;
}

export const PLAN_CATALOG: Record<PlanTierKey, PlanCatalogEntry> = {
    STARTER: {
        tier: 'STARTER',
        name: 'Starter',
        monthlyPriceInr: 2999,
        annualMonthlyPriceInr: 2499,
        maxLeases: 25,
        maxUsers: 3,
    },
    PROFESSIONAL: {
        tier: 'PROFESSIONAL',
        name: 'Professional',
        monthlyPriceInr: 9999,
        annualMonthlyPriceInr: 7999,
        maxLeases: 150,
        maxUsers: 10,
    },
    ENTERPRISE: {
        tier: 'ENTERPRISE',
        name: 'Enterprise',
        monthlyPriceInr: 24999,
        annualMonthlyPriceInr: 19999,
        maxLeases: 9999,
        maxUsers: 50,
    },
};

export const GST_RATE = 0.18;

export interface ComputedPlanPricing {
    plan: PlanCatalogEntry;
    billingCycle: BillingCycleKey;
    baseAmountInr: number;
    gstAmountInr: number;
    totalAmountInr: number;
    totalAmountPaise: number;
    mrrInr: number;
    description: string;
}

export function computePlanPricing(
    tier: PlanTierKey,
    billingCycle: BillingCycleKey
): ComputedPlanPricing {
    const plan = PLAN_CATALOG[tier];
    const baseAmountInr =
        billingCycle === 'ANNUAL' ? plan.annualMonthlyPriceInr * 12 : plan.monthlyPriceInr;
    const gstAmountInr = Math.round(baseAmountInr * GST_RATE * 100) / 100;
    const totalAmountInr = Math.round((baseAmountInr + gstAmountInr) * 100) / 100;
    const totalAmountPaise = Math.round(totalAmountInr * 100);
    const mrrInr =
        billingCycle === 'ANNUAL' ? plan.annualMonthlyPriceInr : plan.monthlyPriceInr;

    return {
        plan,
        billingCycle,
        baseAmountInr,
        gstAmountInr,
        totalAmountInr,
        totalAmountPaise,
        mrrInr,
        description: `${plan.name} Plan — ${billingCycle === 'ANNUAL' ? 'Annual' : 'Monthly'} Subscription (Incl. 18% GST)`,
    };
}

export function isRazorpayConfigured(): boolean {
    const keyId = process.env.RAZORPAY_KEY_ID || '';
    const keySecret = process.env.RAZORPAY_KEY_SECRET || '';
    return (
        keyId.startsWith('rzp_') &&
        keySecret.length >= 12 &&
        !keyId.includes('REPLACE') &&
        !keySecret.includes('REPLACE')
    );
}

/**
 * Verifies a Razorpay Checkout payment signature using HMAC-SHA256 + timing-safe comparison.
 * Expected payload format per Razorpay docs: `${razorpay_order_id}|${razorpay_payment_id}`
 */
export function verifyRazorpayPaymentSignature(
    orderId: string,
    paymentId: string,
    signature: string,
    secret: string
): boolean {
    if (!orderId || !paymentId || !signature || !secret) return false;
    const expected = crypto
        .createHmac('sha256', secret)
        .update(`${orderId}|${paymentId}`)
        .digest('hex');

    const sigBuf = Buffer.from(signature, 'utf8');
    const expBuf = Buffer.from(expected, 'utf8');
    if (sigBuf.length !== expBuf.length) return false;
    return crypto.timingSafeEqual(sigBuf, expBuf);
}

/**
 * Verifies Razorpay Webhook signature (`x-razorpay-signature` header).
 */
export function verifyRazorpayWebhookSignature(
    rawPayload: string,
    signature: string,
    webhookSecret: string
): boolean {
    if (!rawPayload || !signature || !webhookSecret) return false;
    const expected = crypto
        .createHmac('sha256', webhookSecret)
        .update(rawPayload)
        .digest('hex');

    const sigBuf = Buffer.from(signature, 'utf8');
    const expBuf = Buffer.from(expected, 'utf8');
    if (sigBuf.length !== expBuf.length) return false;
    return crypto.timingSafeEqual(sigBuf, expBuf);
}

/**
 * Calls Razorpay Orders API directly via built-in fetch (Node 18+) without extra SDK bloat.
 */
export async function createRazorpayOrder(params: {
    amountPaise: number;
    receipt: string;
    notes: Record<string, string>;
}): Promise<{ id: string; amount: number; currency: string; status: string }> {
    const keyId = process.env.RAZORPAY_KEY_ID!;
    const keySecret = process.env.RAZORPAY_KEY_SECRET!;
    const authHeader = 'Basic ' + Buffer.from(`${keyId}:${keySecret}`).toString('base64');

    const response = await fetch('https://api.razorpay.com/v1/orders', {
        method: 'POST',
        headers: {
            'Content-Type': 'application/json',
            Authorization: authHeader,
        },
        body: JSON.stringify({
            amount: params.amountPaise,
            currency: 'INR',
            receipt: params.receipt,
            notes: params.notes,
        }),
    });

    if (!response.ok) {
        const errText = await response.text();
        throw new Error(`Razorpay API error (${response.status}): ${errText}`);
    }

    return (await response.json()) as {
        id: string;
        amount: number;
        currency: string;
        status: string;
    };
}
