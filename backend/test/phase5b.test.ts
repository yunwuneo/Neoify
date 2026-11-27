import { describe, expect, it } from 'vitest';
import { createApp } from '../src/app.js';
import type { AppConfig } from '../src/config.js';
import type { AppleIdentityVerifier } from '../src/modules/auth/apple.js';
import { InMemoryAuthRepository } from '../src/modules/auth/repository.js';
import { InMemoryScrobbleRepository } from '../src/modules/scrobbles/repository.js';
import { InMemorySnapshotRepository } from '../src/modules/snapshots/repository.js';

function makeTestConfig(): AppConfig {
  return {
    nodeEnv: 'test',
    port: 8787,
    databaseUrl: 'postgresql://neoify:neoify@localhost:5432/neoify',
    autoMigrate: false,
    jwtAccessSecret: 'test_super_secret_key_for_neoify_phase5b_unit_tests_67890',
    jwtIssuer: 'neoify-backend',
    jwtAudience: 'neoify-client',
    jwtAccessTtlSeconds: 900,
    refreshTokenTtlDays: 30,
    appleAllowedAudiences: ['com.neo.neoify.ios'],
    corsOrigins: ['*'],
    authRateLimitWindowMs: 60_000,
    authRateLimitMaxRequests: 100,
  };
}

const dummyAppleVerifier: AppleIdentityVerifier = {
  isConfigured: false,
  async verify() {
    throw new Error('Unused in Phase 5B tests');
  },
};

async function createAuthenticatedApp(fixedNow = new Date('2026-11-27T12:00:00.000Z')) {
  const app = createApp({
    config: makeTestConfig(),
    authRepository: new InMemoryAuthRepository(),
    scrobbleRepository: new InMemoryScrobbleRepository(),
    snapshotRepository: new InMemorySnapshotRepository(),
    appleVerifier: dummyAppleVerifier,
    now: () => fixedNow,
  });

  const regRes = await app.request('/v1/auth/register', {
    method: 'POST',
    headers: { 'Content-Type': 'application/json' },
    body: JSON.stringify({
      email: 'archive@neoify.local',
      password: 'StrongPassword123',
      displayName: 'Archive Tester',
    }),
  });
  const regJson = (await regRes.json()) as { tokens: { accessToken: string } };
  return { app, accessToken: regJson.tokens.accessToken };
}

