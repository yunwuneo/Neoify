import { randomUUID } from 'node:crypto';
import { and, desc, eq, gte, lte } from 'drizzle-orm';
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

export interface ScrobbleRepository {
  insertManyIdempotent(items: CreateScrobbleInput[]): Promise<{ inserted: number }>;
  listAllByUser(userId: string): Promise<ScrobbleRow[]>;
  listByUserInRange(userId: string, start: Date | null, end: Date): Promise<ScrobbleRow[]>;
  listRecentByUser(userId: string, limit: number): Promise<ScrobbleRow[]>;
  listByUserAndTrack(userId: string, trackUri: string): Promise<ScrobbleRow[]>;
}

export class DrizzleScrobbleRepository implements ScrobbleRepository {
  constructor(private readonly db: NeoifyDatabase) {}

  async insertManyIdempotent(items: CreateScrobbleInput[]): Promise<{ inserted: number }> {
    if (items.length === 0) return { inserted: 0 };

    const insertedRows = await this.db
      .insert(scrobbles)
      .values(
        items.map((item) => ({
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
      .returning({ id: scrobbles.id });

    return { inserted: insertedRows.length };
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
  private readonly uniqueKeys = new Set<string>();

  async insertManyIdempotent(items: CreateScrobbleInput[]): Promise<{ inserted: number }> {
    let inserted = 0;
    for (const item of items) {
      const composite = `${item.userId}::${item.idempotencyKey}`;
      if (this.uniqueKeys.has(composite)) {
        continue;
      }
      this.uniqueKeys.add(composite);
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
    return { inserted };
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
