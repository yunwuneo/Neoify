import { z } from 'zod';
import type { AIInsightCacheRow } from '../../db/schema.js';
import type { ScrobbleService } from '../scrobbles/service.js';
import { extractJSONObject, type LLMClient } from './llm-client.js';
import type { AIInsightsRepository } from './repository.js';

export interface AIStatusDTO {
  enabled: boolean;
  model: string | null;
}

export interface AIPlaylistDraftTrackDTO {
  title: string;
  artistName: string;
  albumName: string | null;
  reason: string | null;
}

export interface AIPlaylistDraftDTO {
  title: string;
  description: string;
  reasoning: string;
  tags: string[];
  usedListeningHistory: boolean;
  model: string;
  tracks: AIPlaylistDraftTrackDTO[];
}

export interface AIEntityInsightDTO {
  spotifyUri: string;
  entityType: 'track' | 'album';
  language: string;
  title: string;
  artistName: string;
  summary: string;
  background: string;
  musicalStyle: string;
  moodTags: string[];
  relatedRecommendations: Array<{ title: string; artistName: string; reason: string }>;
  model: string;
  cacheHit: boolean;
  updatedAt: string;
}

const playlistDraftResponseSchema = z.object({
  title: z.string().min(1),
  description: z.string().default(''),
  reasoning: z.string().default(''),
  tags: z.array(z.string()).default([]),
  tracks: z
    .array(
      z.object({
        title: z.string().min(1),
        artistName: z.string().min(1),
        albumName: z.string().optional().nullable(),
        reason: z.string().optional().nullable(),
      })
    )
    .min(1),
});

const entityInsightResponseSchema = z.object({
  summary: z.string().min(1),
  background: z.string().min(1),
  musicalStyle: z.string().min(1),
  moodTags: z.array(z.string()).default([]),
  relatedRecommendations: z
    .array(
      z.object({
        title: z.string().min(1),
        artistName: z.string().min(1),
        reason: z.string().default(''),
      })
    )
    .default([]),
});

function rowToInsightDTO(row: AIInsightCacheRow, cacheHit: boolean): AIEntityInsightDTO {
  return {
    spotifyUri: row.spotifyUri,
    entityType: row.entityType === 'album' ? 'album' : 'track',
    language: row.language,
    title: row.title,
    artistName: row.artistName,
    summary: row.summary,
    background: row.background,
    musicalStyle: row.musicalStyle,
    moodTags: row.moodTags ?? [],
    relatedRecommendations: row.relatedRecommendations ?? [],
    model: row.model,
    cacheHit,
    updatedAt: row.updatedAt.toISOString(),
  };
}

export class AIAssistantService {
  private readonly now: () => Date;

  constructor(
    private readonly llmClient: LLMClient,
    private readonly insightsRepository: AIInsightsRepository,
    private readonly scrobbleService: ScrobbleService,
    now?: () => Date
  ) {
    this.now = now ?? (() => new Date());
  }

  getStatus(): AIStatusDTO {
    return {
      enabled: this.llmClient.isConfigured,
      model: this.llmClient.isConfigured ? this.llmClient.modelName : null,
    };
  }

