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
function handleApplyUpdate(event) {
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
}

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
const REMINDER_EPOCH_KEY = new URL('__push_reminder_epoch_v2__', BASE).href;
const REMINDER_REVOKED_PREFIX=new URL('__push_reminder_revoked_v2__/',BASE).href;
const revokedKey=epoch=>REMINDER_REVOKED_PREFIX+epoch;
const REMINDER_UUID = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
const PHRASE_KEY = new URL('__last_workout_phrase__', BASE).href;
const ROTATION_KEY = new URL('__workout_phrase_rotation_v2__', BASE).href;
const ATTENDANCE_CACHE = 'miau-treino-attendance-v1:' + BASE.href;
const attendanceKey = (kind, day) => new URL('__attendance__/' + kind + '/' + day, BASE).href;
const SKIP_WORKOUT_DAY = 'skip-workout-day';
const reminderTag = day => 'miau-treino-reminder' + (day ? ':' + day : '');
function isWorkoutDay(day) {
  if (typeof day !== 'string' || !/^\d{4}-\d{2}-\d{2}$/.test(day)) return false;
  const instant = new Date(day + 'T00:00:00Z');
  return Number.isFinite(instant.getTime()) && instant.toISOString().slice(0, 10) === day;
}
async function reminderConsent(id, cache) {
  const response = await cache.match(PUSH_KEY);
  const consent = response ? await response.json() : null;
  if (consent?.id !== id || !(Date.parse(consent.expires) > Date.now())) return null;
  // A revised receipt is valid only while the worker-owned generation matches.
  // Legacy receipts can show ordinary reminders without the skip action.
  if(REMINDER_UUID.test(consent.epoch||'')&&await cache.match(revokedKey(consent.epoch)))return null;
  if (consent.owner || REMINDER_UUID.test(consent.revision || '')) {
    const marker = await readCacheJson(cache, REMINDER_EPOCH_KEY);
    if (!marker || marker.epoch !== consent.epoch || marker.owner !== consent.owner) return null;
  }
  return consent;
}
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
function handleReminderCommand(event) {
  const data=event.data,port=event.ports?.[0];
  if(!port || !isAppWindow(event.source))return;
  pushQueue=pushQueue.then(async()=>{
    try {
      const cache=await caches.open(PUSH_CACHE);
      const marker=await readCacheJson(cache,REMINDER_EPOCH_KEY);
      if(data.type==='MIAU_REMINDER_PREPARE'){
        if(!REMINDER_UUID.test(data.owner||'')){port.postMessage(null);return;}
        const epoch=crypto.randomUUID();
        for(const entry of await cache.keys?.()||[]){
          if(!entry.url.startsWith(REMINDER_REVOKED_PREFIX))continue;
          const until=await readCacheJson(cache,entry.url);
          if(typeof until==='number'&&until<=Date.now())await cache.delete(entry.url);
        }
        await writeCacheJson(cache,REMINDER_EPOCH_KEY,{owner:data.owner,epoch});
        await cache.delete(PUSH_KEY);
        port.postMessage(epoch);return;
      }
      if(data.type==='MIAU_REMINDER_CLEAR'||data.type==='MIAU_REMINDER_CANCEL'){
        if(data.type==='MIAU_REMINDER_CANCEL'&&(marker?.owner!==data.owner||marker?.epoch!==data.epoch)){
          port.postMessage(false);return;
        }
        if(REMINDER_UUID.test(marker?.epoch||''))await writeCacheJson(cache,revokedKey(marker.epoch),Date.now()+31*86400000);
        await writeCacheJson(cache,REMINDER_EPOCH_KEY,{owner:null,epoch:crypto.randomUUID()});
        await cache.delete(PUSH_KEY);
        port.postMessage(true);return;
      }
      if(data.type==='MIAU_ATTENDANCE_CLEAR'){
        await caches.delete(ATTENDANCE_CACHE);port.postMessage(true);return;
      }
      if(data.type==='MIAU_ATTENDANCE_CORRECT'){
        if(!isWorkoutDay(data.day)){port.postMessage(false);return;}
        await (await caches.open(ATTENDANCE_CACHE)).put(attendanceKey('corrected',data.day),new Response('1'));
        port.postMessage(true);return;
      }
      const expiry=Date.parse(data.expires);
      if(marker?.owner!==data.owner||marker?.epoch!==data.epoch||!REMINDER_UUID.test(data.owner||'')||
        !REMINDER_UUID.test(data.id||'')||!REMINDER_UUID.test(data.epoch||'')||
        (data.revision!==null&&!REMINDER_UUID.test(data.revision||''))||
        !(expiry>Date.now())||expiry>Date.now()+31*86400000||await cache.match(revokedKey(data.epoch))){port.postMessage(false);return;}
      await writeCacheJson(cache,PUSH_KEY,{id:data.id,expires:data.expires,revision:data.revision,owner:data.owner,epoch:data.epoch});
      // Direct legacy revocation/timeout fallback may run outside the worker.
      const after=await readCacheJson(cache,REMINDER_EPOCH_KEY);
      const receipt=await readCacheJson(cache,PUSH_KEY);
      if(after?.epoch!==data.epoch||after?.owner!==data.owner||receipt?.epoch!==data.epoch||await cache.match(revokedKey(data.epoch))){
        if(receipt?.epoch===data.epoch)await cache.delete(PUSH_KEY);
        port.postMessage(false);return;
      }
      port.postMessage(true);
    }catch(_){port.postMessage(null);}
  }).catch(()=>{});
  event.waitUntil(pushQueue);
}

