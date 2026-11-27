import { createHash } from 'node:crypto';
import { createRemoteJWKSet, jwtVerify } from 'jose';
import { AppError } from '../../middleware/error-handler.js';

export interface VerifiedAppleIdentity {
  sub: string;
  email: string | null;
  emailVerified: boolean;
}

export interface AppleIdentityVerifier {
  readonly isConfigured: boolean;
  verify(identityToken: string, rawNonce?: string): Promise<VerifiedAppleIdentity>;
}

const APPLE_ISSUER = 'https://appleid.apple.com';
const APPLE_JWKS_URL = new URL('https://appleid.apple.com/auth/keys');

export class RemoteAppleIdentityVerifier implements AppleIdentityVerifier {
  private readonly allowedAudiences: string[];
  private readonly jwks = createRemoteJWKSet(APPLE_JWKS_URL);

  constructor(allowedAudiences: string[]) {
    this.allowedAudiences = allowedAudiences;
  }

  get isConfigured(): boolean {
    return this.allowedAudiences.length > 0;
  }

  async verify(identityToken: string, rawNonce?: string): Promise<VerifiedAppleIdentity> {
    if (!this.isConfigured) {
      throw new AppError(
        503,
        'APPLE_SIGN_IN_NOT_CONFIGURED',
        'Sign in with Apple is not configured on this server.'
      );
    }

    try {
      const { payload } = await jwtVerify(identityToken, this.jwks, {
        issuer: APPLE_ISSUER,
        audience: this.allowedAudiences,
      });

      if (!payload.sub || typeof payload.sub !== 'string') {
        throw new AppError(401, 'INVALID_APPLE_TOKEN', 'Apple identity token is missing subject.');
      }

      if (rawNonce) {
        const expectedNonceHash = createHash('sha256').update(rawNonce).digest('hex');
        const tokenNonce = typeof payload.nonce === 'string' ? payload.nonce : undefined;
        if (!tokenNonce || (tokenNonce !== expectedNonceHash && tokenNonce !== rawNonce)) {
          throw new AppError(401, 'INVALID_APPLE_NONCE', 'Apple identity token nonce mismatch.');
        }
      }

      const email = typeof payload.email === 'string' ? payload.email.trim().toLowerCase() : null;
      const emailVerified =
        payload.email_verified === true ||
        payload.email_verified === 'true';

      return {
        sub: payload.sub,
        email: email && email.length > 0 ? email : null,
        emailVerified,
      };
    } catch (error) {
      if (error instanceof AppError) {
        throw error;
      }
      throw new AppError(401, 'INVALID_APPLE_TOKEN', 'Apple identity token verification failed.');
    }
  }
}
