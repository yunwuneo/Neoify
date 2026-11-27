import { Hono } from 'hono';
import { cors } from 'hono/cors';
import { logger } from 'hono/logger';
import type { AppConfig } from './config.js';
import { handleAppError } from './middleware/error-handler.js';
import { createRateLimitMiddleware } from './middleware/rate-limit.js';
import type { AppleIdentityVerifier } from './modules/auth/apple.js';
import { TokenService } from './modules/auth/jwt.js';
import type { AuthRepository } from './modules/auth/repository.js';
import { createAuthRoutes } from './modules/auth/routes.js';
import { AuthService } from './modules/auth/service.js';
import {
  InMemoryScrobbleRepository,
  type ScrobbleRepository,
} from './modules/scrobbles/repository.js';
import { createScrobbleRoutes } from './modules/scrobbles/routes.js';
import { ScrobbleService } from './modules/scrobbles/service.js';
import {
  InMemorySnapshotRepository,
  type SnapshotRepository,
} from './modules/snapshots/repository.js';
import { createSnapshotRoutes } from './modules/snapshots/routes.js';
import { SnapshotService } from './modules/snapshots/service.js';
import {
  InMemorySyncRepository,
  type SyncRepository,
} from './modules/sync/repository.js';
import { createSyncRoutes } from './modules/sync/routes.js';
import { SyncService } from './modules/sync/service.js';
import {
  RemoteLrclibFetcher,
  type LrclibFetcher,
} from './modules/lyrics/lrclib.js';
import {
  InMemoryLyricsRepository,
  type LyricsRepository,
} from './modules/lyrics/repository.js';
import { createLyricsRoutes } from './modules/lyrics/routes.js';
import { LyricsCenterService } from './modules/lyrics/service.js';
import {
  OpenAICompatibleLLMClient,
  type LLMClient,
} from './modules/ai/llm-client.js';
import {
  InMemoryAIInsightsRepository,
  type AIInsightsRepository,
} from './modules/ai/repository.js';
import { createAIRoutes } from './modules/ai/routes.js';
import { AIAssistantService } from './modules/ai/service.js';

export const APP_VERSION = '0.4.0';

export interface CreateAppDependencies {
  config: AppConfig;
  authRepository: AuthRepository;
  scrobbleRepository?: ScrobbleRepository;
  snapshotRepository?: SnapshotRepository;
  syncRepository?: SyncRepository;
  lyricsRepository?: LyricsRepository;
  lrclibFetcher?: LrclibFetcher;
  aiInsightsRepository?: AIInsightsRepository;
  llmClient?: LLMClient;
  appleVerifier: AppleIdentityVerifier;
  enableLogger?: boolean;
  now?: () => Date;
}

export function createApp(deps: CreateAppDependencies) {
  const app = new Hono();

  if (deps.enableLogger ?? deps.config.nodeEnv !== 'test') {
    app.use('*', logger());
  }

  const allowAllOrigins = deps.config.corsOrigins.includes('*');
  app.use(
    '*',
    cors({
      origin: (origin) => {
        if (allowAllOrigins) return origin || '*';
        return deps.config.corsOrigins.includes(origin) ? origin : '';
      },
      allowHeaders: ['Authorization', 'Content-Type'],
      allowMethods: ['GET', 'POST', 'PUT', 'PATCH', 'DELETE', 'OPTIONS'],
      maxAge: 86400,
    })
  );

  app.onError(handleAppError);

  const tokenService = new TokenService({
    secret: deps.config.jwtAccessSecret,
    issuer: deps.config.jwtIssuer,
    audience: deps.config.jwtAudience,
    accessTtlSeconds: deps.config.jwtAccessTtlSeconds,
  });

  const authService = new AuthService({
    repository: deps.authRepository,
    tokenService,
    appleVerifier: deps.appleVerifier,
    refreshTokenTtlDays: deps.config.refreshTokenTtlDays,
    now: deps.now,
  });

  const llmClient =
    deps.llmClient ??
    new OpenAICompatibleLLMClient({
      baseUrl: deps.config.aiBaseUrl,
      apiKey: deps.config.aiApiKey,
      model: deps.config.aiModel,
      timeoutMs: deps.config.aiTimeoutMs,
    });

  app.get('/health', (c) => {
    return c.json({
      status: 'ok',
      service: 'neoify-backend',
      version: APP_VERSION,
      appleSignInEnabled: authService.isAppleSignInEnabled,
      aiAssistantEnabled: llmClient.isConfigured,
    });
  });

  const authRateLimiter = createRateLimitMiddleware({
    windowMs: deps.config.authRateLimitWindowMs,
    maxRequests: deps.config.authRateLimitMaxRequests,
    now: deps.now ? () => deps.now!().getTime() : undefined,
  });

  app.use('/v1/auth/*', authRateLimiter);
  app.route('/v1/auth', createAuthRoutes(authService, tokenService));

  const scrobbleService = new ScrobbleService(
    deps.scrobbleRepository ?? new InMemoryScrobbleRepository(),
    deps.now
  );
  app.route('/v1/scrobbles', createScrobbleRoutes(scrobbleService, tokenService));

  const snapshotService = new SnapshotService(
    deps.snapshotRepository ?? new InMemorySnapshotRepository()
  );
  app.route('/v1/playlists', createSnapshotRoutes(snapshotService, tokenService));

  const syncService = new SyncService(
    deps.syncRepository ?? new InMemorySyncRepository(),
    deps.now
  );
  app.route('/v1/sync', createSyncRoutes(syncService, tokenService));

  const lyricsService = new LyricsCenterService(
    deps.lyricsRepository ?? new InMemoryLyricsRepository(),
    deps.lrclibFetcher ?? new RemoteLrclibFetcher(),
    deps.now
  );
  app.route('/v1/lyrics', createLyricsRoutes(lyricsService, tokenService));

  const aiService = new AIAssistantService(
    llmClient,
    deps.aiInsightsRepository ?? new InMemoryAIInsightsRepository(),
    scrobbleService,
    deps.now
  );
  app.route('/v1/ai', createAIRoutes(aiService, tokenService));

  app.notFound((c) => {
    return c.json(
      {
        error: {
          code: 'NOT_FOUND',
          message: `Route ${c.req.method} ${c.req.path} not found.`,
        },
      },
      404
    );
  });

  return app;
}
