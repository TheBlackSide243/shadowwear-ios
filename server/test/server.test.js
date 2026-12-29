import test from 'node:test';
import assert from 'node:assert/strict';
import { mkdtemp, rm, utimes } from 'node:fs/promises';
import { tmpdir } from 'node:os';
import path from 'node:path';
import { createServer, makeSetupCode, sameSetupCode } from '../src/server.js';
import { Store, isoNow, time } from '../src/store.js';
import { clean, Ollama } from '../src/ollama.js';
import { imageBase } from '../src/images.js';
import { MAX_POLLS } from '../src/polls.js';

const A = '6A9D6F1C-2E1B-4C55-9C4B-6C0F9D1E2A11';
const B = '0B1C2D3E-4F50-4612-8734-9A8B7C6D5E4F';
const O = 'C0FFEE00-1111-4222-8333-444455556666';
const W = 'DEADBEEF-1111-4222-8333-444455556666';

async function start(t, options = {}) {
  const dir = await mkdtemp(path.join(tmpdir(), 'sw-'));
  const app = await createServer({ dataDir: dir, ...options });
  await new Promise((r) => app.server.listen(0, '127.0.0.1', r));
  const base = `http://127.0.0.1:${app.server.address().port}`;
  t.after(async () => {
    await new Promise((r) => app.server.close(r));
    await rm(dir, { recursive: true, force: true });
  });
  return { ...app, base, dir };
}

async function call(base, method, pathname, { token, body, raw, headers = {} } = {}) {
  const res = await fetch(base + pathname, {
    method,
    headers: {
      ...(token ? { authorization: `Bearer ${token}` } : {}),
      ...(body ? { 'content-type': 'application/json' } : {}),
      ...headers,
    },
    body: raw ?? (body ? JSON.stringify(body) : undefined),
  });
  const type = res.headers.get('content-type') ?? '';
  return { status: res.status, headers: res.headers, json: type.includes('json') ? await res.json() : null, res };
}

async function setup(base) {
  const r = await call(base, 'POST', '/api/setup', { body: { user: 'Anna', password: 'una password lunga', device: 'Test' } });
  assert.equal(r.status, 200);
  return r.json.token;
}

test('setup once, then login with user name and password', async (t) => {
  const { base } = await start(t);
  assert.equal((await call(base, 'GET', '/api/status')).json.configured, false);
  assert.equal((await call(base, 'GET', '/api/closet')).status, 401);
  assert.equal((await call(base, 'POST', '/api/setup', { body: { user: 'Anna', password: 'corta' } })).status, 400);
  assert.equal((await call(base, 'POST', '/api/setup', { body: { user: '', password: 'una password lunga' } })).status, 400);
  const token = await setup(base);
  assert.equal((await call(base, 'POST', '/api/setup', { body: { user: 'altro', password: "un'altra password" } })).status, 409);
  assert.equal((await call(base, 'GET', '/api/closet', { token })).status, 200);
  assert.equal((await call(base, 'POST', '/api/login', { body: { user: 'Anna', password: 'sbagliata!!' } })).status, 401);
  assert.equal((await call(base, 'POST', '/api/login', { body: { user: 'qualcuno', password: 'una password lunga' } })).status, 401);
  assert.equal((await call(base, 'POST', '/api/login', { body: { password: 'una password lunga' } })).status, 401);
  const login = await call(base, 'POST', '/api/login', { body: { user: 'anna', password: 'una password lunga', device: 'iPhone' } });
  assert.equal(login.status, 200);
  assert.match(login.headers.get('set-cookie'), /sw_session=.*HttpOnly; SameSite=Strict/);
  const devices = await call(base, 'GET', '/api/devices', { token: login.json.token });
  assert.deepEqual(devices.json.devices.map((d) => d.name).sort(), ['Test', 'iPhone']);
  assert.equal((await call(base, 'GET', '/api/account', { token })).json.user, 'Anna');
});

test('the first account only from the house; proxies pass the real address', async (t) => {
  const { base } = await start(t);
  const outside = { 'cf-connecting-ip': '203.0.113.7' };
  const r = await call(base, 'POST', '/api/setup', { body: { user: 'Anna', password: 'una password lunga' }, headers: outside });
  assert.equal(r.status, 403);
  const status = await call(base, 'GET', '/api/status');
  assert.equal(status.json.configured, false);
  assert.equal(status.json.needsSetupCode, false);
  assert.equal((await call(base, 'GET', '/api/status', { headers: outside })).json.needsSetupCode, true);
  await setup(base);
  // From the internet the login works, with the account.
  const login = await call(base, 'POST', '/api/login', { body: { user: 'Anna', password: 'una password lunga' }, headers: outside });
  assert.equal(login.status, 200);
});

test('change user name and password', async (t) => {
  const { base } = await start(t);
  const token = await setup(base);
  assert.equal((await call(base, 'POST', '/api/account', { token, body: { current: 'sbagliata!!', user: 'Nuovo' } })).status, 401);
  const renamed = await call(base, 'POST', '/api/account', { token, body: { current: 'una password lunga', user: 'Nuovo' } });
  assert.equal(renamed.status, 200);
  assert.equal(renamed.json.token, undefined);
  // Only the name changed: the device stays signed in.
  assert.equal((await call(base, 'GET', '/api/closet', { token })).status, 200);
  assert.equal((await call(base, 'POST', '/api/login', { body: { user: 'Anna', password: 'una password lunga' } })).status, 401);
  assert.equal((await call(base, 'POST', '/api/login', { body: { user: 'nuovo', password: 'una password lunga' } })).status, 200);
  const changed = await call(base, 'POST', '/api/account', { token, body: { current: 'una password lunga', next: 'password nuova!' } });
  assert.equal(changed.status, 200);
  assert.ok(changed.json.token);
  assert.equal((await call(base, 'GET', '/api/closet', { token })).status, 401);
  assert.equal((await call(base, 'GET', '/api/closet', { token: changed.json.token })).status, 200);
});