describe('Phase 5B Scrobbles & Listening Archive', () => {
  it('records scrobbles idempotently and aggregates stats, heatmap, top lists, and first discovery', async () => {
    const { app, accessToken } = await createAuthenticatedApp(new Date('2026-11-27T12:00:00.000Z'));

    const batchPayload = {
      items: [
        {
          idempotencyKey: 'spotify:track:t1#1764000000',
          trackUri: 'spotify:track:t1',
          trackName: 'Midnight City',
          artistName: 'M83',
          artistId: 'artist-m83',
          albumName: "Hurry Up, We're Dreaming",
          albumId: 'album-1',
          durationMs: 243_000,
          listenedMs: 210_000,
          startedAt: '2026-11-25T08:00:00.000Z',
          playedAt: '2026-11-25T08:03:30.000Z',
          deviceName: 'MacBook Pro',
        },
        {
          idempotencyKey: 'spotify:track:t1#1764100000',
          trackUri: 'spotify:track:t1',
          trackName: 'Midnight City',
          artistName: 'M83',
          artistId: 'artist-m83',
          albumName: "Hurry Up, We're Dreaming",
          albumId: 'album-1',
          durationMs: 243_000,
          listenedMs: 180_000,
          startedAt: '2026-11-26T09:00:00.000Z',
          playedAt: '2026-11-26T09:03:00.000Z',
          deviceName: 'iPhone',
        },
        {
          idempotencyKey: 'spotify:track:t2#1764200000',
          trackUri: 'spotify:track:t2',
          trackName: 'Instant Crush',
          artistName: 'Daft Punk',
          artistId: 'artist-dp',
          albumName: 'Random Access Memories',
          albumId: 'album-2',
          durationMs: 337_000,
          listenedMs: 300_000,
          startedAt: '2026-11-27T07:00:00.000Z',
          playedAt: '2026-11-27T07:05:00.000Z',
          deviceName: 'MacBook Pro',
        },
      ],
    };

    const firstUpload = await app.request('/v1/scrobbles', {
      method: 'POST',
      headers: {
        'Content-Type': 'application/json',
        Authorization: `Bearer ${accessToken}`,
      },
      body: JSON.stringify(batchPayload),
    });
    expect(firstUpload.status).toBe(200);
    expect(await firstUpload.json()).toEqual({ accepted: 3, inserted: 3, duplicates: 0 });

    // Re-uploading the exact same batch must be 100% idempotent
    const secondUpload = await app.request('/v1/scrobbles', {
      method: 'POST',
      headers: {
        'Content-Type': 'application/json',
        Authorization: `Bearer ${accessToken}`,
      },
      body: JSON.stringify(batchPayload),
    });
    expect(secondUpload.status).toBe(200);
    expect(await secondUpload.json()).toEqual({ accepted: 3, inserted: 0, duplicates: 3 });

    // Query weekly stats with UTC+8 offset (+480m)
    const statsRes = await app.request('/v1/scrobbles/stats?period=week&tzOffsetMinutes=480', {
      headers: { Authorization: `Bearer ${accessToken}` },
    });
    expect(statsRes.status).toBe(200);
    const stats = (await statsRes.json()) as {
      summary: {
        totalPlays: number;
        totalListenedMs: number;
        uniqueTracks: number;
        uniqueArtists: number;
        activeDays: number;
        currentStreakDays: number;
      };
      heatmap: Array<{ date: string; playCount: number; listenedMs: number }>;
      topTracks: Array<{ trackUri: string; playCount: number; firstDiscoveredAt: string }>;
      topArtists: Array<{ artistName: string; playCount: number }>;
    };

    expect(stats.summary.totalPlays).toBe(3);
    expect(stats.summary.totalListenedMs).toBe(690_000);
    expect(stats.summary.uniqueTracks).toBe(2);
    expect(stats.summary.uniqueArtists).toBe(2);
    expect(stats.summary.activeDays).toBe(3);
    expect(stats.summary.currentStreakDays).toBe(3);
    expect(stats.heatmap.map((d) => d.date)).toEqual(['2026-11-25', '2026-11-26', '2026-11-27']);
    expect(stats.topTracks[0]?.trackUri).toBe('spotify:track:t1');
    expect(stats.topTracks[0]?.playCount).toBe(2);
    expect(stats.topTracks[0]?.firstDiscoveredAt).toBe('2026-11-25T08:03:30.000Z');
    expect(stats.topArtists[0]?.artistName).toBe('M83');

    // Single-track stat query
    const trackStatRes = await app.request(
      '/v1/scrobbles/tracks/stats?trackUri=spotify:track:t1',
      { headers: { Authorization: `Bearer ${accessToken}` } }
    );
    expect(trackStatRes.status).toBe(200);
    const trackStat = (await trackStatRes.json()) as {
      playCount: number;
      firstDiscoveredAt: string;
      totalListenedMs: number;
    };
    expect(trackStat.playCount).toBe(2);
    expect(trackStat.totalListenedMs).toBe(390_000);
    expect(trackStat.firstDiscoveredAt).toBe('2026-11-25T08:03:30.000Z');

    // Recent scrobbles include cumulative playCount
    const recentRes = await app.request('/v1/scrobbles/recent?limit=10', {
      headers: { Authorization: `Bearer ${accessToken}` },
    });
    expect(recentRes.status).toBe(200);
    const recentJson = (await recentRes.json()) as {
      items: Array<{ trackUri: string; totalPlayCount: number }>;
    };
    expect(recentJson.items).toHaveLength(3);
    expect(recentJson.items[0]?.trackUri).toBe('spotify:track:t2');
    expect(recentJson.items[1]?.totalPlayCount).toBe(2);
  });
});

