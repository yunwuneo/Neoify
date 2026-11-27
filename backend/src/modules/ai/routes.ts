import { Hono } from 'hono';
import { z } from 'zod';
import { createRequireAuthMiddleware, type AuthVariables } from '../../middleware/auth.js';
import type { TokenService } from '../auth/jwt.js';
import type { AIAssistantService } from './service.js';

const playlistDraftSchema = z.object({
  prompt: z.string().trim().min(2, 'Please describe the playlist you want.').max(1000),
  trackCount: z.number().int().min(3).max(30).default(12),
  useListeningHistory: z.boolean().default(true),
  language: z.string().trim().max(24).default('zh-CN'),
});

const insightRequestSchema = z.object({
  spotifyUri: z.string().trim().min(5).max(256),
  entityType: z.enum(['track', 'album']),
  title: z.string().trim().min(1).max(500),
  artistName: z.string().trim().min(1).max(500),
  albumName: z.string().trim().max(500).optional().nullable(),
  releaseYear: z.string().trim().max(16).optional().nullable(),
  language: z.string().trim().max(24).default('zh-CN'),
  forceRefresh: z.boolean().default(false),
});

export function createAIRoutes(aiService: AIAssistantService, tokenService: TokenService) {
  const router = new Hono<{ Variables: AuthVariables }>();
  const requireAuth = createRequireAuthMiddleware(tokenService);

  router.use('*', requireAuth);

  router.get('/status', (c) => {
    return c.json(aiService.getStatus(), 200);
  });

  router.post('/playlist-draft', async (c) => {
    const authUser = c.get('authUser');
    const body = playlistDraftSchema.parse(await c.req.json());
    const draft = await aiService.generatePlaylistDraft(authUser.id, body);
    return c.json(draft, 200);
  });

  router.post('/insights', async (c) => {
    const body = insightRequestSchema.parse(await c.req.json());
    const insight = await aiService.getEntityInsight(body);
    return c.json(insight, 200);
  });

  return router;
}
