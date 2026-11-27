import type { MiddlewareHandler } from 'hono';
import { AppError } from './error-handler.js';
import type { TokenService } from '../modules/auth/jwt.js';

export interface AuthContextUser {
  id: string;
  email: string | null;
}

export interface AuthVariables {
  authUser: AuthContextUser;
}

export function extractBearerToken(authorizationHeader: string | undefined): string | null {
  if (!authorizationHeader) return null;
  const parts = authorizationHeader.trim().split(/\s+/);
  if (parts.length !== 2 || parts[0]?.toLowerCase() !== 'bearer' || !parts[1]) {
    return null;
  }
  return parts[1];
}

export function createRequireAuthMiddleware(
  tokenService: TokenService
): MiddlewareHandler<{ Variables: AuthVariables }> {
  return async (c, next) => {
    const token = extractBearerToken(c.req.header('Authorization'));
    if (!token) {
      throw new AppError(401, 'UNAUTHORIZED', 'Missing or invalid Authorization header.');
    }

    try {
      const payload = await tokenService.verifyAccessToken(token);
      c.set('authUser', {
        id: payload.sub,
        email: payload.email ?? null,
      });
    } catch {
      throw new AppError(401, 'INVALID_ACCESS_TOKEN', 'Access token is invalid or expired.');
    }

    await next();
  };
}
