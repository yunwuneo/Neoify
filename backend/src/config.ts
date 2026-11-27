import { z } from 'zod';

const envSchema = z.object({
  NODE_ENV: z.enum(['development', 'test', 'production']).default('development'),
  PORT: z.coerce.number().int().min(1).max(65535).default(8787),
  DATABASE_URL: z
    .string()
    .min(1, 'DATABASE_URL is required')
    .default('postgresql://neoify:neoify@localhost:5432/neoify'),
  AUTO_MIGRATE: z
    .string()
    .optional()
    .transform((value) => (value === undefined ? true : value.toLowerCase() !== 'false')),
  JWT_ACCESS_SECRET: z
    .string()
    .min(32, 'JWT_ACCESS_SECRET must be at least 32 characters long'),
  JWT_ISSUER: z.string().min(1).default('neoify-backend'),
  JWT_AUDIENCE: z.string().min(1).default('neoify-client'),
  JWT_ACCESS_TTL_SECONDS: z.coerce.number().int().min(60).max(3600).default(900),
  REFRESH_TOKEN_TTL_DAYS: z.coerce.number().int().min(1).max(180).default(30),
  APPLE_ALLOWED_AUDIENCES: z.string().default('com.neo.neoify.ios,com.neo.neoify.macos'),
  CORS_ORIGINS: z.string().default('*'),
  AUTH_RATE_LIMIT_WINDOW_MS: z.coerce.number().int().min(1000).default(60_000),
  AUTH_RATE_LIMIT_MAX_REQUESTS: z.coerce.number().int().min(1).default(30),
  AI_BASE_URL: z.string().optional().default(''),
  AI_API_KEY: z.string().optional().default(''),
  AI_MODEL: z.string().optional().default('gpt-4.1-mini'),
  AI_TIMEOUT_MS: z.coerce.number().int().min(5000).max(120_000).default(45_000),
});

export interface AppConfig {
  nodeEnv: 'development' | 'test' | 'production';
  port: number;
  databaseUrl: string;
  autoMigrate: boolean;
  jwtAccessSecret: string;
  jwtIssuer: string;
  jwtAudience: string;
  jwtAccessTtlSeconds: number;
  refreshTokenTtlDays: number;
  appleAllowedAudiences: string[];
  corsOrigins: string[];
  authRateLimitWindowMs: number;
  authRateLimitMaxRequests: number;
  aiBaseUrl?: string | null;
  aiApiKey?: string | null;
  aiModel?: string;
  aiTimeoutMs?: number;
}

function parseCommaList(raw: string): string[] {
  return raw
    .split(',')
    .map((item) => item.trim())
    .filter((item) => item.length > 0);
}

export function loadConfig(env: Record<string, string | undefined> = process.env): AppConfig {
  const parsed = envSchema.parse(env);
  return {
    nodeEnv: parsed.NODE_ENV,
    port: parsed.PORT,
    databaseUrl: parsed.DATABASE_URL,
    autoMigrate: parsed.AUTO_MIGRATE,
    jwtAccessSecret: parsed.JWT_ACCESS_SECRET,
    jwtIssuer: parsed.JWT_ISSUER,
    jwtAudience: parsed.JWT_AUDIENCE,
    jwtAccessTtlSeconds: parsed.JWT_ACCESS_TTL_SECONDS,
    refreshTokenTtlDays: parsed.REFRESH_TOKEN_TTL_DAYS,
    appleAllowedAudiences: parseCommaList(parsed.APPLE_ALLOWED_AUDIENCES),
    corsOrigins: parseCommaList(parsed.CORS_ORIGINS),
    authRateLimitWindowMs: parsed.AUTH_RATE_LIMIT_WINDOW_MS,
    authRateLimitMaxRequests: parsed.AUTH_RATE_LIMIT_MAX_REQUESTS,
    aiBaseUrl: parsed.AI_BASE_URL.trim() || null,
    aiApiKey: parsed.AI_API_KEY.trim() || null,
    aiModel: parsed.AI_MODEL.trim() || 'gpt-4.1-mini',
    aiTimeoutMs: parsed.AI_TIMEOUT_MS,
  };
}
