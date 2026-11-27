import { describe, expect, it } from 'vitest';
import { createApp } from '../src/app.js';
import type { AppConfig } from '../src/config.js';
import type { AppleIdentityVerifier } from '../src/modules/auth/apple.js';
import { InMemoryAuthRepository } from '../src/modules/auth/repository.js';
import type { LrclibFetcher, LrclibQuery, LrclibResult } from '../src/modules/lyrics/lrclib.js';
import { InMemoryLyricsRepository } from '../src/modules/lyrics/repository.js';
import { InMemorySyncRepository } from '../src/modules/sync/repository.js';

function makeConfig(): AppConfig {
  return {
    nodeEnv: 'test',
    port: 8787,
    databaseUrl: 'postgresql://neoify:neoify@localhost:5432/neoify',
    autoMigrate: false,
    jwtAccessSecret: 'test_super_secret_key_for_neoify_phase5c_unit_tests_12345',
    jwtIssuer: 'neoify-backend',
    jwtAudience: 'neoify-client',
    jwtAccessTtlSeconds: 900,
    refreshTokenTtlDays: 30,
    appleAllowedAudiences: [],
    corsOrigins: ['*'],
    authRateLimitWindowMs: 60_000,
    authRateLimitMaxRequests: 100,
  };
}

const noopApple: AppleIdentityVerifier = {
  isConfigured: false,
  async verify() {
    throw new Error('Unused');
  },
};

class CountingFakeLrclibFetcher implements LrclibFetcher {
  public fetchCount = 0;

  async fetch(query: LrclibQuery): Promise<LrclibResult | null> {
    this.fetchCount += 1;
    if (query.trackName === 'Unknown Song') return null;
    return {
      trackName: query.trackName,
      artistName: query.artistName,
      albumName: query.albumName ?? 'Album',
      durationSeconds: query.durationSeconds ?? 210,
      instrumental: false,
      syncedLyrics: '[00:10.00]Waiting in a car\n[00:15.00]Waiting for a ride in the dark',
      plainLyrics: 'Waiting in a car\nWaiting for a ride in the dark',
    };
  }
}

async function setupApp(lrclibFetcher = new CountingFakeLrclibFetcher()) {
  const app = createApp({
    config: makeConfig(),
    authRepository: new InMemoryAuthRepository(),
    syncRepository: new InMemorySyncRepository(),
    lyricsRepository: new InMemoryLyricsRepository(),
    lrclibFetcher,
    appleVerifier: noopApple,
  });

  const regRes = await app.request('/v1/auth/register', {
    method: 'POST',
    headers: { 'Content-Type': 'application/json' },
    body: JSON.stringify({
      email: 'sync@neoify.local',
      password: 'StrongPassword123',
    }),
  });
  const regJson = (await regRes.json()) as { tokens: { accessToken: string } };
  return { app, accessToken: regJson.tokens.accessToken, lrclibFetcher };
}