describe('Phase 5B Playlist Snapshots, Diff & Export', () => {
  it('deduplicates unchanged snapshots, diffs added/removed/unavailable tracks, and exports JSON & Markdown', async () => {
    const { app, accessToken } = await createAuthenticatedApp();
    const playlistId = 'pl_favorites_2026';

    // v1 snapshot
    const v1Res = await app.request(`/v1/playlists/${playlistId}/snapshots`, {
      method: 'POST',
      headers: {
        'Content-Type': 'application/json',
        Authorization: `Bearer ${accessToken}`,
      },
      body: JSON.stringify({
        playlistName: '深夜写代码 BGM',
        playlistDescription: 'Focus & Synthwave',
        items: [
          {
            trackUri: 'spotify:track:keep',
            trackName: 'Nightcall',
            artistName: 'Kavinsky',
            albumName: 'OutRun',
            durationMs: 258_000,
            isAvailable: true,
          },
          {
            trackUri: 'spotify:track:removed',
            trackName: 'Old Favorite',
            artistName: 'Classic Band',
            durationMs: 200_000,
            isAvailable: true,
          },
          {
            trackUri: 'spotify:track:delisted',
            trackName: 'Vanishing Song',
            artistName: 'Indie Artist',
            durationMs: 215_000,
            isAvailable: true,
          },
        ],
      }),
    });
    expect(v1Res.status).toBe(201);
    const v1 = (await v1Res.json()) as {
      created: boolean;
      deduplicated: boolean;
      snapshot: { id: string; version: number; contentHash: string };
    };
    expect(v1.created).toBe(true);
    expect(v1.snapshot.version).toBe(1);

    // Uploading identical content deduplicates without creating v2
    const v1DupRes = await app.request(`/v1/playlists/${playlistId}/snapshots`, {
      method: 'POST',
      headers: {
        'Content-Type': 'application/json',
        Authorization: `Bearer ${accessToken}`,
      },
      body: JSON.stringify({
        playlistName: '深夜写代码 BGM',
        items: [
          {
            trackUri: 'spotify:track:keep',
            trackName: 'Nightcall',
            artistName: 'Kavinsky',
            albumName: 'OutRun',
            durationMs: 258_000,
            isAvailable: true,
          },
          {
            trackUri: 'spotify:track:removed',
            trackName: 'Old Favorite',
            artistName: 'Classic Band',
            durationMs: 200_000,
            isAvailable: true,
          },
          {
            trackUri: 'spotify:track:delisted',
            trackName: 'Vanishing Song',
            artistName: 'Indie Artist',
            durationMs: 215_000,
            isAvailable: true,
          },
        ],
      }),
    });
    expect(v1DupRes.status).toBe(200);
    const v1Dup = (await v1DupRes.json()) as { created: boolean; deduplicated: boolean; snapshot: { version: number } };
    expect(v1Dup.created).toBe(false);
    expect(v1Dup.deduplicated).toBe(true);
    expect(v1Dup.snapshot.version).toBe(1);

    // v2: 1 unchanged, 1 removed, 1 became unavailable, 1 added
    const v2Res = await app.request(`/v1/playlists/${playlistId}/snapshots`, {
      method: 'POST',
      headers: {
        'Content-Type': 'application/json',
        Authorization: `Bearer ${accessToken}`,
      },
      body: JSON.stringify({
        playlistName: '深夜写代码 BGM',
        note: '月度备份',
        items: [
          {
            trackUri: 'spotify:track:keep',
            trackName: 'Nightcall',
            artistName: 'Kavinsky',
            albumName: 'OutRun',
            durationMs: 258_000,
            isAvailable: true,
          },
          {
            trackUri: 'spotify:track:delisted',
            trackName: 'Vanishing Song',
            artistName: 'Indie Artist',
            durationMs: 215_000,
            isAvailable: false,
          },
          {
            trackUri: 'spotify:track:added',
            trackName: 'Resonance',
            artistName: 'HOME',
            albumName: 'Odyssey',
            durationMs: 212_000,
            isAvailable: true,
          },
        ],
      }),
    });
    expect(v2Res.status).toBe(201);
    const v2 = (await v2Res.json()) as { snapshot: { id: string; version: number } };
    expect(v2.snapshot.version).toBe(2);

    // Overview lists 1 playlist with 2 snapshots
    const overviewRes = await app.request('/v1/playlists/snapshots', {
      headers: { Authorization: `Bearer ${accessToken}` },
    });
    expect(overviewRes.status).toBe(200);
    const overview = (await overviewRes.json()) as {
      playlists: Array<{ spotifyPlaylistId: string; snapshotCount: number; latestVersion: number }>;
    };
    expect(overview.playlists).toHaveLength(1);
    expect(overview.playlists[0]?.snapshotCount).toBe(2);
    expect(overview.playlists[0]?.latestVersion).toBe(2);

    // Diff v1 -> v2
    const diffRes = await app.request(
      `/v1/playlists/${playlistId}/snapshots/diff?from=${v1.snapshot.id}&to=${v2.snapshot.id}`,
      { headers: { Authorization: `Bearer ${accessToken}` } }
    );
    expect(diffRes.status).toBe(200);
    const diff = (await diffRes.json()) as {
      summary: {
        addedCount: number;
        removedCount: number;
        suspectedUnavailableCount: number;
        unchangedCount: number;
      };
      added: Array<{ trackUri: string }>;
      removed: Array<{ trackUri: string }>;
      suspectedUnavailable: Array<{ trackUri: string }>;
    };
    expect(diff.summary).toEqual({
      fromTrackCount: 3,
      toTrackCount: 3,
      addedCount: 1,
      removedCount: 1,
      suspectedUnavailableCount: 1,
      unchangedCount: 1,
    });
    expect(diff.added[0]?.trackUri).toBe('spotify:track:added');
    expect(diff.removed[0]?.trackUri).toBe('spotify:track:removed');
    expect(diff.suspectedUnavailable[0]?.trackUri).toBe('spotify:track:delisted');

    // Export Markdown & JSON
    const mdRes = await app.request(
      `/v1/playlists/${playlistId}/snapshots/${v2.snapshot.id}/export?format=markdown`,
      { headers: { Authorization: `Bearer ${accessToken}` } }
    );
    expect(mdRes.status).toBe(200);
    expect(mdRes.headers.get('Content-Type')).toContain('text/markdown');
    const mdText = await mdRes.text();
    expect(mdText).toContain('# 深夜写代码 BGM（快照 v2）');
    expect(mdText).toContain('Resonance');
    expect(mdText).toContain('⚠️ 不可用');

    const jsonExportRes = await app.request(
      `/v1/playlists/${playlistId}/snapshots/${v2.snapshot.id}/export?format=json`,
      { headers: { Authorization: `Bearer ${accessToken}` } }
    );
    expect(jsonExportRes.status).toBe(200);
    const exportedJson = (await jsonExportRes.json()) as { version: number; items: unknown[] };
    expect(exportedJson.version).toBe(2);
    expect(exportedJson.items).toHaveLength(3);
  });
});
