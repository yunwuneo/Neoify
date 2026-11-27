import type { MiddlewareHandler } from 'hono';

export interface RateLimitOptions {
  windowMs: number;
  maxRequests: number;
  now?: () => number;
}

interface Bucket {
  count: number;
  resetAt: number;
}

function extractClientKey(headers: Headers): string {
  const forwarded = headers.get('x-forwarded-for');
  if (forwarded) {
    const first = forwarded.split(',')[0]?.trim();
    if (first) return first;
  }
  const realIp = headers.get('x-real-ip')?.trim();
  if (realIp) return realIp;
  return 'local';
}

export function createRateLimitMiddleware(options: RateLimitOptions): MiddlewareHandler {
  const buckets = new Map<string, Bucket>();
  const now = options.now ?? (() => Date.now());
  let lastCleanupAt = now();

  return async (c, next) => {
    const currentTime = now();
    if (currentTime - lastCleanupAt > options.windowMs) {
      for (const [key, bucket] of buckets) {
        if (bucket.resetAt <= currentTime) {
          buckets.delete(key);
        }
      }
      lastCleanupAt = currentTime;
    }

    const clientKey = extractClientKey(c.req.raw.headers);
    const existing = buckets.get(clientKey);

    let bucket: Bucket;
    if (!existing || existing.resetAt <= currentTime) {
      bucket = { count: 0, resetAt: currentTime + options.windowMs };
      buckets.set(clientKey, bucket);
    } else {
      bucket = existing;
    }

    bucket.count += 1;

    const remaining = Math.max(0, options.maxRequests - bucket.count);
    c.header('X-RateLimit-Limit', String(options.maxRequests));
    c.header('X-RateLimit-Remaining', String(remaining));

    if (bucket.count > options.maxRequests) {
      const retryAfterSeconds = Math.max(1, Math.ceil((bucket.resetAt - currentTime) / 1000));
      c.header('Retry-After', String(retryAfterSeconds));
      return c.json(
        {
          error: {
            code: 'RATE_LIMITED',
            message: 'Too many requests. Please try again later.',
          },
        },
        429
      );
    }

    await next();
  };
}
