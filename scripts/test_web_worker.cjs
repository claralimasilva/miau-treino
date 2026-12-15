// Validate the generated worker without a live service worker environment.
const assert = require('node:assert/strict');
const vm = require('node:vm');
const fs = require('node:fs');
const handlers = {};
const cached = new Map();
const removed = [];
let windows = [];
let skipped = 0;
const home = 'https://example.test/miau-treino/index.html';
const cache = {
  addAll: async requests => {
    for (const request of requests) cached.set(request.url, { body: request.url });
  },
  match: async url => cached.get(url)
};
const context = {
  self: {
    registration: { scope: 'https://example.test/miau-treino/' },
    clients: {matchAll: async () => windows},
    skipWaiting: async () => { skipped++; },
    addEventListener: (name, fn) => handlers[name] = fn
  },
  URL, Request,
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
  console.log('Offline cache and API isolation checks passed.');
})().catch(error => { console.error(error); process.exitCode = 1; });
