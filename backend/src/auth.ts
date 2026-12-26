import { FastifyRequest, FastifyReply } from 'fastify';
import { prisma } from './tenant';

type VerifyIdTokenFn = (token: string) => Promise<{
    uid: string;
    email?: string;
    tenantId?: string;
    role?: string;
    [key: string]: unknown;
}>;

let firebaseReady = false;
let verifyIdTokenFn: VerifyIdTokenFn | null = null;
let setCustomClaimsFn: ((uid: string, claims: Record<string, unknown>) => Promise<void>) | null = null;
let firebaseInitializedAttempted = false;

function getFirebaseServiceAccountRaw(): string | undefined {
    return process.env.FIREBASE_SERVICE_ACCOUNT_JSON || process.env.FIREBASE_SERVICE_ACCOUNT_KEY;
}

function ensureFirebaseAdmin(): boolean {
    if (firebaseInitializedAttempted) return firebaseReady;
    firebaseInitializedAttempted = true;

    const rawSa = getFirebaseServiceAccountRaw();
    const hasCredentials = Boolean(rawSa || process.env.GOOGLE_APPLICATION_CREDENTIALS);
    if (!hasCredentials) {
        return false;
    }

    try {
        // Lazy-load Firebase Admin only when credentials are configured
        // eslint-disable-next-line @typescript-eslint/no-var-requires
        const { getApps, initializeApp, cert } = require('firebase-admin/app');
        // eslint-disable-next-line @typescript-eslint/no-var-requires
        const { getAuth } = require('firebase-admin/auth');

        if (!getApps().length) {
            if (rawSa) {
                const serviceAccount = JSON.parse(rawSa);
                initializeApp({ credential: cert(serviceAccount) });
            } else {
                initializeApp();
            }
        }
        const authInstance = getAuth();
        verifyIdTokenFn = (token: string) => authInstance.verifyIdToken(token);
        setCustomClaimsFn = (uid: string, claims: Record<string, unknown>) =>
            authInstance.setCustomUserClaims(uid, claims);
        firebaseReady = true;
    } catch (error) {
        console.error('Firebase Admin initialization error:', error);
        firebaseReady = false;
    }

    return firebaseReady;
}

export async function syncFirebaseCustomClaims(uid: string, tenantId: string, role: string): Promise<void> {
    if (!uid || !ensureFirebaseAdmin() || !setCustomClaimsFn) return;
    try {
        await setCustomClaimsFn(uid, { tenantId, role });
    } catch {
        // Non-fatal: DB user record remains authoritative fallback
    }
}

declare module 'fastify' {
    interface FastifyRequest {
        user?: {
            uid: string;
            tenantId: string;
            role: string;
            email: string;
        };
    }
}

/**
 * Fastify preHandler hook to verify Firebase ID tokens and extract user/tenant context.
 * In production (NODE_ENV === 'production'), authentication and tenantId are strictly enforced
 * unless REQUIRE_AUTH is explicitly set to 'false'.
 * In local development without Firebase credentials, attaches a scoped dev tenant context.
 */
export async function authenticate(request: FastifyRequest, reply: FastifyReply) {
    const isProd = process.env.NODE_ENV === 'production';
    const isFirebaseUp = ensureFirebaseAdmin();
    const requireAuth = process.env.REQUIRE_AUTH !== 'false' && (isProd || isFirebaseUp);

    const authHeader = request.headers.authorization;
    if (!authHeader || !authHeader.startsWith('Bearer ')) {
        if (!requireAuth) {
            request.user = {
                uid: (request.headers['x-dev-user-id'] as string) || 'dev-user',
                tenantId: (request.headers['x-tenant-id'] as string) || 'default-tenant',
                role: (request.headers['x-dev-role'] as string) || 'ADMIN',
                email: 'dev@fintools.local',
            };
            return;
        }
        return reply.status(401).send({ status: 'error', message: 'Unauthorized: No token provided' });
    }

    const token = authHeader.split('Bearer ')[1];

    if (!isFirebaseUp || !verifyIdTokenFn) {
        if (!requireAuth) {
            request.user = {
                uid: 'dev-user',
                tenantId: (request.headers['x-tenant-id'] as string) || 'default-tenant',
                role: 'ADMIN',
                email: 'dev@fintools.local',
            };
            return;
        }
        return reply.status(503).send({ status: 'error', message: 'Auth service unavailable' });
    }

    try {
        const decodedToken = await verifyIdTokenFn(token);
        let tenantId = (decodedToken.tenantId as string) || '';
        let role = (decodedToken.role as string) || '';

        // Resolve authoritative tenantId & role from PostgreSQL User table when claims are absent
        if (!tenantId || !role) {
            try {
                const dbUser = await prisma.user.findFirst({
                    where: decodedToken.email
                        ? { OR: [{ ssoId: decodedToken.uid }, { email: decodedToken.email.toLowerCase() }] }
                        : { ssoId: decodedToken.uid },
                });
                if (dbUser) {
                    if (dbUser.status === 'Suspended') {
                        return reply.status(403).send({ status: 'error', message: 'Account suspended by workspace administrator' });
                    }
                    tenantId = tenantId || dbUser.tenantId;
                    role = role || dbUser.role;
                }
            } catch {
                // DB offline: fall back to token claims only
            }
        }

        if (!tenantId && !isProd) {
            tenantId = decodedToken.uid;
        }
        role = role || 'VIEWER';

        if (!tenantId) {
            return reply.status(403).send({ status: 'error', message: 'Forbidden: No tenant context' });
        }

        request.user = {
            uid: decodedToken.uid,
            tenantId,
            role,
            email: decodedToken.email || '',
        };
    } catch {
        return reply.status(401).send({ status: 'error', message: 'Unauthorized: Invalid token' });
    }
}

/**
 * Middleware to enforce role-based access control.
 */
export function requireRole(allowedRoles: string[]) {
    return async (request: FastifyRequest, reply: FastifyReply) => {
        if (!request.user || !allowedRoles.includes(request.user.role)) {
            return reply.status(403).send({ status: 'error', message: 'Forbidden: Insufficient permissions' });
        }
    };
}
