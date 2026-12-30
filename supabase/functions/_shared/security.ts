export const corsHeaders = {
  'Access-Control-Allow-Origin': '*',
  'Access-Control-Allow-Headers': 'authorization, x-client-info, apikey, content-type',
  'Access-Control-Allow-Methods': 'POST, OPTIONS',
  'Content-Type': 'application/json; charset=utf-8',
};

type DenoRuntime = {
  env?: { get(key: string): string | undefined };
  serve?: (handler: (request: Request) => Response | Promise<Response>) => void;
};

type NodeProcess = {
  env?: Record<string, string | undefined>;
};

export function getEnv(name: string): string | undefined {
  const deno = (globalThis as { Deno?: DenoRuntime }).Deno;
  if (deno?.env) return deno.env.get(name);
  const proc = (globalThis as { process?: NodeProcess }).process;
  return proc?.env?.[name];
}

export function serveIfDeno(
  handler: (request: Request) => Response | Promise<Response>,
): void {
  const deno = (globalThis as { Deno?: DenoRuntime }).Deno;
  if (typeof deno?.serve === 'function') {
    deno.serve((request: Request) => handler(request));
  }
}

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
  const legacyAnonKey = getEnv('SUPABASE_ANON_KEY');
  if (legacyAnonKey) accepted.add(legacyAnonKey);

  const singlePublishable = getEnv('SUPABASE_PUBLISHABLE_KEY');
  if (singlePublishable) accepted.add(singlePublishable);

  const publishableKeys = getEnv('SUPABASE_PUBLISHABLE_KEYS');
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

export function resetLocalBucketsForTests(): void {
  buckets.clear();
}

/// Extracts the most trustworthy client IP available behind Supabase/Cloudflare:
/// 1) cf-connecting-ip (set by Cloudflare edge, cannot be spoofed by clients)
/// 2) last entry of x-forwarded-for (appended by the reverse proxy, not the first spoofable hop)
/// 3) x-real-ip
/// 4) 'unknown' (shared conservative bucket)
export function extractClientIp(request: Request): string {
  const cfIp = request.headers.get('cf-connecting-ip')?.trim();
  if (cfIp) return cfIp;

  const xff = request.headers.get('x-forwarded-for');
  if (xff) {
    const hops = xff.split(',').map((h) => h.trim()).filter((h) => h.length > 0);
    if (hops.length > 0) return hops[hops.length - 1];
  }

  const realIp = request.headers.get('x-real-ip')?.trim();
  if (realIp) return realIp;

  return 'unknown';
}

async function hashIdentifier(scope: string, raw: string): Promise<string> {
  const bytes = new TextEncoder().encode(`${scope}:${raw}`);
  const digest = await crypto.subtle.digest('SHA-256', bytes);
  return Array.from(new Uint8Array(digest))
    .map((byte) => byte.toString(16).padStart(2, '0'))
    .join('');
}

function getSecretKeyNames(): string {
  const raw = getEnv('SUPABASE_SECRET_KEYS');
  if (!raw) return 'unset';
  try {
    const parsed = JSON.parse(raw);
    if (parsed && typeof parsed === 'object' && !Array.isArray(parsed)) {
      const names = Object.keys(parsed as Record<string, unknown>);
      return names.length > 0 ? names.join(',') : 'empty_object';
    }
    return 'non_object_json';
  } catch {
    return 'invalid_json';
  }
}

async function readPostgrestErrorCode(response: Response): Promise<string | undefined> {
  try {
    const parsed = (await response.json()) as Record<string, unknown>;
    const code = parsed?.['code'];
    if (typeof code === 'string' && /^[A-Za-z0-9_-]{1,32}$/.test(code)) {
      return code;
    }
  } catch {
    // Corps non-JSON ou vide.
  }
  return undefined;
}

export function getServerKey(): string | undefined {
  const raw = getEnv('SUPABASE_SECRET_KEYS');
  if (raw) {
    try {
      const key = (JSON.parse(raw) as Record<string, unknown>)?.['default'];
      if (typeof key === 'string' && key) return key;
    } catch {
      // JSON invalide : on tente l'ancienne clé.
    }
  }
  return getEnv('SUPABASE_SERVICE_ROLE_KEY') || undefined;
}

