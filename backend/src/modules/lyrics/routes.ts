import { Hono } from 'hono';
import { z } from 'zod';
import { createRequireAuthMiddleware, type AuthVariables } from '../../middleware/auth.js';
import type { TokenService } from '../auth/jwt.js';
import type { LyricsCenterService } from './service.js';

const querySchema = z.object({
  trackUri: z.string().trim().min(5).max(256),
  trackName: z.string().trim().min(1).max(500),
  artistName: z.string().trim().min(1).max(500),
  albumName: z.string().trim().max(500).optional(),
  durationSeconds: z.coerce.number().int().min(0).max(86_400).optional(),
  forceRefresh: z
    .string()
    .optional()
    .transform((v) => v?.toLowerCase() === 'true'),
});

const overrideSchema = z.object({
  trackUri: z.string().trim().min(5).max(256),
  offsetMs: z.number().int().min(-30_000).max(30_000).default(0),
  customSyncedLyrics: z.string().max(100_000).optional().nullable(),
  customPlainLyrics: z.string().max(100_000).optional().nullable(),
  bilingualLyrics: z.string().max(100_000).optional().nullable(),
});

export function createLyricsRoutes(lyricsService: LyricsCenterService, tokenService: TokenService) {
  const router = new Hono<{ Variables: AuthVariables }>();
  const requireAuth = createRequireAuthMiddleware(tokenService);

  router.use('*', requireAuth);

  router.get('/', async (c) => {
    const authUser = c.get('authUser');
    const query = querySchema.parse({
      trackUri: c.req.query('trackUri'),
      trackName: c.req.query('trackName'),
      artistName: c.req.query('artistName'),
      albumName: c.req.query('albumName') || undefined,
      durationSeconds: c.req.query('durationSeconds') || undefined,
      forceRefresh: c.req.query('forceRefresh') || undefined,
    });
    const result = await lyricsService.resolveLyrics(authUser.id, query);
    return c.json(result, 200);
  });

  router.put('/override', async (c) => {
    const authUser = c.get('authUser');
    const body = overrideSchema.parse(await c.req.json());
    const override = await lyricsService.upsertOverride(authUser.id, body);
    return c.json({ override }, 200);
  });

  router.delete('/override', async (c) => {
    const authUser = c.get('authUser');
    const trackUri = c.req.query('trackUri');
    if (!trackUri) {
      return c.json(
        { error: { code: 'VALIDATION_ERROR', message: 'trackUri query parameter is required.' } },
        400
      );
    }
    await lyricsService.deleteOverride(authUser.id, trackUri);
    return c.body(null, 204);
  });

  return router;
}
