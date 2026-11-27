import { createHash } from 'node:crypto';
import type { PlaylistSnapshotItemRow, PlaylistSnapshotRow } from '../../db/schema.js';
import { AppError } from '../../middleware/error-handler.js';
import type { SnapshotRepository } from './repository.js';

export interface SnapshotTrackPayload {
  trackUri: string;
  trackName: string;
  artistName: string;
  albumName?: string | null;
  durationMs?: number | null;
  artworkUrl?: string | null;
  isAvailable?: boolean;
  addedAt?: string | null;
}

export interface CreatePlaylistSnapshotRequest {
  playlistName: string;
  playlistDescription?: string | null;
  artworkUrl?: string | null;
  spotifySnapshotId?: string | null;
  note?: string | null;
  force?: boolean;
  items: SnapshotTrackPayload[];
}

export interface PlaylistSnapshotSummaryDTO {
  id: string;
  spotifyPlaylistId: string;
  playlistName: string;
  playlistDescription: string | null;
  artworkUrl: string | null;
  spotifySnapshotId: string | null;
  contentHash: string;
  version: number;
  trackCount: number;
  note: string | null;
  createdAt: string;
}

export interface PlaylistSnapshotItemDTO {
  position: number;
  trackUri: string;
  trackName: string;
  artistName: string;
  albumName: string | null;
  durationMs: number | null;
  artworkUrl: string | null;
  isAvailable: boolean;
  addedAt: string | null;
}

export interface PlaylistSnapshotDetailDTO extends PlaylistSnapshotSummaryDTO {
  items: PlaylistSnapshotItemDTO[];
}

export interface PlaylistSnapshotOverviewDTO {
  spotifyPlaylistId: string;
  playlistName: string;
  artworkUrl: string | null;
  latestSnapshotId: string;
  latestVersion: number;
  snapshotCount: number;
  latestTrackCount: number;
  latestContentHash: string;
  lastSnapshotAt: string;
}

export interface PlaylistSnapshotCreateResultDTO {
  created: boolean;
  deduplicated: boolean;
  snapshot: PlaylistSnapshotSummaryDTO;
}

export interface PlaylistSnapshotDiffEntryDTO {
  trackUri: string;
  trackName: string;
  artistName: string;
  albumName: string | null;
  durationMs: number | null;
  artworkUrl: string | null;
  fromPosition: number | null;
  toPosition: number | null;
  reason?: string;
}

export interface PlaylistSnapshotDiffDTO {
  spotifyPlaylistId: string;
  fromSnapshot: PlaylistSnapshotSummaryDTO;
  toSnapshot: PlaylistSnapshotSummaryDTO;
  summary: {
    fromTrackCount: number;
    toTrackCount: number;
    addedCount: number;
    removedCount: number;
    suspectedUnavailableCount: number;
    unchangedCount: number;
  };
  added: PlaylistSnapshotDiffEntryDTO[];
  removed: PlaylistSnapshotDiffEntryDTO[];
  suspectedUnavailable: PlaylistSnapshotDiffEntryDTO[];
}

export function computePlaylistContentHash(items: SnapshotTrackPayload[]): string {
  const canonical = items
    .map((item) => {
      const available = item.isAvailable ?? true ? '1' : '0';
      return `${item.trackUri.trim()}|${item.trackName.trim()}|${item.artistName.trim()}|${available}`;
    })
    .join('\n');
  return createHash('sha256').update(canonical).digest('hex');
}

function toSummaryDTO(row: PlaylistSnapshotRow): PlaylistSnapshotSummaryDTO {
  return {
    id: row.id,
    spotifyPlaylistId: row.spotifyPlaylistId,
    playlistName: row.playlistName,
    playlistDescription: row.playlistDescription,
    artworkUrl: row.artworkUrl,
    spotifySnapshotId: row.spotifySnapshotId,
    contentHash: row.contentHash,
    version: row.version,
    trackCount: row.trackCount,
    note: row.note,
    createdAt: row.createdAt.toISOString(),
  };
}

function toItemDTO(row: PlaylistSnapshotItemRow): PlaylistSnapshotItemDTO {
  return {
    position: row.position,
    trackUri: row.trackUri,
    trackName: row.trackName,
    artistName: row.artistName,
    albumName: row.albumName,
    durationMs: row.durationMs,
    artworkUrl: row.artworkUrl,
    isAvailable: row.isAvailable,
    addedAt: row.addedAt ? row.addedAt.toISOString() : null,
  };
}