/// Calls public.check_and_increment_rate_limit(p_identifier, p_endpoint,
/// p_max_requests, p_window_seconds) via PostgREST with the server secret key.
/// Fail-closed: any missing config, network failure, timeout, non-2xx HTTP
/// status or non-true response blocks the request (returns false).
export async function checkDbRateLimit(
  identifier: string,
  endpoint: string,
  maxRequests: number,
  windowSeconds: number,
  fetchImpl: typeof fetch = fetch,
): Promise<boolean> {
  const supabaseUrl = getEnv('SUPABASE_URL')?.replace(/\/+$/, '');
  const serverKey = getServerKey();
  if (!supabaseUrl || !serverKey) {
    console.error(
      `[rate_limit] reason=missing_config secret_key_names=${getSecretKeyNames()}`,
    );
    return false;
  }
  if (maxRequests <= 0 || windowSeconds <= 0) return false;

  const headers: Record<string, string> = {
    apikey: serverKey,
    'Content-Type': 'application/json',
  };
  // Une clé sb_secret_ n'est pas un JWT.
  if (!serverKey.startsWith('sb_')) {
    headers.Authorization = `Bearer ${serverKey}`;
  }

  const controller = new AbortController();
  const timeout = setTimeout(() => controller.abort(), 4_000);
  try {
    const response = await fetchImpl(
      `${supabaseUrl}/rest/v1/rpc/check_and_increment_rate_limit`,
      {
        method: 'POST',
        headers,
        signal: controller.signal,
        body: JSON.stringify({
          p_identifier: identifier,
          p_endpoint: endpoint,
          p_max_requests: maxRequests,
          p_window_seconds: windowSeconds,
        }),
      },
    );
    if (!response.ok) {
      const pgCode = await readPostgrestErrorCode(response);
      console.error(
        `[rate_limit] reason=rpc_http_${response.status}` +
          (pgCode ? ` postgrest_code=${pgCode}` : '') +
          ` secret_key_names=${getSecretKeyNames()}`,
      );
      return false;
    }
    const allowed: unknown = await response.json();
    if (allowed !== true) {
      console.error(
        `[rate_limit] reason=rpc_non_true secret_key_names=${getSecretKeyNames()}`,
      );
      return false;
    }
    return true;
  } catch (err) {
    const errName = err instanceof Error && err.name ? err.name : typeof err;
    console.error(
      `[rate_limit] reason=rpc_fetch_error:${errName} secret_key_names=${getSecretKeyNames()}`,
    );
    return false;
  } finally {
    clearTimeout(timeout);
  }
}

/// Persistent per-IP rate limit (with in-memory fast-fail pre-check).
/// Fail-closed: any error in hashing or DB RPC denies the request.
export async function allowRequest(
  request: Request,
  scope: string,
  limit: number,
  windowMs = 60_000,
  fetchImpl: typeof fetch = fetch,
): Promise<boolean> {
  try {
    const ip = extractClientIp(request);
    const hash = await hashIdentifier(scope, ip);

    const now = Date.now();
    if (buckets.size > 5000) {
      for (const [key, bucket] of buckets) {
        if (now - bucket.startedAt >= windowMs) buckets.delete(key);
      }
    }

    const bucket = buckets.get(hash);
    if (bucket && now - bucket.startedAt < windowMs && bucket.count >= limit) {
      return false;
    }

    const windowSeconds = Math.max(1, Math.ceil(windowMs / 1000));
    const allowed = await checkDbRateLimit(
      hash,
      `${scope}:ip`,
      limit,
      windowSeconds,
      fetchImpl,
    );
    if (!allowed) return false;

    if (!bucket || now - bucket.startedAt >= windowMs) {
      buckets.set(hash, { startedAt: now, count: 1 });
    } else {
      bucket.count += 1;
    }
    return true;
  } catch {
    return false;
  }
}

/// Persistent daily per-IP quota for costly endpoints. Fail-closed on any error.
export async function allowDailyIpLimit(
  request: Request,
  scope: string,
  dailyIpLimit: number,
  fetchImpl: typeof fetch = fetch,
): Promise<boolean> {
  try {
    const ip = extractClientIp(request);
    const hash = await hashIdentifier(`${scope}:daily`, ip);
    return await checkDbRateLimit(
      hash,
      `${scope}:ip_daily`,
      dailyIpLimit,
      86_400,
      fetchImpl,
    );
  } catch {
    return false;
  }
}

/// Persistent daily global cap across all users/IPs for costly endpoints
/// (e.g. gemini-proxy, jev-proxy). Fail-closed on any error.
export async function allowDailyGlobalLimit(
  scope: string,
  dailyLimit: number,
  fetchImpl: typeof fetch = fetch,
): Promise<boolean> {
  try {
    return await checkDbRateLimit(
      'global',
      `${scope}:daily`,
      dailyLimit,
      86_400,
      fetchImpl,
    );
  } catch {
    return false;
  }
}

/// Reads and parses a JSON object while strictly enforcing maxBytes even when
/// Content-Length is omitted (chunked transfer encoding).
export async function readJson(
  request: Request,
  maxBytes: number,
): Promise<Record<string, unknown> | null> {
  const declaredRaw = request.headers.get('content-length');
  if (declaredRaw !== null) {
    const declaredLength = Number(declaredRaw);
    if (!Number.isFinite(declaredLength) || declaredLength < 0 || declaredLength > maxBytes) {
      return null;
    }
  }

  let rawBytes: Uint8Array;
  if (request.body) {
    const reader = request.body.getReader();
    const chunks: Uint8Array[] = [];
    let total = 0;
    try {
      while (true) {
        const { done, value } = await reader.read();
        if (done) break;
        if (!value) continue;
        total += value.byteLength;
        if (total > maxBytes) {
          await reader.cancel().catch(() => {});
          return null;
        }
        chunks.push(value);
      }
    } catch {
      return null;
    }
    rawBytes = new Uint8Array(total);
    let offset = 0;
    for (const chunk of chunks) {
      rawBytes.set(chunk, offset);
      offset += chunk.byteLength;
    }
  } else {
    const text = await request.text();
    rawBytes = new TextEncoder().encode(text);
    if (rawBytes.byteLength > maxBytes) return null;
  }

  try {
    const raw = new TextDecoder('utf-8', { fatal: true }).decode(rawBytes);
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
