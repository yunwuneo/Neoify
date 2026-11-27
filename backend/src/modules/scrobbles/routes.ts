import { Hono } from 'hono';
import { z } from 'zod';
import { createRequireAuthMiddleware, type AuthVariables } from '../../middleware/auth.js';
import type { TokenService } from '../auth/jwt.js';
import type { ScrobbleService, StatsPeriod } from './service.js';

const isoDateString = z.string().refine((value) => !Number.isNaN(Date.parse(value)), {
  message: 'Must be a valid ISO-8601 timestamp.',
});

const scrobbleItemSchema = z.object({
  idempotencyKey: z.string().trim().min(4).max(256),
  trackUri: z.string().trim().min(5).max(256),
  trackName: z.string().trim().min(1).max(500),
  artistName: z.string().trim().min(1).max(500),
  artistId: z.string().trim().max(128).optional().nullable(),
  albumName: z.string().trim().max(500).optional().nullable(),
  albumId: z.string().trim().max(128).optional().nullable(),
  artworkUrl: z.string().trim().max(2048).optional().nullable(),
  durationMs: z.number().int().min(0).max(86_400_000),
  listenedMs: z.number().int().min(1000).max(86_400_000),
  startedAt: isoDateString,
  playedAt: isoDateString,
  deviceName: z.string().trim().max(200).optional().nullable(),
});

const batchScrobbleSchema = z.object({
  items: z.array(scrobbleItemSchema).min(1).max(100),
});

const statsQuerySchema = z.object({
  period: z.enum(['day', 'week', 'month', 'year', 'all']).default('month'),
  tzOffsetMinutes: z.coerce.number().int().min(-720).max(840).default(0),
  limit: z.coerce.number().int().min(1).max(50).default(15),
});

const recentQuerySchema = z.object({
  limit: z.coerce.number().int().min(1).max(100).default(30),
});

const trackStatsQuerySchema = z.object({
  trackUri: z.string().trim().min(5).max(256),
});

export function createScrobbleRoutes(scrobbleService: ScrobbleService, tokenService: TokenService) {
  const router = new Hono<{ Variables: AuthVariables }>();
  const requireAuth = createRequireAuthMiddleware(tokenService);

  router.use('*', requireAuth);

  router.post('/', async (c) => {
    const authUser = c.get('authUser');
    const body = batchScrobbleSchema.parse(await c.req.json());
    const result = await scrobbleService.recordBatch(authUser.id, body.items);
    return c.json(result, 200);
  });

  router.get('/recent', async (c) => {
    const authUser = c.get('authUser');
    const query = recentQuerySchema.parse({
      limit: c.req.query('limit'),
    });
    const items = await scrobbleService.getRecent(authUser.id, query.limit);
    return c.json({ items }, 200);
  });

  router.get('/stats', async (c) => {
    const authUser = c.get('authUser');
    const query = statsQuerySchema.parse({
      period: c.req.query('period') as StatsPeriod | undefined,
      tzOffsetMinutes: c.req.query('tzOffsetMinutes'),
      limit: c.req.query('limit'),
    });
    const stats = await scrobbleService.getStats(authUser.id, query);
    return c.json(stats, 200);
  });

  router.get('/tracks/stats', async (c) => {
    const authUser = c.get('authUser');
    const query = trackStatsQuerySchema.parse({
      trackUri: c.req.query('trackUri'),
    });
    const stat = await scrobbleService.getTrackStats(authUser.id, query.trackUri);
    return c.json(stat, 200);
  });

  return router;
}