function formatDurationMMSS(durationMs: number | null): string {
  if (!durationMs || durationMs <= 0) return '--:--';
  const totalSeconds = Math.floor(durationMs / 1000);
  const minutes = Math.floor(totalSeconds / 60);
  const seconds = totalSeconds % 60;
  return `${minutes}:${String(seconds).padStart(2, '0')}`;
}

function isPlaceholderUnavailableTrack(item: {
  trackUri: string;
  trackName: string;
  isAvailable: boolean;
}): boolean {
  if (!item.isAvailable) return true;
  const trimmedName = item.trackName.trim().toLowerCase();
  if (trimmedName.length === 0 || trimmedName === 'unavailable' || trimmedName === 'unknown track') {
    return true;
  }
  return item.trackUri.startsWith('spotify:local:') && trimmedName.length === 0;
}

export class SnapshotService {
  constructor(private readonly repository: SnapshotRepository) {}

  async createIncrementalSnapshot(
    userId: string,
    spotifyPlaylistId: string,
    input: CreatePlaylistSnapshotRequest
  ): Promise<PlaylistSnapshotCreateResultDTO> {
    const cleanPlaylistId = spotifyPlaylistId.trim();
    const contentHash = computePlaylistContentHash(input.items);
    const latest = await this.repository.findLatestByPlaylist(userId, cleanPlaylistId);

    if (latest && latest.contentHash === contentHash && !input.force) {
      return {
        created: false,
        deduplicated: true,
        snapshot: toSummaryDTO(latest),
      };
    }

    const nextVersion = latest ? latest.version + 1 : 1;
    const created = await this.repository.createSnapshot({
      userId,
      spotifyPlaylistId: cleanPlaylistId,
      playlistName: input.playlistName.trim(),
      playlistDescription: input.playlistDescription?.trim() || null,
      artworkUrl: input.artworkUrl?.trim() || null,
      spotifySnapshotId: input.spotifySnapshotId?.trim() || null,
      contentHash,
      version: nextVersion,
      trackCount: input.items.length,
      note: input.note?.trim() || null,
      items: input.items.map((item, index) => ({
        position: index,
        trackUri: item.trackUri.trim(),
        trackName: item.trackName.trim(),
        artistName: item.artistName.trim(),
        albumName: item.albumName?.trim() || null,
        durationMs: item.durationMs ?? null,
        artworkUrl: item.artworkUrl?.trim() || null,
        isAvailable: item.isAvailable ?? true,
        addedAt: item.addedAt ? new Date(item.addedAt) : null,
      })),
    });

    return {
      created: true,
      deduplicated: false,
      snapshot: toSummaryDTO(created),
    };
  }

  async listOverviews(userId: string): Promise<PlaylistSnapshotOverviewDTO[]> {
    const rows = await this.repository.listAllSnapshotsByUser(userId);
    const grouped = new Map<
      string,
      { latest: PlaylistSnapshotRow; count: number }
    >();

    for (const row of rows) {
      const existing = grouped.get(row.spotifyPlaylistId);
      if (!existing) {
        grouped.set(row.spotifyPlaylistId, { latest: row, count: 1 });
      } else {
        existing.count += 1;
        if (row.version > existing.latest.version) {
          existing.latest = row;
        }
      }
    }

    return Array.from(grouped.values())
      .map(({ latest, count }) => ({
        spotifyPlaylistId: latest.spotifyPlaylistId,
        playlistName: latest.playlistName,
        artworkUrl: latest.artworkUrl,
        latestSnapshotId: latest.id,
        latestVersion: latest.version,
        snapshotCount: count,
        latestTrackCount: latest.trackCount,
        latestContentHash: latest.contentHash,
        lastSnapshotAt: latest.createdAt.toISOString(),
      }))
      .sort((a, b) => b.lastSnapshotAt.localeCompare(a.lastSnapshotAt));
  }

  async listByPlaylist(
    userId: string,
    spotifyPlaylistId: string
  ): Promise<PlaylistSnapshotSummaryDTO[]> {
    const rows = await this.repository.listSnapshotsByPlaylist(userId, spotifyPlaylistId.trim());
    return rows.map(toSummaryDTO);
  }

