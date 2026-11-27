import {
  boolean,
  index,
  integer,
  pgTable,
  text,
  timestamp,
  uniqueIndex,
  uuid,
} from 'drizzle-orm/pg-core';

export const users = pgTable(
  'users',
  {
    id: uuid('id').defaultRandom().primaryKey(),
    email: text('email'),
    passwordHash: text('password_hash'),
    appleSub: text('apple_sub'),
    displayName: text('display_name'),
    createdAt: timestamp('created_at', { withTimezone: true }).defaultNow().notNull(),
    updatedAt: timestamp('updated_at', { withTimezone: true }).defaultNow().notNull(),
  },
  (table) => [
    uniqueIndex('users_email_unique_idx').on(table.email),
    uniqueIndex('users_apple_sub_unique_idx').on(table.appleSub),
  ]
);

export const refreshTokens = pgTable(
  'refresh_tokens',
  {
    id: uuid('id').defaultRandom().primaryKey(),
    userId: uuid('user_id')
      .notNull()
      .references(() => users.id, { onDelete: 'cascade' }),
    tokenHash: text('token_hash').notNull(),
    familyId: uuid('family_id').notNull(),
    deviceName: text('device_name'),
    expiresAt: timestamp('expires_at', { withTimezone: true }).notNull(),
    revokedAt: timestamp('revoked_at', { withTimezone: true }),
    replacedByTokenId: uuid('replaced_by_token_id'),
    createdAt: timestamp('created_at', { withTimezone: true }).defaultNow().notNull(),
  },
  (table) => [
    uniqueIndex('refresh_tokens_token_hash_unique_idx').on(table.tokenHash),
    index('refresh_tokens_user_id_idx').on(table.userId),
    index('refresh_tokens_family_id_idx').on(table.familyId),
  ]
);

export const scrobbles = pgTable(
  'scrobbles',
  {
    id: uuid('id').defaultRandom().primaryKey(),
    userId: uuid('user_id')
      .notNull()
      .references(() => users.id, { onDelete: 'cascade' }),
    idempotencyKey: text('idempotency_key').notNull(),
    trackUri: text('track_uri').notNull(),
    trackName: text('track_name').notNull(),
    artistName: text('artist_name').notNull(),
    artistId: text('artist_id'),
    albumName: text('album_name'),
    albumId: text('album_id'),
    artworkUrl: text('artwork_url'),
    durationMs: integer('duration_ms').notNull(),
    listenedMs: integer('listened_ms').notNull(),
    startedAt: timestamp('started_at', { withTimezone: true }).notNull(),
    playedAt: timestamp('played_at', { withTimezone: true }).notNull(),
    deviceName: text('device_name'),
    createdAt: timestamp('created_at', { withTimezone: true }).defaultNow().notNull(),
  },
  (table) => [
    uniqueIndex('scrobbles_user_idempotency_unique_idx').on(table.userId, table.idempotencyKey),
    index('scrobbles_user_played_at_idx').on(table.userId, table.playedAt),
    index('scrobbles_user_track_uri_idx').on(table.userId, table.trackUri),
  ]
);

export const playlistSnapshots = pgTable(
  'playlist_snapshots',
  {
    id: uuid('id').defaultRandom().primaryKey(),
    userId: uuid('user_id')
      .notNull()
      .references(() => users.id, { onDelete: 'cascade' }),
    spotifyPlaylistId: text('spotify_playlist_id').notNull(),
    playlistName: text('playlist_name').notNull(),
    playlistDescription: text('playlist_description'),
    artworkUrl: text('artwork_url'),
    spotifySnapshotId: text('spotify_snapshot_id'),
    contentHash: text('content_hash').notNull(),
    version: integer('version').notNull(),
    trackCount: integer('track_count').notNull(),
    note: text('note'),
    createdAt: timestamp('created_at', { withTimezone: true }).defaultNow().notNull(),
  },
  (table) => [
    uniqueIndex('playlist_snapshots_user_playlist_version_unique_idx').on(
      table.userId,
      table.spotifyPlaylistId,
      table.version
    ),
    index('playlist_snapshots_user_playlist_idx').on(
      table.userId,
      table.spotifyPlaylistId,
      table.createdAt
    ),
  ]
);

export const playlistSnapshotItems = pgTable(
  'playlist_snapshot_items',
  {
    id: uuid('id').defaultRandom().primaryKey(),
    snapshotId: uuid('snapshot_id')
      .notNull()
      .references(() => playlistSnapshots.id, { onDelete: 'cascade' }),
    position: integer('position').notNull(),
    trackUri: text('track_uri').notNull(),
    trackName: text('track_name').notNull(),
    artistName: text('artist_name').notNull(),
    albumName: text('album_name'),
    durationMs: integer('duration_ms'),
    artworkUrl: text('artwork_url'),
    isAvailable: boolean('is_available').default(true).notNull(),
    addedAt: timestamp('added_at', { withTimezone: true }),
  },
  (table) => [
    index('playlist_snapshot_items_snapshot_pos_idx').on(table.snapshotId, table.position),
  ]
);

export type UserRow = typeof users.$inferSelect;
export type NewUserRow = typeof users.$inferInsert;
export type RefreshTokenRow = typeof refreshTokens.$inferSelect;
export type NewRefreshTokenRow = typeof refreshTokens.$inferInsert;
export type ScrobbleRow = typeof scrobbles.$inferSelect;
export type NewScrobbleRow = typeof scrobbles.$inferInsert;
export type PlaylistSnapshotRow = typeof playlistSnapshots.$inferSelect;
export type NewPlaylistSnapshotRow = typeof playlistSnapshots.$inferInsert;
export type PlaylistSnapshotItemRow = typeof playlistSnapshotItems.$inferSelect;
export type NewPlaylistSnapshotItemRow = typeof playlistSnapshotItems.$inferInsert;
