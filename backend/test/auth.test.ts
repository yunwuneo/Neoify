import { describe, expect, it } from 'vitest';
import { createApp } from '../src/app.js';
import type { AppConfig } from '../src/config.js';
import { AppError } from '../src/middleware/error-handler.js';
import type { AppleIdentityVerifier, VerifiedAppleIdentity } from '../src/modules/auth/apple.js';
import { hashPassword, verifyPassword } from '../src/modules/auth/password.js';
import { InMemoryAuthRepository } from '../src/modules/auth/repository.js';

function makeTestConfig(overrides: Partial<AppConfig> = {}): AppConfig {
  return {
    nodeEnv: 'test',
    port: 8787,
    databaseUrl: 'postgresql://neoify:neoify@localhost:5432/neoify',
    autoMigrate: false,
    jwtAccessSecret: 'test_super_secret_key_for_neoify_phase5a_unit_tests_12345',
    jwtIssuer: 'neoify-backend',
    jwtAudience: 'neoify-client',
    jwtAccessTtlSeconds: 900,
    refreshTokenTtlDays: 30,
    appleAllowedAudiences: ['com.neo.neoify.ios', 'com.neo.neoify.macos'],
    corsOrigins: ['*'],
    authRateLimitWindowMs: 60_000,
    authRateLimitMaxRequests: 100,
    ...overrides,
  };
}

class FakeAppleVerifier implements AppleIdentityVerifier {
  public readonly isConfigured: boolean;
  private readonly tokens: Map<string, { identity: VerifiedAppleIdentity; expectedNonce?: string }>;

  constructor(
    entries: Array<{ token: string; identity: VerifiedAppleIdentity; expectedNonce?: string }> = [],
    isConfigured = true
  ) {
    this.isConfigured = isConfigured;
    this.tokens = new Map(
      entries.map((entry) => [entry.token, { identity: entry.identity, expectedNonce: entry.expectedNonce }])
    );
  }

  async verify(identityToken: string, rawNonce?: string): Promise<VerifiedAppleIdentity> {
    if (!this.isConfigured) {
      throw new AppError(503, 'APPLE_SIGN_IN_NOT_CONFIGURED', 'Apple Sign In disabled.');
    }
    const found = this.tokens.get(identityToken);
    if (!found) {
      throw new AppError(401, 'INVALID_APPLE_TOKEN', 'Invalid fake Apple token.');
    }
    if (found.expectedNonce && found.expectedNonce !== rawNonce) {
      throw new AppError(401, 'INVALID_APPLE_NONCE', 'Nonce mismatch.');
    }
    return found.identity;
  }
}

