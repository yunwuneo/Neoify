import { randomUUID } from 'node:crypto';
import type { UserRow } from '../../db/schema.js';
import { AppError } from '../../middleware/error-handler.js';
import type { AppleIdentityVerifier } from './apple.js';
import type { TokenService } from './jwt.js';
import { hashPassword, verifyPassword } from './password.js';
import type { AuthRepository } from './repository.js';

export interface PublicUserDTO {
  id: string;
  email: string | null;
  displayName: string | null;
  hasPassword: boolean;
  hasAppleSignIn: boolean;
  createdAt: string;
  updatedAt: string;
}

export interface AuthTokensDTO {
  accessToken: string;
  refreshToken: string;
  tokenType: 'Bearer';
  expiresIn: number;
}

export interface AuthSessionResponseDTO {
  user: PublicUserDTO;
  tokens: AuthTokensDTO;
}

export interface AuthServiceOptions {
  repository: AuthRepository;
  tokenService: TokenService;
  appleVerifier: AppleIdentityVerifier;
  refreshTokenTtlDays: number;
  now?: () => Date;
}

export function toPublicUserDTO(row: UserRow): PublicUserDTO {
  return {
    id: row.id,
    email: row.email,
    displayName: row.displayName,
    hasPassword: Boolean(row.passwordHash),
    hasAppleSignIn: Boolean(row.appleSub),
    createdAt: row.createdAt.toISOString(),
    updatedAt: row.updatedAt.toISOString(),
  };
}

export class AuthService {
  private readonly repository: AuthRepository;
  private readonly tokenService: TokenService;
  private readonly appleVerifier: AppleIdentityVerifier;
  private readonly refreshTokenTtlDays: number;
  private readonly now: () => Date;

  constructor(options: AuthServiceOptions) {
    this.repository = options.repository;
    this.tokenService = options.tokenService;
    this.appleVerifier = options.appleVerifier;
    this.refreshTokenTtlDays = options.refreshTokenTtlDays;
    this.now = options.now ?? (() => new Date());
  }

  get isAppleSignInEnabled(): boolean {
    return this.appleVerifier.isConfigured;
  }

  async registerWithEmail(input: {
    email: string;
    password: string;
    displayName?: string | null;
    deviceName?: string | null;
  }): Promise<AuthSessionResponseDTO> {
    const normalizedEmail = input.email.trim().toLowerCase();
    const existing = await this.repository.findUserByEmail(normalizedEmail);
    if (existing) {
      throw new AppError(409, 'EMAIL_ALREADY_EXISTS', 'An account with this email already exists.');
    }

    const passwordHash = await hashPassword(input.password);
    const trimmedName = input.displayName?.trim() || null;

    const user = await this.repository.createUser({
      email: normalizedEmail,
      passwordHash,
      displayName: trimmedName,
    });

    const tokens = await this.issueSessionTokens(user, {
      familyId: randomUUID(),
      deviceName: input.deviceName,
    });

    return {
      user: toPublicUserDTO(user),
      tokens,
    };
  }

  async loginWithEmail(input: {
    email: string;
    password: string;
    deviceName?: string | null;
  }): Promise<AuthSessionResponseDTO> {
    const normalizedEmail = input.email.trim().toLowerCase();
    const user = await this.repository.findUserByEmail(normalizedEmail);

    if (!user || !user.passwordHash) {
      throw new AppError(401, 'INVALID_CREDENTIALS', 'Invalid email or password.');
    }

    const isValid = await verifyPassword(input.password, user.passwordHash);
    if (!isValid) {
      throw new AppError(401, 'INVALID_CREDENTIALS', 'Invalid email or password.');
    }

    const tokens = await this.issueSessionTokens(user, {
      familyId: randomUUID(),
      deviceName: input.deviceName,
    });

    return {
      user: toPublicUserDTO(user),
      tokens,
    };
  }

  async signInWithApple(input: {
    identityToken: string;
    nonce?: string;
    displayName?: string | null;
    deviceName?: string | null;
  }): Promise<AuthSessionResponseDTO> {
    const verified = await this.appleVerifier.verify(input.identityToken, input.nonce);
    const trimmedName = input.displayName?.trim() || null;

    let user = await this.repository.findUserByAppleSub(verified.sub);

    if (!user && verified.email && verified.emailVerified) {
      const existingByEmail = await this.repository.findUserByEmail(verified.email);
      if (existingByEmail) {
        if (existingByEmail.appleSub && existingByEmail.appleSub !== verified.sub) {
          throw new AppError(
            409,
            'APPLE_ACCOUNT_CONFLICT',
            'This email is already linked to a different Apple ID.'
          );
        }
        const linked = await this.repository.updateUser(existingByEmail.id, {
          appleSub: verified.sub,
          displayName: existingByEmail.displayName ?? trimmedName,
          updatedAt: this.now(),
        });
        user = linked ?? existingByEmail;
      }
    }

    if (!user) {
      user = await this.repository.createUser({
        email: verified.email,
        appleSub: verified.sub,
        displayName: trimmedName,
      });
    } else if (trimmedName && !user.displayName) {
      const updated = await this.repository.updateUser(user.id, {
        displayName: trimmedName,
        updatedAt: this.now(),
      });
      if (updated) {
        user = updated;
      }
    }

    const tokens = await this.issueSessionTokens(user, {
      familyId: randomUUID(),
      deviceName: input.deviceName,
    });

    return {
      user: toPublicUserDTO(user),
      tokens,
    };
  }

