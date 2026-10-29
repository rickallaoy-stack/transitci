import {
  allowRequest,
  corsHeaders,
  hasOnlyFields,
  hasValidProjectKey,
  jsonResponse,
  readJson,
} from '../_shared/security.ts';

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
  if (!await allowRequest(request, 'weather', 30)) {
    return jsonResponse({ error: 'rate_limited' }, 429);
  }

  const body = await readJson(request, 1024);
  if (!body || !hasOnlyFields(body, ['lat', 'lon'])) {
    return jsonResponse({ error: 'invalid_request' }, 400);
  }
  const { lat, lon } = body;
  if (typeof lat !== 'number' || !Number.isFinite(lat) || lat < -90 || lat > 90 ||
      typeof lon !== 'number' || !Number.isFinite(lon) || lon < -180 || lon > 180) {
    return jsonResponse({ error: 'invalid_coordinates' }, 400);
  }

  const apiKey = Deno.env.get('OPENWEATHER_API_KEY');
  if (!apiKey) {
    return jsonResponse({ error: 'weather_proxy_misconfigured' }, 503);
  }

  const url = new URL('https://api.openweathermap.org/data/2.5/weather');
  url.searchParams.set('lat', lat.toFixed(5));
  url.searchParams.set('lon', lon.toFixed(5));
  url.searchParams.set('appid', apiKey);
  url.searchParams.set('units', 'metric');
  url.searchParams.set('lang', 'fr');

  const controller = new AbortController();
  const timeout = setTimeout(() => controller.abort(), 8_000);
  try {
    const upstream = await fetch(url, { signal: controller.signal });
    if (upstream.status === 401 || upstream.status === 403) {
      return jsonResponse({ error: 'weather_provider_key_invalid' }, 502);
    }
    if (upstream.status === 429) {
      return jsonResponse({ error: 'weather_provider_rate_limited' }, 429);
    }
    if (!upstream.ok) {
      return jsonResponse({ error: 'weather_provider_unavailable' }, 502);
    }
    const weather = await upstream.json();
    return jsonResponse(weather);
  } catch (error) {
    if (error instanceof DOMException && error.name === 'AbortError') {
      return jsonResponse({ error: 'weather_provider_timeout' }, 504);
    }
    return jsonResponse({ error: 'weather_provider_unavailable' }, 502);
  } finally {
    clearTimeout(timeout);
  }
});