  async generatePlaylistDraft(
    userId: string,
    input: {
      prompt: string;
      trackCount: number;
      useListeningHistory: boolean;
      language: string;
    }
  ): Promise<AIPlaylistDraftDTO> {
    let historyContext = '';
    let usedListeningHistory = false;

    if (input.useListeningHistory) {
      const stats = await this.scrobbleService.getStats(userId, {
        period: 'month',
        tzOffsetMinutes: 0,
        limit: 10,
      });

      if (stats.topArtists.length > 0 || stats.topTracks.length > 0) {
        usedListeningHistory = true;
        const artistsList = stats.topArtists
          .slice(0, 8)
          .map((a) => `${a.artistName} (${a.playCount} plays)`)
          .join(', ');
        const tracksList = stats.topTracks
          .slice(0, 8)
          .map((t) => `${t.trackName} - ${t.artistName}`)
          .join('; ');
        historyContext = `\nUser recent listening taste (use as subtle inspiration without blindly repeating every song):\n- Top Artists: ${artistsList}\n- Recent Favorite Tracks: ${tracksList}`;
      }
    }

    const systemPrompt = [
      'You are Neoify AI Music Curator, an expert music archivist and playlist designer.',
      'Return ONLY a strict JSON object matching this schema:',
      '{"title":"string","description":"string","reasoning":"string","tags":["string"],"tracks":[{"title":"string","artistName":"string","albumName":"string or null","reason":"string"}]}',
      `Recommend exactly ${input.trackCount} real, widely available songs on Spotify with accurate original song titles and artist names so Spotify Search can match them precisely.`,
      `Write title, description, reasoning, tags, and track reasons in language: ${input.language}.`,
    ].join('\n');

    const userPrompt = `Playlist request: ${input.prompt.trim()}${historyContext}`;

    const completion = await this.llmClient.completeJSON(
      [
        { role: 'system', content: systemPrompt },
        { role: 'user', content: userPrompt },
      ],
      0.8
    );

    const parsed = playlistDraftResponseSchema.parse(extractJSONObject(completion.content));

    return {
      title: parsed.title.trim(),
      description: parsed.description.trim(),
      reasoning: parsed.reasoning.trim(),
      tags: parsed.tags.map((t) => t.trim()).filter(Boolean).slice(0, 8),
      usedListeningHistory,
      model: completion.model,
      tracks: parsed.tracks.slice(0, input.trackCount).map((t) => ({
        title: t.title.trim(),
        artistName: t.artistName.trim(),
        albumName: t.albumName?.trim() || null,
        reason: t.reason?.trim() || null,
      })),
    };
  }

  async getEntityInsight(input: {
    spotifyUri: string;
    entityType: 'track' | 'album';
    title: string;
    artistName: string;
    albumName?: string | null;
    releaseYear?: string | null;
    language: string;
    forceRefresh?: boolean;
  }): Promise<AIEntityInsightDTO> {
    const cleanUri = input.spotifyUri.trim();
    const cleanLang = input.language.trim() || 'zh-CN';

    if (!input.forceRefresh) {
      const cached = await this.insightsRepository.findByUriAndLanguage(cleanUri, cleanLang);
      if (cached) {
        return rowToInsightDTO(cached, true);
      }
    }

    const systemPrompt = [
      'You are Neoify AI Music Historian and Critic.',
      'Return ONLY a strict JSON object matching this schema:',
      '{"summary":"string","background":"string","musicalStyle":"string","moodTags":["string"],"relatedRecommendations":[{"title":"string","artistName":"string","reason":"string"}]}',
      `Write all fields clearly and concisely in language: ${cleanLang}.`,
      'Provide 3 to 5 moodTags and 3 to 5 relatedRecommendations of real tracks or albums.',
    ].join('\n');

    const entityLabel = input.entityType === 'album' ? 'Album' : 'Track';
    const userPrompt = [
      `${entityLabel}: ${input.title}`,
      `Artist: ${input.artistName}`,
      input.albumName ? `Album: ${input.albumName}` : null,
      input.releaseYear ? `Release Year: ${input.releaseYear}` : null,
      `Spotify URI: ${cleanUri}`,
    ]
      .filter(Boolean)
      .join('\n');

    const completion = await this.llmClient.completeJSON(
      [
        { role: 'system', content: systemPrompt },
        { role: 'user', content: userPrompt },
      ],
      0.5
    );

    const parsed = entityInsightResponseSchema.parse(extractJSONObject(completion.content));

    const saved = await this.insightsRepository.save({
      spotifyUri: cleanUri,
      entityType: input.entityType,
      language: cleanLang,
      title: input.title.trim(),
      artistName: input.artistName.trim(),
      summary: parsed.summary.trim(),
      background: parsed.background.trim(),
      musicalStyle: parsed.musicalStyle.trim(),
      moodTags: parsed.moodTags.map((t) => t.trim()).filter(Boolean).slice(0, 6),
      relatedRecommendations: parsed.relatedRecommendations.slice(0, 5).map((r) => ({
        title: r.title.trim(),
        artistName: r.artistName.trim(),
        reason: r.reason.trim(),
      })),
      model: completion.model,
      now: this.now(),
    });

    return rowToInsightDTO(saved, false);
  }
}
