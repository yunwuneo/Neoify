import type { LrclibFetcher } from './lrclib.js';
import type { LyricsRepository } from './repository.js';

export interface EnhancedLyricsResponseDTO {
  found: boolean;
  trackUri: string;
  trackName: string;
  artistName: string;
  albumName: string | null;
  durationSeconds: number | null;
  instrumental: boolean;
  syncedLyrics: string | null;
  plainLyrics: string | null;
  bilingualLyrics: string | null;
  offsetMs: number;
  source: string;
  hasUserOverride: boolean;
  cacheHit: boolean;
}

export interface UserLyricsOverrideDTO {
  trackUri: string;
  offsetMs: number;
  customSyncedLyrics: string | null;
  customPlainLyrics: string | null;
  bilingualLyrics: string | null;
  updatedAt: string;
}

export function makeLyricsCacheKey(
  trackName: string,
  artistName: string,
  durationSeconds?: number | null
): string {
  const normTrack = trackName.trim().toLowerCase();
  const normArtist = artistName.trim().toLowerCase();
  // Bucket duration to nearest 2 seconds to maximize safe cache hits across releases.
  const bucket =
    durationSeconds && durationSeconds > 0 ? Math.round(durationSeconds / 2) * 2 : 0;
  return `${normTrack}::${normArtist}::${bucket}`;
}

export class LyricsCenterService {
  private readonly now: () => Date;

  constructor(
    private readonly repository: LyricsRepository,
    private readonly fetcher: LrclibFetcher,
    now?: () => Date
  ) {
    this.now = now ?? (() => new Date());
  }

  async resolveLyrics(
    userId: string,
    query: {
      trackUri: string;
      trackName: string;
      artistName: string;
      albumName?: string | null;
      durationSeconds?: number | null;
      forceRefresh?: boolean;
    }
  ): Promise<EnhancedLyricsResponseDTO> {
    const cleanTrackUri = query.trackUri.trim();
    const cleanTrackName = query.trackName.trim();
    const cleanArtistName = query.artistName.trim();
    const cacheKey = makeLyricsCacheKey(cleanTrackName, cleanArtistName, query.durationSeconds);

    const [override, cachedRow] = await Promise.all([
      this.repository.findUserOverride(userId, cleanTrackUri),
      query.forceRefresh ? Promise.resolve(null) : this.repository.findCachedByKey(cacheKey),
    ]);

    let baseLyrics = cachedRow;
    let cacheHit = Boolean(cachedRow);

    if (!baseLyrics) {
      const fetched = await this.fetcher.fetch({
        trackName: cleanTrackName,
        artistName: cleanArtistName,
        albumName: query.albumName,
        durationSeconds: query.durationSeconds,
      });

      if (fetched) {
        baseLyrics = await this.repository.saveCached({
          cacheKey,
          trackUri: cleanTrackUri,
          trackName: fetched.trackName,
          artistName: fetched.artistName,
          albumName: fetched.albumName,
          durationSeconds: fetched.durationSeconds,
          instrumental: fetched.instrumental,
          syncedLyrics: fetched.syncedLyrics,
          plainLyrics: fetched.plainLyrics,
          source: 'lrclib',
          fetchedAt: this.now(),
        });
      }
      cacheHit = false;
    }

    const syncedLyrics = override?.customSyncedLyrics ?? baseLyrics?.syncedLyrics ?? null;
    const plainLyrics = override?.customPlainLyrics ?? baseLyrics?.plainLyrics ?? null;
    const bilingualLyrics = override?.bilingualLyrics ?? null;
    const offsetMs = override?.offsetMs ?? 0;
    const instrumental = Boolean(baseLyrics?.instrumental && !override?.customSyncedLyrics && !override?.customPlainLyrics);
    const hasContent = Boolean(
      instrumental || syncedLyrics?.trim() || plainLyrics?.trim() || bilingualLyrics?.trim()
    );

    const source =
      override?.customSyncedLyrics || override?.customPlainLyrics
        ? 'custom'
        : baseLyrics?.source ?? 'none';

    return {
      found: hasContent,
      trackUri: cleanTrackUri,
      trackName: baseLyrics?.trackName ?? cleanTrackName,
      artistName: baseLyrics?.artistName ?? cleanArtistName,
      albumName: baseLyrics?.albumName ?? query.albumName ?? null,
      durationSeconds: baseLyrics?.durationSeconds ?? query.durationSeconds ?? null,
      instrumental,
      syncedLyrics,
      plainLyrics,
      bilingualLyrics,
      offsetMs,
      source,
      hasUserOverride: Boolean(override),
      cacheHit,
    };
  }

  async upsertOverride(
    userId: string,
    input: {
      trackUri: string;
      offsetMs: number;
      customSyncedLyrics?: string | null;
      customPlainLyrics?: string | null;
      bilingualLyrics?: string | null;
    }
  ): Promise<UserLyricsOverrideDTO> {
    const saved = await this.repository.upsertUserOverride({
      userId,
      trackUri: input.trackUri.trim(),
      offsetMs: Math.max(-30_000, Math.min(30_000, Math.round(input.offsetMs))),
      customSyncedLyrics: input.customSyncedLyrics?.trim() ? input.customSyncedLyrics : null,
      customPlainLyrics: input.customPlainLyrics?.trim() ? input.customPlainLyrics : null,
      bilingualLyrics: input.bilingualLyrics?.trim() ? input.bilingualLyrics : null,
      updatedAt: this.now(),
    });

    return {
      trackUri: saved.trackUri,
      offsetMs: saved.offsetMs,
      customSyncedLyrics: saved.customSyncedLyrics,
      customPlainLyrics: saved.customPlainLyrics,
      bilingualLyrics: saved.bilingualLyrics,
      updatedAt: saved.updatedAt.toISOString(),
    };
  }

  async deleteOverride(userId: string, trackUri: string): Promise<boolean> {
    return this.repository.deleteUserOverride(userId, trackUri.trim());
  }
}
