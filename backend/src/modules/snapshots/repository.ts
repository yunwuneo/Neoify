import { randomUUID } from 'node:crypto';
import { and, asc, desc, eq } from 'drizzle-orm';
import type { NeoifyDatabase } from '../../db/index.js';
import {
  playlistSnapshotItems,
  playlistSnapshots,
  type PlaylistSnapshotItemRow,
  type PlaylistSnapshotRow,
} from '../../db/schema.js';

export interface CreateSnapshotItemInput {
  position: number;
  trackUri: string;
  trackName: string;
  artistName: string;
  albumName?: string | null;
  durationMs?: number | null;
  artworkUrl?: string | null;
  isAvailable: boolean;
  addedAt?: Date | null;
}

export interface CreateSnapshotInput {
  userId: string;
  spotifyPlaylistId: string;
  playlistName: string;
  playlistDescription?: string | null;
  artworkUrl?: string | null;
  spotifySnapshotId?: string | null;
  contentHash: string;
  version: number;
  trackCount: number;
  note?: string | null;
  items: CreateSnapshotItemInput[];
}

export interface SnapshotWithItems {
  snapshot: PlaylistSnapshotRow;
  items: PlaylistSnapshotItemRow[];
}

export interface SnapshotRepository {
  findLatestByPlaylist(userId: string, spotifyPlaylistId: string): Promise<PlaylistSnapshotRow | null>;
  createSnapshot(input: CreateSnapshotInput): Promise<PlaylistSnapshotRow>;
  listAllSnapshotsByUser(userId: string): Promise<PlaylistSnapshotRow[]>;
  listSnapshotsByPlaylist(userId: string, spotifyPlaylistId: string): Promise<PlaylistSnapshotRow[]>;
  findSnapshotWithItems(
    userId: string,
    spotifyPlaylistId: string,
    snapshotId: string
  ): Promise<SnapshotWithItems | null>;
}

export class DrizzleSnapshotRepository implements SnapshotRepository {
  constructor(private readonly db: NeoifyDatabase) {}

  async findLatestByPlaylist(
    userId: string,
    spotifyPlaylistId: string
  ): Promise<PlaylistSnapshotRow | null> {
    const [row] = await this.db
      .select()
      .from(playlistSnapshots)
      .where(
        and(
          eq(playlistSnapshots.userId, userId),
          eq(playlistSnapshots.spotifyPlaylistId, spotifyPlaylistId)
        )
      )
      .orderBy(desc(playlistSnapshots.version))
      .limit(1);
    return row ?? null;
  }

  async createSnapshot(input: CreateSnapshotInput): Promise<PlaylistSnapshotRow> {
    return this.db.transaction(async (tx) => {
      const [created] = await tx
        .insert(playlistSnapshots)
        .values({
          userId: input.userId,
          spotifyPlaylistId: input.spotifyPlaylistId,
          playlistName: input.playlistName,
          playlistDescription: input.playlistDescription ?? null,
          artworkUrl: input.artworkUrl ?? null,
          spotifySnapshotId: input.spotifySnapshotId ?? null,
          contentHash: input.contentHash,
          version: input.version,
          trackCount: input.trackCount,
          note: input.note ?? null,
        })
        .returning();

      if (!created) {
        throw new Error('Failed to create playlist snapshot');
      }

      if (input.items.length > 0) {
        const chunkSize = 200;
        for (let i = 0; i < input.items.length; i += chunkSize) {
          const chunk = input.items.slice(i, i + chunkSize);
          await tx.insert(playlistSnapshotItems).values(
            chunk.map((item) => ({
              snapshotId: created.id,
              position: item.position,
              trackUri: item.trackUri,
              trackName: item.trackName,
              artistName: item.artistName,
              albumName: item.albumName ?? null,
              durationMs: item.durationMs ?? null,
              artworkUrl: item.artworkUrl ?? null,
              isAvailable: item.isAvailable,
              addedAt: item.addedAt ?? null,
            }))
          );
        }
      }

      return created;
    });
  }

  async listAllSnapshotsByUser(userId: string): Promise<PlaylistSnapshotRow[]> {
    return this.db
      .select()
      .from(playlistSnapshots)
      .where(eq(playlistSnapshots.userId, userId))
      .orderBy(desc(playlistSnapshots.createdAt));
  }

