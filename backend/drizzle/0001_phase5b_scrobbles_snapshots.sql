CREATE TABLE IF NOT EXISTS "scrobbles" (
  "id" uuid PRIMARY KEY DEFAULT gen_random_uuid() NOT NULL,
  "user_id" uuid NOT NULL REFERENCES "users"("id") ON DELETE cascade,
  "idempotency_key" text NOT NULL,
  "track_uri" text NOT NULL,
  "track_name" text NOT NULL,
  "artist_name" text NOT NULL,
  "artist_id" text,
  "album_name" text,
  "album_id" text,
  "artwork_url" text,
  "duration_ms" integer NOT NULL,
  "listened_ms" integer NOT NULL,
  "started_at" timestamp with time zone NOT NULL,
  "played_at" timestamp with time zone NOT NULL,
  "device_name" text,
  "created_at" timestamp with time zone DEFAULT now() NOT NULL
);

CREATE UNIQUE INDEX IF NOT EXISTS "scrobbles_user_idempotency_unique_idx"
  ON "scrobbles" USING btree ("user_id", "idempotency_key");
CREATE INDEX IF NOT EXISTS "scrobbles_user_played_at_idx"
  ON "scrobbles" USING btree ("user_id", "played_at");
CREATE INDEX IF NOT EXISTS "scrobbles_user_track_uri_idx"
  ON "scrobbles" USING btree ("user_id", "track_uri");

CREATE TABLE IF NOT EXISTS "playlist_snapshots" (
  "id" uuid PRIMARY KEY DEFAULT gen_random_uuid() NOT NULL,
  "user_id" uuid NOT NULL REFERENCES "users"("id") ON DELETE cascade,
  "spotify_playlist_id" text NOT NULL,
  "playlist_name" text NOT NULL,
  "playlist_description" text,
  "artwork_url" text,
  "spotify_snapshot_id" text,
  "content_hash" text NOT NULL,
  "version" integer NOT NULL,
  "track_count" integer NOT NULL,
  "note" text,
  "created_at" timestamp with time zone DEFAULT now() NOT NULL
);

CREATE UNIQUE INDEX IF NOT EXISTS "playlist_snapshots_user_playlist_version_unique_idx"
  ON "playlist_snapshots" USING btree ("user_id", "spotify_playlist_id", "version");
CREATE INDEX IF NOT EXISTS "playlist_snapshots_user_playlist_idx"
  ON "playlist_snapshots" USING btree ("user_id", "spotify_playlist_id", "created_at");

CREATE TABLE IF NOT EXISTS "playlist_snapshot_items" (
  "id" uuid PRIMARY KEY DEFAULT gen_random_uuid() NOT NULL,
  "snapshot_id" uuid NOT NULL REFERENCES "playlist_snapshots"("id") ON DELETE cascade,
  "position" integer NOT NULL,
  "track_uri" text NOT NULL,
  "track_name" text NOT NULL,
  "artist_name" text NOT NULL,
  "album_name" text,
  "duration_ms" integer,
  "artwork_url" text,
  "is_available" boolean DEFAULT true NOT NULL,
  "added_at" timestamp with time zone
);

CREATE INDEX IF NOT EXISTS "playlist_snapshot_items_snapshot_pos_idx"
  ON "playlist_snapshot_items" USING btree ("snapshot_id", "position");
