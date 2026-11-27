import { randomUUID } from 'node:crypto';
import { and, eq, isNull } from 'drizzle-orm';
import type { NeoifyDatabase } from '../../db/index.js';
import {
  refreshTokens,
  users,
  type RefreshTokenRow,
  type UserRow,
} from '../../db/schema.js';

export interface CreateUserInput {
  email?: string | null;
  passwordHash?: string | null;
  appleSub?: string | null;
  displayName?: string | null;
}

export interface CreateRefreshTokenInput {
  userId: string;
  tokenHash: string;
  familyId: string;
  deviceName?: string | null;
  expiresAt: Date;
}

export interface AuthRepository {
  findUserById(id: string): Promise<UserRow | null>;
  findUserByEmail(email: string): Promise<UserRow | null>;
  findUserByAppleSub(appleSub: string): Promise<UserRow | null>;
  createUser(input: CreateUserInput): Promise<UserRow>;
  updateUser(
    id: string,
    patch: {
      email?: string | null;
      appleSub?: string | null;
      displayName?: string | null;
      updatedAt: Date;
    }
  ): Promise<UserRow | null>;
  createRefreshToken(input: CreateRefreshTokenInput): Promise<RefreshTokenRow>;
  findRefreshTokenByHash(tokenHash: string): Promise<RefreshTokenRow | null>;
  revokeRefreshToken(id: string, revokedAt: Date, replacedByTokenId?: string | null): Promise<void>;
  revokeRefreshTokenFamily(familyId: string, revokedAt: Date): Promise<void>;
  revokeAllUserRefreshTokens(userId: string, revokedAt: Date): Promise<void>;
}

export class DrizzleAuthRepository implements AuthRepository {
  constructor(private readonly db: NeoifyDatabase) {}

  async findUserById(id: string): Promise<UserRow | null> {
    const [row] = await this.db.select().from(users).where(eq(users.id, id)).limit(1);
    return row ?? null;
  }

  async findUserByEmail(email: string): Promise<UserRow | null> {
    const [row] = await this.db.select().from(users).where(eq(users.email, email)).limit(1);
    return row ?? null;
  }

  async findUserByAppleSub(appleSub: string): Promise<UserRow | null> {
    const [row] = await this.db.select().from(users).where(eq(users.appleSub, appleSub)).limit(1);
    return row ?? null;
  }

  async createUser(input: CreateUserInput): Promise<UserRow> {
    const [created] = await this.db
      .insert(users)
      .values({
        email: input.email ?? null,
        passwordHash: input.passwordHash ?? null,
        appleSub: input.appleSub ?? null,
        displayName: input.displayName ?? null,
      })
      .returning();

    if (!created) {
      throw new Error('Failed to insert user record');
    }
    return created;
  }

  async updateUser(
    id: string,
    patch: {
      email?: string | null;
      appleSub?: string | null;
      displayName?: string | null;
      updatedAt: Date;
    }
  ): Promise<UserRow | null> {
    const updateValues: Partial<typeof users.$inferInsert> = {
      updatedAt: patch.updatedAt,
    };
    if (patch.email !== undefined) updateValues.email = patch.email;
    if (patch.appleSub !== undefined) updateValues.appleSub = patch.appleSub;
    if (patch.displayName !== undefined) updateValues.displayName = patch.displayName;

    const [updated] = await this.db
      .update(users)
      .set(updateValues)
      .where(eq(users.id, id))
      .returning();

    return updated ?? null;
  }

  async createRefreshToken(input: CreateRefreshTokenInput): Promise<RefreshTokenRow> {
    const [created] = await this.db
      .insert(refreshTokens)
      .values({
        userId: input.userId,
        tokenHash: input.tokenHash,
        familyId: input.familyId,
        deviceName: input.deviceName ?? null,
        expiresAt: input.expiresAt,
      })
      .returning();

    if (!created) {
      throw new Error('Failed to insert refresh token record');
    }
    return created;
  }

  async findRefreshTokenByHash(tokenHash: string): Promise<RefreshTokenRow | null> {
    const [row] = await this.db
      .select()
      .from(refreshTokens)
      .where(eq(refreshTokens.tokenHash, tokenHash))
      .limit(1);
    return row ?? null;
  }

