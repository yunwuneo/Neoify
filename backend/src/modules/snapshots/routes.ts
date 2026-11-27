import { Hono } from 'hono';
import { z } from 'zod';
import { createRequireAuthMiddleware, type AuthVariables } from '../../middleware/auth.js';
import type { TokenService } from '../auth/jwt.js';
import type { SnapshotService } from './service.js';

const isoDateOrNull = z
  .string()
  .refine((value) => !Number.isNaN(Date.parse(value)), {
    message: 'Must be a valid ISO-8601 timestamp.',
  })
  .optional()
  .nullable();

const snapshotItemSchema = z.object({
  trackUri: z.string().trim().min(1).max(256),
  trackName: z.string().trim().max(500),
  artistName: z.string().trim().max(500),
  albumName: z.string().trim().max(500).optional().nullable(),
  durationMs: z.number().int().min(0).max(86_400_000).optional().nullable(),
  artworkUrl: z.string().trim().max(2048).optional().nullable(),
  isAvailable: z.boolean().optional(),
  addedAt: isoDateOrNull,
});

const createSnapshotSchema = z.object({
  playlistName: z.string().trim().min(1).max(300),
  playlistDescription: z.string().trim().max(2000).optional().nullable(),
  artworkUrl: z.string().trim().max(2048).optional().nullable(),
  spotifySnapshotId: z.string().trim().max(256).optional().nullable(),
  note: z.string().trim().max(500).optional().nullable(),
  force: z.boolean().optional(),
  items: z.array(snapshotItemSchema).max(10_000),
});

const diffQuerySchema = z.object({
  from: z.string().uuid('from must be a valid snapshot UUID.'),
  to: z.string().uuid('to must be a valid snapshot UUID.'),
});

const exportQuerySchema = z.object({
  format: z.enum(['json', 'markdown']).default('json'),
});

export function createSnapshotRoutes(snapshotService: SnapshotService, tokenService: TokenService) {
  const router = new Hono<{ Variables: AuthVariables }>();
  const requireAuth = createRequireAuthMiddleware(tokenService);

  router.use('*', requireAuth);

  // Overview of all snapshotted playlists for the current user
  router.get('/snapshots', async (c) => {
    const authUser = c.get('authUser');
    const playlists = await snapshotService.listOverviews(authUser.id);
    return c.json({ playlists }, 200);
  });

  // Upload an incremental snapshot for a specific Spotify playlist
  router.post('/:spotifyId/snapshots', async (c) => {
    const authUser = c.get('authUser');
    const spotifyId = c.req.param('spotifyId');
    const body = createSnapshotSchema.parse(await c.req.json());
    const result = await snapshotService.createIncrementalSnapshot(authUser.id, spotifyId, body);
    return c.json(result, result.created ? 201 : 200);
  });

  // List all historical snapshots for a playlist
  router.get('/:spotifyId/snapshots', async (c) => {
    const authUser = c.get('authUser');
    const spotifyId = c.req.param('spotifyId');
    const snapshots = await snapshotService.listByPlaylist(authUser.id, spotifyId);
    return c.json({ snapshots }, 200);
  });

  // Diff two snapshot versions of a playlist (declared before /:snapshotId)
  router.get('/:spotifyId/snapshots/diff', async (c) => {
    const authUser = c.get('authUser');
    const spotifyId = c.req.param('spotifyId');
    const query = diffQuerySchema.parse({
      from: c.req.query('from'),
      to: c.req.query('to'),
    });
    const diff = await snapshotService.diffSnapshots(
      authUser.id,
      spotifyId,
      query.from,
      query.to
    );
    return c.json(diff, 200);
  });

  // Export a snapshot in JSON or Markdown format
  router.get('/:spotifyId/snapshots/:snapshotId/export', async (c) => {
    const authUser = c.get('authUser');
    const spotifyId = c.req.param('spotifyId');
    const snapshotId = c.req.param('snapshotId');
    const query = exportQuerySchema.parse({
      format: c.req.query('format'),
    });
    const exported = await snapshotService.exportSnapshot(
      authUser.id,
      spotifyId,
      snapshotId,
      query.format
    );
    c.header('Content-Type', exported.contentType);
    c.header(
      'Content-Disposition',
      `attachment; filename*=UTF-8''${encodeURIComponent(exported.filename)}`
    );
    return c.body(exported.content, 200);
  });

  // Fetch single snapshot detail with all track items
  router.get('/:spotifyId/snapshots/:snapshotId', async (c) => {
    const authUser = c.get('authUser');
    const spotifyId = c.req.param('spotifyId');
    const snapshotId = c.req.param('snapshotId');
    const detail = await snapshotService.getSnapshotDetail(authUser.id, spotifyId, snapshotId);
    return c.json({ snapshot: detail }, 200);
  });

  return router;
}