  async getSnapshotDetail(
    userId: string,
    spotifyPlaylistId: string,
    snapshotId: string
  ): Promise<PlaylistSnapshotDetailDTO> {
    const found = await this.repository.findSnapshotWithItems(
      userId,
      spotifyPlaylistId.trim(),
      snapshotId
    );
    if (!found) {
      throw new AppError(404, 'SNAPSHOT_NOT_FOUND', 'Playlist snapshot not found.');
    }

    return {
      ...toSummaryDTO(found.snapshot),
      items: found.items.map(toItemDTO),
    };
  }

  async diffSnapshots(
    userId: string,
    spotifyPlaylistId: string,
    fromSnapshotId: string,
    toSnapshotId: string
  ): Promise<PlaylistSnapshotDiffDTO> {
    const cleanPlaylistId = spotifyPlaylistId.trim();
    const [fromData, toData] = await Promise.all([
      this.repository.findSnapshotWithItems(userId, cleanPlaylistId, fromSnapshotId),
      this.repository.findSnapshotWithItems(userId, cleanPlaylistId, toSnapshotId),
    ]);

    if (!fromData || !toData) {
      throw new AppError(404, 'SNAPSHOT_NOT_FOUND', 'One or both snapshots could not be found.');
    }

    // Track multiset counts by URI so duplicate tracks in a playlist are diffed accurately.
    const fromQueues = new Map<string, PlaylistSnapshotItemRow[]>();
    for (const item of fromData.items) {
      const queue = fromQueues.get(item.trackUri) ?? [];
      queue.push(item);
      fromQueues.set(item.trackUri, queue);
    }

    const added: PlaylistSnapshotDiffEntryDTO[] = [];
    const suspectedUnavailable: PlaylistSnapshotDiffEntryDTO[] = [];
    const suspectedURIs = new Set<string>();
    let unchangedCount = 0;

    const toByNameArtist = new Map<string, PlaylistSnapshotItemRow[]>();
    for (const item of toData.items) {
      const nameKey = `${item.trackName.trim().toLowerCase()}::${item.artistName.trim().toLowerCase()}`;
      const list = toByNameArtist.get(nameKey) ?? [];
      list.push(item);
      toByNameArtist.set(nameKey, list);
    }

    for (const toItem of toData.items) {
      const matchingQueue = fromQueues.get(toItem.trackUri);
      const matchedFrom = matchingQueue && matchingQueue.length > 0 ? matchingQueue.shift()! : null;

      if (matchedFrom) {
        if (matchedFrom.isAvailable && isPlaceholderUnavailableTrack(toItem)) {
          suspectedUnavailable.push({
            trackUri: toItem.trackUri,
            trackName: matchedFrom.trackName || toItem.trackName,
            artistName: matchedFrom.artistName || toItem.artistName,
            albumName: matchedFrom.albumName ?? toItem.albumName,
            durationMs: matchedFrom.durationMs ?? toItem.durationMs,
            artworkUrl: matchedFrom.artworkUrl ?? toItem.artworkUrl,
            fromPosition: matchedFrom.position,
            toPosition: toItem.position,
            reason: '曲目在 Spotify 中变为不可播放（疑似版权下架）',
          });
          suspectedURIs.add(toItem.trackUri);
        } else {
          unchangedCount += 1;
        }
      } else {
        if (isPlaceholderUnavailableTrack(toItem)) {
          suspectedUnavailable.push({
            trackUri: toItem.trackUri,
            trackName: toItem.trackName,
            artistName: toItem.artistName,
            albumName: toItem.albumName,
            durationMs: toItem.durationMs,
            artworkUrl: toItem.artworkUrl,
            fromPosition: null,
            toPosition: toItem.position,
            reason: '新版本中该曲目标记为不可用',
          });
          suspectedURIs.add(toItem.trackUri);
        } else {
          added.push({
            trackUri: toItem.trackUri,
            trackName: toItem.trackName,
            artistName: toItem.artistName,
            albumName: toItem.albumName,
            durationMs: toItem.durationMs,
            artworkUrl: toItem.artworkUrl,
            fromPosition: null,
            toPosition: toItem.position,
          });
        }
      }
    }

    const removed: PlaylistSnapshotDiffEntryDTO[] = [];
    for (const remainingQueue of fromQueues.values()) {
      for (const fromItem of remainingQueue) {
        const nameKey = `${fromItem.trackName.trim().toLowerCase()}::${fromItem.artistName.trim().toLowerCase()}`;
        const sameTitleInTarget = toByNameArtist.get(nameKey);
        const becameUnavailableVariant = sameTitleInTarget?.find((candidate) => !candidate.isAvailable);

        if (becameUnavailableVariant && !suspectedURIs.has(fromItem.trackUri)) {
          suspectedUnavailable.push({
            trackUri: fromItem.trackUri,
            trackName: fromItem.trackName,
            artistName: fromItem.artistName,
            albumName: fromItem.albumName,
            durationMs: fromItem.durationMs,
            artworkUrl: fromItem.artworkUrl,
            fromPosition: fromItem.position,
            toPosition: becameUnavailableVariant.position,
            reason: '原 URI 消失且同名曲目处于不可用状态（疑似下架/重新发行）',
          });
        } else {
          removed.push({
            trackUri: fromItem.trackUri,
            trackName: fromItem.trackName,
            artistName: fromItem.artistName,
            albumName: fromItem.albumName,
            durationMs: fromItem.durationMs,
            artworkUrl: fromItem.artworkUrl,
            fromPosition: fromItem.position,
            toPosition: null,
          });
        }
      }
    }

    removed.sort((a, b) => (a.fromPosition ?? 0) - (b.fromPosition ?? 0));
    added.sort((a, b) => (a.toPosition ?? 0) - (b.toPosition ?? 0));

    return {
      spotifyPlaylistId: cleanPlaylistId,
      fromSnapshot: toSummaryDTO(fromData.snapshot),
      toSnapshot: toSummaryDTO(toData.snapshot),
      summary: {
        fromTrackCount: fromData.items.length,
        toTrackCount: toData.items.length,
        addedCount: added.length,
        removedCount: removed.length,
        suspectedUnavailableCount: suspectedUnavailable.length,
        unchangedCount,
      },
      added,
      removed,
      suspectedUnavailable,
    };
  }

