import 'dotenv/config';
import { loadConfig } from '../config.js';
import { createDatabase, runMigrations } from './index.js';

async function main() {
  const config = loadConfig();
  const handle = createDatabase(config.databaseUrl);
  try {
    await runMigrations(handle.db);
    console.log('[neoify-backend] Database migrations completed successfully.');
  } finally {
    await handle.close();
  }
}

main().catch((error) => {
  console.error('[neoify-backend] Database migration failed:', error);
  process.exit(1);
});