  async listSnapshotsByPlaylist(
    userId: string,
    spotifyPlaylistId: string
  ): Promise<PlaylistSnapshotRow[]> {
    return this.db
      .select()
      .from(playlistSnapshots)
      .where(
        and(
          eq(playlistSnapshots.userId, userId),
          eq(playlistSnapshots.spotifyPlaylistId, spotifyPlaylistId)
        )
      )
      .orderBy(desc(playlistSnapshots.version));
  }

  async findSnapshotWithItems(
    userId: string,
    spotifyPlaylistId: string,
    snapshotId: string
  ): Promise<SnapshotWithItems | null> {
    const [snapshot] = await this.db
      .select()
      .from(playlistSnapshots)
      .where(
        and(
          eq(playlistSnapshots.id, snapshotId),
          eq(playlistSnapshots.userId, userId),
          eq(playlistSnapshots.spotifyPlaylistId, spotifyPlaylistId)
        )
      )
      .limit(1);

    if (!snapshot) return null;

    const items = await this.db
      .select()
      .from(playlistSnapshotItems)
      .where(eq(playlistSnapshotItems.snapshotId, snapshot.id))
      .orderBy(asc(playlistSnapshotItems.position));

    return { snapshot, items };
  }
}

export class InMemorySnapshotRepository implements SnapshotRepository {
  private readonly snapshots: PlaylistSnapshotRow[] = [];
  private readonly itemsBySnapshotId = new Map<string, PlaylistSnapshotItemRow[]>();

  async findLatestByPlaylist(
    userId: string,
    spotifyPlaylistId: string
  ): Promise<PlaylistSnapshotRow | null> {
    const list = await this.listSnapshotsByPlaylist(userId, spotifyPlaylistId);
    return list[0] ?? null;
  }

  async createSnapshot(input: CreateSnapshotInput): Promise<PlaylistSnapshotRow> {
    const snapshot: PlaylistSnapshotRow = {
      id: randomUUID(),
      userId: input.userId,
      spotifyPlaylistId: input.spotifyPlaylistId,
      playlistName: input.playlistName,
      playlistDescription: input.playlistDescription ?? null,
      artworkUrl: input.artworkUrl ?? null,
      spotifySnapshotId: input.spotifySnapshotId ?? null,
      contentHash: input.contentHash,
      version: input.version,
      trackCount: input.trackCount,
      note: input.note ?? null,
      createdAt: new Date(),
    };
    this.snapshots.push(snapshot);
    this.itemsBySnapshotId.set(
      snapshot.id,
      input.items.map((item) => ({
        id: randomUUID(),
        snapshotId: snapshot.id,
        position: item.position,
        trackUri: item.trackUri,
        trackName: item.trackName,
        artistName: item.artistName,
        albumName: item.albumName ?? null,
        durationMs: item.durationMs ?? null,
        artworkUrl: item.artworkUrl ?? null,
        isAvailable: item.isAvailable,
        addedAt: item.addedAt ?? null,
      }))
    );
    return snapshot;
  }

  async listAllSnapshotsByUser(userId: string): Promise<PlaylistSnapshotRow[]> {
    return this.snapshots
      .filter((s) => s.userId === userId)
      .sort((a, b) => b.createdAt.getTime() - a.createdAt.getTime());
  }

  async listSnapshotsByPlaylist(
    userId: string,
    spotifyPlaylistId: string
  ): Promise<PlaylistSnapshotRow[]> {
    return this.snapshots
      .filter((s) => s.userId === userId && s.spotifyPlaylistId === spotifyPlaylistId)
      .sort((a, b) => b.version - a.version);
  }

  async findSnapshotWithItems(
    userId: string,
    spotifyPlaylistId: string,
    snapshotId: string
  ): Promise<SnapshotWithItems | null> {
    const snapshot = this.snapshots.find(
      (s) =>
        s.id === snapshotId &&
        s.userId === userId &&
        s.spotifyPlaylistId === spotifyPlaylistId
    );
    if (!snapshot) return null;
    const items = [...(this.itemsBySnapshotId.get(snapshot.id) ?? [])].sort(
      (a, b) => a.position - b.position
    );
    return { snapshot, items };
  }
}
