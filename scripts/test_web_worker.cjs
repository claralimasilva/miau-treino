// Validate the generated worker without a live service worker environment.
const assert = require('node:assert/strict');
const vm = require('node:vm');
const fs = require('node:fs');
const handlers = {};
const cached = new Map();
const removed = [];
let windows = [];
let skipped = 0;
let failPhraseWrites = false;
const notifications = [];
let focused = 0;
let opened = '';
const home = 'https://example.test/miau-treino/index.html';
const cache = {
  addAll: async requests => {
    for (const request of requests) cached.set(request.url, { body: request.url });
  },
  match: async url => {
    const value = cached.get(url);
    return value instanceof Response ? value.clone() : value;
  },
  put: async (url, response) => {
    if (failPhraseWrites) throw new Error('Storage quota full');
    cached.set(url, response);
  }
};
const context = {
  self: {
    registration: {
      scope: 'https://example.test/miau-treino/',
      showNotification: async (title, options) => notifications.push({title, options})
    },
    clients: {
      matchAll: async () => windows,
      openWindow: async url => { opened = url; }
    },
    skipWaiting: async () => { skipped++; },
    addEventListener: (name, fn) => handlers[name] = fn
  },
  URL, Request, Response,
  caches: {
    open: async () => cache,
    keys: async () => ['miau-treino-pwa-old', 'another-app'],
    delete: async name => removed.push(name)
  },
  fetch: async () => { throw new Error('network unavailable'); }
};
vm.runInNewContext(fs.readFileSync('build/web/miau-sw.js', 'utf8'), context);
const lifecycle = name => {
  let promise;
  handlers[name]({waitUntil: value => promise = value});
  return promise;
};
const request = (url, {mode = 'cors', method = 'GET', headers = []} = {}) => {
  let response;
  handlers.fetch({
    request: {url, mode, method, headers: new Headers(headers)},
    respondWith: value => response = value
  });
  return response;
};
(async () => {
  await lifecycle('install');
  assert(cached.has(home));
  assert(cached.has('https://example.test/miau-treino/flutter_bootstrap.js'));
  assert.equal((await request('https://example.test/miau-treino/', {mode: 'navigate'})).body, home);
  assert.equal((await request(home)).body, home);
  assert.equal(request('https://example.test/miau-treino/private-data'), undefined);
  assert.equal(request('https://example.test/miau-treino/version.json'), undefined);
  assert.equal(request('https://example.test/miau-treino/index.html?token=123'), undefined);
  assert.equal(request(home, {headers: [['authorization', 'secret']]}), undefined);
  assert.equal(request(home, {method: 'POST'}), undefined);
  assert.equal(request('https://example.supabase.co/rest/v1/miau_backups'), undefined);
  const apply = async () => {
    let answer;
    let pending;
    handlers.message({
      data: {type: 'MIAU_APPLY_UPDATE'},
      source: {id: 'one'},
      ports: [{postMessage: value => {answer = value;}}],
      waitUntil: value => {pending = value;}
    });
    await pending;
    return answer;
  };
  windows = [{id: 'one', url: home}, {id: 'two', url: home}];
  assert.equal(await apply(), 'other-tabs');
  assert.equal(skipped, 0);
  windows = [{id: 'one', url: home}, {id: 'unrelated', url: 'https://example.test/other/'}];
  assert.equal(await apply(), 'accepted');
  assert.equal(skipped, 1);
  await lifecycle('activate');
  assert.deepEqual(removed, ['miau-treino-pwa-old']);
  const consentKey = 'https://example.test/miau-treino/__push_consent__';
  const id = '00000000-0000-0000-0000-000000000001';
  const push = async data => {
    let pending;
    handlers.push({data: {json: () => data}, waitUntil: value => pending = value});
    await pending;
  };
  await push({kind: 'miau-treino-reminder', id});
  assert.equal(notifications.length, 0);
  cached.set(consentKey, {json: async () => ({
    id, expires: new Date(Date.now() + 3600000).toISOString()
  })});
  await push({kind: 'other-app', id});
  await push({kind: 'miau-treino-reminder', id: 'other'});
  assert.equal(notifications.length, 0);
  await push({kind: 'miau-treino-reminder', id, body: 'untrusted'});
  assert.equal(notifications.length, 1);
  assert.notEqual(notifications[0].options.body, 'untrusted');
  const lastKey = 'https://example.test/miau-treino/__last_workout_phrase__';
  assert.equal(await cached.get(lastKey).clone().text(), notifications[0].options.body);
  // Simulate a new worker process; the last phrase is retained in the cache.
  vm.runInNewContext(fs.readFileSync('build/web/miau-sw.js', 'utf8'), {...context});
  await push({kind: 'miau-treino-reminder', id});
  assert.equal(notifications.length, 2);
  assert.notEqual(notifications[1].options.body, notifications[0].options.body);
  for (let i = 2; i < 20; i++) {
    vm.runInNewContext(fs.readFileSync('build/web/miau-sw.js', 'utf8'), {...context});
    await push({kind: 'miau-treino-reminder', id});
    assert.notEqual(notifications[i].options.body, notifications[i - 1].options.body);
  }
  assert.equal(new Set(notifications.slice(0, 10).map(n => n.options.body)).size, 10);
  assert.equal(new Set(notifications.slice(10, 20).map(n => n.options.body)).size, 10);
  cached.delete(consentKey);
  await push({kind: 'miau-treino-reminder', id});
  assert.equal(notifications.length, 20);
  cached.set(consentKey, {json: async () => ({id, expires: '2000-01-01T00:00:00Z'})});
  await push({kind: 'miau-treino-reminder', id});
  assert.equal(notifications.length, 20);
  // A valid consent receipt still delivers reminders when phrase storage is full.
  cached.set(consentKey, {json: async () => ({
    id, expires: new Date(Date.now() + 3600000).toISOString()
  })});
  failPhraseWrites = true;
  await push({kind: 'miau-treino-reminder', id});
  await push({kind: 'miau-treino-reminder', id});
  assert.equal(notifications.length, 22);
  assert.notEqual(notifications[20].options.body, notifications[19].options.body);
  assert.notEqual(notifications[21].options.body, notifications[20].options.body);
  cached.delete(consentKey);
  await push({kind: 'miau-treino-reminder', id});
  assert.equal(notifications.length, 22);
  const click = async () => {
    let pending;
    handlers.notificationclick({
      notification: {data: {kind: 'miau-treino-reminder'}, close: () => {}},
      waitUntil: value => pending = value
    });
    await pending;
  };
  windows = [
    {url: 'https://example.test/another-app/', focus: async () => { throw Error('wrong app'); }},
    {url: home, focus: async () => { focused++; }}
  ];
  await click();
  assert.equal(focused, 1);
  assert.equal(opened, '');
  windows = [{url: 'https://example.test/another-app/'}];
  await click();
  assert.equal(opened, 'https://example.test/miau-treino/');
  console.log('Offline cache, API isolation and push consent checks passed.');
})().catch(error => { console.error(error); process.exitCode = 1; });
