// The build pipeline replaces both placeholders after Flutter has built the app.
const CACHE_PREFIX = 'miau-treino-pwa-';
const CACHE = CACHE_PREFIX + '__MIAU_BUILD__';
const BASE = new URL(self.registration.scope);
const FILES = __MIAU_FILES__;
const URLS = new Set(FILES.map(path => new URL(path, BASE).href));
const HOME = new URL('index.html', BASE).href;

self.addEventListener('install', event => {
  event.waitUntil((async () => {
    const cache = await caches.open(CACHE);
    try {
      // Cache only known static same-origin build resources, never API data.
      for (let i = 0; i < FILES.length; i += 8) {
        await cache.addAll(FILES.slice(i, i + 8).map(path =>
          new Request(new URL(path, BASE), {cache: 'reload'})));
      }
    } catch (error) {
      await caches.delete(CACHE);
      throw error;
    }
  })());
});

self.addEventListener('activate', event => {
  event.waitUntil((async () => {
    for (const key of await caches.keys()) {
      if (key.startsWith(CACHE_PREFIX) && key !== CACHE) {
        await caches.delete(key);
      }
    }
    // Do not claim an existing uncontrolled tab: it might be running a
    // different version. The next navigation uses this complete cache.
  })());
});

self.addEventListener('fetch', event => {
  const request = event.request;
  if (request.method !== 'GET' || request.headers.has('authorization')) return;
  const url = new URL(request.url);
  if (url.origin !== BASE.origin || !url.pathname.startsWith(BASE.pathname)) return;
  const isHome = request.mode === 'navigate' &&
    (url.pathname === BASE.pathname || url.pathname === new URL(HOME).pathname);
  // Query-bearing requests (other than opening the app), non-static endpoints,
  // and all cross-origin Supabase calls stay on the network.
  if (!isHome && (url.search || !URLS.has(url.href))) return;
  event.respondWith((async () => {
    const cache = await caches.open(CACHE);
    const response = await cache.match(isHome ? HOME : url.href);
    return response || fetch(request);
  })());
});
