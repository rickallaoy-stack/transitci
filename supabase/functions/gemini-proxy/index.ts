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

  const controller = new AbortController();
  const timeout = setTimeout(() => controller.abort(), 36_000);
  try {
    const upstream = await fetchImpl(
      `https://generativelanguage.googleapis.com/v1beta/models/${encodeURIComponent(model)}:generateContent?key=${encodeURIComponent(apiKey)}`,
      {
        method: 'POST',
        headers: { 'Content-Type': 'application/json' },
        signal: controller.signal,
        body: JSON.stringify({
          systemInstruction: { parts: [{ text: systemInstruction }] },
          contents,
          generationConfig: { temperature, maxOutputTokens },
        }),
      },
    );

    if (!upstream.ok) {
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
    const parts = result?.candidates?.[0]?.content?.parts;
    const answer = Array.isArray(parts)
      ? parts.map((part: { text?: unknown }) =>
        typeof part.text === 'string' ? part.text : ''
      ).join('').trim()
      : '';
    if (!answer) return jsonResponse({ error: 'empty_response' }, 502);
    return jsonResponse({ text: answer });
  } catch (error) {
    if (error instanceof DOMException && error.name === 'AbortError') {
      return jsonResponse({ error: 'provider_timeout' }, 504);
    }
    return jsonResponse({ error: 'provider_unavailable' }, 502);
  } finally {
    clearTimeout(timeout);
  }
}

serveIfDeno(handleRequest);