describe('Phase 5A Backend Auth', () => {
  it('hashes and verifies passwords with crypto.scrypt', async () => {
    const hash = await hashPassword('NeoifySuperSecret!2026');
    expect(hash.startsWith('scrypt$')).toBe(true);
    await expect(verifyPassword('NeoifySuperSecret!2026', hash)).resolves.toBe(true);
    await expect(verifyPassword('WrongPassword', hash)).resolves.toBe(false);
    await expect(verifyPassword('anything', 'invalid-format')).resolves.toBe(false);
  });

  it('serves /health with service metadata', async () => {
    const app = createApp({
      config: makeTestConfig(),
      authRepository: new InMemoryAuthRepository(),
      appleVerifier: new FakeAppleVerifier(),
    });

    const response = await app.request('/health');
    expect(response.status).toBe(200);
    const json = (await response.json()) as {
      status: string;
      service: string;
      appleSignInEnabled: boolean;
    };
    expect(json.status).toBe('ok');
    expect(json.service).toBe('neoify-backend');
    expect(json.appleSignInEnabled).toBe(true);
  });

  it('supports email registration, duplicate prevention, login, and /v1/auth/me', async () => {
    const app = createApp({
      config: makeTestConfig(),
      authRepository: new InMemoryAuthRepository(),
      appleVerifier: new FakeAppleVerifier(),
    });

    const registerRes = await app.request('/v1/auth/register', {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({
        email: 'Neo@Example.com',
        password: 'StrongPassword123',
        displayName: 'Neo',
        deviceName: 'MacBook Pro',
      }),
    });
    expect(registerRes.status).toBe(201);
    const registered = (await registerRes.json()) as {
      user: { id: string; email: string; displayName: string; hasPassword: boolean; hasAppleSignIn: boolean };
      tokens: { accessToken: string; refreshToken: string; tokenType: string; expiresIn: number };
    };
    expect(registered.user.email).toBe('neo@example.com');
    expect(registered.user.displayName).toBe('Neo');
    expect(registered.user.hasPassword).toBe(true);
    expect(registered.user.hasAppleSignIn).toBe(false);
    expect(registered.tokens.tokenType).toBe('Bearer');
    expect(registered.tokens.expiresIn).toBe(900);

    // Duplicate email rejected with 409
    const duplicateRes = await app.request('/v1/auth/register', {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({
        email: 'neo@example.com',
        password: 'AnotherPassword123',
      }),
    });
    expect(duplicateRes.status).toBe(409);

    // Wrong password rejected with 401
    const badLoginRes = await app.request('/v1/auth/login', {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({
        email: 'neo@example.com',
        password: 'WrongPassword123',
      }),
    });
    expect(badLoginRes.status).toBe(401);

    // Valid login succeeds
    const loginRes = await app.request('/v1/auth/login', {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({
        email: 'neo@example.com',
        password: 'StrongPassword123',
      }),
    });
    expect(loginRes.status).toBe(200);

    // /v1/auth/me requires valid bearer token
    const unauthMe = await app.request('/v1/auth/me');
    expect(unauthMe.status).toBe(401);

    const meRes = await app.request('/v1/auth/me', {
      headers: { Authorization: `Bearer ${registered.tokens.accessToken}` },
    });
    expect(meRes.status).toBe(200);
    const meJson = (await meRes.json()) as { user: { id: string; email: string } };
    expect(meJson.user.id).toBe(registered.user.id);
    expect(meJson.user.email).toBe('neo@example.com');
  });

  it('rotates refresh tokens and revokes entire family on token reuse', async () => {
    const app = createApp({
      config: makeTestConfig(),
      authRepository: new InMemoryAuthRepository(),
      appleVerifier: new FakeAppleVerifier(),
    });

    const registerRes = await app.request('/v1/auth/register', {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({
        email: 'rotate@example.com',
        password: 'StrongPassword123',
      }),
    });
    const initial = (await registerRes.json()) as {
      tokens: { accessToken: string; refreshToken: string };
    };

    // First refresh rotates token
    const refresh1Res = await app.request('/v1/auth/refresh', {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({ refreshToken: initial.tokens.refreshToken }),
    });
    expect(refresh1Res.status).toBe(200);
    const rotated = (await refresh1Res.json()) as {
      tokens: { accessToken: string; refreshToken: string };
    };
    expect(rotated.tokens.refreshToken).not.toBe(initial.tokens.refreshToken);

    // Reusing the old refresh token fails and revokes the whole family
    const replayRes = await app.request('/v1/auth/refresh', {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({ refreshToken: initial.tokens.refreshToken }),
    });
    expect(replayRes.status).toBe(401);
    const replayError = (await replayRes.json()) as { error: { code: string } };
    expect(replayError.error.code).toBe('REFRESH_TOKEN_REUSED');

    // The newly rotated token is now also revoked because the family was compromised
    const compromisedRes = await app.request('/v1/auth/refresh', {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({ refreshToken: rotated.tokens.refreshToken }),
    });
    expect(compromisedRes.status).toBe(401);
  });

  it('supports Sign in with Apple creation, nonce verification, and linking to verified email account', async () => {
    const appleVerifier = new FakeAppleVerifier([
      {
        token: 'apple-id-token-new-user',
        expectedNonce: 'nonce-123',
        identity: {
          sub: 'apple-sub-001',
          email: 'appleuser@privaterelay.appleid.com',
          emailVerified: true,
        },
      },
      {
        token: 'apple-id-token-link-existing',
        identity: {
          sub: 'apple-sub-002',
          email: 'existing@example.com',
          emailVerified: true,
        },
      },
    ]);

    const app = createApp({
      config: makeTestConfig(),
      authRepository: new InMemoryAuthRepository(),
      appleVerifier,
    });

    // Wrong nonce fails
    const badNonceRes = await app.request('/v1/auth/apple', {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({
        identityToken: 'apple-id-token-new-user',
        nonce: 'wrong-nonce',
      }),
    });
    expect(badNonceRes.status).toBe(401);

    // First-time Apple sign-in creates account
    const appleRes = await app.request('/v1/auth/apple', {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({
        identityToken: 'apple-id-token-new-user',
        nonce: 'nonce-123',
        displayName: 'Apple Listener',
      }),
    });
    expect(appleRes.status).toBe(200);
    const appleSession = (await appleRes.json()) as {
      user: { id: string; email: string; displayName: string; hasAppleSignIn: boolean; hasPassword: boolean };
    };
    expect(appleSession.user.hasAppleSignIn).toBe(true);
    expect(appleSession.user.hasPassword).toBe(false);
    expect(appleSession.user.displayName).toBe('Apple Listener');

    // Register email account first, then link via Apple Sign In with same verified email
    const emailRes = await app.request('/v1/auth/register', {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({
        email: 'existing@example.com',
        password: 'StrongPassword123',
        displayName: 'Existing User',
      }),
    });
    const emailSession = (await emailRes.json()) as { user: { id: string } };

    const linkedRes = await app.request('/v1/auth/apple', {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({
        identityToken: 'apple-id-token-link-existing',
      }),
    });
    expect(linkedRes.status).toBe(200);
    const linkedSession = (await linkedRes.json()) as {
      user: { id: string; hasAppleSignIn: boolean; hasPassword: boolean };
    };
    expect(linkedSession.user.id).toBe(emailSession.user.id);
    expect(linkedSession.user.hasAppleSignIn).toBe(true);
    expect(linkedSession.user.hasPassword).toBe(true);
  });

  it('revokes sessions on single-device and all-devices logout', async () => {
    const app = createApp({
      config: makeTestConfig(),
      authRepository: new InMemoryAuthRepository(),
      appleVerifier: new FakeAppleVerifier(),
    });

    const reg = await app.request('/v1/auth/register', {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({
        email: 'logout@example.com',
        password: 'StrongPassword123',
        deviceName: 'iPhone',
      }),
    });
    const sessionA = (await reg.json()) as {
      tokens: { accessToken: string; refreshToken: string };
    };

    const loginB = await app.request('/v1/auth/login', {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({
        email: 'logout@example.com',
        password: 'StrongPassword123',
        deviceName: 'Mac',
      }),
    });
    const sessionB = (await loginB.json()) as {
      tokens: { accessToken: string; refreshToken: string };
    };

    // Logout device A only
    const logoutARes = await app.request('/v1/auth/logout', {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({ refreshToken: sessionA.tokens.refreshToken }),
    });
    expect(logoutARes.status).toBe(204);

    // Session A refresh now fails, but Session B still works
    const refreshA = await app.request('/v1/auth/refresh', {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({ refreshToken: sessionA.tokens.refreshToken }),
    });
    expect(refreshA.status).toBe(401);

    const refreshB = await app.request('/v1/auth/refresh', {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({ refreshToken: sessionB.tokens.refreshToken }),
    });
    expect(refreshB.status).toBe(200);
    const sessionB2 = (await refreshB.json()) as {
      tokens: { accessToken: string; refreshToken: string };
    };

    // Logout all devices via Bearer token
    const logoutAllRes = await app.request('/v1/auth/logout', {
      method: 'POST',
      headers: {
        'Content-Type': 'application/json',
        Authorization: `Bearer ${sessionB2.tokens.accessToken}`,
      },
      body: JSON.stringify({ allDevices: true }),
    });
    expect(logoutAllRes.status).toBe(204);

    const refreshB2 = await app.request('/v1/auth/refresh', {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({ refreshToken: sessionB2.tokens.refreshToken }),
    });
    expect(refreshB2.status).toBe(401);
  });

  it('enforces auth endpoint rate limiting', async () => {
    const app = createApp({
      config: makeTestConfig({ authRateLimitMaxRequests: 2, authRateLimitWindowMs: 60_000 }),
      authRepository: new InMemoryAuthRepository(),
      appleVerifier: new FakeAppleVerifier(),
    });

    const reqInit: RequestInit = {
      method: 'POST',
      headers: { 'Content-Type': 'application/json', 'x-forwarded-for': '203.0.113.10' },
      body: JSON.stringify({ email: 'nobody@example.com', password: 'password123' }),
    };

    expect((await app.request('/v1/auth/login', reqInit)).status).toBe(401);
    expect((await app.request('/v1/auth/login', reqInit)).status).toBe(401);

    const limited = await app.request('/v1/auth/login', reqInit);
    expect(limited.status).toBe(429);
    expect(limited.headers.get('Retry-After')).toBeTruthy();
  });
});
