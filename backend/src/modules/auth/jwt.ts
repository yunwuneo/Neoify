import { createHash, randomBytes } from 'node:crypto';
import { SignJWT, jwtVerify } from 'jose';

export interface AccessTokenPayload {
  sub: string;
  email?: string | null;
}

export interface TokenSignerOptions {
  secret: string;
  issuer: string;
  audience: string;
  accessTtlSeconds: number;
}

export class TokenService {
  private readonly secretKey: Uint8Array;
  private readonly issuer: string;
  private readonly audience: string;
  public readonly accessTtlSeconds: number;

  constructor(options: TokenSignerOptions) {
    this.secretKey = new TextEncoder().encode(options.secret);
    this.issuer = options.issuer;
    this.audience = options.audience;
    this.accessTtlSeconds = options.accessTtlSeconds;
  }

  async signAccessToken(payload: AccessTokenPayload): Promise<string> {
    const claims: Record<string, unknown> = {};
    if (payload.email) {
      claims.email = payload.email;
    }

    return new SignJWT(claims)
      .setProtectedHeader({ alg: 'HS256', typ: 'JWT' })
      .setSubject(payload.sub)
      .setIssuer(this.issuer)
      .setAudience(this.audience)
      .setIssuedAt()
      .setExpirationTime(`${this.accessTtlSeconds}s`)
      .sign(this.secretKey);
  }

  async verifyAccessToken(token: string): Promise<AccessTokenPayload> {
    const { payload } = await jwtVerify(token, this.secretKey, {
      issuer: this.issuer,
      audience: this.audience,
      algorithms: ['HS256'],
    });

    if (!payload.sub || typeof payload.sub !== 'string') {
      throw new Error('Missing subject claim');
    }

    return {
      sub: payload.sub,
      email: typeof payload.email === 'string' ? payload.email : null,
    };
  }

  generateRefreshToken(): string {
    return randomBytes(32).toString('base64url');
  }

  hashRefreshToken(rawToken: string): string {
    return createHash('sha256').update(rawToken).digest('hex');
  }
}
