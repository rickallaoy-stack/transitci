import assert from 'node:assert/strict';
import { beforeEach, describe, it } from 'node:test';

import {
  allowDailyGlobalLimit,
  allowRequest,
  checkDbRateLimit,
  extractClientIp,
  getServerKey,
  readJson,
  resetLocalBucketsForTests,
  serveIfDeno,
} from '../functions/_shared/security.ts';
import {
  ALLOWED_GEMINI_MODELS,
  FALLBACK_GEMINI_MODEL,
  GEMINI_DAILY_GLOBAL_LIMIT,
  GEMINI_DAILY_IP_LIMIT,
  GEMINI_IP_LIMIT_PER_MIN,
  GEMINI_TOTAL_BUDGET_MS,
  handleRequest as handleGeminiRequest,
} from '../functions/gemini-proxy/index.ts';
import {
  JEV_DAILY_GLOBAL_LIMIT,
  JEV_DAILY_IP_LIMIT,
  JEV_IP_LIMIT_PER_MIN,
  handleRequest as handleJevRequest,
} from '../functions/jev-proxy/index.ts';
import {
  handleRequest as handleWeatherRequest,
} from '../functions/weather-proxy/index.ts';

const TEST_PROJECT_KEY = 'sb_publishable_test_key_local';

function configureEnv() {
  delete process.env.SUPABASE_SECRET_KEYS;
  process.env.SUPABASE_URL = 'https://example.supabase.co';
  process.env.SUPABASE_SERVICE_ROLE_KEY = 'eyJhbGciOiJIUzI1NiJ9.legacy.sig';
  process.env.SUPABASE_PUBLISHABLE_KEY = TEST_PROJECT_KEY;
  process.env.GEMINI_API_KEY = 'test-gemini-key';
  process.env.JEV_API_KEY = 'test-jev-key';
  process.env.OPENWEATHER_API_KEY = 'test-openweather-key';
}

function makeGeminiBody(overrides: Record<string, unknown> = {}) {
  return {
    prompt: 'Comment aller de Cocody au Plateau ?',
    history: [],
    model: 'gemini-flash-latest',
    temperature: 0.4,
    maxOutputTokens: 512,
    preferredTransport: 'SOTRA',
    responseStyle: 'Concise',
    ...overrides,
  };
}

function makeChunkedRequest(
  url: string,
  chunks: string[],
  headers: Record<string, string> = {},
): Request {
  const encoder = new TextEncoder();
  const stream = new ReadableStream<Uint8Array>({
    start(controller) {
      for (const chunk of chunks) {
        controller.enqueue(encoder.encode(chunk));
      }
      controller.close();
    },
  });
  return new Request(url, {
    method: 'POST',
    headers: {
      'content-type': 'application/json',
      ...headers,
    },
    body: stream,
    // @ts-expect-error Node fetch requires duplex for streaming Request bodies.
    duplex: 'half',
  });
}

