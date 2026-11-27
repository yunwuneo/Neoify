import type {
  PlaylistGroupJson,
  SyncPreferencesJson,
  TrackBookmarkJson,
  TrackNoteRow,
  UserSyncStateRow,
} from '../../db/schema.js';
import { AppError } from '../../middleware/error-handler.js';
import type { SyncRepository } from './repository.js';

export interface CloudSyncStateDTO {
  version: number;
  preferences: SyncPreferencesJson;
  deviceAliases: Record<string, string>;
  playlistGroups: PlaylistGroupJson[];
  pinnedPlaylistIds: string[];
  updatedAt: string;
}

export interface TrackNoteDTO {
  id: string;
  trackUri: string;
  trackName: string | null;
  artistName: string | null;
  note: string;
  bookmarks: TrackBookmarkJson[];
  version: number;
  updatedAt: string;
}

export interface SyncPullResponseDTO {
  notModified: boolean;
  state: CloudSyncStateDTO;
  trackNotes: TrackNoteDTO[];
}

function toStateDTO(row: UserSyncStateRow | null, fallbackNow: Date): CloudSyncStateDTO {
  if (!row) {
    return {
      version: 0,
      preferences: {},
      deviceAliases: {},
      playlistGroups: [],
      pinnedPlaylistIds: [],
      updatedAt: fallbackNow.toISOString(),
    };
  }
  return {
    version: row.version,
    preferences: row.preferences ?? {},
    deviceAliases: row.deviceAliases ?? {},
    playlistGroups: row.playlistGroups ?? [],
    pinnedPlaylistIds: row.pinnedPlaylistIds ?? [],
    updatedAt: row.updatedAt.toISOString(),
  };
}

function toNoteDTO(row: TrackNoteRow): TrackNoteDTO {
  return {
    id: row.id,
    trackUri: row.trackUri,
    trackName: row.trackName,
    artistName: row.artistName,
    note: row.note,
    bookmarks: row.bookmarks ?? [],
    version: row.version,
    updatedAt: row.updatedAt.toISOString(),
  };
}

export class SyncService {
  private readonly now: () => Date;

  constructor(
    private readonly repository: SyncRepository,
    now?: () => Date
  ) {
    this.now = now ?? (() => new Date());
  }

  async pullState(
    userId: string,
    options: { sinceVersion?: number; since?: Date | null }
  ): Promise<SyncPullResponseDTO> {
    const [existing, notes] = await Promise.all([
      this.repository.getSyncState(userId),
      this.repository.listTrackNotes(userId, options.since ?? null),
    ]);

    const stateDto = toStateDTO(existing, this.now());
    const notModified =
      options.sinceVersion !== undefined &&
      stateDto.version <= options.sinceVersion &&
      notes.length === 0;

    return {
      notModified,
      state: stateDto,
      trackNotes: notes.map(toNoteDTO),
    };
  }

  async updateState(
    userId: string,
    patch: {
      baseVersion?: number;
      preferences?: SyncPreferencesJson;
      deviceAliases?: Record<string, string>;
      playlistGroups?: PlaylistGroupJson[];
      pinnedPlaylistIds?: string[];
    }
  ): Promise<CloudSyncStateDTO> {
    const existing = await this.repository.getSyncState(userId);
    const currentVersion = existing?.version ?? 0;

    if (patch.baseVersion !== undefined && patch.baseVersion !== currentVersion) {
      throw new AppError(
        409,
        'SYNC_VERSION_CONFLICT',
        `Sync state conflict: expected version ${patch.baseVersion}, current version is ${currentVersion}.`,
        { currentState: toStateDTO(existing, this.now()) }
      );
    }

    const mergedPreferences: SyncPreferencesJson = {
      ...(existing?.preferences ?? {}),
      ...(patch.preferences ?? {}),
    };

    const nextDeviceAliases =
      patch.deviceAliases !== undefined
        ? Object.fromEntries(
            Object.entries(patch.deviceAliases)
              .map(([k, v]) => [k.trim(), v.trim()] as const)
              .filter(([k, v]) => k.length > 0 && v.length > 0)
          )
        : existing?.deviceAliases ?? {};

    const nextPlaylistGroups =
      patch.playlistGroups !== undefined
        ? patch.playlistGroups.map((g, index) => ({
            id: g.id.trim(),
            name: g.name.trim(),
            playlistIds: Array.from(new Set(g.playlistIds.map((id) => id.trim()).filter(Boolean))),
            pinned: Boolean(g.pinned),
            order: Number.isFinite(g.order) ? g.order : index,
          }))
        : existing?.playlistGroups ?? [];

    const nextPinnedIds =
      patch.pinnedPlaylistIds !== undefined
        ? Array.from(new Set(patch.pinnedPlaylistIds.map((id) => id.trim()).filter(Boolean)))
        : existing?.pinnedPlaylistIds ?? [];

    const saved = await this.repository.saveSyncState({
      userId,
      version: currentVersion + 1,
      preferences: mergedPreferences,
      deviceAliases: nextDeviceAliases,
      playlistGroups: nextPlaylistGroups,
      pinnedPlaylistIds: nextPinnedIds,
      updatedAt: this.now(),
    });

    return toStateDTO(saved, this.now());
  }

  async listNotes(userId: string, trackUri?: string): Promise<TrackNoteDTO[]> {
    if (trackUri) {
      const single = await this.repository.findTrackNote(userId, trackUri.trim());
      return single ? [toNoteDTO(single)] : [];
    }
    const rows = await this.repository.listTrackNotes(userId);
    return rows.map(toNoteDTO);
  }

  async upsertNote(
    userId: string,
    input: {
      trackUri: string;
      trackName?: string | null;
      artistName?: string | null;
      note: string;
      bookmarks: TrackBookmarkJson[];
    }
  ): Promise<TrackNoteDTO> {
    const saved = await this.repository.upsertTrackNote({
      userId,
      trackUri: input.trackUri.trim(),
      trackName: input.trackName?.trim() || null,
      artistName: input.artistName?.trim() || null,
      note: input.note.trim(),
      bookmarks: input.bookmarks
        .map((b) => ({
          id: b.id.trim(),
          positionMs: Math.max(0, Math.round(b.positionMs)),
          label: b.label.trim(),
          createdAt: b.createdAt,
        }))
        .sort((a, b) => a.positionMs - b.positionMs),
      updatedAt: this.now(),
    });
    return toNoteDTO(saved);
  }

  async deleteNote(userId: string, trackUri: string): Promise<boolean> {
    return this.repository.deleteTrackNote(userId, trackUri.trim());
  }
}