let phraseRotation = null;
function handleReminderPush(event) {
  pushQueue = pushQueue.then(async () => {
    try {
      const data = event.data?.json();
      if (data?.kind !== 'miau-treino-reminder' || typeof data.id !== 'string') return;
      const cache = await caches.open(PUSH_CACHE);
      const consent = await reminderConsent(data.id, cache);
      if (!consent) return;
      // Newly dated reminders bind to the exact server registration receipt.
      // Older workers see no workoutDay/workoutExpiry and show a normal reminder.
      const validRevision = value => typeof value === 'string' && /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i.test(value);
      const hasRevision = validRevision(data.registrationRevision) && validRevision(consent.revision);
      if (hasRevision && data.registrationRevision !== consent.revision) return;
      const day = hasRevision && isWorkoutDay(data.attendanceDay) ? data.attendanceDay : null;
      const expiry = typeof data.attendanceExpiry === 'string'
        ? Date.parse(data.attendanceExpiry) : NaN;
      const validAction = day && Number.isFinite(expiry) &&
        expiry > Date.now() && expiry - Date.now() <= 28 * 3600000;
      let canSkip = false;
      if (day) {
        try {
          const attendance = await caches.open(ATTENDANCE_CACHE);
          const corrected = await attendance.match(attendanceKey('corrected', day));
          if (!corrected && await attendance.match(attendanceKey('absent', day))) return;
          canSkip = validAction && self.Notification?.maxActions > 0 && !corrected;
        } catch (_) { /* The reminder can still open the app if attendance storage is unavailable. */ }
      }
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
      const now = new Date(Date.now());
      const localDay = [now.getFullYear(), String(now.getMonth() + 1).padStart(2, '0'),
        String(now.getDate()).padStart(2, '0')].join('-');
      const message = day && day !== localDay
        ? body + '\nTreino de ' + day.slice(8, 10) + '/' + day.slice(5, 7) + '.'
        : body;
      await self.registration.showNotification('Miau Treino', {
        body: message,
        icon: new URL('icons/Icon-192.png', BASE).href,
        tag: reminderTag(day),
        data: {kind: 'miau-treino-reminder', id: data.id, epoch: consent.epoch, registrationRevision: data.registrationRevision, day, actionExpiry: validAction ? expiry : 0},
        ...(canSkip ? {actions: [{action: SKIP_WORKOUT_DAY, title: 'Não vou hoje'}]} : {})
      });
    } catch (_) { /* Invalid, revoked or expired messages are ignored. */ }
  });
  event.waitUntil(pushQueue);
}
function handleReminderClick(event) {
  const data = event.notification.data;
  if (data?.kind !== 'miau-treino-reminder') return;
  if (event.action === SKIP_WORKOUT_DAY) {
    if (!isWorkoutDay(data.day) || typeof data.id !== 'string' || typeof data.registrationRevision !== 'string' ||
        !(Date.now() < data.actionExpiry) || event.notification.tag !== reminderTag(data.day)) return;
    pushQueue = pushQueue.then(async () => {
      if (!(Date.now() < data.actionExpiry)) return;
      let changed = false;
      try {
        const attendance = await caches.open(ATTENDANCE_CACHE);
        const cache=await caches.open(PUSH_CACHE);
        const stillValid=async()=>{
          const consent=await reminderConsent(data.id,cache);
          return !!consent&&consent.epoch===data.epoch&&consent.revision===data.registrationRevision&&Date.now()<data.actionExpiry;
        };
        if (!await stillValid() || await attendance.match(attendanceKey('corrected', data.day))) return;
        if (!await attendance.match(attendanceKey('absent', data.day))) {
          // New clients serialize correction/revocation in pushQueue. Recheck
          // after cache reads for legacy clients and offline timeout fallback.
          if (await attendance.match(attendanceKey('corrected', data.day)) || !await stillValid()) return;
          const absent=attendanceKey('absent',data.day);
          await attendance.put(absent,new Response('1'));
          if (await attendance.match(attendanceKey('corrected',data.day)) || !await stillValid()){
            await attendance.delete(absent);return;
          }
          changed=true;
        } else if(!await stillValid())return;
      } catch (_) {
        // Do not dismiss on storage failure. Some platforms close action
        // notifications automatically, so offer a visible retry there as well.
        const current=await reminderConsent(data.id,await caches.open(PUSH_CACHE)).catch(()=>null);
        if(!current||current.epoch!==data.epoch||current.revision!==data.registrationRevision||!(Date.now()<data.actionExpiry))return;
        await self.registration.showNotification('Miau Treino', {
          body: 'Não foi possível salvar a falta. Tente novamente.',
          tag: reminderTag(data.day),
          data,
          actions: [{action: SKIP_WORKOUT_DAY, title: 'Não vou hoje'}]
        }).catch(() => {});
        return;
      }
      event.notification.close();
      if (!changed) return;
      const windows = await self.clients.matchAll({type: 'window'});
      for (const client of windows.filter(isAppWindow)) {
        client.postMessage({type: 'MIAU_ATTENDANCE_CHANGED'});
      }
    }).catch(() => {});
    event.waitUntil(pushQueue);
    return;
  }
  if (event.action) return;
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
}

