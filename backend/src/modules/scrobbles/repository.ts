import { randomUUID } from 'node:crypto';
import { and, desc, eq, gte, inArray, lte, or } from 'drizzle-orm';
import type { NeoifyDatabase } from '../../db/index.js';
import { scrobbles, type ScrobbleRow } from '../../db/schema.js';

export interface CreateScrobbleInput {
  userId: string;
  idempotencyKey: string;
  trackUri: string;
  trackName: string;
  artistName: string;
  artistId?: string | null;
  albumName?: string | null;
  albumId?: string | null;
  artworkUrl?: string | null;
  durationMs: number;
  listenedMs: number;
  startedAt: Date;
  playedAt: Date;
  deviceName?: string | null;
}

export interface UpsertBatchResult {
  inserted: number;
  updated: number;
}

const MAX_DEDUP_WINDOW_MS = 90_000;
const MIN_DEDUP_WINDOW_MS = 5_000;

interface ComparablePlayback {
  userId: string;
  idempotencyKey: string;
  trackUri: string;
  durationMs: number;
  listenedMs: number;
  startedAt: Date;
  playedAt: Date;
}

export function isSamePlaybackSession(a: ComparablePlayback, b: ComparablePlayback): boolean {
  if (a.userId !== b.userId) return false;
  if (a.idempotencyKey === b.idempotencyKey) return true;
  if (a.trackUri !== b.trackUri) return false;

  const refDurationMs = Math.max(a.durationMs, b.durationMs, a.listenedMs, b.listenedMs);
  const windowMs =
    refDurationMs > 0
      ? Math.min(MAX_DEDUP_WINDOW_MS, Math.max(MIN_DEDUP_WINDOW_MS, Math.floor(refDurationMs * 0.5)))
      : 60_000;

  const startDiff = Math.abs(a.startedAt.getTime() - b.startedAt.getTime());
  if (startDiff <= windowMs) return true;

  const playedDiff = Math.abs(a.playedAt.getTime() - b.playedAt.getTime());
  if (playedDiff <= windowMs) return true;

  return false;
}

function mergeInputIntoExisting(
  existing: Pick<
    ScrobbleRow,
    | 'durationMs'
    | 'listenedMs'
    | 'startedAt'
    | 'playedAt'
    | 'deviceName'
    | 'artistId'
    | 'albumName'
    | 'albumId'
    | 'artworkUrl'
  >,
  incoming: CreateScrobbleInput
) {
  const nextDurationMs = Math.max(existing.durationMs, incoming.durationMs);
  const rawListenedMs = Math.max(existing.listenedMs, incoming.listenedMs);
  const nextListenedMs = nextDurationMs > 0 ? Math.min(rawListenedMs, nextDurationMs) : rawListenedMs;
  const nextStartedAt =
    incoming.startedAt.getTime() < existing.startedAt.getTime()
      ? incoming.startedAt
      : existing.startedAt;
  const nextPlayedAt =
    incoming.playedAt.getTime() > existing.playedAt.getTime()
      ? incoming.playedAt
      : existing.playedAt;
  const nextDeviceName = existing.deviceName || incoming.deviceName || null;
  const nextArtistId = existing.artistId || incoming.artistId || null;
  const nextAlbumName = existing.albumName || incoming.albumName || null;
  const nextAlbumId = existing.albumId || incoming.albumId || null;
  const nextArtworkUrl = existing.artworkUrl || incoming.artworkUrl || null;

  const changed =
    nextDurationMs !== existing.durationMs ||
    nextListenedMs !== existing.listenedMs ||
    nextStartedAt.getTime() !== existing.startedAt.getTime() ||
    nextPlayedAt.getTime() !== existing.playedAt.getTime() ||
    nextDeviceName !== existing.deviceName ||
    nextArtistId !== existing.artistId ||
    nextAlbumName !== existing.albumName ||
    nextAlbumId !== existing.albumId ||
    nextArtworkUrl !== existing.artworkUrl;

  return {
    changed,
    patch: {
      durationMs: nextDurationMs,
      listenedMs: nextListenedMs,
      startedAt: nextStartedAt,
      playedAt: nextPlayedAt,
      deviceName: nextDeviceName,
      artistId: nextArtistId,
      albumName: nextAlbumName,
      albumId: nextAlbumId,
      artworkUrl: nextArtworkUrl,
    },
  };
}

