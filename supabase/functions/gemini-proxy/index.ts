import {
  allowDailyGlobalLimit,
  allowDailyIpLimit,
  allowRequest,
  corsHeaders,
  getEnv,
  hasOnlyFields,
  hasValidProjectKey,
  jsonResponse,
  readJson,
  serveIfDeno,
} from '../_shared/security.ts';

const allowedRequestFields = [
  'prompt',
  'history',
  'model',
  'temperature',
  'maxOutputTokens',
  'preferredTransport',
  'responseStyle',
] as const;

/// Allowlist stricte des modèles économiques autorisés côté serveur.
export const ALLOWED_GEMINI_MODELS = new Set([
  'gemini-flash-latest',
  'gemini-3.5-flash-lite',
]);

/// Modèle économique de repli utilisé uniquement après double 503 sur le modèle demandé.
export const FALLBACK_GEMINI_MODEL = 'gemini-3.5-flash-lite';

/// Budget global strictement inférieur au timeout client (42 s dans GeminiService / 45 s UI).
export const GEMINI_TOTAL_BUDGET_MS = 34_000;
export const GEMINI_ATTEMPT_TIMEOUT_MS = 12_000;
export const GEMINI_RETRY_DELAY_MS = 800;

/// 25 req/min/IP (IP mobiles CGNAT partagées à Abidjan),
/// 150 req/24h/IP et 1 000 req/24h global (plafond de coût journalier).
export const GEMINI_IP_LIMIT_PER_MIN = 25;
export const GEMINI_DAILY_IP_LIMIT = 150;
export const GEMINI_DAILY_GLOBAL_LIMIT = 1_000;

const transports = new Set(['SOTRA', 'Gbaka', 'Woro-Woro', 'Yango', 'Aucun']);
const responseStyles = new Set(['Concise', 'Simple', 'Detaillee']);
const outputTokenOptions = new Set([256, 512, 1024, 2048]);

type ChatMessage = { role: 'user' | 'assistant'; text: string };

