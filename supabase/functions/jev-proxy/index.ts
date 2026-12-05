import {
  allowRequest,
  corsHeaders,
  hasOnlyFields,
  hasValidProjectKey,
  jsonResponse,
  readJson,
} from '../_shared/security.ts';

/**
 * Proxy Jev (TypeSafe AI — modèles « System One »).
 *
 * Jev ne produit pas de texte : il répond à des questions typées (`noul`,
 * `choice`, `score`) sur un `state` fourni. La clé `JEV_API_KEY` reste côté
 * serveur ; l'application appelle cette fonction Edge comme pour Gemini.
 *
 * Docs : https://docs.typesafe.ai/api/system-one
 */

const DEFAULT_MODEL = 'jev-latest';
const DEFAULT_API_URL = 'https://api.typesafe.ai/v1/systemone';
const allowedQuestionTypes = new Set(['noul', 'choice', 'score']);
const questionNamePattern = /^[a-zA-Z0-9_-]{1,64}$/;

type Json = Record<string, unknown> | unknown[] | string | number | boolean | null;

function jsonSize(value: Json): number {
  try {
    return JSON.stringify(value).length;
  } catch {
    return Number.POSITIVE_INFINITY;
  }
}

function isPlainObject(value: unknown): value is Record<string, unknown> {
  return typeof value === 'object' && value !== null && !Array.isArray(value);
}

/** `state` accepte une chaîne, un objet ou un tableau, avec une taille bornée. */
function isValidState(value: unknown): value is Json {
  if (typeof value === 'string') return value.length <= 12_000;
  if (isPlainObject(value) || Array.isArray(value)) return jsonSize(value) <= 16_000;
  return false;
}

function isValidInstructions(value: unknown): boolean {
  if (value === undefined || value === null) return true;
  if (typeof value === 'string') return value.length <= 2_000;
  if (isPlainObject(value) || Array.isArray(value)) return jsonSize(value) <= 2_000;
  return false;
}

function isValidCriteriaValue(value: unknown): boolean {
  if (typeof value === 'string') return value.length <= 500;
  if (isPlainObject(value) || Array.isArray(value)) return jsonSize(value) <= 1_000;
  return false;
}

function validateQuestion(name: string, value: unknown): string | null {
  if (!questionNamePattern.test(name)) return 'invalid_question_name';
  if (!isPlainObject(value)) return 'invalid_question';
  if (!hasOnlyFields(value, ['type', 'instructions', 'criteria'])) {
    return 'invalid_question';
  }

  const type = value.type;
  if (typeof type !== 'string' || !allowedQuestionTypes.has(type)) {
    return 'invalid_question_type';
  }
  if (!isValidInstructions(value.instructions)) return 'invalid_instructions';

  if (type === 'choice') {
    const criteria = value.criteria;
    if (!isPlainObject(criteria)) return 'invalid_criteria';
    const entries = Object.entries(criteria);
    if (entries.length < 1 || entries.length > 20) return 'invalid_criteria';
    for (const [choice, description] of entries) {
      if (!questionNamePattern.test(choice)) return 'invalid_criteria';
      if (!isValidCriteriaValue(description)) return 'invalid_criteria';
    }
  } else if (type === 'score') {
    const criteria = value.criteria;
    if (!Array.isArray(criteria) || criteria.length < 1 || criteria.length > 10) {
      return 'invalid_criteria';
    }
    if (!criteria.every(isValidCriteriaValue)) return 'invalid_criteria';
  } else if (type === 'noul') {
    const criteria = value.criteria;
    if (criteria !== undefined && criteria !== null) {
      if (!isPlainObject(criteria)) return 'invalid_criteria';
      if (!hasOnlyFields(criteria, ['true', 'false'])) return 'invalid_criteria';
      if (jsonSize(criteria) > 1_000) return 'invalid_criteria';
    }
  }

  return null;
}

Deno.serve(async (request) => {
  if (request.method === 'OPTIONS') {
    return new Response('ok', { headers: corsHeaders });
  }
  if (request.method !== 'POST') {
    return jsonResponse({ error: 'method_not_allowed' }, 405);
  }
  if (!hasValidProjectKey(request)) {
    return jsonResponse({ error: 'invalid_project_key' }, 401);
  }
  if (!await allowRequest(request, 'jev', 10)) {
    return jsonResponse({ error: 'rate_limited' }, 429);
  }

  const body = await readJson(request, 32_000);
  if (!body || !hasOnlyFields(body, ['model', 'state', 'questions'])) {
    return jsonResponse({ error: 'invalid_request' }, 400);
  }

  const model = body.model ?? DEFAULT_MODEL;
  if (typeof model !== 'string' || model.length > 80 || !questionNamePattern.test(model)) {
    return jsonResponse({ error: 'invalid_model' }, 400);
  }
  if (!isValidState(body.state)) {
    return jsonResponse({ error: 'invalid_state' }, 400);
  }
  if (!isPlainObject(body.questions)) {
    return jsonResponse({ error: 'invalid_questions' }, 400);
  }

  const questions = body.questions;
  const questionEntries = Object.entries(questions);
  if (questionEntries.length < 1 || questionEntries.length > 8) {
    return jsonResponse({ error: 'invalid_questions' }, 400);
  }
  for (const [name, question] of questionEntries) {
    const error = validateQuestion(name, question);
    if (error) return jsonResponse({ error }, 400);
  }

  const apiKey = Deno.env.get('JEV_API_KEY');
  if (!apiKey) {
    return jsonResponse({ error: 'proxy_misconfigured' }, 503);
  }
  const apiUrl = Deno.env.get('JEV_API_URL') ?? DEFAULT_API_URL;

  const controller = new AbortController();
  const timeout = setTimeout(() => controller.abort(), 20_000);
  try {
    const upstream = await fetch(apiUrl, {
      method: 'POST',
      headers: {
        'Authorization': `Bearer ${apiKey}`,
        'Content-Type': 'application/json',
      },
      signal: controller.signal,
      body: JSON.stringify({ model, state: body.state, questions }),
    });

    if (!upstream.ok) {
      if (upstream.status === 401 || upstream.status === 403) {
        return jsonResponse({ error: 'provider_key_invalid' }, 502);
      }
      if (upstream.status === 429) {
        return jsonResponse({ error: 'provider_quota_exceeded' }, 429);
      }
      if (upstream.status === 400 || upstream.status === 422) {
        return jsonResponse({ error: 'provider_rejected_request' }, 400);
      }
      return jsonResponse({ error: 'provider_unavailable' }, 502);
    }

    const result = await upstream.json();
    if (!isPlainObject(result) || !isPlainObject(result.answers)) {
      return jsonResponse({ error: 'invalid_provider_response' }, 502);
    }

    return jsonResponse({
      model: typeof result.model === 'string' ? result.model : model,
      answers: result.answers,
      usage: isPlainObject(result.usage) ? result.usage : {},
    });
  } catch (error) {
    if (error instanceof DOMException && error.name === 'AbortError') {
      return jsonResponse({ error: 'provider_timeout' }, 504);
    }
    return jsonResponse({ error: 'provider_unavailable' }, 502);
  } finally {
    clearTimeout(timeout);
  }
});