function coalesceBatchItems(items: CreateScrobbleInput[]): CreateScrobbleInput[] {
  const coalesced: CreateScrobbleInput[] = [];
  for (const item of items) {
    const existingIndex = coalesced.findIndex((candidate) => isSamePlaybackSession(candidate, item));
    if (existingIndex === -1) {
      coalesced.push({ ...item });
      continue;
    }
    const existing = coalesced[existingIndex]!;
    const merged = mergeInputIntoExisting(
      {
        durationMs: existing.durationMs,
        listenedMs: existing.listenedMs,
        startedAt: existing.startedAt,
        playedAt: existing.playedAt,
        deviceName: existing.deviceName ?? null,
        artistId: existing.artistId ?? null,
        albumName: existing.albumName ?? null,
        albumId: existing.albumId ?? null,
        artworkUrl: existing.artworkUrl ?? null,
      },
      item
    );
    coalesced[existingIndex] = {
      ...existing,
      ...merged.patch,
    };
  }
  return coalesced;
}

export interface ScrobbleRepository {
  insertManyIdempotent(items: CreateScrobbleInput[]): Promise<UpsertBatchResult>;
  listAllByUser(userId: string): Promise<ScrobbleRow[]>;
  listByUserInRange(userId: string, start: Date | null, end: Date): Promise<ScrobbleRow[]>;
  listRecentByUser(userId: string, limit: number): Promise<ScrobbleRow[]>;
  listByUserAndTrack(userId: string, trackUri: string): Promise<ScrobbleRow[]>;
}

export class DrizzleScrobbleRepository implements ScrobbleRepository {
  constructor(private readonly db: NeoifyDatabase) {}

  async insertManyIdempotent(items: CreateScrobbleInput[]): Promise<UpsertBatchResult> {
    if (items.length === 0) return { inserted: 0, updated: 0 };

    const coalesced = coalesceBatchItems(items);
    const byUser = new Map<string, CreateScrobbleInput[]>();
    for (const item of coalesced) {
      const list = byUser.get(item.userId) ?? [];
      list.push(item);
      byUser.set(item.userId, list);
    }

    let totalInserted = 0;
    let totalUpdated = 0;

    for (const [userId, userItems] of byUser.entries()) {
      const keys = Array.from(new Set(userItems.map((item) => item.idempotencyKey)));
      const trackUris = Array.from(new Set(userItems.map((item) => item.trackUri)));
      let minTs = Number.POSITIVE_INFINITY;
      let maxTs = Number.NEGATIVE_INFINITY;
      for (const item of userItems) {
        minTs = Math.min(minTs, item.startedAt.getTime(), item.playedAt.getTime());
        maxTs = Math.max(maxTs, item.startedAt.getTime(), item.playedAt.getTime());
      }

      const windowStart = new Date(minTs - MAX_DEDUP_WINDOW_MS - 5_000);
      const windowEnd = new Date(maxTs + MAX_DEDUP_WINDOW_MS + 5_000);

      const existingRows = await this.db
        .select()
        .from(scrobbles)
        .where(
          and(
            eq(scrobbles.userId, userId),
            or(
              inArray(scrobbles.idempotencyKey, keys),
              and(
                inArray(scrobbles.trackUri, trackUris),
                or(
                  and(gte(scrobbles.startedAt, windowStart), lte(scrobbles.startedAt, windowEnd)),
                  and(gte(scrobbles.playedAt, windowStart), lte(scrobbles.playedAt, windowEnd))
                )
              )
            )
          )
        );

      const toInsert: CreateScrobbleInput[] = [];

      for (const item of userItems) {
        const match = existingRows.find((row) => isSamePlaybackSession(row, item));
        if (match) {
          const { changed, patch } = mergeInputIntoExisting(match, item);
          if (changed) {
            await this.db
              .update(scrobbles)
              .set(patch)
              .where(eq(scrobbles.id, match.id));
            Object.assign(match, patch);
            totalUpdated += 1;
          }
        } else {
          toInsert.push(item);
        }
      }

      if (toInsert.length > 0) {
        const insertedRows = await this.db
          .insert(scrobbles)
          .values(
            toInsert.map((item) => ({
              userId: item.userId,
              idempotencyKey: item.idempotencyKey,
              trackUri: item.trackUri,
              trackName: item.trackName,
              artistName: item.artistName,
              artistId: item.artistId ?? null,
              albumName: item.albumName ?? null,
              albumId: item.albumId ?? null,
              artworkUrl: item.artworkUrl ?? null,
              durationMs: item.durationMs,
              listenedMs: item.listenedMs,
              startedAt: item.startedAt,
              playedAt: item.playedAt,
              deviceName: item.deviceName ?? null,
            }))
          )
          .onConflictDoNothing({
            target: [scrobbles.userId, scrobbles.idempotencyKey],
          })
          .returning({ id: scrobbles.id, idempotencyKey: scrobbles.idempotencyKey });

        totalInserted += insertedRows.length;

        if (insertedRows.length < toInsert.length) {
          const insertedKeySet = new Set(insertedRows.map((row) => row.idempotencyKey));
          const conflictedItems = toInsert.filter((item) => !insertedKeySet.has(item.idempotencyKey));
          const conflictedKeys = conflictedItems.map((item) => item.idempotencyKey);
          const conflictedRows = await this.db
            .select()
            .from(scrobbles)
            .where(and(eq(scrobbles.userId, userId), inArray(scrobbles.idempotencyKey, conflictedKeys)));

          for (const item of conflictedItems) {
            const match = conflictedRows.find((row) => row.idempotencyKey === item.idempotencyKey);
            if (!match) continue;
            const { changed, patch } = mergeInputIntoExisting(match, item);
            if (changed) {
              await this.db
                .update(scrobbles)
                .set(patch)
                .where(eq(scrobbles.id, match.id));
              totalUpdated += 1;
            }
          }
        }
      }
    }

    return { inserted: totalInserted, updated: totalUpdated };
  }

