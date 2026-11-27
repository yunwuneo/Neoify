import { describe, expect, it } from 'vitest';
import { createApp } from '../src/app.js';
import type { AppConfig } from '../src/config.js';
import type { LLMChatMessage, LLMClient, LLMCompletionResult } from '../src/modules/ai/llm-client.js';
import { InMemoryAIInsightsRepository } from '../src/modules/ai/repository.js';
import type { AppleIdentityVerifier } from '../src/modules/auth/apple.js';
import { InMemoryAuthRepository } from '../src/modules/auth/repository.js';
import { InMemoryScrobbleRepository } from '../src/modules/scrobbles/repository.js';

function makeConfig(): AppConfig {
  return {
    nodeEnv: 'test',
    port: 8787,
    databaseUrl: 'postgresql://neoify:neoify@localhost:5432/neoify',
    autoMigrate: false,
    jwtAccessSecret: 'test_super_secret_key_for_neoify_phase5d_unit_tests_99999',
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

class FakeLLMClient implements LLMClient {
  public readonly isConfigured = true;
  public readonly modelName = 'gpt-4.1-mini-mock';
  public calls: LLMChatMessage[][] = [];

  async completeJSON(messages: LLMChatMessage[]): Promise<LLMCompletionResult> {
    this.calls.push(messages);
    const joined = messages.map((m) => m.content).join('\n');

    if (joined.includes('Playlist request:')) {
      return {
        model: this.modelName,
        content: JSON.stringify({
          title: '深夜合成器编码流',
          description: '结合你常听的 M83 与复古合成器浪潮打造的深夜专注歌单。',
          reasoning: '融合听歌档案里的 Synthwave 偏好，控制人声干扰。',
          tags: ['Synthwave', '深夜专注', '电子'],
          tracks: [
            { title: 'Nightcall', artistName: 'Kavinsky', albumName: 'OutRun', reason: '经典夜景合成器开场' },
            { title: 'Resonance', artistName: 'HOME', albumName: 'Odyssey', reason: '律动克制且充满氛围感' },
          ],
        }),
      };
    }

    return {
      model: this.modelName,
      content: JSON.stringify({
        summary: '2011 年最具代表性的梦幻合成器流行单曲之一。',
        background: '由法国电子音乐人 Anthony Gonzalez 创作，灵感来自洛杉矶夜晚的霓虹天际线。',
        musicalStyle: 'Dream Pop 与 Synthpop 融合，标志性失真合成器 Hook 配合结尾萨克斯风独奏。',
        moodTags: ['梦幻', '夜景', '怀旧', '合成器'],
        relatedRecommendations: [
          { title: 'Nightcall', artistName: 'Kavinsky', reason: '同样具有强烈的复古都市夜景氛围' },
          { title: 'A Real Hero', artistName: 'College & Electric Youth', reason: '标志性 80s 合成器浪漫情绪' },
        ],
      }),
    };
  }
}

describe('Phase 5D AI Music Assistant', () => {
  it('generates personalized playlist draft using listening history and caches entity insights by spotify_uri', async () => {
    const fakeLLM = new FakeLLMClient();
    const app = createApp({
      config: makeConfig(),
      authRepository: new InMemoryAuthRepository(),
      scrobbleRepository: new InMemoryScrobbleRepository(),
      aiInsightsRepository: new InMemoryAIInsightsRepository(),
      llmClient: fakeLLM,
      appleVerifier: noopApple,
    });

    const regRes = await app.request('/v1/auth/register', {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({ email: 'ai@neoify.local', password: 'StrongPassword123' }),
    });
    const { tokens } = (await regRes.json()) as { tokens: { accessToken: string } };
    const authHeaders = {
      'Content-Type': 'application/json',
      Authorization: `Bearer ${tokens.accessToken}`,
    };

    // Seed listening history first so AI uses it
    await app.request('/v1/scrobbles', {
      method: 'POST',
      headers: authHeaders,
      body: JSON.stringify({
        items: [
          {
            idempotencyKey: 'spotify:track:m83#1764200000',
            trackUri: 'spotify:track:m83',
            trackName: 'Midnight City',
            artistName: 'M83',
            durationMs: 243_000,
            listenedMs: 220_000,
            startedAt: new Date().toISOString(),
            playedAt: new Date().toISOString(),
          },
        ],
      }),
    });

    // Status endpoint reports AI enabled
    const statusRes = await app.request('/v1/ai/status', { headers: authHeaders });
    expect(statusRes.status).toBe(200);
    expect(await statusRes.json()).toEqual({ enabled: true, model: 'gpt-4.1-mini-mock' });

    // Generate playlist draft referencing listening history
    const draftRes = await app.request('/v1/ai/playlist-draft', {
      method: 'POST',
      headers: authHeaders,
      body: JSON.stringify({
        prompt: '深夜写代码用的合成器歌单',
        trackCount: 8,
        useListeningHistory: true,
      }),
    });
    expect(draftRes.status).toBe(200);
    const draft = (await draftRes.json()) as {
      title: string;
      usedListeningHistory: boolean;
      tracks: Array<{ title: string; artistName: string }>;
    };
    expect(draft.title).toBe('深夜合成器编码流');
    expect(draft.usedListeningHistory).toBe(true);
    expect(draft.tracks).toHaveLength(2);
    expect(fakeLLM.calls[0]?.[1]?.content).toContain('M83');

    // Entity insight generation (cache miss -> LLM call)
    const insight1Res = await app.request('/v1/ai/insights', {
      method: 'POST',
      headers: authHeaders,
      body: JSON.stringify({
        spotifyUri: 'spotify:track:m83',
        entityType: 'track',
        title: 'Midnight City',
        artistName: 'M83',
        albumName: "Hurry Up, We're Dreaming",
        releaseYear: '2011',
      }),
    });
    expect(insight1Res.status).toBe(200);
    const insight1 = (await insight1Res.json()) as { cacheHit: boolean; moodTags: string[] };
    expect(insight1.cacheHit).toBe(false);
    expect(insight1.moodTags).toContain('合成器');
    expect(fakeLLM.calls).toHaveLength(2);

    // Repeat insight query hits persistent cache with zero extra LLM calls
    const insight2Res = await app.request('/v1/ai/insights', {
      method: 'POST',
      headers: authHeaders,
      body: JSON.stringify({
        spotifyUri: 'spotify:track:m83',
        entityType: 'track',
        title: 'Midnight City',
        artistName: 'M83',
      }),
    });
    expect(insight2Res.status).toBe(200);
    const insight2 = (await insight2Res.json()) as { cacheHit: boolean };
    expect(insight2.cacheHit).toBe(true);
    expect(fakeLLM.calls).toHaveLength(2);
  });
});
