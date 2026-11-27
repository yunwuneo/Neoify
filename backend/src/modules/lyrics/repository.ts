import { randomUUID } from 'node:crypto';
import { and, eq } from 'drizzle-orm';
import type { NeoifyDatabase } from '../../db/index.js';
import {
  lyricsCache,
  userLyricsOverrides,
  type LyricsCacheRow,
  type UserLyricsOverrideRow,
} from '../../db/schema.js';

export interface SaveLyricsCacheInput {
  cacheKey: string;
  trackUri?: string | null;
  trackName: string;
  artistName: string;
  albumName?: string | null;
  durationSeconds?: number | null;
  instrumental: boolean;
  syncedLyrics?: string | null;
  plainLyrics?: string | null;
  source: string;
  fetchedAt: Date;
}

export interface UpsertLyricsOverrideInput {
  userId: string;
  trackUri: string;
  offsetMs: number;
  customSyncedLyrics?: string | null;
  customPlainLyrics?: string | null;
  bilingualLyrics?: string | null;
  updatedAt: Date;
}

export interface LyricsRepository {
  findCachedByKey(cacheKey: string): Promise<LyricsCacheRow | null>;
  saveCached(input: SaveLyricsCacheInput): Promise<LyricsCacheRow>;
  findUserOverride(userId: string, trackUri: string): Promise<UserLyricsOverrideRow | null>;
  upsertUserOverride(input: UpsertLyricsOverrideInput): Promise<UserLyricsOverrideRow>;
  deleteUserOverride(userId: string, trackUri: string): Promise<boolean>;
}

export class DrizzleLyricsRepository implements LyricsRepository {
  constructor(private readonly db: NeoifyDatabase) {}

  async findCachedByKey(cacheKey: string): Promise<LyricsCacheRow | null> {
    const [row] = await this.db
      .select()
      .from(lyricsCache)
      .where(eq(lyricsCache.cacheKey, cacheKey))
      .limit(1);
    return row ?? null;
  }

  async saveCached(input: SaveLyricsCacheInput): Promise<LyricsCacheRow> {
    const [saved] = await this.db
      .insert(lyricsCache)
      .values({
        cacheKey: input.cacheKey,
        trackUri: input.trackUri ?? null,
        trackName: input.trackName,
        artistName: input.artistName,
        albumName: input.albumName ?? null,
        durationSeconds: input.durationSeconds ?? null,
        instrumental: input.instrumental,
        syncedLyrics: input.syncedLyrics ?? null,
        plainLyrics: input.plainLyrics ?? null,
        source: input.source,
        fetchedAt: input.fetchedAt,
      })
      .onConflictDoUpdate({
        target: lyricsCache.cacheKey,
        set: {
          trackUri: input.trackUri ?? null,
          albumName: input.albumName ?? null,
          durationSeconds: input.durationSeconds ?? null,
          instrumental: input.instrumental,
          syncedLyrics: input.syncedLyrics ?? null,
          plainLyrics: input.plainLyrics ?? null,
          source: input.source,
          fetchedAt: input.fetchedAt,
        },
      })
      .returning();

    if (!saved) {
      throw new Error('Failed to save lyrics cache');
    }
    return saved;
  }

  async findUserOverride(userId: string, trackUri: string): Promise<UserLyricsOverrideRow | null> {
    const [row] = await this.db
      .select()
      .from(userLyricsOverrides)
      .where(
        and(eq(userLyricsOverrides.userId, userId), eq(userLyricsOverrides.trackUri, trackUri))
      )
      .limit(1);
    return row ?? null;
  }

  async upsertUserOverride(input: UpsertLyricsOverrideInput): Promise<UserLyricsOverrideRow> {
    const [saved] = await this.db
      .insert(userLyricsOverrides)
      .values({
        userId: input.userId,
        trackUri: input.trackUri,
        offsetMs: input.offsetMs,
        customSyncedLyrics: input.customSyncedLyrics ?? null,
        customPlainLyrics: input.customPlainLyrics ?? null,
        bilingualLyrics: input.bilingualLyrics ?? null,
        updatedAt: input.updatedAt,
      })
      .onConflictDoUpdate({
        target: [userLyricsOverrides.userId, userLyricsOverrides.trackUri],
        set: {
          offsetMs: input.offsetMs,
          customSyncedLyrics: input.customSyncedLyrics ?? null,
          customPlainLyrics: input.customPlainLyrics ?? null,
          bilingualLyrics: input.bilingualLyrics ?? null,
          updatedAt: input.updatedAt,
        },
      })
      .returning();

    if (!saved) {
      throw new Error('Failed to save user lyrics override');
    }
    return saved;
  }

  async deleteUserOverride(userId: string, trackUri: string): Promise<boolean> {
    const deleted = await this.db
      .delete(userLyricsOverrides)
      .where(
        and(eq(userLyricsOverrides.userId, userId), eq(userLyricsOverrides.trackUri, trackUri))
      )
      .returning({ id: userLyricsOverrides.id });
    return deleted.length > 0;
  }
}

export class InMemoryLyricsRepository implements LyricsRepository {
  private readonly cache = new Map<string, LyricsCacheRow>();
  private readonly overrides = new Map<string, UserLyricsOverrideRow>();

  async findCachedByKey(cacheKey: string): Promise<LyricsCacheRow | null> {
    return this.cache.get(cacheKey) ?? null;
  }

  async saveCached(input: SaveLyricsCacheInput): Promise<LyricsCacheRow> {
    const existing = this.cache.get(input.cacheKey);
    const row: LyricsCacheRow = {
      id: existing?.id ?? randomUUID(),
      cacheKey: input.cacheKey,
      trackUri: input.trackUri ?? null,
      trackName: input.trackName,
      artistName: input.artistName,
      albumName: input.albumName ?? null,
      durationSeconds: input.durationSeconds ?? null,
      instrumental: input.instrumental,
      syncedLyrics: input.syncedLyrics ?? null,
      plainLyrics: input.plainLyrics ?? null,
      source: input.source,
      fetchedAt: input.fetchedAt,
    };
    this.cache.set(input.cacheKey, row);
    return row;
  }

  async findUserOverride(userId: string, trackUri: string): Promise<UserLyricsOverrideRow | null> {
    return this.overrides.get(`${userId}::${trackUri}`) ?? null;
  }

  async upsertUserOverride(input: UpsertLyricsOverrideInput): Promise<UserLyricsOverrideRow> {
    const key = `${input.userId}::${input.trackUri}`;
    const existing = this.overrides.get(key);
    const row: UserLyricsOverrideRow = {
      id: existing?.id ?? randomUUID(),
      userId: input.userId,
      trackUri: input.trackUri,
      offsetMs: input.offsetMs,
      customSyncedLyrics: input.customSyncedLyrics ?? null,
      customPlainLyrics: input.customPlainLyrics ?? null,
      bilingualLyrics: input.bilingualLyrics ?? null,
      updatedAt: input.updatedAt,
    };
    this.overrides.set(key, row);
    return row;
  }

  async deleteUserOverride(userId: string, trackUri: string): Promise<boolean> {
    return this.overrides.delete(`${userId}::${trackUri}`);
  }
}
