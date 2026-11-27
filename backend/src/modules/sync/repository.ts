import { randomUUID } from 'node:crypto';
import { and, desc, eq, gte } from 'drizzle-orm';
import type { NeoifyDatabase } from '../../db/index.js';
import {
  trackNotes,
  userSyncStates,
  type PlaylistGroupJson,
  type SyncPreferencesJson,
  type TrackBookmarkJson,
  type TrackNoteRow,
  type UserSyncStateRow,
} from '../../db/schema.js';

export interface SaveSyncStateInput {
  userId: string;
  version: number;
  preferences: SyncPreferencesJson;
  deviceAliases: Record<string, string>;
  playlistGroups: PlaylistGroupJson[];
  pinnedPlaylistIds: string[];
  updatedAt: Date;
}

export interface UpsertTrackNoteInput {
  userId: string;
  trackUri: string;
  trackName?: string | null;
  artistName?: string | null;
  note: string;
  bookmarks: TrackBookmarkJson[];
  updatedAt: Date;
}

export interface SyncRepository {
  getSyncState(userId: string): Promise<UserSyncStateRow | null>;
  saveSyncState(input: SaveSyncStateInput): Promise<UserSyncStateRow>;
  listTrackNotes(userId: string, since?: Date | null): Promise<TrackNoteRow[]>;
  findTrackNote(userId: string, trackUri: string): Promise<TrackNoteRow | null>;
  upsertTrackNote(input: UpsertTrackNoteInput): Promise<TrackNoteRow>;
  deleteTrackNote(userId: string, trackUri: string): Promise<boolean>;
}

export class DrizzleSyncRepository implements SyncRepository {
  constructor(private readonly db: NeoifyDatabase) {}

  async getSyncState(userId: string): Promise<UserSyncStateRow | null> {
    const [row] = await this.db
      .select()
      .from(userSyncStates)
      .where(eq(userSyncStates.userId, userId))
      .limit(1);
    return row ?? null;
  }

  async saveSyncState(input: SaveSyncStateInput): Promise<UserSyncStateRow> {
    const [saved] = await this.db
      .insert(userSyncStates)
      .values({
        userId: input.userId,
        version: input.version,
        preferences: input.preferences,
        deviceAliases: input.deviceAliases,
        playlistGroups: input.playlistGroups,
        pinnedPlaylistIds: input.pinnedPlaylistIds,
        updatedAt: input.updatedAt,
      })
      .onConflictDoUpdate({
        target: userSyncStates.userId,
        set: {
          version: input.version,
          preferences: input.preferences,
          deviceAliases: input.deviceAliases,
          playlistGroups: input.playlistGroups,
          pinnedPlaylistIds: input.pinnedPlaylistIds,
          updatedAt: input.updatedAt,
        },
      })
      .returning();

    if (!saved) {
      throw new Error('Failed to save sync state');
    }
    return saved;
  }

  async listTrackNotes(userId: string, since?: Date | null): Promise<TrackNoteRow[]> {
    const conditions = [eq(trackNotes.userId, userId)];
    if (since) {
      conditions.push(gte(trackNotes.updatedAt, since));
    }
    return this.db
      .select()
      .from(trackNotes)
      .where(and(...conditions))
      .orderBy(desc(trackNotes.updatedAt));
  }

  async findTrackNote(userId: string, trackUri: string): Promise<TrackNoteRow | null> {
    const [row] = await this.db
      .select()
      .from(trackNotes)
      .where(and(eq(trackNotes.userId, userId), eq(trackNotes.trackUri, trackUri)))
      .limit(1);
    return row ?? null;
  }

  async upsertTrackNote(input: UpsertTrackNoteInput): Promise<TrackNoteRow> {
    const existing = await this.findTrackNote(input.userId, input.trackUri);
    const nextVersion = (existing?.version ?? 0) + 1;

    const [saved] = await this.db
      .insert(trackNotes)
      .values({
        userId: input.userId,
        trackUri: input.trackUri,
        trackName: input.trackName ?? null,
        artistName: input.artistName ?? null,
        note: input.note,
        bookmarks: input.bookmarks,
        version: nextVersion,
        updatedAt: input.updatedAt,
      })
      .onConflictDoUpdate({
        target: [trackNotes.userId, trackNotes.trackUri],
        set: {
          trackName: input.trackName ?? existing?.trackName ?? null,
          artistName: input.artistName ?? existing?.artistName ?? null,
          note: input.note,
          bookmarks: input.bookmarks,
          version: nextVersion,
          updatedAt: input.updatedAt,
        },
      })
      .returning();

    if (!saved) {
      throw new Error('Failed to upsert track note');
    }
    return saved;
  }

  async deleteTrackNote(userId: string, trackUri: string): Promise<boolean> {
    const deleted = await this.db
      .delete(trackNotes)
      .where(and(eq(trackNotes.userId, userId), eq(trackNotes.trackUri, trackUri)))
      .returning({ id: trackNotes.id });
    return deleted.length > 0;
  }
}

export class InMemorySyncRepository implements SyncRepository {
  private readonly states = new Map<string, UserSyncStateRow>();
  private readonly notes = new Map<string, TrackNoteRow>();

  async getSyncState(userId: string): Promise<UserSyncStateRow | null> {
    return this.states.get(userId) ?? null;
  }

  async saveSyncState(input: SaveSyncStateInput): Promise<UserSyncStateRow> {
    const row: UserSyncStateRow = {
      userId: input.userId,
      version: input.version,
      preferences: { ...input.preferences },
      deviceAliases: { ...input.deviceAliases },
      playlistGroups: input.playlistGroups.map((g) => ({ ...g, playlistIds: [...g.playlistIds] })),
      pinnedPlaylistIds: [...input.pinnedPlaylistIds],
      updatedAt: input.updatedAt,
    };
    this.states.set(input.userId, row);
    return row;
  }

  async listTrackNotes(userId: string, since?: Date | null): Promise<TrackNoteRow[]> {
    return Array.from(this.notes.values())
      .filter((n) => {
        if (n.userId !== userId) return false;
        if (since && n.updatedAt.getTime() < since.getTime()) return false;
        return true;
      })
      .sort((a, b) => b.updatedAt.getTime() - a.updatedAt.getTime());
  }

  async findTrackNote(userId: string, trackUri: string): Promise<TrackNoteRow | null> {
    return this.notes.get(`${userId}::${trackUri}`) ?? null;
  }

  async upsertTrackNote(input: UpsertTrackNoteInput): Promise<TrackNoteRow> {
    const key = `${input.userId}::${input.trackUri}`;
    const existing = this.notes.get(key);
    const row: TrackNoteRow = {
      id: existing?.id ?? randomUUID(),
      userId: input.userId,
      trackUri: input.trackUri,
      trackName: input.trackName ?? existing?.trackName ?? null,
      artistName: input.artistName ?? existing?.artistName ?? null,
      note: input.note,
      bookmarks: [...input.bookmarks],
      version: (existing?.version ?? 0) + 1,
      updatedAt: input.updatedAt,
    };
    this.notes.set(key, row);
    return row;
  }

  async deleteTrackNote(userId: string, trackUri: string): Promise<boolean> {
    return this.notes.delete(`${userId}::${trackUri}`);
  }
}
