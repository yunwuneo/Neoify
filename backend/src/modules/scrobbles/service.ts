import type { ScrobbleRow } from '../../db/schema.js';
import type { CreateScrobbleInput, ScrobbleRepository } from './repository.js';

export type StatsPeriod = 'day' | 'week' | 'month' | 'year' | 'all';

export interface ScrobbleUploadItem {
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
  startedAt: string;
  playedAt: string;
  deviceName?: string | null;
}

export interface ScrobbleBatchUploadResultDTO {
  accepted: number;
  inserted: number;
  duplicates: number;
}

export interface ListeningHeatmapDayDTO {
  date: string;
  playCount: number;
  listenedMs: number;
}

export interface TopTrackStatDTO {
  trackUri: string;
  trackName: string;
  artistName: string;
  artistId: string | null;
  albumName: string | null;
  albumId: string | null;
  artworkUrl: string | null;
  playCount: number;
  totalListenedMs: number;
  firstDiscoveredAt: string;
  lastPlayedAt: string;
}

export interface TopArtistStatDTO {
  artistName: string;
  artistId: string | null;
  artworkUrl: string | null;
  playCount: number;
  totalListenedMs: number;
  uniqueTracks: number;
  firstDiscoveredAt: string;
}

export interface TopAlbumStatDTO {
  albumName: string;
  albumId: string | null;
  artistName: string;
  artworkUrl: string | null;
  playCount: number;
  totalListenedMs: number;
  firstDiscoveredAt: string;
}

export interface ListeningStatsSummaryDTO {
  totalPlays: number;
  totalListenedMs: number;
  uniqueTracks: number;
  uniqueArtists: number;
  uniqueAlbums: number;
  activeDays: number;
  currentStreakDays: number;
}

export interface ListeningStatsResponseDTO {
  period: StatsPeriod;
  rangeStart: string | null;
  rangeEnd: string;
  summary: ListeningStatsSummaryDTO;
  heatmap: ListeningHeatmapDayDTO[];
  topTracks: TopTrackStatDTO[];
  topArtists: TopArtistStatDTO[];
  topAlbums: TopAlbumStatDTO[];
}

export interface RecentScrobbleItemDTO {
  id: string;
  trackUri: string;
  trackName: string;
  artistName: string;
  artistId: string | null;
  albumName: string | null;
  albumId: string | null;
  artworkUrl: string | null;
  durationMs: number;
  listenedMs: number;
  startedAt: string;
  playedAt: string;
  deviceName: string | null;
  totalPlayCount: number;
  firstDiscoveredAt: string;
}

export interface TrackListeningStatDTO {
  trackUri: string;
  playCount: number;
  totalListenedMs: number;
  firstDiscoveredAt: string | null;
  lastPlayedAt: string | null;
}

function toLocalDateKey(date: Date, tzOffsetMinutes: number): string {
  const shifted = new Date(date.getTime() + tzOffsetMinutes * 60_000);
  const year = shifted.getUTCFullYear();
  const month = String(shifted.getUTCMonth() + 1).padStart(2, '0');
  const day = String(shifted.getUTCDate()).padStart(2, '0');
  return `${year}-${month}-${day}`;
}

function addDaysToDateKey(dateKey: string, deltaDays: number): string {
  const parts = dateKey.split('-').map(Number);
  const year = parts[0] ?? 1970;
  const month = parts[1] ?? 1;
  const day = parts[2] ?? 1;
  const utc = new Date(Date.UTC(year, month - 1, day + deltaDays));
  const y = utc.getUTCFullYear();
  const m = String(utc.getUTCMonth() + 1).padStart(2, '0');
  const d = String(utc.getUTCDate()).padStart(2, '0');
  return `${y}-${m}-${d}`;
}

function computeRangeStart(period: StatsPeriod, now: Date, tzOffsetMinutes: number): Date | null {
  if (period === 'all') return null;

  const shiftedNow = new Date(now.getTime() + tzOffsetMinutes * 60_000);
  const startOfTodayUtc = Date.UTC(
    shiftedNow.getUTCFullYear(),
    shiftedNow.getUTCMonth(),
    shiftedNow.getUTCDate()
  );
  const startOfTodayRealMs = startOfTodayUtc - tzOffsetMinutes * 60_000;

  switch (period) {
    case 'day':
      return new Date(startOfTodayRealMs);
    case 'week':
      return new Date(startOfTodayRealMs - 6 * 24 * 60 * 60 * 1000);
    case 'month':
      return new Date(startOfTodayRealMs - 29 * 24 * 60 * 60 * 1000);
    case 'year':
      return new Date(startOfTodayRealMs - 364 * 24 * 60 * 60 * 1000);
  }
}

