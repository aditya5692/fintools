import { FastifyRequest, FastifyReply } from 'fastify';

type VerifyIdTokenFn = (token: string) => Promise<{
    uid: string;
    email?: string;
    tenantId?: string;
    role?: string;
    [key: string]: unknown;
}>;

let firebaseReady = false;
let verifyIdTokenFn: VerifyIdTokenFn | null = null;
let firebaseInitializedAttempted = false;

function ensureFirebaseAdmin(): boolean {
    if (firebaseInitializedAttempted) return firebaseReady;
    firebaseInitializedAttempted = true;

    const hasCredentials = Boolean(
        process.env.FIREBASE_SERVICE_ACCOUNT_KEY || process.env.GOOGLE_APPLICATION_CREDENTIALS
    );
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
            if (process.env.FIREBASE_SERVICE_ACCOUNT_KEY) {
                const serviceAccount = JSON.parse(process.env.FIREBASE_SERVICE_ACCOUNT_KEY);
                initializeApp({ credential: cert(serviceAccount) });
            } else {
                initializeApp();
            }
        }
        verifyIdTokenFn = (token: string) => getAuth().verifyIdToken(token);
        firebaseReady = true;
    } catch (error) {
        console.error('Firebase Admin initialization error:', error);
        firebaseReady = false;
    }

    return firebaseReady;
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
        const tenantId = (decodedToken.tenantId as string) || (isProd ? '' : decodedToken.uid);
        const role = (decodedToken.role as string) || 'VIEWER';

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