test('the web session needs its header to change things', async (t) => {
  const { base } = await start(t);
  const token = await setup(base);
  const cookie = `sw_session=${token}`;
  const item = { id: A, name: 'Maglia', category: 'top', updated: new Date().toISOString() };
  assert.equal((await call(base, 'PUT', `/api/items/${A}`, { body: item, headers: { cookie } })).status, 403);
  assert.equal((await call(base, 'PUT', `/api/items/${A}`, { body: item, headers: { cookie, 'x-shadowwear': 'web' } })).status, 200);
  assert.equal((await call(base, 'GET', '/api/closet', { headers: { cookie } })).json.items.length, 1);
});

test('two devices end up with the same closet', async (t) => {
  const { base } = await start(t);
  const token = await setup(base);
  const t1 = '2026-11-10T10:00:00Z';
  const t2 = '2026-11-11T10:00:00Z';

  // The iPhone has a piece and an outfit; the server is empty and asks for them.
  let answer = (await call(base, 'POST', '/api/sync/compare', {
    token,
    body: { items: [{ id: A, updated: t1 }], outfits: [{ id: O, updated: t1 }], wears: [W], deleted: [] },
  })).json;
  assert.deepEqual(answer.need, { items: [A], outfits: [O], wears: [W], wishes: [], inspirations: [], profile: [] });
  assert.deepEqual(answer.send, { items: [], outfits: [], wears: [], wishes: [], inspirations: [], profile: [] });
  await call(base, 'POST', '/api/sync/push', {
    token,
    body: {
      items: [{ id: A, name: 'Maglia', category: 'top', updated: t1, photos: [{ id: A }] }],
      outfits: [{ id: O, name: 'Weekend', items: [A], updated: t1 }],
      wears: [{ id: W, day: '2026-11-10', outfit: O, items: [A] }],
    },
  });

  // The iPad has nothing: it gets everything.
  answer = (await call(base, 'POST', '/api/sync/compare', { token, body: { items: [], outfits: [], wears: [], deleted: [] } })).json;
  assert.equal(answer.send.items[0].name, 'Maglia');
  assert.equal(answer.send.outfits[0].name, 'Weekend');
  assert.equal(answer.send.wears[0].day, '2026-11-10');

  // The iPad renames the piece later: the server asks for it, then the iPhone gets the new name.
  answer = (await call(base, 'POST', '/api/sync/compare', { token, body: { items: [{ id: A, updated: t2 }] } })).json;
  assert.deepEqual(answer.need.items, [A]);
  await call(base, 'POST', '/api/sync/push', { token, body: { items: [{ id: A, name: 'Maglia blu', category: 'top', updated: t2 }] } });
  answer = (await call(base, 'POST', '/api/sync/compare', { token, body: { items: [{ id: A, updated: t1 }] } })).json;
  assert.equal(answer.send.items[0].name, 'Maglia blu');
  assert.deepEqual(answer.need.items, []);

  // An older copy never wins.
  await call(base, 'POST', '/api/sync/push', { token, body: { items: [{ id: A, name: 'Vecchia', category: 'top', updated: t1 }] } });
  assert.equal((await call(base, 'GET', '/api/closet', { token })).json.items[0].name, 'Maglia blu');
});

test('a deletion reaches the other devices and is not undone by an old copy', async (t) => {
  const { base } = await start(t);
  const token = await setup(base);
  const t1 = '2026-11-10T10:00:00Z';
  await call(base, 'POST', '/api/sync/push', {
    token,
    body: {
      items: [{ id: A, name: 'Maglia', category: 'top', updated: t1 }, { id: B, name: 'Jeans', category: 'bottom', updated: t1 }],
      outfits: [{ id: O, name: 'Weekend', items: [A, B], updated: t1 }],
    },
  });
  // The iPhone deleted the top.
  const answer = (await call(base, 'POST', '/api/sync/compare', {
    token,
    body: { items: [{ id: B, updated: t1 }], outfits: [{ id: O, updated: t1 }], deleted: [{ kind: 'items', id: A, at: '2026-11-12T10:00:00Z' }] },
  })).json;
  assert.ok(answer.deleted.some((d) => d.id === A));
  // The outfit lost the piece and is newer now, so it comes back to the iPhone.
  assert.deepEqual(answer.send.outfits[0].items, [B]);
  // The iPad still has the old top: it is not asked for, and pushing it does nothing.
  const ipad = (await call(base, 'POST', '/api/sync/compare', { token, body: { items: [{ id: A, updated: t1 }, { id: B, updated: t1 }] } })).json;
  assert.deepEqual(ipad.need.items, []);
  await call(base, 'POST', '/api/sync/push', { token, body: { items: [{ id: A, name: 'Maglia', category: 'top', updated: t1 }] } });
  assert.deepEqual((await call(base, 'GET', '/api/closet', { token })).json.items.map((i) => i.id), [B]);
});

test('two changes in the same second: the milliseconds tell which is newer', async (t) => {
  const { base } = await start(t);
  const token = await setup(base);
  const made = '2026-11-12T10:00:00.300Z';
  const renamed = '2026-11-12T10:00:00.800Z';
  await call(base, 'POST', '/api/sync/push', {
    token,
    body: { items: [{ id: A, name: 'Maglia', category: 'top', updated: made }, { id: B, name: 'Jeans', category: 'bottom', updated: made }] },
  });
  // The second phone renamed the top half a second later: the server wants it, the first phone gets it.
  let answer = (await call(base, 'POST', '/api/sync/compare', { token, body: { items: [{ id: A, updated: renamed }, { id: B, updated: made }] } })).json;
  assert.deepEqual(answer.need.items, [A]);
  await call(base, 'POST', '/api/sync/push', { token, body: { items: [{ id: A, name: 'Maglia blu', category: 'top', updated: renamed }] } });
  answer = (await call(base, 'POST', '/api/sync/compare', { token, body: { items: [{ id: A, updated: made }, { id: B, updated: made }] } })).json;
  assert.deepEqual(answer.send.items.map((i) => i.name), ['Maglia blu']);
  // A deletion stamped before the last change keeps the piece; one after it deletes it.
  await call(base, 'POST', '/api/sync/compare', { token, body: { deleted: [{ kind: 'items', id: A, at: '2026-11-12T10:00:00.500Z' }] } });
  await call(base, 'POST', '/api/sync/compare', { token, body: { deleted: [{ kind: 'items', id: B, at: '2026-11-12T10:00:00.900Z' }] } });
  assert.deepEqual((await call(base, 'GET', '/api/closet', { token })).json.items.map((i) => i.name), ['Maglia blu']);
});