// Shared navigation contract for social push, independent of reminders.
// The social consent writer and dispatcher remain gated in the next stage.
const GYMCATS_CONSENT_KEY = new URL('__gymcats_push_consent_v1__', BASE).href;
const GYMCATS_CLICK_KEY = new URL('__gymcats_notice_click_v1__', BASE).href;
const GYMCATS_UUID = /^[0-9a-f]{8}(?:-[0-9a-f]{4}){3}-[0-9a-f]{12}$/;
let gymcatsClickQueue = Promise.resolve();
function isAppWindow(client) {
  try {
    const url = new URL(client.url);
    return url.origin === BASE.origin && url.pathname.startsWith(BASE.pathname);
  } catch (_) { return false; }
}
function handleGymcatsTake(event) {
  if (event.data?.type !== 'GYMIAU_TAKE_NOTICE' || !event.ports[0]) return;
  const port = event.ports[0];
  if (!isGymcatsAppShell(event.source)) {
    port.postMessage(null);
    return;
  }
  gymcatsClickQueue = gymcatsClickQueue.then(async () => {
    try {
      const cache = await caches.open(PUSH_CACHE);
      const saved = await cache.match(GYMCATS_CLICK_KEY);
      const pending = saved ? await saved.json() : null;
      const response = await cache.match(GYMCATS_CONSENT_KEY);
      const consent = response ? await response.json() : null;
      if (!pending || !consent || pending.owner !== consent.owner ||
          pending.registration !== consent.id || !(Date.parse(consent.expires) > Date.now()) ||
          !(pending.expires > Date.now()) || !GYMCATS_UUID.test(pending.owner) ||
          !GYMCATS_UUID.test(pending.notice)) {
        await cache.delete(GYMCATS_CLICK_KEY);
        port.postMessage(null);
        return;
      }
      if (pending.clientId && pending.clientId !== event.source.id) {
        port.postMessage(null);
        return;
      }
      await cache.delete(GYMCATS_CLICK_KEY);
      port.postMessage({owner: pending.owner, notice: pending.notice});
    } catch (_) { port.postMessage(null); }
  });
  event.waitUntil(gymcatsClickQueue);
}
function isGymcatsAppShell(client) {
  if (!isAppWindow(client)) return false;
  const path = new URL(client.url).pathname;
  return path === BASE.pathname || path === new URL('index.html', BASE).pathname;
}

