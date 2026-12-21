import { test } from 'node:test';
import assert from 'node:assert/strict';

const uid = '11111111-2222-4333-8444-555555555555';
const env = new Map([
  ['SUPABASE_URL', 'https://project.example'],
  ['SUPABASE_ANON_KEY', 'public-test'],
  ['SUPABASE_SERVICE_ROLE_KEY', 'server-test'],
  ['KINOPOISK_API_KEY', 'kp-test-key'],
  ['YOUTUBE_API_KEY', 'yt-test-key'],
]);
let handler;
globalThis.Deno = { env: { get: key => env.get(key) }, serve: fn => { handler = fn; } };
await import('../../supabase/functions/provider-proxy/index.ts');
const origin = 'https://verge88.github.io';
function request(provider, operation, params = {}, authorization = 'Bearer valid', extra = {}) {
  return new Request('https://project.example/functions/v1/provider-proxy', {
    method: 'POST',
    headers: { origin, authorization, 'content-type': 'application/json' },
    body: JSON.stringify({ provider, operation, params, ...extra }),
  });
}
function mock({ valid = true, quota = true, upstreamStatus = 200 } = {}) {
  const calls = [];
  globalThis.fetch = async (target, options) => {
    const url = new URL(target);
    const headers = new Headers(options.headers);
    calls.push({ url, options, headers });
    if (url.pathname === '/auth/v1/user') {
      assert.equal(headers.get('apikey'), 'public-test');
      return Response.json(valid ? { id: uid } : {}, { status: valid ? 200 : 401 });
    }
    if (url.pathname.endsWith('/consume_provider_proxy_quota')) {
      assert.deepEqual(JSON.parse(options.body), { p_user_id: uid, p_limit: 60 });
      assert.equal(headers.get('authorization'), 'Bearer server-test');
      return Response.json(quota);
    }
    return Response.json({ items: [], key: url.searchParams.get('key') }, { status: upstreamStatus });
  };
  return calls;
}

test('CORS accepts the published site and refuses other origins', async () => {
  const good = await handler(new Request('https://project.example', { method: 'OPTIONS', headers: { origin } }));
  assert.equal(good.status, 200);
  assert.equal(good.headers.get('access-control-allow-origin'), origin);
  const bad = await handler(new Request('https://project.example', { method: 'OPTIONS', headers: { origin: 'https://other.example' } }));
  assert.equal(bad.status, 403);
});
test('YouTube searches use a server API key and do not return it', async () => {
  const calls = mock();
  const response = await handler(request('youtube', 'search', { q: 'English', maxResults: '20' }));
  assert.equal(response.status, 200);
  assert.equal(calls.length, 3);
  assert.equal(calls[2].url.hostname, 'www.googleapis.com');
  assert.equal(calls[2].url.searchParams.get('key'), 'yt-test-key');
  assert.equal(calls[2].url.searchParams.get('q'), 'English');
  assert.ok(!(await response.text()).includes('yt-test-key'));
});
test('Kinopoisk uses server header and repeated fields', async () => {
  const calls = mock();
  const response = await handler(request('kinopoisk', 'movie-list', { selectFields: ['id','name'], limit: '30' }));
  assert.equal(response.status, 200);
  assert.equal(calls[2].url.hostname, 'api.poiskkino.dev');
  assert.equal(calls[2].headers.get('x-api-key'), 'kp-test-key');
  assert.deepEqual(calls[2].url.searchParams.getAll('selectFields'), ['id','name']);
});
test('forged sessions cannot exhaust a user quota or reach providers', async () => {
  const calls = mock({ valid: false });
  assert.equal((await handler(request('youtube', 'search'))).status, 401);
  assert.equal(calls.length, 1);
});
test('quota blocks upstream requests', async () => {
  const calls = mock({ quota: false });
  assert.equal((await handler(request('youtube', 'search'))).status, 429);
  assert.equal(calls.length, 2);
});
test('unlisted operations and injected API keys cannot reach providers', async () => {
  const calls = mock();
  assert.equal((await handler(request('youtube', 'constructor'))).status, 400);
  assert.equal(calls.length, 0);
  assert.equal((await handler(request('youtube', 'search', { key: 'client-key' }))).status, 400);
  assert.equal(calls.length, 2);
});