describe('Chantier 1b — Sécurité Edge Functions', () => {
  beforeEach(() => {
    configureEnv();
    resetLocalBucketsForTests();
  });

  it('getServerKey et checkDbRateLimit gèrent SUPABASE_SECRET_KEYS (sb_secret_ sans Bearer) et repli legacy JWT', async () => {
    // 1) SUPABASE_SECRET_KEYS prioritaire avec clé sb_secret_ -> pas de header Authorization
    process.env.SUPABASE_SECRET_KEYS = JSON.stringify({
      default: 'sb_secret_test_key_value',
    });
    assert.equal(getServerKey(), 'sb_secret_test_key_value');

    let seenHeaders: Record<string, string> = {};
    const captureFetch: typeof fetch = async (_input, init) => {
      seenHeaders = (init?.headers ?? {}) as Record<string, string>;
      return new Response('true', { status: 200 });
    };
    const okSecret = await checkDbRateLimit('id1', 'gemini:ip', 25, 60, captureFetch);
    assert.equal(okSecret, true);
    assert.equal(seenHeaders.apikey, 'sb_secret_test_key_value');
    assert.equal(seenHeaders.Authorization, undefined);

    // 2) JSON invalide dans SUPABASE_SECRET_KEYS -> repli sur SUPABASE_SERVICE_ROLE_KEY (JWT avec Bearer)
    process.env.SUPABASE_SECRET_KEYS = '{invalid-json';
    assert.equal(getServerKey(), 'eyJhbGciOiJIUzI1NiJ9.legacy.sig');
    const okLegacy = await checkDbRateLimit('id2', 'gemini:ip', 25, 60, captureFetch);
    assert.equal(okLegacy, true);
    assert.equal(seenHeaders.apikey, 'eyJhbGciOiJIUzI1NiJ9.legacy.sig');
    assert.equal(seenHeaders.Authorization, 'Bearer eyJhbGciOiJIUzI1NiJ9.legacy.sig');

    // 3) Aucune clé serveur -> bloqué (fail-closed)
    delete process.env.SUPABASE_SECRET_KEYS;
    delete process.env.SUPABASE_SERVICE_ROLE_KEY;
    assert.equal(getServerKey(), undefined);
    assert.equal(await checkDbRateLimit('id3', 'gemini:ip', 25, 60, captureFetch), false);
  });

  it('extractClientIp privilégie cf-connecting-ip puis le dernier hop x-forwarded-for', () => {
    const reqCf = new Request('https://edge.local', {
      headers: {
        'cf-connecting-ip': '196.47.10.5',
        'x-forwarded-for': '1.2.3.4, 10.0.0.1',
      },
    });
    assert.equal(extractClientIp(reqCf), '196.47.10.5');

    const reqXff = new Request('https://edge.local', {
      headers: {
        'x-forwarded-for': '1.2.3.4, 196.47.10.99',
      },
    });
    assert.equal(extractClientIp(reqXff), '196.47.10.99');
  });

  it('rate-limit en erreur (HTTP 500, exception réseau ou clé absente) BLOQUE la requête (fail-closed)', async () => {
    const req = new Request('https://edge.local/gemini-proxy', {
      method: 'POST',
      headers: {
        apikey: TEST_PROJECT_KEY,
        'cf-connecting-ip': '196.47.11.1',
        'content-type': 'application/json',
      },
      body: JSON.stringify(makeGeminiBody()),
    });

    let upstreamCalled = false;
    const fetch500: typeof fetch = async (input) => {
      if (String(input).includes('/rest/v1/rpc/check_and_increment_rate_limit')) {
        return new Response('Internal Server Error', { status: 500 });
      }
      upstreamCalled = true;
      return new Response('{}', { status: 200 });
    };
    const res500 = await handleGeminiRequest(req.clone(), fetch500);
    assert.equal(res500.status, 429);
    assert.deepEqual(await res500.json(), { error: 'rate_limited' });
    assert.equal(upstreamCalled, false);

    const fetchThrows: typeof fetch = async () => {
      throw new Error('network down');
    };
    assert.equal(
      await allowRequest(req.clone(), 'gemini', 25, 60_000, fetchThrows),
      false,
    );
    assert.equal(
      await allowDailyGlobalLimit('gemini', 1000, fetchThrows),
      false,
    );
  });

  it('ordre strict gemini-proxy : IP/min -> validation corps -> IP/jour (150) -> global/jour (1000) -> Gemini', async () => {
    const sequence: string[] = [];
    const rpcPayloads: Array<Record<string, unknown>> = [];
    const fetchMock: typeof fetch = async (input, init) => {
      const url = String(input);
      if (url.includes('/rest/v1/rpc/check_and_increment_rate_limit')) {
        const parsed = JSON.parse(String(init?.body)) as Record<string, unknown>;
        rpcPayloads.push(parsed);
        sequence.push(`rpc:${parsed.p_endpoint}`);
        return new Response('true', { status: 200 });
      }
      if (url.includes('generativelanguage.googleapis.com')) {
        sequence.push('upstream:gemini');
        return new Response(
          JSON.stringify({
            candidates: [{ content: { parts: [{ text: 'Prends le Gbaka.' }] } }],
          }),
          { status: 200, headers: { 'content-type': 'application/json' } },
        );
      }
      return new Response('{}', { status: 404 });
    };

    const req = new Request('https://edge.local/gemini-proxy', {
      method: 'POST',
      headers: {
        apikey: TEST_PROJECT_KEY,
        'cf-connecting-ip': '196.47.12.2',
        'content-type': 'application/json',
      },
      body: JSON.stringify(makeGeminiBody()),
    });

    const res = await handleGeminiRequest(req, fetchMock);
    assert.equal(res.status, 200);
    assert.deepEqual(sequence, [
      'rpc:gemini:ip',
      'rpc:gemini:ip_daily',
      'rpc:gemini:daily',
      'upstream:gemini',
    ]);
    assert.equal(rpcPayloads[0].p_max_requests, GEMINI_IP_LIMIT_PER_MIN);
    assert.equal(rpcPayloads[0].p_window_seconds, 60);
    assert.equal(rpcPayloads[1].p_max_requests, GEMINI_DAILY_IP_LIMIT);
    assert.equal(rpcPayloads[1].p_window_seconds, 86_400);
    assert.deepEqual(rpcPayloads[2], {
      p_identifier: 'global',
      p_endpoint: 'gemini:daily',
      p_max_requests: GEMINI_DAILY_GLOBAL_LIMIT,
      p_window_seconds: 86_400,
    });
  });

  it('quota IP/jour atteint bloque AVANT le quota global et AVANT Gemini', async () => {
    const calledEndpoints: string[] = [];
    const fetchMock: typeof fetch = async (input, init) => {
      if (String(input).includes('/rest/v1/rpc/check_and_increment_rate_limit')) {
        const parsed = JSON.parse(String(init?.body)) as Record<string, unknown>;
        calledEndpoints.push(String(parsed.p_endpoint));
        const allow = parsed.p_endpoint !== 'gemini:ip_daily';
        return new Response(JSON.stringify(allow), { status: 200 });
      }
      assert.fail('Gemini ne doit pas être appelé quand gemini:ip_daily bloque');
    };

    const req = new Request('https://edge.local/gemini-proxy', {
      method: 'POST',
      headers: {
        apikey: TEST_PROJECT_KEY,
        'cf-connecting-ip': '196.47.12.9',
        'content-type': 'application/json',
      },
      body: JSON.stringify(makeGeminiBody()),
    });
    const res = await handleGeminiRequest(req, fetchMock);
    assert.equal(res.status, 429);
    assert.deepEqual(await res.json(), { error: 'daily_ip_quota_reached' });
    assert.deepEqual(calledEndpoints, ['gemini:ip', 'gemini:ip_daily']);
  });

  it('corps trop gros SANS Content-Length (chunked) est refusé et ne consomme PAS les quotas journaliers', async () => {
    const oversizedPayload = JSON.stringify(
      makeGeminiBody({ prompt: 'A'.repeat(20_000) }),
    );
    const chunks = [
      oversizedPayload.slice(0, 8_000),
      oversizedPayload.slice(8_000, 16_000),
      oversizedPayload.slice(16_000),
    ];

    const rawReq = makeChunkedRequest('https://edge.local/test', chunks);
    assert.equal(rawReq.headers.get('content-length'), null);
    assert.equal(await readJson(rawReq, 16_000), null);

    const smallReq = makeChunkedRequest('https://edge.local/test', ['{"ok":', 'true}']);
    assert.equal(smallReq.headers.get('content-length'), null);
    assert.deepEqual(await readJson(smallReq, 1024), { ok: true });

    const calledEndpoints: string[] = [];
    const fetchAllowRl: typeof fetch = async (input, init) => {
      if (String(input).includes('/rest/v1/rpc/check_and_increment_rate_limit')) {
        const parsed = JSON.parse(String(init?.body)) as Record<string, unknown>;
        calledEndpoints.push(String(parsed.p_endpoint));
        return new Response('true', { status: 200 });
      }
      assert.fail('Gemini ne doit pas être appelé sur un corps trop gros');
    };
    const proxyReq = makeChunkedRequest(
      'https://edge.local/gemini-proxy',
      chunks,
      {
        apikey: TEST_PROJECT_KEY,
        'cf-connecting-ip': '196.47.13.3',
      },
    );
    const res = await handleGeminiRequest(proxyReq, fetchAllowRl);
    assert.equal(res.status, 400);
    assert.deepEqual(await res.json(), { error: 'invalid_request' });
    // Seule la limite IP/min a été vérifiée ; ni ip_daily ni daily global consommés.
    assert.deepEqual(calledEndpoints, ['gemini:ip']);
  });

  it('modèle hors allowlist est refusé (400 invalid_model) SANS consommer les quotas journaliers', async () => {
    for (const model of [
      'gemini-2.0-flash',
      'gemini-2.5-flash',
      'gemini-2.5-pro',
      'gemini-3.8-flash',
      'modele-inconnu',
    ]) {
      resetLocalBucketsForTests();
      const calledEndpoints: string[] = [];
      const fetchMock: typeof fetch = async (input, init) => {
        if (String(input).includes('/rest/v1/rpc/check_and_increment_rate_limit')) {
          const parsed = JSON.parse(String(init?.body)) as Record<string, unknown>;
          calledEndpoints.push(String(parsed.p_endpoint));
          return new Response('true', { status: 200 });
        }
        assert.fail(`Gemini ne doit pas être appelé pour ${model}`);
      };
      const req = new Request('https://edge.local/gemini-proxy', {
        method: 'POST',
        headers: {
          apikey: TEST_PROJECT_KEY,
          'cf-connecting-ip': '196.47.14.4',
          'content-type': 'application/json',
        },
        body: JSON.stringify(makeGeminiBody({ model })),
      });
      const res = await handleGeminiRequest(req, fetchMock);
      assert.equal(res.status, 400, `Le modèle ${model} doit être refusé`);
      assert.deepEqual(await res.json(), { error: 'invalid_model' });
      assert.deepEqual(calledEndpoints, ['gemini:ip']);
    }

    for (const model of ALLOWED_GEMINI_MODELS) {
      resetLocalBucketsForTests();
      const fetchOk: typeof fetch = async (input) => {
        if (String(input).includes('/rest/v1/rpc/check_and_increment_rate_limit')) {
          return new Response('true', { status: 200 });
        }
        return new Response(
          JSON.stringify({
            candidates: [{ content: { parts: [{ text: 'Prends le bus 28.' }] } }],
          }),
          { status: 200, headers: { 'content-type': 'application/json' } },
        );
      };
      const req = new Request('https://edge.local/gemini-proxy', {
        method: 'POST',
        headers: {
          apikey: TEST_PROJECT_KEY,
          'cf-connecting-ip': '196.47.14.5',
          'content-type': 'application/json',
        },
        body: JSON.stringify(makeGeminiBody({ model })),
      });
      const res = await handleGeminiRequest(req, fetchOk);
      assert.equal(res.status, 200, `Le modèle ${model} doit être accepté`);
      assert.deepEqual(await res.json(), { text: 'Prends le bus 28.' });
    }
  });

  it('jev-proxy applique l\'ordre strict et ne consomme pas les quotas journaliers sur modèle refusé', async () => {
    const calledInvalid: string[] = [];
    const fetchInvalid: typeof fetch = async (input, init) => {
      if (String(input).includes('/rest/v1/rpc/check_and_increment_rate_limit')) {
        const body = JSON.parse(String(init?.body)) as Record<string, unknown>;
        calledInvalid.push(String(body.p_endpoint));
        return new Response('true', { status: 200 });
      }
      assert.fail('Jev upstream ne doit pas être appelé pour un modèle interdit');
    };
    const badReq = new Request('https://edge.local/jev-proxy', {
      method: 'POST',
      headers: {
        apikey: TEST_PROJECT_KEY,
        'cf-connecting-ip': '196.47.15.5',
        'content-type': 'application/json',
      },
      body: JSON.stringify({
        model: 'jev-ultra-secret',
        state: 'test',
        questions: { ok: { type: 'noul' } },
      }),
    });
    const badRes = await handleJevRequest(badReq, fetchInvalid);
    assert.equal(badRes.status, 400);
    assert.deepEqual(await badRes.json(), { error: 'invalid_model' });
    assert.deepEqual(calledInvalid, ['jev:ip']);

    // Requête valide -> vérifie les 3 appels RPC dans l'ordre exact + valeurs (25 / 75 / 500)
    resetLocalBucketsForTests();
    const validOrder: string[] = [];
    const fetchValid: typeof fetch = async (input, init) => {
      const url = String(input);
      if (url.includes('/rest/v1/rpc/check_and_increment_rate_limit')) {
        const body = JSON.parse(String(init?.body)) as Record<string, unknown>;
        validOrder.push(`${body.p_endpoint}:${body.p_max_requests}:${body.p_window_seconds}`);
        return new Response('true', { status: 200 });
      }
      validOrder.push('upstream:jev');
      return new Response(
        JSON.stringify({ model: 'jev-latest', answers: { ok: true }, usage: {} }),
        { status: 200, headers: { 'content-type': 'application/json' } },
      );
    };
    const okReq = new Request('https://edge.local/jev-proxy', {
      method: 'POST',
      headers: {
        apikey: TEST_PROJECT_KEY,
        'cf-connecting-ip': '196.47.15.6',
        'content-type': 'application/json',
      },
      body: JSON.stringify({
        model: 'jev-latest',
        state: 'test',
        questions: { ok: { type: 'noul' } },
      }),
    });
    const okRes = await handleJevRequest(okReq, fetchValid);
    assert.equal(okRes.status, 200);
    assert.deepEqual(validOrder, [
      `jev:ip:${JEV_IP_LIMIT_PER_MIN}:60`,
      `jev:ip_daily:${JEV_DAILY_IP_LIMIT}:86400`,
      `jev:daily:${JEV_DAILY_GLOBAL_LIMIT}:86400`,
      'upstream:jev',
    ]);
  });

  it('weather-proxy arrondit lat/lon à 2 décimales avant appel OpenWeatherMap', async () => {
    let calledUrl = '';
    const fetchMock: typeof fetch = async (input) => {
      const url = String(input);
      if (url.includes('/rest/v1/rpc/check_and_increment_rate_limit')) {
        return new Response('true', { status: 200 });
      }
      calledUrl = url;
      return new Response(JSON.stringify({ weather: [{ main: 'Clear' }] }), {
        status: 200,
        headers: { 'content-type': 'application/json' },
      });
    };

    const req = new Request('https://edge.local/weather-proxy', {
      method: 'POST',
      headers: {
        apikey: TEST_PROJECT_KEY,
        'cf-connecting-ip': '196.47.16.6',
        'content-type': 'application/json',
      },
      body: JSON.stringify({ lat: 5.34857, lon: -4.00267 }),
    });
    const res = await handleWeatherRequest(req, fetchMock);
    assert.equal(res.status, 200);
    assert.match(calledUrl, /lat=5\.35/);
    assert.match(calledUrl, /lon=-4\.00/);
  });

  it('serveIfDeno ne transmet pas le 2e argument Deno.ServeHandlerInfo comme fetchImpl', async () => {
    const g = globalThis as Record<string, unknown>;
    const previousDeno = g.Deno;
    let registered: ((req: Request, info: unknown) => Promise<Response> | Response) | undefined;
    g.Deno = {
      serve(cb: (req: Request, info: unknown) => Promise<Response> | Response) {
        registered = cb;
      },
    };

    try {
      let receivedSecondArg: unknown = 'UNSET';
      const fakeHandler = async (
        _request: Request,
        fetchImpl: typeof fetch = fetch,
      ): Promise<Response> => {
        receivedSecondArg = fetchImpl;
        return new Response('ok', { status: 200 });
      };

      serveIfDeno(fakeHandler);
      assert.equal(typeof registered, 'function');

      const res = await registered!(
        new Request('https://edge.local/weather-proxy', { method: 'OPTIONS' }),
        { remoteAddr: { transport: 'tcp', hostname: '127.0.0.1', port: 4321 } },
      );
      assert.equal(res.status, 200);
      assert.equal(typeof receivedSecondArg, 'function');
      assert.equal(receivedSecondArg, fetch);
    } finally {
      if (previousDeno === undefined) {
        delete g.Deno;
      } else {
        g.Deno = previousDeno;
      }
    }
  });

  it('gemini-proxy : 503 puis succès sur le même modèle (1 seul réessai, quotas comptés une fois)', async () => {
    const quotaCalls: string[] = [];
    const calledModels: string[] = [];
    const fetchMock: typeof fetch = async (input, init) => {
      const url = String(input);
      if (url.includes('/rest/v1/rpc/check_and_increment_rate_limit')) {
        const body = JSON.parse(String(init?.body)) as Record<string, unknown>;
        quotaCalls.push(String(body.p_endpoint));
        return new Response('true', { status: 200 });
      }
      const match = /\/models\/([^:]+):generateContent/.exec(url);
      calledModels.push(match ? decodeURIComponent(match[1]) : 'unknown');
      if (calledModels.length === 1) {
        return new Response(
          JSON.stringify({ error: { status: 'UNAVAILABLE' } }),
          { status: 503, headers: { 'content-type': 'application/json' } },
        );
      }
      return new Response(
        JSON.stringify({
          candidates: [
            {
              finishReason: 'STOP',
              content: { parts: [{ text: 'Prends le bus 28.' }] },
            },
          ],
        }),
        { status: 200, headers: { 'content-type': 'application/json' } },
      );
    };

    const req = new Request('https://edge.local/gemini-proxy', {
      method: 'POST',
      headers: {
        apikey: TEST_PROJECT_KEY,
        'cf-connecting-ip': '196.47.20.1',
        'content-type': 'application/json',
      },
      body: JSON.stringify(makeGeminiBody({ model: 'gemini-flash-latest' })),
    });
    const res = await handleGeminiRequest(req, fetchMock, 0);
    assert.equal(res.status, 200);
    assert.deepEqual(await res.json(), { text: 'Prends le bus 28.' });
    assert.deepEqual(calledModels, ['gemini-flash-latest', 'gemini-flash-latest']);
    assert.deepEqual(quotaCalls, ['gemini:ip', 'gemini:ip_daily', 'gemini:daily']);
    assert.ok(GEMINI_TOTAL_BUDGET_MS < 42_000, 'Le budget serveur doit rester sous le timeout app (42 s)');
  });

  it('gemini-proxy : deux 503 puis repli sur gemini-3.5-flash-lite sans recompter les quotas', async () => {
    const quotaCalls: string[] = [];
    const calledModels: string[] = [];
    const fetchMock: typeof fetch = async (input, init) => {
      const url = String(input);
      if (url.includes('/rest/v1/rpc/check_and_increment_rate_limit')) {
        const body = JSON.parse(String(init?.body)) as Record<string, unknown>;
        quotaCalls.push(String(body.p_endpoint));
        return new Response('true', { status: 200 });
      }
      const match = /\/models\/([^:]+):generateContent/.exec(url);
      calledModels.push(match ? decodeURIComponent(match[1]) : 'unknown');
      if (calledModels.length <= 2) {
        return new Response(
          JSON.stringify({ error: { status: 'UNAVAILABLE' } }),
          { status: 503, headers: { 'content-type': 'application/json' } },
        );
      }
      return new Response(
        JSON.stringify({
          candidates: [
            {
              finishReason: 'STOP',
              content: { parts: [{ text: 'Réponse via repli léger.' }] },
            },
          ],
        }),
        { status: 200, headers: { 'content-type': 'application/json' } },
      );
    };

    const req = new Request('https://edge.local/gemini-proxy', {
      method: 'POST',
      headers: {
        apikey: TEST_PROJECT_KEY,
        'cf-connecting-ip': '196.47.20.2',
        'content-type': 'application/json',
      },
      body: JSON.stringify(makeGeminiBody({ model: 'gemini-flash-latest' })),
    });
    const res = await handleGeminiRequest(req, fetchMock, 0);
    assert.equal(res.status, 200);
    assert.deepEqual(await res.json(), { text: 'Réponse via repli léger.' });
    assert.deepEqual(calledModels, [
      'gemini-flash-latest',
      'gemini-flash-latest',
      FALLBACK_GEMINI_MODEL,
    ]);
    assert.deepEqual(quotaCalls, ['gemini:ip', 'gemini:ip_daily', 'gemini:daily']);
  });

  it('gemini-proxy : erreur 400 Google s\'arrête immédiatement sans réessai ni repli', async () => {
    const calledModels: string[] = [];
    const fetchMock: typeof fetch = async (input) => {
      const url = String(input);
      if (url.includes('/rest/v1/rpc/check_and_increment_rate_limit')) {
        return new Response('true', { status: 200 });
      }
      const match = /\/models\/([^:]+):generateContent/.exec(url);
      calledModels.push(match ? decodeURIComponent(match[1]) : 'unknown');
      return new Response(
        JSON.stringify({ error: { status: 'INVALID_ARGUMENT' } }),
        { status: 400, headers: { 'content-type': 'application/json' } },
      );
    };

    const req = new Request('https://edge.local/gemini-proxy', {
      method: 'POST',
      headers: {
        apikey: TEST_PROJECT_KEY,
        'cf-connecting-ip': '196.47.20.3',
        'content-type': 'application/json',
      },
      body: JSON.stringify(makeGeminiBody({ model: 'gemini-flash-latest' })),
    });
    const res = await handleGeminiRequest(req, fetchMock, 0);
    assert.equal(res.status, 502);
    assert.deepEqual(await res.json(), { error: 'provider_unavailable' });
    assert.deepEqual(calledModels, ['gemini-flash-latest']);
  });

  it('gemini-proxy : tout en 503 renvoie une erreur 502 propre après 1 réessai + 1 repli', async () => {
    const quotaCalls: string[] = [];
    const calledModels: string[] = [];
    const fetchMock: typeof fetch = async (input, init) => {
      const url = String(input);
      if (url.includes('/rest/v1/rpc/check_and_increment_rate_limit')) {
        const body = JSON.parse(String(init?.body)) as Record<string, unknown>;
        quotaCalls.push(String(body.p_endpoint));
        return new Response('true', { status: 200 });
      }
      const match = /\/models\/([^:]+):generateContent/.exec(url);
      calledModels.push(match ? decodeURIComponent(match[1]) : 'unknown');
      return new Response(
        JSON.stringify({ error: { status: 'UNAVAILABLE' } }),
        { status: 503, headers: { 'content-type': 'application/json' } },
      );
    };

    const req = new Request('https://edge.local/gemini-proxy', {
      method: 'POST',
      headers: {
        apikey: TEST_PROJECT_KEY,
        'cf-connecting-ip': '196.47.20.4',
        'content-type': 'application/json',
      },
      body: JSON.stringify(makeGeminiBody({ model: 'gemini-flash-latest' })),
    });
    const res = await handleGeminiRequest(req, fetchMock, 0);
    assert.equal(res.status, 502);
    assert.deepEqual(await res.json(), { error: 'provider_unavailable' });
    assert.deepEqual(calledModels, [
      'gemini-flash-latest',
      'gemini-flash-latest',
      FALLBACK_GEMINI_MODEL,
    ]);
    assert.deepEqual(quotaCalls, ['gemini:ip', 'gemini:ip_daily', 'gemini:daily']);
  });
});
