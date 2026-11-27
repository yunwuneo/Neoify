import { Hono } from 'hono';
import { z } from 'zod';
import {
  createRequireAuthMiddleware,
  extractBearerToken,
  type AuthVariables,
} from '../../middleware/auth.js';
import type { TokenService } from './jwt.js';
import type { AuthService } from './service.js';

const registerSchema = z.object({
  email: z.string().trim().email('Please provide a valid email address.').max(255),
  password: z
    .string()
    .min(8, 'Password must be at least 8 characters long.')
    .max(128, 'Password must be at most 128 characters long.'),
  displayName: z.string().trim().max(80).optional().nullable(),
  deviceName: z.string().trim().max(120).optional().nullable(),
});

const loginSchema = z.object({
  email: z.string().trim().email('Please provide a valid email address.').max(255),
  password: z.string().min(1, 'Password is required.').max(128),
  deviceName: z.string().trim().max(120).optional().nullable(),
});

const appleSignInSchema = z.object({
  identityToken: z.string().min(10, 'Apple identity token is required.'),
  nonce: z.string().min(1).max(256).optional(),
  displayName: z.string().trim().max(80).optional().nullable(),
  deviceName: z.string().trim().max(120).optional().nullable(),
});

const refreshSchema = z.object({
  refreshToken: z.string().min(10, 'Refresh token is required.'),
  deviceName: z.string().trim().max(120).optional().nullable(),
});

const logoutSchema = z
  .object({
    refreshToken: z.string().min(1).optional(),
    allDevices: z.boolean().optional(),
  })
  .default({});

export function createAuthRoutes(authService: AuthService, tokenService: TokenService) {
  const router = new Hono<{ Variables: AuthVariables }>();
  const requireAuth = createRequireAuthMiddleware(tokenService);

  router.post('/register', async (c) => {
    const body = registerSchema.parse(await c.req.json());
    const result = await authService.registerWithEmail(body);
    return c.json(result, 201);
  });

  router.post('/login', async (c) => {
    const body = loginSchema.parse(await c.req.json());
    const result = await authService.loginWithEmail(body);
    return c.json(result, 200);
  });

  router.post('/apple', async (c) => {
    const body = appleSignInSchema.parse(await c.req.json());
    const result = await authService.signInWithApple(body);
    return c.json(result, 200);
  });

  router.post('/refresh', async (c) => {
    const body = refreshSchema.parse(await c.req.json());
    const result = await authService.refreshSession(body);
    return c.json(result, 200);
  });

  router.post('/logout', async (c) => {
    let rawBody: unknown = {};
    const contentLength = c.req.header('content-length');
    if (contentLength !== '0') {
      try {
        rawBody = await c.req.json();
      } catch {
        rawBody = {};
      }
    }
    const body = logoutSchema.parse(rawBody);

    let userId: string | undefined;
    const bearer = extractBearerToken(c.req.header('Authorization'));
    if (bearer) {
      try {
        const verified = await tokenService.verifyAccessToken(bearer);
        userId = verified.sub;
      } catch {
        // Ignore expired access token during logout; refreshToken can still revoke the session.
      }
    }

    await authService.logout({
      refreshToken: body.refreshToken,
      userId,
      allDevices: body.allDevices,
    });

    return c.body(null, 204);
  });

  router.get('/me', requireAuth, async (c) => {
    const authUser = c.get('authUser');
    const user = await authService.getCurrentUser(authUser.id);
    return c.json({ user }, 200);
  });

  return router;
}