export class ScrobbleService {
  private readonly now: () => Date;

  constructor(
    private readonly repository: ScrobbleRepository,
    now?: () => Date
  ) {
    this.now = now ?? (() => new Date());
  }

  async recordBatch(
    userId: string,
    items: ScrobbleUploadItem[]
  ): Promise<ScrobbleBatchUploadResultDTO> {
    const inputs: CreateScrobbleInput[] = items.map((item) => ({
      userId,
      idempotencyKey: item.idempotencyKey.trim(),
      trackUri: item.trackUri.trim(),
      trackName: item.trackName.trim(),
      artistName: item.artistName.trim(),
      artistId: item.artistId?.trim() || null,
      albumName: item.albumName?.trim() || null,
      albumId: item.albumId?.trim() || null,
      artworkUrl: item.artworkUrl?.trim() || null,
      durationMs: Math.max(0, Math.round(item.durationMs)),
      listenedMs: Math.max(0, Math.round(item.listenedMs)),
      startedAt: new Date(item.startedAt),
      playedAt: new Date(item.playedAt),
      deviceName: item.deviceName?.trim() || null,
    }));

    const { inserted } = await this.repository.insertManyIdempotent(inputs);
    return {
      accepted: inputs.length,
      inserted,
      duplicates: Math.max(0, inputs.length - inserted),
    };
  }

  async getRecent(userId: string, limit: number): Promise<RecentScrobbleItemDTO[]> {
    const allRows = await this.repository.listAllByUser(userId);
    const trackMeta = this.buildGlobalTrackMetadata(allRows);
    const recent = allRows.slice(0, limit);

    return recent.map((row) => {
      const meta = trackMeta.get(row.trackUri);
      return {
        id: row.id,
        trackUri: row.trackUri,
        trackName: row.trackName,
        artistName: row.artistName,
        artistId: row.artistId,
        albumName: row.albumName,
        albumId: row.albumId,
        artworkUrl: row.artworkUrl,
        durationMs: row.durationMs,
        listenedMs: row.listenedMs,
        startedAt: row.startedAt.toISOString(),
        playedAt: row.playedAt.toISOString(),
        deviceName: row.deviceName,
        totalPlayCount: meta?.playCount ?? 1,
        firstDiscoveredAt: (meta?.firstDiscoveredAt ?? row.playedAt).toISOString(),
      };
    });
  }

  async getTrackStats(userId: string, trackUri: string): Promise<TrackListeningStatDTO> {
    const rows = await this.repository.listByUserAndTrack(userId, trackUri.trim());
    if (rows.length === 0) {
      return {
        trackUri: trackUri.trim(),
        playCount: 0,
        totalListenedMs: 0,
        firstDiscoveredAt: null,
        lastPlayedAt: null,
      };
    }

    let totalListenedMs = 0;
    let earliest = rows[0]!.playedAt;
    let latest = rows[0]!.playedAt;

    for (const row of rows) {
      totalListenedMs += row.listenedMs;
      if (row.playedAt.getTime() < earliest.getTime()) earliest = row.playedAt;
      if (row.playedAt.getTime() > latest.getTime()) latest = row.playedAt;
    }

    return {
      trackUri: trackUri.trim(),
      playCount: rows.length,
      totalListenedMs,
      firstDiscoveredAt: earliest.toISOString(),
      lastPlayedAt: latest.toISOString(),
    };
  }

