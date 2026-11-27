import 'dotenv/config';
import { serve } from '@hono/node-server';
import { createApp } from './app.js';
import { loadConfig } from './config.js';
import { createDatabase, runMigrations } from './db/index.js';
import { RemoteAppleIdentityVerifier } from './modules/auth/apple.js';
import { DrizzleAuthRepository } from './modules/auth/repository.js';
import { DrizzleScrobbleRepository } from './modules/scrobbles/repository.js';
import { DrizzleSnapshotRepository } from './modules/snapshots/repository.js';
import { DrizzleSyncRepository } from './modules/sync/repository.js';
import { DrizzleLyricsRepository } from './modules/lyrics/repository.js';
import { DrizzleAIInsightsRepository } from './modules/ai/repository.js';

async function bootstrap() {
  const config = loadConfig();
  const database = createDatabase(config.databaseUrl);

  if (config.autoMigrate) {
    console.log('[neoify-backend] Running pending database migrations...');
    await runMigrations(database.db);
  }

  const app = createApp({
    config,
    authRepository: new DrizzleAuthRepository(database.db),
    scrobbleRepository: new DrizzleScrobbleRepository(database.db),
    snapshotRepository: new DrizzleSnapshotRepository(database.db),
    syncRepository: new DrizzleSyncRepository(database.db),
    lyricsRepository: new DrizzleLyricsRepository(database.db),
    aiInsightsRepository: new DrizzleAIInsightsRepository(database.db),
    appleVerifier: new RemoteAppleIdentityVerifier(config.appleAllowedAudiences),
  });

  const server = serve(
    {
      fetch: app.fetch,
      port: config.port,
    },
    (info) => {
      console.log(`[neoify-backend] Listening on http://0.0.0.0:${info.port}`);
    }
  );

  const shutdown = async (signal: string) => {
    console.log(`[neoify-backend] Received ${signal}, shutting down gracefully...`);
    server.close();
    await database.close();
    process.exit(0);
  };

  process.on('SIGINT', () => {
    void shutdown('SIGINT');
  });
  process.on('SIGTERM', () => {
    void shutdown('SIGTERM');
  });
}

bootstrap().catch((error) => {
  console.error('[neoify-backend] Fatal startup error:', error);
  process.exit(1);
});