test('the server stamps its own changes with milliseconds, after the copy they change', () => {
  assert.equal(isoNow(Date.parse('2026-11-12T10:00:00.345Z')), '2026-11-12T10:00:00.345Z');
  const store = new Store('unused');
  const later = isoNow(Date.now() + 60_000);
  store.put('items', { id: A, name: 'Maglia', category: 'top', updated: isoNow() });
  store.put('outfits', { id: O, name: 'Weekend', items: [A], updated: later });
  store.remove('items', A);
  const outfit = store.get('outfits', O);
  assert.deepEqual(outfit.items, []);
  assert.equal(time(outfit.updated), time(later) + 1);
});

test('photos go up and come down, only real images', async (t) => {
  const { base } = await start(t);
  const token = await setup(base);
  const jpeg = Buffer.concat([Buffer.from([0xff, 0xd8, 0xff, 0xe0]), Buffer.alloc(200, 7)]);
  assert.equal((await call(base, 'PUT', `/api/photos/${A}.jpg`, { token, raw: Buffer.from('ciao') })).status, 400);
  assert.equal((await call(base, 'PUT', `/api/photos/..%2Fx.jpg`, { token, raw: jpeg })).status, 400);
  assert.equal((await call(base, 'PUT', `/api/photos/${A}.jpg`, { token, raw: jpeg })).status, 200);
  const got = await call(base, 'GET', `/api/photos/${A}.jpg`, { token });
  assert.equal(got.status, 200);
  assert.equal(got.headers.get('content-type'), 'image/jpeg');
  assert.deepEqual(Buffer.from(await got.res.arrayBuffer()), jpeg);
  const again = await call(base, 'GET', `/api/photos/${A}.jpg`, { token, headers: { 'if-none-match': got.headers.get('etag') } });
  assert.equal(again.status, 304);
  const closet = await call(base, 'GET', '/api/closet', { token });
  assert.deepEqual(closet.json.photos, [`${A}.jpg`]);
});

test('unused photos are pruned only when old', async (t) => {
  const dir = path.join(tmpdir(), `sw-store-${Date.now()}`);
  t.after(() => rm(dir, { recursive: true, force: true }));
  const store = await new Store(dir).open();
  store.put('items', { id: A, name: 'x', category: 'top', updated: new Date().toISOString(), photos: [{ id: A }] });
  await store.writePhoto(`${A}.jpg`, Buffer.from([0xff, 0xd8]));
  await store.writePhoto(`${B}.jpg`, Buffer.from([0xff, 0xd8]));
  assert.equal(await store.prunePhotos(), 0);
  const old = new Date(Date.now() - 3 * 86_400_000);
  await utimes(store.photoPath(`${B}.jpg`), old, old);
  assert.equal(await store.prunePhotos(), 1);
  assert.deepEqual(await store.photoNames(), [`${A}.jpg`]);
});

test('the AI answer is kept to what the app knows', () => {
  const out = clean('{"name":"Felpa grigia","category":"top","colors":["grey","Grey","pink-ish","navy","black"],"warmth":"warm","notes":"Con i jeans."}');
  assert.equal(out.name, 'Felpa grigia');
  assert.equal(out.category, 'top');
  assert.deepEqual(out.colors, ['grey', 'navy', 'black']);
  assert.equal(out.warmth, 2);
  assert.equal(clean('{"category":"hat"}').category, 'other');
  const read = clean(`{"name":"T-shirt bianca","category":"top","colors":["white"],"brand":" Levi's ","size":"N/A"}`);
  assert.equal(read.brand, "Levi's");
  assert.equal(read.size, '');
  assert.equal(clean('{"brand":"unknown","size":"M"}').brand, '');
  assert.equal(clean('{"brand":"unknown","size":"M"}').size, 'M');
  assert.deepEqual(clean('{"colors":["bianco","Rossa","white","blu scuro","fluo"]}').colors, ['white', 'red', 'navy']);
  assert.equal(clean('ecco: {"name":"Scarpe","category":"shoes","colors":[],"warmth":"x"} fine').name, 'Scarpe');
});

test('describe asks Ollama with the photo and the chosen model', async (t) => {
  const asked = [];
  const fakeOllama = async (url, init) => {
    asked.push({ url, body: init?.body ? JSON.parse(init.body) : null });
    if (url.endsWith('/api/tags')) return Response.json({ models: [{ name: 'vista:7b', size: 1 }, { name: 'testo:3b', size: 1 }] });
    if (url.endsWith('/api/show')) return Response.json({ capabilities: JSON.parse(init.body).model === 'vista:7b' ? ['completion', 'vision'] : ['completion'] });
    return Response.json({ message: { content: '{"name":"Jeans dritti","category":"bottom","colors":["blue"],"warmth":"medium"}' } });
  };
  const { base } = await start(t, { ollamaURL: 'http://ollama:11434', fetcher: fakeOllama });
  const token = await setup(base);
  const models = await call(base, 'GET', '/api/ai/models', { token });
  assert.deepEqual(models.json.models.map((m) => [m.name, m.vision]), [['vista:7b', true], ['testo:3b', false]]);
  assert.equal((await call(base, 'POST', '/api/ai/describe', { token, raw: Buffer.alloc(500, 1) })).status, 502);
  await call(base, 'PUT', '/api/settings', { token, body: { aiModel: 'vista:7b' } });
  const described = await call(base, 'POST', '/api/ai/describe', { token, raw: Buffer.alloc(500, 1) });
  assert.equal(described.status, 200);
  assert.equal(described.json.category, 'bottom');
  const chat = asked.find((a) => a.url.endsWith('/api/chat'));
  assert.equal(chat.body.model, 'vista:7b');
  assert.equal(chat.body.messages[0].images.length, 1);
  assert.equal(chat.body.think, false);
});

