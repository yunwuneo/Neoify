CREATE TABLE IF NOT EXISTS "user_sync_states" (
  "user_id" uuid PRIMARY KEY NOT NULL REFERENCES "users"("id") ON DELETE cascade,
  "version" integer DEFAULT 1 NOT NULL,
  "preferences" jsonb DEFAULT '{}'::jsonb NOT NULL,
  "device_aliases" jsonb DEFAULT '{}'::jsonb NOT NULL,
  "playlist_groups" jsonb DEFAULT '[]'::jsonb NOT NULL,
  "pinned_playlist_ids" jsonb DEFAULT '[]'::jsonb NOT NULL,
  "updated_at" timestamp with time zone DEFAULT now() NOT NULL
);

CREATE TABLE IF NOT EXISTS "track_notes" (
  "id" uuid PRIMARY KEY DEFAULT gen_random_uuid() NOT NULL,
  "user_id" uuid NOT NULL REFERENCES "users"("id") ON DELETE cascade,
  "track_uri" text NOT NULL,
  "track_name" text,
  "artist_name" text,
  "note" text DEFAULT '' NOT NULL,
  "bookmarks" jsonb DEFAULT '[]'::jsonb NOT NULL,
  "version" integer DEFAULT 1 NOT NULL,
  "updated_at" timestamp with time zone DEFAULT now() NOT NULL
);

CREATE UNIQUE INDEX IF NOT EXISTS "track_notes_user_track_unique_idx"
  ON "track_notes" USING btree ("user_id", "track_uri");
CREATE INDEX IF NOT EXISTS "track_notes_user_updated_idx"
  ON "track_notes" USING btree ("user_id", "updated_at");

CREATE TABLE IF NOT EXISTS "lyrics_cache" (
  "id" uuid PRIMARY KEY DEFAULT gen_random_uuid() NOT NULL,
  "cache_key" text NOT NULL,
  "track_uri" text,
  "track_name" text NOT NULL,
  "artist_name" text NOT NULL,
  "album_name" text,
  "duration_seconds" integer,
  "instrumental" boolean DEFAULT false NOT NULL,
  "synced_lyrics" text,
  "plain_lyrics" text,
  "source" text DEFAULT 'lrclib' NOT NULL,
  "fetched_at" timestamp with time zone DEFAULT now() NOT NULL
);

CREATE UNIQUE INDEX IF NOT EXISTS "lyrics_cache_key_unique_idx"
  ON "lyrics_cache" USING btree ("cache_key");
CREATE INDEX IF NOT EXISTS "lyrics_cache_track_uri_idx"
  ON "lyrics_cache" USING btree ("track_uri");

CREATE TABLE IF NOT EXISTS "user_lyrics_overrides" (
  "id" uuid PRIMARY KEY DEFAULT gen_random_uuid() NOT NULL,
  "user_id" uuid NOT NULL REFERENCES "users"("id") ON DELETE cascade,
  "track_uri" text NOT NULL,
  "offset_ms" integer DEFAULT 0 NOT NULL,
  "custom_synced_lyrics" text,
  "custom_plain_lyrics" text,
  "bilingual_lyrics" text,
  "updated_at" timestamp with time zone DEFAULT now() NOT NULL
);

CREATE UNIQUE INDEX IF NOT EXISTS "user_lyrics_overrides_user_track_unique_idx"
  ON "user_lyrics_overrides" USING btree ("user_id", "track_uri");
