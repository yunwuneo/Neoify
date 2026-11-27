export interface LrclibResult {
  trackName: string;
  artistName: string;
  albumName: string | null;
  durationSeconds: number | null;
  instrumental: boolean;
  syncedLyrics: string | null;
  plainLyrics: string | null;
}

export interface LrclibQuery {
  trackName: string;
  artistName: string;
  albumName?: string | null;
  durationSeconds?: number | null;
}

export interface LrclibFetcher {
  fetch(query: LrclibQuery): Promise<LrclibResult | null>;
}

interface LrclibApiResponse {
  trackName?: string | null;
  artistName?: string | null;
  albumName?: string | null;
  duration?: number | null;
  instrumental?: boolean | null;
  syncedLyrics?: string | null;
  plainLyrics?: string | null;
}

export class RemoteLrclibFetcher implements LrclibFetcher {
  private readonly userAgent: string;

  constructor(userAgent = 'NeoifyBackend/0.3 (https://github.com/neo/neoify)') {
    this.userAgent = userAgent;
  }

  async fetch(query: LrclibQuery): Promise<LrclibResult | null> {
    const exact = await this.fetchExact(query);
    if (exact) return exact;
    return this.fetchBySearch(query);
  }

  private async fetchExact(query: LrclibQuery): Promise<LrclibResult | null> {
    const url = new URL('https://lrclib.net/api/get');
    url.searchParams.set('track_name', query.trackName);
    url.searchParams.set('artist_name', query.artistName);
    if (query.albumName) {
      url.searchParams.set('album_name', query.albumName);
    }
    if (query.durationSeconds && query.durationSeconds > 0) {
      url.searchParams.set('duration', String(Math.round(query.durationSeconds)));
    }

    try {
      const res = await fetch(url, {
        headers: {
          Accept: 'application/json',
          'User-Agent': this.userAgent,
        },
        signal: AbortSignal.timeout(8_000),
      });
      if (!res.ok) return null;
      const dto = (await res.json()) as LrclibApiResponse;
      return this.mapDto(dto, query);
    } catch {
      return null;
    }
  }

  private async fetchBySearch(query: LrclibQuery): Promise<LrclibResult | null> {
    const url = new URL('https://lrclib.net/api/search');
    url.searchParams.set('track_name', query.trackName);
    url.searchParams.set('artist_name', query.artistName);

    try {
      const res = await fetch(url, {
        headers: {
          Accept: 'application/json',
          'User-Agent': this.userAgent,
        },
        signal: AbortSignal.timeout(8_000),
      });
      if (!res.ok) return null;
      const candidates = (await res.json()) as LrclibApiResponse[];
      if (!Array.isArray(candidates) || candidates.length === 0) return null;

      const sorted = [...candidates].sort((a, b) => {
        const aSynced = Boolean(a.syncedLyrics?.trim());
        const bSynced = Boolean(b.syncedLyrics?.trim());
        if (aSynced !== bSynced) return aSynced ? -1 : 1;
        if (query.durationSeconds && a.duration && b.duration) {
          return (
            Math.abs(a.duration - query.durationSeconds) -
            Math.abs(b.duration - query.durationSeconds)
          );
        }
        return 0;
      });

      const best = sorted[0];
      return best ? this.mapDto(best, query) : null;
    } catch {
      return null;
    }
  }

  private mapDto(dto: LrclibApiResponse, fallback: LrclibQuery): LrclibResult {
    return {
      trackName: dto.trackName?.trim() || fallback.trackName,
      artistName: dto.artistName?.trim() || fallback.artistName,
      albumName: dto.albumName?.trim() || fallback.albumName || null,
      durationSeconds:
        typeof dto.duration === 'number' && Number.isFinite(dto.duration)
          ? Math.round(dto.duration)
          : fallback.durationSeconds ?? null,
      instrumental: Boolean(dto.instrumental),
      syncedLyrics: dto.syncedLyrics?.trim() ? dto.syncedLyrics : null,
      plainLyrics: dto.plainLyrics?.trim() ? dto.plainLyrics : null,
    };
  }
}