async function openGymcatsApp(saveClick) {
  const windows = await self.clients.matchAll({type: 'window', includeUncontrolled: true})
    .catch(() => []);
  for (const client of windows) {
    if (!isGymcatsAppShell(client)) continue;
    try {
      const focused = await client.focus();
      if (!isGymcatsAppShell(focused)) continue;
      await saveClick(focused.id);
      focused.postMessage({type: 'GYMIAU_NOTICE_AVAILABLE'});
      return;
    } catch (_) { /* This client may have closed or navigated while focusing. */ }
  }
  // A cold app reads the saved ticket during startup.
  await saveClick();
  const opened = await self.clients.openWindow(BASE.href);
  if (isGymcatsAppShell(opened)) await saveClick(opened.id);
}

function handleGymcatsClick(event) {
  const data = event.notification.data;
  if (data?.kind !== 'gymiau-notice') return;
  event.notification.close();
  gymcatsClickQueue = gymcatsClickQueue.then(async () => {
    try {
      const now = Date.now();
      if (!Number.isFinite(data.expires) || data.expires <= now) return;
      const cache = await caches.open(PUSH_CACHE);
      const response = await cache.match(GYMCATS_CONSENT_KEY);
      const consent = response ? await response.json() : null;
      if (!consent || consent.id !== data.id || !(Date.parse(consent.expires) > now) ||
          !GYMCATS_UUID.test(consent.owner) || !GYMCATS_UUID.test(data.notice)) return;
      const pending = {owner: consent.owner, registration: consent.id, notice: data.notice,
        expires: Math.min(now + 60000, data.expires)};
      await openGymcatsApp(clientId => cache.put(
        GYMCATS_CLICK_KEY,
        new Response(JSON.stringify({...pending, clientId})),
      ));
    } catch (_) { /* A failed open leaves only the short-lived ticket. */ }
  });
  event.waitUntil(gymcatsClickQueue);
}