test('an Ollama that does not know think is asked again without it, then always without', async () => {
  const asked = [];
  const fakeOllama = async (url, init) => {
    const body = JSON.parse(init.body);
    asked.push(body);
    if ('think' in body) return new Response('{"error":"\\"vecchio:1b\\" does not support thinking"}', { status: 400 });
    return Response.json({ message: { content: 'ciao' } });
  };
  const ollama = new Ollama('http://ollama:11434', fakeOllama);
  assert.equal(await ollama.chat('vecchio:1b', { prompt: 'ciao' }), 'ciao');
  assert.equal(await ollama.chat('vecchio:1b', { prompt: 'ancora' }), 'ciao');
  assert.deepEqual(asked.map((b) => 'think' in b), [true, false, false]);
  // Any other error is the answer.
  const broken = new Ollama('http://ollama:11434', async () => new Response('model not found', { status: 404 }));
  await assert.rejects(broken.chat('x', { prompt: 'ciao' }), /Ollama 404/);
});

test('the web page and its files are served, nothing outside', async (t) => {
  const { base } = await start(t);
  const page = await fetch(`${base}/`);
  assert.equal(page.status, 200);
  assert.match(page.headers.get('content-security-policy'), /default-src 'self'/);
  assert.equal((await fetch(`${base}/app.js`)).status, 200);
  // What app.js loads, and the script that puts the chosen look on before the page is drawn.
  for (const name of ['logic.mjs', 'qr.mjs', 'theme.js', 'style.css']) assert.equal((await fetch(`${base}/${name}`)).status, 200, name);
  assert.match((await fetch(`${base}/logic.mjs`)).headers.get('content-type'), /javascript/);
  assert.equal((await fetch(`${base}/..%2Fpackage.json`)).status, 200); // falls back to the page
  assert.doesNotMatch(await (await fetch(`${base}/..%2Fpackage.json`)).text(), /"name"/);
});

test('the list of things to buy goes from one device to the other', async (t) => {
  const { base } = await start(t);
  const token = await setup(base);
  const L = '11111111-2222-4333-8444-555566667777';
  let answer = (await call(base, 'POST', '/api/sync/compare', { token, body: { wishes: [{ id: L, updated: '2026-11-10T10:00:00Z' }] } })).json;
  assert.deepEqual(answer.need.wishes, [L]);
  await call(base, 'POST', '/api/sync/push', {
    token,
    body: { wishes: [{ id: L, title: 'Giacca di lana', link: 'https://example.org/giacca', price: 89.9, updated: '2026-11-10T10:00:00Z' }] },
  });
  answer = (await call(base, 'POST', '/api/sync/compare', { token, body: { items: [], wishes: [] } })).json;
  assert.equal(answer.send.wishes[0].title, 'Giacca di lana');
  assert.equal(answer.send.wishes[0].price, 89.9);
  // Deleted on one device: gone for the others.
  await call(base, 'POST', '/api/sync/compare', { token, body: { deleted: [{ kind: 'wishes', id: L, at: '2026-11-11T10:00:00Z' }] } });
  answer = (await call(base, 'POST', '/api/sync/compare', { token, body: { wishes: [] } })).json;
  assert.deepEqual(answer.send.wishes, []);
  assert.ok(answer.deleted.some((d) => d.kind === 'wishes' && d.id === L));
});

test('the site reads and writes the things to buy', async (t) => {
  const { base } = await start(t);
  const token = await setup(base);
  const headers = { cookie: `sw_session=${token}`, 'x-shadowwear': 'web' };
  const W = '22222222-3333-4444-8555-666677778888';
  const wish = { id: W, title: 'Sneakers bianche', link: 'https://example.org/sneakers', price: 79, currency: 'EUR', bought: false };
  assert.equal((await call(base, 'PUT', `/api/wishes/${W}`, { body: wish, headers })).status, 200);
  const closet = (await call(base, 'GET', '/api/closet', { headers })).json;
  assert.equal(closet.wishes.length, 1);
  assert.equal(closet.wishes[0].title, 'Sneakers bianche');
  assert.ok(closet.wishes[0].created, 'the server dates a new wish');
  // The app gets it at the next sync.
  const answer = (await call(base, 'POST', '/api/sync/compare', { token, body: { wishes: [] } })).json;
  assert.equal(answer.send.wishes[0].price, 79);
  assert.equal((await call(base, 'DELETE', `/api/wishes/${W}`, { headers })).status, 200);
  assert.deepEqual((await call(base, 'GET', '/api/closet', { headers })).json.wishes, []);
});

test('the app asks its own questions to the model, with a photo or not', async (t) => {
  const asked = [];
  const fakeOllama = async (url, init) => {
    asked.push({ url, body: init?.body ? JSON.parse(init.body) : null });
    return Response.json({ message: { content: ' {"pieces":[2]} ' } });
  };
  const { base } = await start(t, { ollamaURL: 'http://ollama:11434', fetcher: fakeOllama });
  const token = await setup(base);
  // No model chosen yet.
  assert.equal((await call(base, 'POST', '/api/ai/chat', { token, body: { prompt: 'Ciao' } })).status, 503);
  await call(base, 'PUT', '/api/settings', { token, body: { aiModel: 'vista:7b' } });
  assert.equal((await call(base, 'POST', '/api/ai/chat', { token, body: {} })).status, 400);
  const photo = Buffer.alloc(500, 7).toString('base64');
  const r = await call(base, 'POST', '/api/ai/chat', { token, body: { system: 'Sei uno stylist.', prompt: 'Cosa indosso?', image: photo, json: true } });
  assert.equal(r.status, 200);
  assert.equal(r.json.text, '{"pieces":[2]}');
  const sent = asked.at(-1).body;
  assert.equal(sent.model, 'vista:7b');
  assert.equal(sent.format, 'json');
  assert.deepEqual(sent.messages.map((m) => m.role), ['system', 'user']);
  assert.equal(sent.messages[1].images[0], photo);
  // Not signed in: no.
  assert.equal((await call(base, 'POST', '/api/ai/chat', { body: { prompt: 'Ciao' } })).status, 401);
});

