import { Hono } from 'hono';
import { z } from 'zod';
import { createRequireAuthMiddleware, type AuthVariables } from '../../middleware/auth.js';
import type { TokenService } from '../auth/jwt.js';
import type { SyncService } from './service.js';

const preferencesSchema = z.object({
  dynamicAmbientEnabled: z.boolean().optional(),
  hapticsEnabled: z.boolean().optional(),
  showRemainingTime: z.boolean().optional(),
  libraryGridLayout: z.boolean().optional(),
  desktopSplitStageEnabled: z.boolean().optional(),
});

const playlistGroupSchema = z.object({
  id: z.string().trim().min(1).max(128),
  name: z.string().trim().min(1).max(120),
  playlistIds: z.array(z.string().trim().min(1).max(128)).max(500),
  pinned: z.boolean().optional(),
  order: z.number().int().min(0).max(1000).default(0),
});

const updateStateSchema = z.object({
  baseVersion: z.number().int().min(0).optional(),
  preferences: preferencesSchema.optional(),
  deviceAliases: z.record(z.string().min(1).max(128), z.string().max(120)).optional(),
  playlistGroups: z.array(playlistGroupSchema).max(100).optional(),
  pinnedPlaylistIds: z.array(z.string().trim().min(1).max(128)).max(200).optional(),
});

const bookmarkSchema = z.object({
  id: z.string().trim().min(1).max(128),
  positionMs: z.number().int().min(0).max(86_400_000),
  label: z.string().trim().min(1).max(200),
  createdAt: z.string().refine((v) => !Number.isNaN(Date.parse(v)), {
    message: 'Invalid bookmark createdAt timestamp.',
  }),
});

const upsertNoteSchema = z.object({
  trackUri: z.string().trim().min(5).max(256),
  trackName: z.string().trim().max(500).optional().nullable(),
  artistName: z.string().trim().max(500).optional().nullable(),
  note: z.string().max(4000).default(''),
  bookmarks: z.array(bookmarkSchema).max(100).default([]),
});

export function createSyncRoutes(syncService: SyncService, tokenService: TokenService) {
  const router = new Hono<{ Variables: AuthVariables }>();
  const requireAuth = createRequireAuthMiddleware(tokenService);

  router.use('*', requireAuth);

  router.get('/state', async (c) => {
    const authUser = c.get('authUser');
    const sinceVersionRaw = c.req.query('sinceVersion');
    const sinceRaw = c.req.query('since');

    const sinceVersion =
      sinceVersionRaw !== undefined && sinceVersionRaw !== ''
        ? Number(sinceVersionRaw)
        : undefined;
    const since =
      sinceRaw && !Number.isNaN(Date.parse(sinceRaw)) ? new Date(sinceRaw) : null;

    const result = await syncService.pullState(authUser.id, {
      sinceVersion: Number.isInteger(sinceVersion) ? sinceVersion : undefined,
      since,
    });
    return c.json(result, 200);
  });

  router.put('/state', async (c) => {
    const authUser = c.get('authUser');
    const body = updateStateSchema.parse(await c.req.json());
    const state = await syncService.updateState(authUser.id, body);
    return c.json({ state }, 200);
  });

  router.get('/notes', async (c) => {
    const authUser = c.get('authUser');
    const trackUri = c.req.query('trackUri') || undefined;
    const notes = await syncService.listNotes(authUser.id, trackUri);
    return c.json({ notes }, 200);
  });

  router.put('/notes', async (c) => {
    const authUser = c.get('authUser');
    const body = upsertNoteSchema.parse(await c.req.json());
    const note = await syncService.upsertNote(authUser.id, body);
    return c.json({ note }, 200);
  });

  router.delete('/notes', async (c) => {
    const authUser = c.get('authUser');
    const trackUri = c.req.query('trackUri');
    if (!trackUri) {
      return c.json(
        { error: { code: 'VALIDATION_ERROR', message: 'trackUri query parameter is required.' } },
        400
      );
    }
    await syncService.deleteNote(authUser.id, trackUri);
    return c.body(null, 204);
  });

  return router;
}