const GYMCATS_EPOCH_KEY = new URL('__gymcats_push_epoch_v1__', BASE).href;
const GYMCATS_SEEN_KEY = new URL('__gymcats_push_seen_v1__', BASE).href;
async function readCacheJson(cache,key) {
  const value=await cache.match(key);
  return value?await value.json():null;
}
async function writeCacheJson(cache,key,value) {
  await cache.put(key,new Response(JSON.stringify(value),{headers:{'Content-Type':'application/json'}}));
}
// Serialize all social consent changes, push delivery and click consumption
// within the active worker, so a late registration cannot undo local opt-out.
function handleGymcatsConsent(event) {
  const data=event.data;
  if (!['GYMIAU_PREPARE','GYMIAU_COMMIT','GYMIAU_CLEAR','GYMIAU_STATE'].includes(data?.type) ||
      !event.ports[0] || !isAppWindow(event.source)) return;
  const port=event.ports[0];
  gymcatsClickQueue=gymcatsClickQueue.then(async()=>{
    try {
      const cache=await caches.open(PUSH_CACHE);
      const consent=await readCacheJson(cache,GYMCATS_CONSENT_KEY);
      if(data.type==='GYMIAU_CLEAR'){
        await writeCacheJson(cache,GYMCATS_EPOCH_KEY,{epoch:crypto.randomUUID(),owner:null});
        await cache.delete(GYMCATS_CONSENT_KEY);
        await cache.delete(GYMCATS_CLICK_KEY);
        await cache.delete(GYMCATS_SEEN_KEY);
        const notifications=await self.registration.getNotifications();
        for(const n of notifications)if(n.data?.kind==='gymiau-notice')n.close();
        port.postMessage(true);return;
      }
      if(!GYMCATS_UUID.test(data.owner)){port.postMessage(null);return;}
      if(data.type==='GYMIAU_STATE'){
        port.postMessage(consent?.owner===data.owner&&Date.parse(consent.expires)>Date.now()?consent.id:'');return;
      }
      if(data.type==='GYMIAU_PREPARE'){
        if (consent && consent.owner!==data.owner){
          await cache.delete(GYMCATS_CONSENT_KEY);await cache.delete(GYMCATS_CLICK_KEY);await cache.delete(GYMCATS_SEEN_KEY);
        }
        const epoch=crypto.randomUUID();
        await writeCacheJson(cache,GYMCATS_EPOCH_KEY,{epoch,owner:data.owner});
        port.postMessage(epoch);return;
      }
      const epoch=await readCacheJson(cache,GYMCATS_EPOCH_KEY);
      const expires=Date.parse(data.expires);
      if(epoch?.owner!==data.owner||epoch?.epoch!==data.epoch||!GYMCATS_UUID.test(data.id)||
         !(expires>Date.now())||expires>Date.now()+31*86400000){port.postMessage(false);return;}
      await writeCacheJson(cache,GYMCATS_CONSENT_KEY,{owner:data.owner,id:data.id,expires:data.expires});
      port.postMessage(true);
    } catch (_) { port.postMessage(null); }
  });
  event.waitUntil(gymcatsClickQueue);
}
function handleGymcatsPush(event) {
  let data;
  try {data=event.data?.json();}catch(_){return;}
  if(data?.kind!=='gymiau-notice')return;
  gymcatsClickQueue=gymcatsClickQueue.then(async()=>{
    try {
      if(!GYMCATS_UUID.test(data.id)||!GYMCATS_UUID.test(data.notice)||
         !Number.isFinite(data.expires)||data.expires<=Date.now()||data.expires>Date.now()+900000)return;
      const cache=await caches.open(PUSH_CACHE);
      const consent=await readCacheJson(cache,GYMCATS_CONSENT_KEY);
      if(!consent||consent.id!==data.id||!GYMCATS_UUID.test(consent.owner)||!(Date.parse(consent.expires)>Date.now()))return;
      const old=await readCacheJson(cache,GYMCATS_SEEN_KEY);
      const seen=old?.id===consent.id&&Array.isArray(old.notices)?old.notices.filter(x=>GYMCATS_UUID.test(x)).slice(-159):[];
      if(seen.includes(data.notice))return;
      await self.registration.showNotification('GymCats',{
        body:'Nova atividade no GymCats. Abra para conferir.',
        icon:new URL('icons/Icon-192.png',BASE).href,
        tag:'gymcats-'+data.notice,
        data:{kind:'gymiau-notice',id:data.id,notice:data.notice,expires:data.expires},
      });
      seen.push(data.notice);
      await writeCacheJson(cache,GYMCATS_SEEN_KEY,{id:consent.id,notices:seen});
    }catch(_){/* Revoked, invalid, unsupported, or expired messages are ignored. */}
  });
  event.waitUntil(gymcatsClickQueue);
}

// Exactly one listener per event type. Preserve update broadcasts and reminder
// handling while routing GymCats messages independently.
self.addEventListener('message', event => {
  switch (event.data?.type) {
    case 'MIAU_APPLY_UPDATE': handleApplyUpdate(event); break;
    case 'GYMIAU_TAKE_NOTICE': handleGymcatsTake(event); break;
    case 'MIAU_REMINDER_PREPARE':
    case 'MIAU_REMINDER_COMMIT':
    case 'MIAU_REMINDER_CLEAR':
    case 'MIAU_REMINDER_CANCEL':
    case 'MIAU_ATTENDANCE_CLEAR':
    case 'MIAU_ATTENDANCE_CORRECT': handleReminderCommand(event); break;
    case 'GYMIAU_PREPARE':
    case 'GYMIAU_COMMIT':
    case 'GYMIAU_CLEAR':
    case 'GYMIAU_STATE': handleGymcatsConsent(event); break;
  }
});
self.addEventListener('push', event => {
  let kind;
  try { kind = event.data?.json()?.kind; } catch (_) { return; }
  if (kind === 'gymiau-notice') handleGymcatsPush(event);
  else handleReminderPush(event);
});
self.addEventListener('notificationclick', event => {
  if (event.notification.data?.kind === 'gymiau-notice') handleGymcatsClick(event);
  else handleReminderClick(event);
});