test('the address of Ollama is chosen on the site, and each iPhone may ask for its own model', async (t) => {
  const asked = [];
  const fakeOllama = async (url, init) => {
    asked.push({ url, body: init?.body ? JSON.parse(init.body) : null });
    if (url.endsWith('/api/tags')) return Response.json({ models: [{ name: url.includes('casa') ? 'vista:7b' : 'altro:1b', size: 1 }] });
    if (url.endsWith('/api/show')) return Response.json({ capabilities: ['vision'] });
    return Response.json({ message: { content: 'ok' } });
  };
  // No OLLAMA_URL: the site says so, and lets the user write one.
  const { base } = await start(t, { fetcher: fakeOllama });
  const token = await setup(base);
  assert.equal((await call(base, 'GET', '/api/status')).json.ai.available, false);
  assert.equal((await call(base, 'POST', '/api/ai/chat', { token, body: { prompt: 'Ciao' } })).status, 503);
  // Tried before saving: the models of that address.
  const tried = await call(base, 'GET', `/api/ai/models?url=${encodeURIComponent('casa:11434/api')}`, { token });
  assert.equal(tried.status, 200);
  assert.equal(tried.json.url, 'http://casa:11434');
  assert.deepEqual(tried.json.models.map((m) => m.name), ['vista:7b']);
  assert.equal((await call(base, 'GET', `/api/ai/models?url=${encodeURIComponent('ftp://casa')}`, { token })).status, 400);
  assert.equal((await call(base, 'PUT', '/api/settings', { token, body: { ollamaURL: 'file:///etc' } })).status, 400);
  const saved = await call(base, 'PUT', '/api/settings', { token, body: { ollamaURL: 'http://casa:11434/', aiModel: 'vista:7b' } });
  assert.equal(saved.json.ollamaURL, 'http://casa:11434');
  assert.equal(saved.json.ollamaInUse, 'http://casa:11434');
  assert.equal((await call(base, 'GET', '/api/status')).json.ai.available, true);
  // The server's model, or the one this iPhone asks for.
  await call(base, 'POST', '/api/ai/chat', { token, body: { prompt: 'Ciao' } });
  assert.equal(asked.at(-1).url, 'http://casa:11434/api/chat');
  assert.equal(asked.at(-1).body.model, 'vista:7b');
  await call(base, 'POST', '/api/ai/chat', { token, body: { prompt: 'Ciao', model: 'mio:3b' } });
  assert.equal(asked.at(-1).body.model, 'mio:3b');
  await call(base, 'POST', `/api/ai/describe?lang=it&model=${encodeURIComponent('hf.co/a/b:Q4')}`, { token, raw: Buffer.alloc(500, 1) });
  assert.equal(asked.at(-1).body.model, 'hf.co/a/b:Q4');
  // Not signed in: no trying addresses.
  assert.equal((await call(base, 'GET', `/api/ai/models?url=casa`)).status, 401);
});

test('OLLAMA_URL stays the default until the site chooses another address', async (t) => {
  const fakeOllama = async () => Response.json({ models: [] });
  const { base } = await start(t, { ollamaURL: 'http://nas:11434', fetcher: fakeOllama });
  const token = await setup(base);
  let s = (await call(base, 'GET', '/api/settings', { token })).json;
  assert.equal(s.ollamaURL, '');
  assert.equal(s.ollamaDefault, 'http://nas:11434');
  assert.equal(s.ollamaInUse, 'http://nas:11434');
  s = (await call(base, 'PUT', '/api/settings', { token, body: { ollamaURL: 'http://pc:11434' } })).json;
  assert.equal(s.ollamaInUse, 'http://pc:11434');
  // Back to the default by emptying the field.
  s = (await call(base, 'PUT', '/api/settings', { token, body: { ollamaURL: '' } })).json;
  assert.equal(s.ollamaURL, '');
  assert.equal(s.ollamaInUse, 'http://nas:11434');
});

test('from the internet the first account needs the setup code of the log', async (t) => {
  const { base, setupCode } = await start(t);
  const outside = { 'cf-connecting-ip': '203.0.113.7' };
  const body = { user: 'Anna', password: 'una password lunga' };
  assert.equal((await call(base, 'POST', '/api/setup', { body: { ...body, setupCode: 'AAAAAAAAAAAA' }, headers: outside })).status, 403);
  assert.equal((await call(base, 'POST', '/api/setup', { body: { ...body, setupCode: '' }, headers: outside })).status, 403);
  // Typed in lower case and with dashes, as people copy it.
  const typed = setupCode.toLowerCase().replace(/(.{4})(?!$)/g, '$1-');
  const r = await call(base, 'POST', '/api/setup', { body: { ...body, setupCode: typed }, headers: outside });
  assert.equal(r.status, 200);
  assert.equal((await call(base, 'GET', '/api/status', { headers: outside })).json.needsSetupCode, false);
});

test('a setup code chosen with SETUP_CODE', async (t) => {
  const { base } = await start(t, { setupCode: 'MYCODE2345AB' });
  const outside = { 'cf-connecting-ip': '203.0.113.7' };
  const r = await call(base, 'POST', '/api/setup', { body: { user: 'Anna', password: 'una password lunga', setupCode: 'mycode2345ab' }, headers: outside });
  assert.equal(r.status, 200);
});

test('setup codes: 12 letters and digits without look-alikes', () => {
  const code = makeSetupCode();
  assert.match(code, /^[A-HJ-NP-Z2-9]{12}$/);
  assert.notEqual(code, makeSetupCode());
  assert.equal(sameSetupCode(' ' + code.toLowerCase() + ' ', code), true);
  assert.equal(sameSetupCode(code.slice(1), code), false);
  assert.equal(sameSetupCode('', ''), false);
});

