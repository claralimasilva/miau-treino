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

// An explicit request may activate the waiting worker only if the requesting
// tab is the sole window in this app's scope. Other tabs keep the normal
// close-all-tabs activation behavior.
self.addEventListener('message', event => {
  if (event.data?.type !== 'MIAU_APPLY_UPDATE' || !event.ports[0]) return;
  const port = event.ports[0];
  event.waitUntil((async () => {
    try {
      const clients = (await self.clients.matchAll({type: 'window', includeUncontrolled: true}))
        .filter(client => {
          const url = new URL(client.url);
          return url.origin === BASE.origin && url.pathname.startsWith(BASE.pathname);
        });
      if (clients.length !== 1 || clients[0].id !== event.source?.id) {
        port.postMessage('other-tabs');
        return;
      }
      port.postMessage('accepted');
      await self.skipWaiting();
    } catch (_) { port.postMessage('error'); }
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

const PUSH_CACHE = 'miau-treino-push-consent-v1';
const PUSH_KEY = new URL('__push_consent__', BASE).href;
const PHRASE_KEY = new URL('__last_workout_phrase__', BASE).href;
const ROTATION_KEY = new URL('__workout_phrase_rotation_v2__', BASE).href;
const REMINDER_PHRASES = [
  'Seu horário habitual de treino está chegando.',
  'Miau! Separe sua água, o treino está chegando.',
  'É quase hora de mexer as patinhas!',
  'Prepare a garrafinha: seu momento de treino está chegando.',
  'Seu gatinho está na torcida pelo próximo treino!',
  'Uma patinha de cada vez: prepare-se para o treino.',
  'Miau! Reserve um tempinho para cuidar de você.',
  'Alongue as patinhas e se prepare para o treino!',
  'Hora de movimento chegando. Miau, você consegue!',
  'Seu gatinho já está de olho no relógio. Treino chegando!'
];
let pushQueue = Promise.resolve();
let phraseRotation = null;
self.addEventListener('push', event => {
  pushQueue = pushQueue.then(async () => {
    try {
      const data = event.data?.json();
      if (data?.kind !== 'miau-treino-reminder' || typeof data.id !== 'string') return;
      const cache = await caches.open(PUSH_CACHE);
      const response = await cache.match(PUSH_KEY);
      const consent = response ? await response.json() : null;
      if (!consent || consent.id !== data.id || !(Date.parse(consent.expires) > Date.now())) return;
      let state = phraseRotation;
      let last = null;
      if (!state) {
        try {
          const saved = await cache.match(ROTATION_KEY);
          state = saved ? await saved.json() : null;
        } catch (_) { /* The consent check already succeeded. */ }
        if (!REMINDER_PHRASES.includes(state?.last)) {
          try {
            const previous = await cache.match(PHRASE_KEY);
            last = previous ? await previous.text() : null;
          } catch (_) { /* A missing legacy phrase starts a fresh cycle. */ }
        }
      }
      const prior = REMINDER_PHRASES.includes(state?.last) ? state.last : last;
      const used = new Set((Array.isArray(state?.used) ? state.used : [prior])
        .filter(phrase => REMINDER_PHRASES.includes(phrase)));
      let choices = REMINDER_PHRASES.filter(phrase => !used.has(phrase) && phrase !== prior);
      if (!choices.length) {
        used.clear();
        choices = REMINDER_PHRASES.filter(phrase => phrase !== prior);
      }
      const body = choices[Math.floor(Math.random() * choices.length)];
      used.add(body);
      phraseRotation = {last: body, used: [...used]};
      // Phrase persistence is best effort; storage failures do not revoke consent.
      try {
        await cache.put(ROTATION_KEY, new Response(JSON.stringify(phraseRotation)));
      } catch (_) { /* Keep the in-memory cycle until this worker stops. */ }
      try {
        await cache.put(PHRASE_KEY, new Response(body));
      } catch (_) { /* Legacy compatibility must not suppress the notification. */ }
      await self.registration.showNotification('Miau Treino', {
        body,
        icon: new URL('icons/Icon-192.png', BASE).href,
        tag: 'miau-treino-reminder',
        data: {kind: 'miau-treino-reminder'}
      });
    } catch (_) { /* Invalid, revoked or expired messages are ignored. */ }
  });
  event.waitUntil(pushQueue);
});
self.addEventListener('notificationclick', event => {
  if (event.notification.data?.kind !== 'miau-treino-reminder') return;
  event.notification.close();
  event.waitUntil((async () => {
    const windows = await self.clients.matchAll({type: 'window', includeUncontrolled: true});
    for (const client of windows) {
      const url = new URL(client.url);
      if (url.origin === BASE.origin && url.pathname.startsWith(BASE.pathname)) {
        await client.focus();
        return;
      }
    }
    await self.clients.openWindow(BASE.href);
  })());
});