  async revokeRefreshToken(
    id: string,
    revokedAt: Date,
    replacedByTokenId?: string | null
  ): Promise<void> {
    await this.db
      .update(refreshTokens)
      .set({
        revokedAt,
        ...(replacedByTokenId !== undefined ? { replacedByTokenId } : {}),
      })
      .where(eq(refreshTokens.id, id));
  }

  async revokeRefreshTokenFamily(familyId: string, revokedAt: Date): Promise<void> {
    await this.db
      .update(refreshTokens)
      .set({ revokedAt })
      .where(and(eq(refreshTokens.familyId, familyId), isNull(refreshTokens.revokedAt)));
  }

  async revokeAllUserRefreshTokens(userId: string, revokedAt: Date): Promise<void> {
    await this.db
      .update(refreshTokens)
      .set({ revokedAt })
      .where(and(eq(refreshTokens.userId, userId), isNull(refreshTokens.revokedAt)));
  }
}

export class InMemoryAuthRepository implements AuthRepository {
  private readonly usersMap = new Map<string, UserRow>();
  private readonly tokensMap = new Map<string, RefreshTokenRow>();

  async findUserById(id: string): Promise<UserRow | null> {
    return this.usersMap.get(id) ?? null;
  }

  async findUserByEmail(email: string): Promise<UserRow | null> {
    for (const user of this.usersMap.values()) {
      if (user.email === email) return user;
    }
    return null;
  }

  async findUserByAppleSub(appleSub: string): Promise<UserRow | null> {
    for (const user of this.usersMap.values()) {
      if (user.appleSub === appleSub) return user;
    }
    return null;
  }

  async createUser(input: CreateUserInput): Promise<UserRow> {
    const now = new Date();
    const row: UserRow = {
      id: randomUUID(),
      email: input.email ?? null,
      passwordHash: input.passwordHash ?? null,
      appleSub: input.appleSub ?? null,
      displayName: input.displayName ?? null,
      createdAt: now,
      updatedAt: now,
    };
    this.usersMap.set(row.id, row);
    return row;
  }

  async updateUser(
    id: string,
    patch: {
      email?: string | null;
      appleSub?: string | null;
      displayName?: string | null;
      updatedAt: Date;
    }
  ): Promise<UserRow | null> {
    const existing = this.usersMap.get(id);
    if (!existing) return null;
    const updated: UserRow = {
      ...existing,
      email: patch.email !== undefined ? patch.email : existing.email,
      appleSub: patch.appleSub !== undefined ? patch.appleSub : existing.appleSub,
      displayName: patch.displayName !== undefined ? patch.displayName : existing.displayName,
      updatedAt: patch.updatedAt,
    };
    this.usersMap.set(id, updated);
    return updated;
  }

  async createRefreshToken(input: CreateRefreshTokenInput): Promise<RefreshTokenRow> {
    const row: RefreshTokenRow = {
      id: randomUUID(),
      userId: input.userId,
      tokenHash: input.tokenHash,
      familyId: input.familyId,
      deviceName: input.deviceName ?? null,
      expiresAt: input.expiresAt,
      revokedAt: null,
      replacedByTokenId: null,
      createdAt: new Date(),
    };
    this.tokensMap.set(row.id, row);
    return row;
  }

  async findRefreshTokenByHash(tokenHash: string): Promise<RefreshTokenRow | null> {
    for (const token of this.tokensMap.values()) {
      if (token.tokenHash === tokenHash) return token;
    }
    return null;
  }

  async revokeRefreshToken(
    id: string,
    revokedAt: Date,
    replacedByTokenId?: string | null
  ): Promise<void> {
    const existing = this.tokensMap.get(id);
    if (!existing) return;
    this.tokensMap.set(id, {
      ...existing,
      revokedAt,
      replacedByTokenId:
        replacedByTokenId !== undefined ? replacedByTokenId : existing.replacedByTokenId,
    });
  }

  async revokeRefreshTokenFamily(familyId: string, revokedAt: Date): Promise<void> {
    for (const [id, token] of this.tokensMap) {
      if (token.familyId === familyId && token.revokedAt === null) {
        this.tokensMap.set(id, { ...token, revokedAt });
      }
    }
  }

  async revokeAllUserRefreshTokens(userId: string, revokedAt: Date): Promise<void> {
    for (const [id, token] of this.tokensMap) {
      if (token.userId === userId && token.revokedAt === null) {
        this.tokensMap.set(id, { ...token, revokedAt });
      }
    }
  }
}