test('the files of the site are checked again each time and answered with 304 when unchanged', async (t) => {
  const { base } = await start(t);
  const first = await fetch(base + '/style.css');
  assert.equal(first.status, 200);
  assert.equal(first.headers.get('cache-control'), 'no-cache');
  const etag = first.headers.get('etag');
  assert.ok(etag);
  const again = await fetch(base + '/style.css', { headers: { 'if-none-match': etag } });
  assert.equal(again.status, 304);
  assert.equal((await fetch(base + '/style.css', { headers: { 'if-none-match': '"other"' } })).status, 200);
});

test('the weather for the site: towns, today and a trip, only for who is signed in', async (t) => {
  const asked = [];
  const weatherFetcher = async (url) => {
    const u = new URL(url);
    asked.push(u);
    if (u.hostname.startsWith('geocoding')) {
      return Response.json({ results: [{ name: 'Lisbona', latitude: 38.71667, longitude: -9.13333, admin1: 'Lisbona', country: 'Portogallo' }] });
    }
    if (u.searchParams.has('current')) {
      return Response.json({
        current: { temperature_2m: 17.4, weather_code: 2 },
        daily: { time: ['2026-11-21'], temperature_2m_max: [19.1], temperature_2m_min: [11.2], precipitation_probability_max: [30], weather_code: [2] },
      });
    }
    return Response.json({ daily: { time: ['2026-11-25', '2026-11-26'], temperature_2m_max: [18, null], temperature_2m_min: [10, null], precipitation_probability_max: [60, null] } });
  };
  const { base } = await start(t, { weatherFetcher });
  assert.equal((await call(base, 'GET', '/api/weather/places?name=Lisbona')).status, 401);
  const token = await setup(base);

  const places = (await call(base, 'GET', '/api/weather/places?name=Lisbona&lang=it', { token })).json.places;
  assert.deepEqual(places, [{ name: 'Lisbona, Portogallo', latitude: 38.72, longitude: -9.13 }]);
  assert.equal(asked[0].hostname, 'geocoding-api.open-meteo.com');
  // Too short to search: nothing is asked.
  assert.deepEqual((await call(base, 'GET', '/api/weather/places?name=L', { token })).json.places, []);
  assert.equal(asked.length, 1);

  const today = (await call(base, 'GET', '/api/weather/today?lat=38.7167&lon=-9.1333', { token })).json;
  assert.deepEqual(today, { day: '2026-11-21', now: 17.4, high: 19.1, low: 11.2, rain: 30, code: 2 });
  // Only a position rounded to about a kilometre leaves the house.
  assert.equal(asked[1].hostname, 'api.open-meteo.com');
  assert.equal(asked[1].searchParams.get('latitude'), '38.72');
  assert.equal(asked[1].searchParams.get('longitude'), '-9.13');
  // The same question again is answered without asking.
  await call(base, 'GET', '/api/weather/today?lat=38.7167&lon=-9.1333', { token });
  assert.equal(asked.length, 2);

  const trip = (await call(base, 'GET', '/api/weather/trip?lat=38.72&lon=-9.13&start=2026-11-25&days=3&today=2026-11-21', { token })).json.days;
  assert.deepEqual(trip, [{ day: '2026-11-25', high: 18, low: 10, rain: 60 }, { day: '2026-11-26' }, { day: '2026-11-27' }]);
  assert.equal(asked[2].searchParams.get('start_date'), '2026-11-25');
  assert.equal(asked[2].searchParams.get('end_date'), '2026-11-27');
  // Too far away to be known: the days come back empty and nothing is asked.
  const far = (await call(base, 'GET', '/api/weather/trip?lat=38.72&lon=-9.13&start=2027-03-01&days=2&today=2026-11-21', { token })).json.days;
  assert.deepEqual(far, [{ day: '2027-03-01' }, { day: '2027-03-02' }]);
  assert.equal(asked.length, 3);

  for (const bad of ['today?lat=abc&lon=1', 'today?lat=95&lon=1', 'today?lat=1', 'trip?lat=1&lon=1&start=domani&days=2&today=2026-11-21', 'trip?lat=1&lon=1&start=2026-11-25&days=99&today=2026-11-21']) {
    assert.equal((await call(base, 'GET', `/api/weather/${bad}`, { token })).status, 400, bad);
  }
});

test('the weather: when Open-Meteo does not answer the site is told so', async (t) => {
  const { base } = await start(t, { weatherFetcher: async () => new Response('down', { status: 503 }) });
  const token = await setup(base);
  const answer = await call(base, 'GET', '/api/weather/today?lat=38.72&lon=-9.13', { token });
  assert.equal(answer.status, 502);
  assert.match(answer.json.error, /Meteo non disponibile/);
});

// ---------- 0.13: inspirations, the profile, "Quale dei due?", the picture service ----------

const L = '11111111-2222-4333-8444-555566667777';
const LP = '99999999-2222-4333-8444-555566667777';
const PROFILE = '00000000-0000-4000-8000-000000000001';
const JPEG = Buffer.concat([Buffer.from([0xff, 0xd8, 0xff, 0xe0]), Buffer.alloc(200, 7)]);
const PNG = Buffer.concat([Buffer.from([0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a]), Buffer.alloc(200, 3)]);