  async refreshSession(input: {
    refreshToken: string;
    deviceName?: string | null;
  }): Promise<AuthSessionResponseDTO> {
    const tokenHash = this.tokenService.hashRefreshToken(input.refreshToken);
    const stored = await this.repository.findRefreshTokenByHash(tokenHash);
    const currentTime = this.now();

    if (!stored) {
      throw new AppError(401, 'INVALID_REFRESH_TOKEN', 'Refresh token is invalid.');
    }

    if (stored.revokedAt !== null) {
      // Refresh token reuse detected: revoke the entire token family immediately.
      await this.repository.revokeRefreshTokenFamily(stored.familyId, currentTime);
      throw new AppError(
        401,
        'REFRESH_TOKEN_REUSED',
        'Refresh token has already been used or revoked. Please sign in again.'
      );
    }

    if (stored.expiresAt.getTime() <= currentTime.getTime()) {
      await this.repository.revokeRefreshToken(stored.id, currentTime);
      throw new AppError(401, 'REFRESH_TOKEN_EXPIRED', 'Refresh token has expired.');
    }

    const user = await this.repository.findUserById(stored.userId);
    if (!user) {
      await this.repository.revokeRefreshTokenFamily(stored.familyId, currentTime);
      throw new AppError(401, 'USER_NOT_FOUND', 'User account no longer exists.');
    }

    const { dto: tokens, recordId: replacementId } = await this.issueSessionTokensWithRecord(user, {
      familyId: stored.familyId,
      deviceName: input.deviceName ?? stored.deviceName,
    });

    await this.repository.revokeRefreshToken(stored.id, currentTime, replacementId);

    return {
      user: toPublicUserDTO(user),
      tokens,
    };
  }

  async logout(input: {
    refreshToken?: string;
    userId?: string;
    allDevices?: boolean;
  }): Promise<void> {
    const currentTime = this.now();

    if (input.allDevices && input.userId) {
      await this.repository.revokeAllUserRefreshTokens(input.userId, currentTime);
      return;
    }

    if (input.refreshToken) {
      const tokenHash = this.tokenService.hashRefreshToken(input.refreshToken);
      const stored = await this.repository.findRefreshTokenByHash(tokenHash);
      if (stored) {
        if (input.allDevices) {
          await this.repository.revokeAllUserRefreshTokens(stored.userId, currentTime);
        } else {
          await this.repository.revokeRefreshTokenFamily(stored.familyId, currentTime);
        }
      }
    }
  }

  async getCurrentUser(userId: string): Promise<PublicUserDTO> {
    const user = await this.repository.findUserById(userId);
    if (!user) {
      throw new AppError(401, 'USER_NOT_FOUND', 'User account not found.');
    }
    return toPublicUserDTO(user);
  }

  private async issueSessionTokens(
    user: UserRow,
    meta: { familyId: string; deviceName?: string | null }
  ): Promise<AuthTokensDTO> {
    const { dto } = await this.issueSessionTokensWithRecord(user, meta);
    return dto;
  }

  private async issueSessionTokensWithRecord(
    user: UserRow,
    meta: { familyId: string; deviceName?: string | null }
  ): Promise<{ dto: AuthTokensDTO; recordId: string }> {
    const accessToken = await this.tokenService.signAccessToken({
      sub: user.id,
      email: user.email,
    });

    const rawRefreshToken = this.tokenService.generateRefreshToken();
    const tokenHash = this.tokenService.hashRefreshToken(rawRefreshToken);
    const expiresAt = new Date(
      this.now().getTime() + this.refreshTokenTtlDays * 24 * 60 * 60 * 1000
    );

    const record = await this.repository.createRefreshToken({
      userId: user.id,
      tokenHash,
      familyId: meta.familyId,
      deviceName: meta.deviceName?.trim() || null,
      expiresAt,
    });

    return {
      recordId: record.id,
      dto: {
        accessToken,
        refreshToken: rawRefreshToken,
        tokenType: 'Bearer',
        expiresIn: this.tokenService.accessTtlSeconds,
      },
    };
  }
}
