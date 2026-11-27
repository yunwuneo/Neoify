import { randomUUID } from 'node:crypto';
import { and, eq } from 'drizzle-orm';
import type { NeoifyDatabase } from '../../db/index.js';
import {
  aiInsightsCache,
  type AIInsightCacheRow,
  type AIRelatedRecommendationJson,
} from '../../db/schema.js';

export interface SaveAIInsightInput {
  spotifyUri: string;
  entityType: 'track' | 'album';
  language: string;
  title: string;
  artistName: string;
  summary: string;
  background: string;
  musicalStyle: string;
  moodTags: string[];
  relatedRecommendations: AIRelatedRecommendationJson[];
  model: string;
  now: Date;
}

export interface AIInsightsRepository {
  findByUriAndLanguage(spotifyUri: string, language: string): Promise<AIInsightCacheRow | null>;
  save(input: SaveAIInsightInput): Promise<AIInsightCacheRow>;
}

export class DrizzleAIInsightsRepository implements AIInsightsRepository {
  constructor(private readonly db: NeoifyDatabase) {}

  async findByUriAndLanguage(
    spotifyUri: string,
    language: string
  ): Promise<AIInsightCacheRow | null> {
    const [row] = await this.db
      .select()
      .from(aiInsightsCache)
      .where(
        and(
          eq(aiInsightsCache.spotifyUri, spotifyUri),
          eq(aiInsightsCache.language, language)
        )
      )
      .limit(1);
    return row ?? null;
  }

  async save(input: SaveAIInsightInput): Promise<AIInsightCacheRow> {
    const [saved] = await this.db
      .insert(aiInsightsCache)
      .values({
        spotifyUri: input.spotifyUri,
        entityType: input.entityType,
        language: input.language,
        title: input.title,
        artistName: input.artistName,
        summary: input.summary,
        background: input.background,
        musicalStyle: input.musicalStyle,
        moodTags: input.moodTags,
        relatedRecommendations: input.relatedRecommendations,
        model: input.model,
        createdAt: input.now,
        updatedAt: input.now,
      })
      .onConflictDoUpdate({
        target: [aiInsightsCache.spotifyUri, aiInsightsCache.language],
        set: {
          title: input.title,
          artistName: input.artistName,
          summary: input.summary,
          background: input.background,
          musicalStyle: input.musicalStyle,
          moodTags: input.moodTags,
          relatedRecommendations: input.relatedRecommendations,
          model: input.model,
          updatedAt: input.now,
        },
      })
      .returning();

    if (!saved) {
      throw new Error('Failed to persist AI insight cache');
    }
    return saved;
  }
}

export class InMemoryAIInsightsRepository implements AIInsightsRepository {
  private readonly store = new Map<string, AIInsightCacheRow>();

  async findByUriAndLanguage(
    spotifyUri: string,
    language: string
  ): Promise<AIInsightCacheRow | null> {
    return this.store.get(`${spotifyUri}::${language}`) ?? null;
  }

  async save(input: SaveAIInsightInput): Promise<AIInsightCacheRow> {
    const key = `${input.spotifyUri}::${input.language}`;
    const existing = this.store.get(key);
    const row: AIInsightCacheRow = {
      id: existing?.id ?? randomUUID(),
      spotifyUri: input.spotifyUri,
      entityType: input.entityType,
      language: input.language,
      title: input.title,
      artistName: input.artistName,
      summary: input.summary,
      background: input.background,
      musicalStyle: input.musicalStyle,
      moodTags: [...input.moodTags],
      relatedRecommendations: [...input.relatedRecommendations],
      model: input.model,
      createdAt: existing?.createdAt ?? input.now,
      updatedAt: input.now,
    };
    this.store.set(key, row);
    return row;
  }
}