test('inspirations and the profile sync like the other records', async (t) => {
  const { base } = await start(t);
  const token = await setup(base);
  const look = { id: L, photo: LP, board: 'Estate', note: '', link: '', created: isoNow(1_000), updated: isoNow(1_000) };
  const profile = { id: PROFILE, sizes: [{ id: A, brand: 'Linea', category: 'top', size: 'M' }], challenges: [], updated: isoNow(2_000) };
  let answer = (await call(base, 'POST', '/api/sync/compare', {
    token, body: { inspirations: [{ id: L, updated: look.updated }], profile: [{ id: PROFILE, updated: profile.updated }] },
  })).json;
  assert.deepEqual(answer.need.inspirations, [L]);
  assert.deepEqual(answer.need.profile, [PROFILE]);
  assert.equal((await call(base, 'POST', '/api/sync/push', { token, body: { inspirations: [look], profile: [profile] } })).json.changed, 2);

  // Another device, with nothing: it gets both.
  answer = (await call(base, 'POST', '/api/sync/compare', { token, body: {} })).json;
  assert.equal(answer.send.inspirations[0].board, 'Estate');
  assert.equal(answer.send.profile[0].sizes[0].size, 'M');
  // The site reads them with the closet.
  const closet = (await call(base, 'GET', '/api/closet', { token })).json;
  assert.equal(closet.inspirations.length, 1);
  assert.equal(closet.profile.id, PROFILE);

  // An older profile does not take the place of a newer one.
  const older = { ...profile, sizes: [], updated: isoNow(1_500) };
  assert.equal((await call(base, 'POST', '/api/sync/push', { token, body: { profile: [older] } })).json.changed, 0);
  // Deleted on one device, gone for the others.
  answer = (await call(base, 'POST', '/api/sync/compare', { token, body: { deleted: [{ kind: 'inspirations', id: L, at: isoNow(5_000) }] } })).json;
  assert.deepEqual(answer.send.inspirations, []);
  assert.ok(answer.deleted.some((d) => d.id === L));
});

test('the photo of an inspiration is kept, and thrown away with it', async (t) => {
  const { base, store, dir } = await start(t);
  const token = await setup(base);
  const name = `${LP}.jpg`;
  assert.equal((await call(base, 'PUT', `/api/photos/${name}`, { token, raw: JPEG, headers: { 'content-type': 'image/jpeg' } })).status, 200);
  await call(base, 'PUT', `/api/inspirations/${L}`, { token, body: { photo: LP, board: 'Estate' } });
  const old = new Date(Date.now() - 3 * 86_400_000);
  await utimes(path.join(dir, 'photos', name), old, old);
  assert.equal(await store.prunePhotos(), 0);
  await call(base, 'DELETE', `/api/inspirations/${L}`, { token });
  assert.equal(await store.prunePhotos(), 1);
});

async function closetForPoll(base, token) {
  const photoA = '0000000A-1111-4222-8333-444455556666';
  const photoB = '0000000B-1111-4222-8333-444455556666';
  await call(base, 'PUT', `/api/photos/${photoA}.png`, { token, raw: PNG, headers: { 'content-type': 'image/png' } });
  await call(base, 'PUT', `/api/photos/${photoA}.jpg`, { token, raw: JPEG, headers: { 'content-type': 'image/jpeg' } });
  await call(base, 'PUT', `/api/photos/${photoB}.jpg`, { token, raw: JPEG, headers: { 'content-type': 'image/jpeg' } });
  await call(base, 'PUT', `/api/items/${A}`, { token, body: { name: 'Maglietta nera', category: 'top', photos: [{ id: photoA, hasCutout: true, showCutout: true }] } });
  await call(base, 'PUT', `/api/items/${B}`, { token, body: { name: 'Camicia bianca', category: 'top', photos: [{ id: photoB, hasCutout: false }] } });
  return { photoA, photoB };
}

test('Quale dei due: a link to vote, one vote for each friend, the votes for the owner', async (t) => {
  const { base } = await start(t);
  const token = await setup(base);
  const { photoA, photoB } = await closetForPoll(base, token);
  assert.equal((await call(base, 'POST', '/api/polls', { body: { a: { items: [A] }, b: { items: [B] } } })).status, 401);
  assert.equal((await call(base, 'POST', '/api/polls', { token, body: { a: { items: [A] }, b: { items: [O] } } })).status, 400);
  const made = await call(base, 'POST', '/api/polls', {
    token, body: { question: 'Per la cena di sabato?', a: { name: 'Nero', items: [A] }, b: { name: 'Bianco', items: [B] } },
  });
  assert.equal(made.status, 200);
  const poll = made.json;
  assert.match(poll.token, /^[A-Za-z0-9_-]{22}$/);
  assert.equal(poll.voters, undefined);
  assert.equal(poll.a.pieces[0].photo, `${photoA}.png`);
  assert.equal(poll.b.pieces[0].photo, `${photoB}.jpg`);

  // The friend: no account, only the link.
  const page = await call(base, 'GET', '/vote.html');
  assert.equal(page.status, 200);
  const seen = (await call(base, 'GET', `/api/vote/${poll.token}?voter=friend-0001`)).json;
  assert.equal(seen.question, 'Per la cena di sabato?');
  assert.equal(seen.a.name, 'Nero');
  assert.equal(seen.a.pieces[0].name, 'Maglietta nera');
  assert.equal(seen.votes, null);
  assert.equal(seen.a.items, undefined);
  // The photos of the two outfits, and no other.
  assert.equal((await call(base, 'GET', `/api/vote/${poll.token}/photo/${photoA}.png`)).status, 200);
  assert.equal((await call(base, 'GET', `/api/vote/${poll.token}/photo/${photoA}.jpg`)).status, 404);
  assert.equal((await call(base, 'GET', `/api/photos/${photoA}.png`)).status, 401);
  assert.equal((await call(base, 'GET', '/api/vote/AAAAAAAAAAAAAAAAAAAAAA')).status, 404);
  assert.equal((await call(base, 'GET', '/api/vote/short')).status, 404);

  // A vote, a change of mind (still one vote), another friend.
  let voted = await call(base, 'POST', `/api/vote/${poll.token}`, { body: { choice: 'a', voter: 'friend-0001' } });
  assert.deepEqual(voted.json.votes, { a: 1, b: 0 });
  assert.equal(voted.json.voted, 'a');
  voted = await call(base, 'POST', `/api/vote/${poll.token}`, { body: { choice: 'b', voter: 'friend-0001' } });
  assert.deepEqual(voted.json.votes, { a: 0, b: 1 });
  voted = await call(base, 'POST', `/api/vote/${poll.token}`, { body: { choice: 'b', voter: 'friend-0002' } });
  assert.deepEqual(voted.json.votes, { a: 0, b: 2 });
  assert.equal((await call(base, 'POST', `/api/vote/${poll.token}`, { body: { choice: 'c', voter: 'friend-0003' } })).status, 400);
  assert.equal((await call(base, 'POST', `/api/vote/${poll.token}`, { body: { choice: 'a', voter: 'x' } })).status, 400);
  // Not from a page of another site.
  assert.equal((await call(base, 'POST', `/api/vote/${poll.token}`, {
    body: { choice: 'a', voter: 'friend-0004' }, headers: { origin: 'https://example.org' },
  })).status, 403);

  // The owner sees the votes, and closes it.
  const mine = (await call(base, 'GET', '/api/polls', { token })).json.polls;
  assert.equal(mine.length, 1);
  assert.deepEqual(mine[0].votes, { a: 0, b: 2 });
  assert.deepEqual(mine[0].a.items, [A]);
  assert.equal((await call(base, 'GET', '/api/polls')).status, 401);
  assert.equal((await call(base, 'DELETE', `/api/polls/${poll.id}`, { token })).status, 200);
  assert.equal((await call(base, 'GET', `/api/vote/${poll.token}`)).status, 404);
  assert.equal((await call(base, 'GET', `/api/vote/${poll.token}/photo/${photoA}.png`)).status, 404);
});

