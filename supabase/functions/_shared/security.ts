export const corsHeaders = {
  'Access-Control-Allow-Origin': '*',
  'Access-Control-Allow-Headers': 'authorization, x-client-info, apikey, content-type',
  'Access-Control-Allow-Methods': 'POST, OPTIONS',
  'Content-Type': 'application/json; charset=utf-8',
};

export function jsonResponse(
  body: Record<string, unknown>,
  status = 200,
): Response {
  return new Response(JSON.stringify(body), {
    status,
    headers: corsHeaders,
  });
}

/// The functions are public endpoints for app users who don't sign in.
/// Require this project's publishable key, while treating it as public.
export function hasValidProjectKey(request: Request): boolean {
  const supplied = request.headers.get('apikey');
  if (!supplied) return false;

  const accepted = new Set<string>();
  const legacyAnonKey = Deno.env.get('SUPABASE_ANON_KEY');
  if (legacyAnonKey) accepted.add(legacyAnonKey);

  const publishableKeys = Deno.env.get('SUPABASE_PUBLISHABLE_KEYS');
  if (publishableKeys) {
    try {
      const parsed = JSON.parse(publishableKeys) as Record<string, unknown>;
      for (const key of Object.values(parsed)) {
        if (typeof key === 'string') accepted.add(key);
      }
    } catch {
      return false;
    }
  }

  return accepted.has(supplied);
}

type Bucket = { startedAt: number; count: number };
const buckets = new Map<string, Bucket>();

/// Best-effort per-IP limit within each warm Edge Function instance. The
/// raw client address is never retained or logged.
export async function allowRequest(
  request: Request,
  scope: string,
  limit: number,
  windowMs = 60_000,
): Promise<boolean> {
  const forwarded = request.headers.get('cf-connecting-ip') ??
    request.headers.get('x-forwarded-for')?.split(',')[0]?.trim() ??
    request.headers.get('x-real-ip') ??
    'unknown';
  const bytes = new TextEncoder().encode(`${scope}:${forwarded}`);
  const digest = await crypto.subtle.digest('SHA-256', bytes);
  const hash = Array.from(new Uint8Array(digest))
    .map((byte) => byte.toString(16).padStart(2, '0'))
    .join('');

  const now = Date.now();
  if (buckets.size > 5000) {
    for (const [key, bucket] of buckets) {
      if (now - bucket.startedAt >= windowMs) buckets.delete(key);
    }
  }

  const bucket = buckets.get(hash);
  if (!bucket || now - bucket.startedAt >= windowMs) {
    buckets.set(hash, { startedAt: now, count: 1 });
    return true;
  }
  if (bucket.count >= limit) return false;
  bucket.count += 1;
  return true;
}

export async function readJson(
  request: Request,
  maxBytes: number,
): Promise<Record<string, unknown> | null> {
  const declaredLength = Number(request.headers.get('content-length') ?? 0);
  if (declaredLength > maxBytes) return null;

  const raw = await request.text();
  if (new TextEncoder().encode(raw).length > maxBytes) return null;

  try {
    const value: unknown = JSON.parse(raw);
    if (typeof value !== 'object' || value === null || Array.isArray(value)) {
      return null;
    }
    return value as Record<string, unknown>;
  } catch {
    return null;
  }
}

export function hasOnlyFields(
  body: Record<string, unknown>,
  allowed: readonly string[],
): boolean {
  return Object.keys(body).every((key) => allowed.includes(key));
}
