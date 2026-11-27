CREATE TABLE IF NOT EXISTS "ai_insights_cache" (
  "id" uuid PRIMARY KEY DEFAULT gen_random_uuid() NOT NULL,
  "spotify_uri" text NOT NULL,
  "entity_type" text NOT NULL,
  "language" text DEFAULT 'zh-CN' NOT NULL,
  "title" text NOT NULL,
  "artist_name" text NOT NULL,
  "summary" text NOT NULL,
  "background" text NOT NULL,
  "musical_style" text NOT NULL,
  "mood_tags" jsonb DEFAULT '[]'::jsonb NOT NULL,
  "related_recommendations" jsonb DEFAULT '[]'::jsonb NOT NULL,
  "model" text NOT NULL,
  "created_at" timestamp with time zone DEFAULT now() NOT NULL,
  "updated_at" timestamp with time zone DEFAULT now() NOT NULL
);

CREATE UNIQUE INDEX IF NOT EXISTS "ai_insights_cache_uri_lang_unique_idx"
  ON "ai_insights_cache" USING btree ("spotify_uri", "language");