test('Quale dei due: a poll ends after a week, and there is a limit to how many are open', async (t) => {
  const { base, polls, store } = await start(t);
  const token = await setup(base);
  await closetForPoll(base, token);
  const poll = polls.make({ a: { items: [A] }, b: { items: [B] } }, store, Date.now() - 8 * 86_400_000);
  assert.equal((await call(base, 'GET', `/api/vote/${poll.token}`)).status, 404);
  assert.equal((await call(base, 'GET', '/api/polls', { token })).json.polls.length, 0);
  for (let i = 0; i < MAX_POLLS; i += 1) polls.make({ a: { items: [A] }, b: { items: [B] } }, store);
  assert.equal((await call(base, 'POST', '/api/polls', { token, body: { a: { items: [A] }, b: { items: [B] } } })).status, 409);
});

test('the address of a picture service gets its /v1', () => {
  assert.equal(imageBase('https://api.openai.com'), 'https://api.openai.com/v1');
  assert.equal(imageBase('https://api.openai.com/v1/'), 'https://api.openai.com/v1');
  assert.equal(imageBase('192.168.1.10:8080'), 'http://192.168.1.10:8080/v1');
  assert.equal(imageBase('http://192.168.1.10:8080/api/v1'), 'http://192.168.1.10:8080/api/v1');
  assert.equal(imageBase(''), '');
  assert.equal(imageBase('ftp://example.org'), null);
});

test('Provalo addosso: the server asks its picture service, and keeps the key to itself', async (t) => {
  const calls = [];
  const imageFetcher = async (address, options) => {
    calls.push({ address, options });
    return new Response(JSON.stringify({ data: [{ b64_json: PNG.toString('base64') }] }), { status: 200, headers: { 'content-type': 'application/json' } });
  };
  const { base } = await start(t, { imageFetcher });
  const token = await setup(base);
  const body = { person: JPEG.toString('base64'), garments: [PNG.toString('base64'), JPEG.toString('base64')], prompt: 'Dress the person.' };
  assert.equal((await call(base, 'GET', '/api/status')).json.ai.images, false);
  assert.equal((await call(base, 'POST', '/api/ai/tryon', { token, body })).status, 503);
  assert.equal((await call(base, 'PUT', '/api/settings', { token, body: { imageURL: 'nope://x' } })).status, 400);
  const saved = await call(base, 'PUT', '/api/settings', { token, body: { imageURL: 'https://images.example.org', imageModel: 'gpt-image-1', imageKey: 'sk-test-123' } });
  assert.equal(saved.json.imageURL, 'https://images.example.org/v1');
  assert.equal(saved.json.imageKeySet, true);
  assert.equal(saved.json.imageKey, undefined);
  assert.equal((await call(base, 'GET', '/api/settings', { token })).json.imageKey, undefined);
  assert.equal((await call(base, 'GET', '/api/status')).json.ai.images, true);

  assert.equal((await call(base, 'POST', '/api/ai/tryon', { body })).status, 401);
  assert.equal((await call(base, 'POST', '/api/ai/tryon', { token, body: { ...body, garments: [] } })).status, 400);
  assert.equal((await call(base, 'POST', '/api/ai/tryon', { token, body: { ...body, person: Buffer.from('not a picture at all, just words '.repeat(8)).toString('base64') } })).status, 400);
  const made = await call(base, 'POST', '/api/ai/tryon', { token, body });
  assert.equal(made.status, 200);
  assert.ok(Buffer.from(made.json.image, 'base64').equals(PNG));
  assert.equal(calls.length, 1);
  assert.equal(calls[0].address, 'https://images.example.org/v1/images/edits');
  assert.equal(calls[0].options.headers.authorization, 'Bearer sk-test-123');
  const form = calls[0].options.body;
  assert.equal(form.get('model'), 'gpt-image-1');
  assert.equal(form.get('prompt'), 'Dress the person.');
  // The person first, then the clothes.
  const pictures = form.getAll('image[]');
  assert.equal(pictures.length, 3);
  assert.deepEqual(pictures.map((p) => p.type), ['image/jpeg', 'image/png', 'image/jpeg']);
});

test('Provalo addosso: what the picture service says when it fails reaches the app', async (t) => {
  const imageFetcher = async () => new Response(JSON.stringify({ error: { message: 'Billing hard limit has been reached' } }), { status: 400 });
  const { base } = await start(t, { imageFetcher });
  const token = await setup(base);
  await call(base, 'PUT', '/api/settings', { token, body: { imageURL: 'https://images.example.org/v1', imageModel: 'gpt-image-1' } });
  const body = { person: JPEG.toString('base64'), garments: [PNG.toString('base64')], prompt: 'Dress the person.' };
  const made = await call(base, 'POST', '/api/ai/tryon', { token, body });
  assert.equal(made.status, 502);
  assert.match(made.json.error, /Billing hard limit/);
});