  async getStats(
    userId: string,
    options: { period: StatsPeriod; tzOffsetMinutes: number; limit: number }
  ): Promise<ListeningStatsResponseDTO> {
    const currentNow = this.now();
    const rangeStart = computeRangeStart(options.period, currentNow, options.tzOffsetMinutes);
    const allRows = await this.repository.listAllByUser(userId);
    const globalTrackMeta = this.buildGlobalTrackMetadata(allRows);
    const globalArtistFirstSeen = new Map<string, Date>();
    const globalAlbumFirstSeen = new Map<string, Date>();

    for (const row of allRows) {
      const artistKey = row.artistName.trim().toLowerCase();
      const prevArtist = globalArtistFirstSeen.get(artistKey);
      if (!prevArtist || row.playedAt.getTime() < prevArtist.getTime()) {
        globalArtistFirstSeen.set(artistKey, row.playedAt);
      }

      if (row.albumName && row.albumName.trim().length > 0) {
        const albumKey = `${row.albumName.trim().toLowerCase()}::${artistKey}`;
        const prevAlbum = globalAlbumFirstSeen.get(albumKey);
        if (!prevAlbum || row.playedAt.getTime() < prevAlbum.getTime()) {
          globalAlbumFirstSeen.set(albumKey, row.playedAt);
        }
      }
    }

    const periodRows = rangeStart
      ? allRows.filter(
          (row) =>
            row.playedAt.getTime() >= rangeStart.getTime() &&
            row.playedAt.getTime() <= currentNow.getTime()
        )
      : allRows;

    let totalListenedMs = 0;
    const uniqueTrackSet = new Set<string>();
    const uniqueArtistSet = new Set<string>();
    const uniqueAlbumSet = new Set<string>();
    const heatmapMap = new Map<string, { playCount: number; listenedMs: number }>();

    const trackAgg = new Map<
      string,
      {
        row: ScrobbleRow;
        playCount: number;
        totalListenedMs: number;
        lastPlayedAt: Date;
      }
    >();

    const artistAgg = new Map<
      string,
      {
        artistName: string;
        artistId: string | null;
        artworkUrl: string | null;
        playCount: number;
        totalListenedMs: number;
        trackURIs: Set<string>;
      }
    >();

    const albumAgg = new Map<
      string,
      {
        albumName: string;
        albumId: string | null;
        artistName: string;
        artworkUrl: string | null;
        playCount: number;
        totalListenedMs: number;
      }
    >();

    for (const row of periodRows) {
      totalListenedMs += row.listenedMs;
      uniqueTrackSet.add(row.trackUri);

      const artistKey = row.artistName.trim().toLowerCase();
      uniqueArtistSet.add(artistKey);

      const dateKey = toLocalDateKey(row.playedAt, options.tzOffsetMinutes);
      const dayBucket = heatmapMap.get(dateKey) ?? { playCount: 0, listenedMs: 0 };
      dayBucket.playCount += 1;
      dayBucket.listenedMs += row.listenedMs;
      heatmapMap.set(dateKey, dayBucket);

      const existingTrack = trackAgg.get(row.trackUri);
      if (existingTrack) {
        existingTrack.playCount += 1;
        existingTrack.totalListenedMs += row.listenedMs;
        if (row.playedAt.getTime() > existingTrack.lastPlayedAt.getTime()) {
          existingTrack.lastPlayedAt = row.playedAt;
          existingTrack.row = row;
        }
      } else {
        trackAgg.set(row.trackUri, {
          row,
          playCount: 1,
          totalListenedMs: row.listenedMs,
          lastPlayedAt: row.playedAt,
        });
      }

      const existingArtist = artistAgg.get(artistKey);
      if (existingArtist) {
        existingArtist.playCount += 1;
        existingArtist.totalListenedMs += row.listenedMs;
        existingArtist.trackURIs.add(row.trackUri);
        if (!existingArtist.artworkUrl && row.artworkUrl) {
          existingArtist.artworkUrl = row.artworkUrl;
        }
        if (!existingArtist.artistId && row.artistId) {
          existingArtist.artistId = row.artistId;
        }
      } else {
        artistAgg.set(artistKey, {
          artistName: row.artistName,
          artistId: row.artistId,
          artworkUrl: row.artworkUrl,
          playCount: 1,
          totalListenedMs: row.listenedMs,
          trackURIs: new Set([row.trackUri]),
        });
      }

      if (row.albumName && row.albumName.trim().length > 0) {
        const albumKey = `${row.albumName.trim().toLowerCase()}::${artistKey}`;
        uniqueAlbumSet.add(albumKey);
        const existingAlbum = albumAgg.get(albumKey);
        if (existingAlbum) {
          existingAlbum.playCount += 1;
          existingAlbum.totalListenedMs += row.listenedMs;
          if (!existingAlbum.artworkUrl && row.artworkUrl) {
            existingAlbum.artworkUrl = row.artworkUrl;
          }
          if (!existingAlbum.albumId && row.albumId) {
            existingAlbum.albumId = row.albumId;
          }
        } else {
          albumAgg.set(albumKey, {
            albumName: row.albumName,
            albumId: row.albumId,
            artistName: row.artistName,
            artworkUrl: row.artworkUrl,
            playCount: 1,
            totalListenedMs: row.listenedMs,
          });
        }
      }
    }

    // Current listening streak across all history up to today
    const allActiveDates = new Set(
      allRows.map((row) => toLocalDateKey(row.playedAt, options.tzOffsetMinutes))
    );
    const todayKey = toLocalDateKey(currentNow, options.tzOffsetMinutes);
    const yesterdayKey = addDaysToDateKey(todayKey, -1);
    let currentStreakDays = 0;
    let cursor = allActiveDates.has(todayKey)
      ? todayKey
      : allActiveDates.has(yesterdayKey)
        ? yesterdayKey
        : null;
    while (cursor && allActiveDates.has(cursor)) {
      currentStreakDays += 1;
      cursor = addDaysToDateKey(cursor, -1);
    }

    const heatmap: ListeningHeatmapDayDTO[] = Array.from(heatmapMap.entries())
      .map(([date, bucket]) => ({
        date,
        playCount: bucket.playCount,
        listenedMs: bucket.listenedMs,
      }))
      .sort((a, b) => a.date.localeCompare(b.date));

    const topTracks: TopTrackStatDTO[] = Array.from(trackAgg.entries())
      .map(([trackUri, entry]) => {
        const globalMeta = globalTrackMeta.get(trackUri);
        return {
          trackUri,
          trackName: entry.row.trackName,
          artistName: entry.row.artistName,
          artistId: entry.row.artistId,
          albumName: entry.row.albumName,
          albumId: entry.row.albumId,
          artworkUrl: entry.row.artworkUrl,
          playCount: entry.playCount,
          totalListenedMs: entry.totalListenedMs,
          firstDiscoveredAt: (globalMeta?.firstDiscoveredAt ?? entry.lastPlayedAt).toISOString(),
          lastPlayedAt: entry.lastPlayedAt.toISOString(),
        };
      })
      .sort((a, b) => b.playCount - a.playCount || b.totalListenedMs - a.totalListenedMs)
      .slice(0, options.limit);

    const topArtists: TopArtistStatDTO[] = Array.from(artistAgg.entries())
      .map(([artistKey, entry]) => ({
        artistName: entry.artistName,
        artistId: entry.artistId,
        artworkUrl: entry.artworkUrl,
        playCount: entry.playCount,
        totalListenedMs: entry.totalListenedMs,
        uniqueTracks: entry.trackURIs.size,
        firstDiscoveredAt: (globalArtistFirstSeen.get(artistKey) ?? currentNow).toISOString(),
      }))
      .sort((a, b) => b.playCount - a.playCount || b.totalListenedMs - a.totalListenedMs)
      .slice(0, options.limit);

    const topAlbums: TopAlbumStatDTO[] = Array.from(albumAgg.entries())
      .map(([albumKey, entry]) => ({
        albumName: entry.albumName,
        albumId: entry.albumId,
        artistName: entry.artistName,
        artworkUrl: entry.artworkUrl,
        playCount: entry.playCount,
        totalListenedMs: entry.totalListenedMs,
        firstDiscoveredAt: (globalAlbumFirstSeen.get(albumKey) ?? currentNow).toISOString(),
      }))
      .sort((a, b) => b.playCount - a.playCount || b.totalListenedMs - a.totalListenedMs)
      .slice(0, options.limit);

    return {
      period: options.period,
      rangeStart: rangeStart ? rangeStart.toISOString() : null,
      rangeEnd: currentNow.toISOString(),
      summary: {
        totalPlays: periodRows.length,
        totalListenedMs,
        uniqueTracks: uniqueTrackSet.size,
        uniqueArtists: uniqueArtistSet.size,
        uniqueAlbums: uniqueAlbumSet.size,
        activeDays: heatmapMap.size,
        currentStreakDays,
      },
      heatmap,
      topTracks,
      topArtists,
      topAlbums,
    };
  }

  private buildGlobalTrackMetadata(
    rows: ScrobbleRow[]
  ): Map<string, { playCount: number; firstDiscoveredAt: Date }> {
    const map = new Map<string, { playCount: number; firstDiscoveredAt: Date }>();
    for (const row of rows) {
      const existing = map.get(row.trackUri);
      if (existing) {
        existing.playCount += 1;
        if (row.playedAt.getTime() < existing.firstDiscoveredAt.getTime()) {
          existing.firstDiscoveredAt = row.playedAt;
        }
      } else {
        map.set(row.trackUri, {
          playCount: 1,
          firstDiscoveredAt: row.playedAt,
        });
      }
    }
    return map;
  }
}