  async exportSnapshot(
    userId: string,
    spotifyPlaylistId: string,
    snapshotId: string,
    format: 'json' | 'markdown'
  ): Promise<{ filename: string; contentType: string; content: string }> {
    const detail = await this.getSnapshotDetail(userId, spotifyPlaylistId, snapshotId);
    const safeSlug = detail.playlistName
      .replace(/[^a-zA-Z0-9\u4e00-\u9fa5_-]+/g, '_')
      .replace(/^_+|_+$/g, '')
      .slice(0, 48) || detail.spotifyPlaylistId;

    if (format === 'json') {
      return {
        filename: `${safeSlug}-v${detail.version}.json`,
        contentType: 'application/json; charset=utf-8',
        content: JSON.stringify(detail, null, 2),
      };
    }

    const lines: string[] = [
      `# ${detail.playlistName}（快照 v${detail.version}）`,
      '',
      `- **Spotify Playlist ID**: \`${detail.spotifyPlaylistId}\``,
      `- **快照时间**: ${detail.createdAt}`,
      `- **曲目总数**: ${detail.trackCount}`,
      `- **内容哈希 (SHA-256)**: \`${detail.contentHash}\``,
    ];

    if (detail.playlistDescription) {
      lines.push(`- **歌单简介**: ${detail.playlistDescription}`);
    }
    if (detail.note) {
      lines.push(`- **备注**: ${detail.note}`);
    }

    lines.push(
      '',
      '| # | 曲目 | 艺人 | 专辑 | 时长 | 状态 | Spotify URI |',
      '| ---: | :--- | :--- | :--- | :---: | :---: | :--- |'
    );

    const escapeCell = (value: string) => value.replace(/\|/g, '\\|').replace(/\r?\n/g, ' ');

    for (const item of detail.items) {
      lines.push(
        `| ${item.position + 1} | ${escapeCell(item.trackName)} | ${escapeCell(item.artistName)} | ${escapeCell(item.albumName ?? '—')} | ${formatDurationMMSS(item.durationMs)} | ${item.isAvailable ? '可用' : '⚠️ 不可用'} | \`${item.trackUri}\` |`
      );
    }

    return {
      filename: `${safeSlug}-v${detail.version}.md`,
      contentType: 'text/markdown; charset=utf-8',
      content: `${lines.join('\n')}\n`,
    };
  }
}