  async listAllByUser(userId: string): Promise<ScrobbleRow[]> {
    return this.db
      .select()
      .from(scrobbles)
      .where(eq(scrobbles.userId, userId))
      .orderBy(desc(scrobbles.playedAt));
  }

  async listByUserInRange(userId: string, start: Date | null, end: Date): Promise<ScrobbleRow[]> {
    const conditions = [eq(scrobbles.userId, userId), lte(scrobbles.playedAt, end)];
    if (start) {
      conditions.push(gte(scrobbles.playedAt, start));
    }
    return this.db
      .select()
      .from(scrobbles)
      .where(and(...conditions))
      .orderBy(desc(scrobbles.playedAt));
  }

  async listRecentByUser(userId: string, limit: number): Promise<ScrobbleRow[]> {
    return this.db
      .select()
      .from(scrobbles)
      .where(eq(scrobbles.userId, userId))
      .orderBy(desc(scrobbles.playedAt))
      .limit(limit);
  }

  async listByUserAndTrack(userId: string, trackUri: string): Promise<ScrobbleRow[]> {
    return this.db
      .select()
      .from(scrobbles)
      .where(and(eq(scrobbles.userId, userId), eq(scrobbles.trackUri, trackUri)))
      .orderBy(desc(scrobbles.playedAt));
  }
}

export class InMemoryScrobbleRepository implements ScrobbleRepository {
  private readonly rows: ScrobbleRow[] = [];

  async insertManyIdempotent(items: CreateScrobbleInput[]): Promise<UpsertBatchResult> {
    if (items.length === 0) return { inserted: 0, updated: 0 };

    const coalesced = coalesceBatchItems(items);
    let inserted = 0;
    let updated = 0;

    for (const item of coalesced) {
      const match = this.rows.find((row) => isSamePlaybackSession(row, item));
      if (match) {
        const { changed, patch } = mergeInputIntoExisting(match, item);
        if (changed) {
          Object.assign(match, patch);
          updated += 1;
        }
        continue;
      }

      this.rows.push({
        id: randomUUID(),
        userId: item.userId,
        idempotencyKey: item.idempotencyKey,
        trackUri: item.trackUri,
        trackName: item.trackName,
        artistName: item.artistName,
        artistId: item.artistId ?? null,
        albumName: item.albumName ?? null,
        albumId: item.albumId ?? null,
        artworkUrl: item.artworkUrl ?? null,
        durationMs: item.durationMs,
        listenedMs: item.listenedMs,
        startedAt: item.startedAt,
        playedAt: item.playedAt,
        deviceName: item.deviceName ?? null,
        createdAt: new Date(),
      });
      inserted += 1;
    }

    return { inserted, updated };
  }

  async listAllByUser(userId: string): Promise<ScrobbleRow[]> {
    return this.rows
      .filter((row) => row.userId === userId)
      .sort((a, b) => b.playedAt.getTime() - a.playedAt.getTime());
  }

  async listByUserInRange(userId: string, start: Date | null, end: Date): Promise<ScrobbleRow[]> {
    return this.rows
      .filter((row) => {
        if (row.userId !== userId) return false;
        const ts = row.playedAt.getTime();
        if (start && ts < start.getTime()) return false;
        return ts <= end.getTime();
      })
      .sort((a, b) => b.playedAt.getTime() - a.playedAt.getTime());
  }

  async listRecentByUser(userId: string, limit: number): Promise<ScrobbleRow[]> {
    return (await this.listAllByUser(userId)).slice(0, limit);
  }

  async listByUserAndTrack(userId: string, trackUri: string): Promise<ScrobbleRow[]> {
    return this.rows
      .filter((row) => row.userId === userId && row.trackUri === trackUri)
      .sort((a, b) => b.playedAt.getTime() - a.playedAt.getTime());
  }
}