export async function handleRequest(
  request: Request,
  fetchImpl: typeof fetch = fetch,
  retryDelayMs = GEMINI_RETRY_DELAY_MS,
): Promise<Response> {
  if (request.method === 'OPTIONS') {
    return new Response('ok', { headers: corsHeaders });
  }
  if (request.method !== 'POST') {
    return jsonResponse({ error: 'method_not_allowed' }, 405);
  }
  // 1) Vérification apikey
  if (!hasValidProjectKey(request)) {
    return jsonResponse({ error: 'invalid_project_key' }, 401);
  }
  // 2) Limite IP par minute
  if (!await allowRequest(request, 'gemini', GEMINI_IP_LIMIT_PER_MIN, 60_000, fetchImpl)) {
    return jsonResponse({ error: 'rate_limited' }, 429);
  }

  // 3) Validation complète du corps avant toute consommation de quota journalier
  const body = await readJson(request, 16_000);
  if (!body || !hasOnlyFields(body, allowedRequestFields)) {
    return jsonResponse({ error: 'invalid_request' }, 400);
  }

  const prompt = body.prompt;
  const model = body.model;
  const temperature = body.temperature;
  const maxOutputTokens = body.maxOutputTokens;
  const preferredTransport = body.preferredTransport;
  const responseStyle = body.responseStyle;
  const rawHistory = body.history;

  if (typeof prompt !== 'string' || prompt.trim().length === 0 || prompt.length > 6000) {
    return jsonResponse({ error: 'invalid_prompt' }, 400);
  }
  if (typeof model !== 'string' || !ALLOWED_GEMINI_MODELS.has(model)) {
    return jsonResponse({ error: 'invalid_model' }, 400);
  }
  if (typeof temperature !== 'number' || !Number.isFinite(temperature) ||
      temperature < 0 || temperature > 2) {
    return jsonResponse({ error: 'invalid_temperature' }, 400);
  }
  if (typeof maxOutputTokens !== 'number' || !outputTokenOptions.has(maxOutputTokens)) {
    return jsonResponse({ error: 'invalid_output_limit' }, 400);
  }
  if (typeof preferredTransport !== 'string' || !transports.has(preferredTransport)) {
    return jsonResponse({ error: 'invalid_transport' }, 400);
  }
  if (typeof responseStyle !== 'string' || !responseStyles.has(responseStyle)) {
    return jsonResponse({ error: 'invalid_response_style' }, 400);
  }
  if (!Array.isArray(rawHistory) || rawHistory.length > 10) {
    return jsonResponse({ error: 'invalid_history' }, 400);
  }

  const history: ChatMessage[] = [];
  let totalTextLength = prompt.length;
  for (const item of rawHistory) {
    if (typeof item !== 'object' || item === null || Array.isArray(item)) {
      return jsonResponse({ error: 'invalid_history' }, 400);
    }
    const message = item as Record<string, unknown>;
    if (!hasOnlyFields(message, ['role', 'text']) ||
        (message.role !== 'user' && message.role !== 'assistant') ||
        typeof message.text !== 'string' || message.text.length > 3000) {
      return jsonResponse({ error: 'invalid_history' }, 400);
    }
    totalTextLength += message.text.length;
    history.push({ role: message.role, text: message.text });
  }
  if (totalTextLength > 12_000) {
    return jsonResponse({ error: 'prompt_too_large' }, 413);
  }

  const apiKey = getEnv('GEMINI_API_KEY');
  if (!apiKey) {
    return jsonResponse({ error: 'proxy_misconfigured' }, 503);
  }

  // 4) Quota journalier par IP
  if (!await allowDailyIpLimit(request, 'gemini', GEMINI_DAILY_IP_LIMIT, fetchImpl)) {
    return jsonResponse({ error: 'daily_ip_quota_reached' }, 429);
  }
  // 5) Quota journalier global (uniquement pour les requêtes valides)
  if (!await allowDailyGlobalLimit('gemini', GEMINI_DAILY_GLOBAL_LIMIT, fetchImpl)) {
    return jsonResponse({ error: 'daily_quota_reached' }, 429);
  }

  // 6) Appel externe Gemini

  const preference = preferredTransport === 'Aucun'
    ? 'Aucun mode préféré : choisis selon le besoin.'
    : `Transport préféré : ${preferredTransport}.`;
  const systemInstruction = [
    'Tu es TransitBot, assistant de mobilité spécialisé dans les transports à Abidjan.',
    'Réponds en français, sans inventer les horaires, tarifs ou informations inconnus.',
    'Aide à comparer les itinéraires, les correspondances, la durée et le coût.',
    preference,
    `Style demandé : ${responseStyle}.`,
  ].join(' ');
  const contents = [
    ...history.map((message) => ({
      role: message.role === 'assistant' ? 'model' : 'user',
      parts: [{ text: message.text }],
    })),
    { role: 'user', parts: [{ text: prompt.trim() }] },
  ];

  const payload = JSON.stringify({
    systemInstruction: { parts: [{ text: systemInstruction }] },
    contents,
    generationConfig: { temperature, maxOutputTokens },
  });

  // Plan strict : 1 essai initial, 1 seul réessai sur 503, puis 1 seul repli sur
  // FALLBACK_GEMINI_MODEL (si différent du modèle demandé), sans recompter les quotas.
  const attempts: Array<{ targetModel: string; isFallback: boolean }> = [
    { targetModel: model, isFallback: false },
    { targetModel: model, isFallback: false },
    ...(model !== FALLBACK_GEMINI_MODEL
      ? [{ targetModel: FALLBACK_GEMINI_MODEL, isFallback: true }]
      : []),
  ];

  const deadline = Date.now() + GEMINI_TOTAL_BUDGET_MS;

  for (let i = 0; i < attempts.length; i++) {
    const { targetModel, isFallback } = attempts[i];
    const attemptNumber = i + 1;

    // Court délai avant le seul réessai sur le même modèle (pas avant le repli).
    if (i === 1 && retryDelayMs > 0) {
      const remainingBeforeWait = deadline - Date.now();
      if (remainingBeforeWait <= 1_000) {
        return jsonResponse({ error: 'provider_timeout' }, 504);
      }
      const waitMs = Math.min(retryDelayMs, remainingBeforeWait - 1_000);
      await new Promise((resolve) => setTimeout(resolve, waitMs));
    }

    const remainingMs = deadline - Date.now();
    if (remainingMs <= 500) {
      return jsonResponse({ error: 'provider_timeout' }, 504);
    }
    const attemptTimeoutMs = Math.min(GEMINI_ATTEMPT_TIMEOUT_MS, remainingMs);

    const controller = new AbortController();
    const timeout = setTimeout(() => controller.abort(), attemptTimeoutMs);
    try {
      const upstream = await fetchImpl(
        `https://generativelanguage.googleapis.com/v1beta/models/${encodeURIComponent(targetModel)}:generateContent?key=${encodeURIComponent(apiKey)}`,
        {
          method: 'POST',
          headers: { 'Content-Type': 'application/json' },
          signal: controller.signal,
          body: payload,
        },
      );

      if (!upstream.ok) {
        let googleStatus = '';
        try {
          const errBody = (await upstream.json()) as {
            error?: { status?: unknown };
          };
          const rawStatus = errBody?.error?.status;
          if (
            typeof rawStatus === 'string' &&
            /^[A-Z0-9_]{1,40}$/.test(rawStatus)
          ) {
            googleStatus = rawStatus;
          }
        } catch {
          // Corps d'erreur non-JSON ou vide.
        }
        console.error(
          `[gemini_proxy] model=${targetModel} fallback=${isFallback} attempt=${attemptNumber} upstream_status=${upstream.status}` +
            (googleStatus ? ` error_status=${googleStatus}` : ''),
        );

        // Réessai / repli autorisé UNIQUEMENT sur 503 (jamais sur 4xx).
        if (upstream.status === 503 && i < attempts.length - 1) {
          continue;
        }
        if (upstream.status === 401 || upstream.status === 403) {
          return jsonResponse({ error: 'provider_key_invalid' }, 502);
        }
        if (upstream.status === 404) {
          return jsonResponse({ error: 'model_not_found' }, 404);
        }
        if (upstream.status === 429) {
          return jsonResponse({ error: 'provider_quota_exceeded' }, 429);
        }
        return jsonResponse({ error: 'provider_unavailable' }, 502);
      }

      const result = await upstream.json();
      const firstCandidate = result?.candidates?.[0];
      const rawFinishReason = firstCandidate?.finishReason;
      const finishReason =
        typeof rawFinishReason === 'string' &&
        /^[A-Z0-9_]{1,40}$/.test(rawFinishReason)
          ? rawFinishReason
          : 'UNKNOWN';
      const rawThoughts = result?.usageMetadata?.thoughtsTokenCount;
      const thoughtsTokenCount =
        typeof rawThoughts === 'number' && Number.isFinite(rawThoughts)
          ? String(rawThoughts)
          : 'none';
      const parts = firstCandidate?.content?.parts;
      const answer = Array.isArray(parts)
        ? parts.map((part: { text?: unknown }) =>
          typeof part.text === 'string' ? part.text : ''
        ).join('').trim()
        : '';
      if (!answer) {
        console.error(
          `[gemini_proxy] model=${targetModel} fallback=${isFallback} attempt=${attemptNumber} upstream_status=${upstream.status} finishReason=${finishReason} hasText=false thoughtsTokenCount=${thoughtsTokenCount}`,
        );
        return jsonResponse({ error: 'empty_response' }, 502);
      }
      console.info(
        `[gemini_proxy] model=${targetModel} fallback=${isFallback} attempt=${attemptNumber} upstream_status=${upstream.status} finishReason=${finishReason} hasText=true thoughtsTokenCount=${thoughtsTokenCount}`,
      );
      return jsonResponse({ text: answer });
    } catch (error) {
      const errName = error instanceof Error && error.name ? error.name : typeof error;
      console.error(
        `[gemini_proxy] model=${targetModel} fallback=${isFallback} attempt=${attemptNumber} upstream_status=fetch_error:${errName}`,
      );
      if (error instanceof DOMException && error.name === 'AbortError') {
        return jsonResponse({ error: 'provider_timeout' }, 504);
      }
      return jsonResponse({ error: 'provider_unavailable' }, 502);
    } finally {
      clearTimeout(timeout);
    }
  }

  return jsonResponse({ error: 'provider_unavailable' }, 502);
}

serveIfDeno(handleRequest);