describe('Phase 5C Cloud Sync & Track Notes', () => {
  it('syncs preferences, device aliases, playlist groups, pins with optimistic versioning and track notes/bookmarks', async () => {
    const { app, accessToken } = await setupApp();

    // Initial pull returns version 0
    const initialRes = await app.request('/v1/sync/state', {
      headers: { Authorization: `Bearer ${accessToken}` },
    });
    expect(initialRes.status).toBe(200);
    const initial = (await initialRes.json()) as { state: { version: number } };
    expect(initial.state.version).toBe(0);

    // Push v1 update
    const update1Res = await app.request('/v1/sync/state', {
      method: 'PUT',
      headers: {
        'Content-Type': 'application/json',
        Authorization: `Bearer ${accessToken}`,
      },
      body: JSON.stringify({
        baseVersion: 0,
        preferences: { dynamicAmbientEnabled: true, showRemainingTime: false },
        deviceAliases: { 'dev-1': '书房 HomePod' },
        pinnedPlaylistIds: ['pl-1'],
        playlistGroups: [{ id: 'grp-focus', name: '专注工作', playlistIds: ['pl-1', 'pl-2'], pinned: true, order: 0 }],
      }),
    });
    expect(update1Res.status).toBe(200);
    const updated1 = (await update1Res.json()) as {
      state: { version: number; deviceAliases: Record<string, string>; pinnedPlaylistIds: string[] };
    };
    expect(updated1.state.version).toBe(1);
    expect(updated1.state.deviceAliases['dev-1']).toBe('书房 HomePod');
    expect(updated1.state.pinnedPlaylistIds).toEqual(['pl-1']);

    // Stale baseVersion triggers 409 SYNC_VERSION_CONFLICT
    const conflictRes = await app.request('/v1/sync/state', {
      method: 'PUT',
      headers: {
        'Content-Type': 'application/json',
        Authorization: `Bearer ${accessToken}`,
      },
      body: JSON.stringify({ baseVersion: 0, pinnedPlaylistIds: ['pl-9'] }),
    });
    expect(conflictRes.status).toBe(409);

    // Pull with sinceVersion=1 reports notModified
    const noChangeRes = await app.request('/v1/sync/state?sinceVersion=1', {
      headers: { Authorization: `Bearer ${accessToken}` },
    });
    const noChange = (await noChangeRes.json()) as { notModified: boolean };
    expect(noChange.notModified).toBe(true);

    // Upsert track note & timestamp bookmarks
    const noteRes = await app.request('/v1/sync/notes', {
      method: 'PUT',
      headers: {
        'Content-Type': 'application/json',
        Authorization: `Bearer ${accessToken}`,
      },
      body: JSON.stringify({
        trackUri: 'spotify:track:m83',
        trackName: 'Midnight City',
        artistName: 'M83',
        note: '萨克斯风 Solo 太神了',
        bookmarks: [
          { id: 'bm-1', positionMs: 185_000, label: 'Saxophone Solo', createdAt: '2026-11-28T00:00:00.000Z' },
        ],
      }),
    });
    expect(noteRes.status).toBe(200);
    const noteJson = (await noteRes.json()) as { note: { note: string; bookmarks: Array<{ positionMs: number }> } };
    expect(noteJson.note.note).toBe('萨克斯风 Solo 太神了');
    expect(noteJson.note.bookmarks[0]?.positionMs).toBe(185_000);
  });
});

describe('Phase 5C Lyrics Enhancement Center', () => {
  it('caches LRCLIB responses and merges user offset_ms, bilingual & custom lyrics', async () => {
    const { app, accessToken, lrclibFetcher } = await setupApp();

    // First lookup hits upstream LRCLIB and caches it
    const res1 = await app.request(
      '/v1/lyrics?trackUri=spotify:track:m83&trackName=Midnight%20City&artistName=M83&durationSeconds=243',
      { headers: { Authorization: `Bearer ${accessToken}` } }
    );
    expect(res1.status).toBe(200);
    const data1 = (await res1.json()) as { found: boolean; cacheHit: boolean; offsetMs: number };
    expect(data1.found).toBe(true);
    expect(data1.cacheHit).toBe(false);
    expect(data1.offsetMs).toBe(0);
    expect(lrclibFetcher.fetchCount).toBe(1);

    // Second lookup serves directly from persistent backend cache
    const res2 = await app.request(
      '/v1/lyrics?trackUri=spotify:track:m83&trackName=Midnight%20City&artistName=M83&durationSeconds=243',
      { headers: { Authorization: `Bearer ${accessToken}` } }
    );
    const data2 = (await res2.json()) as { cacheHit: boolean };
    expect(data2.cacheHit).toBe(true);
    expect(lrclibFetcher.fetchCount).toBe(1);

    // Save user offset calibration + bilingual translation
    const overrideRes = await app.request('/v1/lyrics/override', {
      method: 'PUT',
      headers: {
        'Content-Type': 'application/json',
        Authorization: `Bearer ${accessToken}`,
      },
      body: JSON.stringify({
        trackUri: 'spotify:track:m83',
        offsetMs: -450,
        bilingualLyrics: '[00:10.00]在车里静静等候\n[00:15.00]在黑夜中等待启程',
      }),
    });
    expect(overrideRes.status).toBe(200);

    // Subsequent fetch merges user override with cached lyrics
    const res3 = await app.request(
      '/v1/lyrics?trackUri=spotify:track:m83&trackName=Midnight%20City&artistName=M83&durationSeconds=243',
      { headers: { Authorization: `Bearer ${accessToken}` } }
    );
    const data3 = (await res3.json()) as {
      offsetMs: number;
      bilingualLyrics: string;
      hasUserOverride: boolean;
    };
    expect(data3.offsetMs).toBe(-450);
    expect(data3.bilingualLyrics).toContain('在车里静静等候');
    expect(data3.hasUserOverride).toBe(true);

    // Delete override resets cleanly
    const delRes = await app.request('/v1/lyrics/override?trackUri=spotify:track:m83', {
      method: 'DELETE',
      headers: { Authorization: `Bearer ${accessToken}` },
    });
    expect(delRes.status).toBe(204);
  });
});
