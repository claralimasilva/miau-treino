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
let failAttendanceWrites = false;
let attendanceWrites = 0;
let correctDuringAbsentCheck = null;
const notifications = [];
let focused = 0;
let opened = '';
const home = 'https://example.test/miau-treino/index.html';
const cache = {
  addAll: async requests => {
    for (const request of requests) cached.set(request.url, { body: request.url });
  },
  match: async url => {
    if (correctDuringAbsentCheck && url === correctDuringAbsentCheck) {
      cached.set(url.replace('/absent/', '/corrected/'), new Response('1'));
      correctDuringAbsentCheck = null;
    }
    const value = cached.get(url);
    return value instanceof Response ? value.clone() : value;
  },
  put: async (url, response) => {
    if (url.includes('__attendance__/absent/')) {
      if (failAttendanceWrites) throw new Error('Storage quota full');
      attendanceWrites++;
    }
    if (failPhraseWrites) throw new Error('Storage quota full');
    cached.set(url, response);
  }
};
let workerNow = Date.now();
class WorkerDate extends Date {
  static now() { return workerNow; }
}
const context = {
  Date: WorkerDate,
  self: {
    Notification: {maxActions: 1},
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
  failPhraseWrites = false;
  // 23:10 on the preceding civil date in Fortaleza; workout is 00:10.
  workerNow = Date.parse('2027-01-01T02:10:00Z');
  const expires = new Date(workerNow + 30 * 86400000).toISOString();
  cached.set(consentKey, Response.json({id, expires, epoch: 'current'}));
  const first = {kind: 'miau-treino-reminder', id, workoutDay: '2027-01-01',
    workoutExpiry: '2027-01-02T03:00:00Z'};
  const second = {...first, workoutDay: '2027-01-04', workoutExpiry: '2027-01-05T03:00:00Z'};
  await push(first);
  const dated = notifications.at(-1).options;
  assert.equal(dated.actions[0].title, 'Não vou hoje');
  assert.equal(dated.tag, 'miau-treino-reminder:2027-01-01');
  assert.equal(dated.data.actionExpiry, Date.parse(first.workoutExpiry));
  let closed = 0;
  let refreshed = 0;
  windows = [{url: home, postMessage: data => {
    assert.equal(data.type, 'MIAU_ATTENDANCE_CHANGED');
    refreshed++;
  }}];
  const skip = async options => {
    let pending;
    handlers.notificationclick({
      action: 'skip-workout-day',
      notification: {...options, close: () => {closed++;}},
      waitUntil: value => {pending = value;}
    });
    await pending;
  };
  failAttendanceWrites = true;
  await skip(dated);
  assert.equal(closed, 0);
  assert.match(notifications.at(-1).options.body, /Tente novamente/);
  failAttendanceWrites = false;
  await Promise.all([skip(dated), skip(dated)]);
  assert.equal(closed, 2);
  assert.equal(refreshed, 1);
  assert.equal(attendanceWrites, 1);
  const saved = 'https://example.test/miau-treino/__attendance__/absent/2027-01-01';
  assert(cached.has(saved));
  const beforeDuplicate = notifications.length;
  await push(first);
  assert.equal(notifications.length, beforeDuplicate);
  // A corrected cache entry takes precedence over the old absence marker.
  const correctedFirst = 'https://example.test/miau-treino/__attendance__/corrected/2027-01-01';
  cached.set(correctedFirst, new Response('1'));
  await push(first);
  assert.equal(notifications.length, beforeDuplicate + 1);
  assert.equal(notifications.at(-1).options.actions, undefined);
  await skip(dated);
  assert.equal(closed, 2);
  workerNow = Date.parse(first.workoutExpiry);
  await skip(dated);
  assert.equal(closed, 2);
  workerNow = Date.parse('2027-01-04T02:10:00Z');
  // Missing expiry from an older Edge deployment must not expose an action.
  await push({...second, workoutExpiry: undefined});
  assert.equal(notifications.at(-1).options.actions, undefined);
  await push(second);
  const future = notifications.at(-1).options;
  assert.equal(future.tag, 'miau-treino-reminder:2027-01-04');
  const corrected = 'https://example.test/miau-treino/__attendance__/corrected/2027-01-04';
  cached.set(corrected, new Response('1'));
  await skip(future);
  assert.equal(attendanceWrites, 1);
  await skip({...future, data: {...future.data, actionExpiry: 0}});
  assert.equal(closed, 2);
  cached.set(consentKey, Response.json({id, expires, epoch: 'new-session'}));
  await skip(future);
  assert.equal(closed, 2);
  // Correcting concurrently must win even if it happens between reads.
  workerNow = Date.parse('2027-01-05T02:10:00Z');
  const third = {...first, workoutDay: '2027-01-05', workoutExpiry: '2027-01-06T03:00:00Z'};
  await push(third);
  const racing = notifications.at(-1).options;
  correctDuringAbsentCheck = 'https://example.test/miau-treino/__attendance__/absent/2027-01-05';
  await skip(racing);
  assert.equal(attendanceWrites, 1);
  assert.equal(closed, 2);
  workerNow = Date.parse('2027-01-06T02:10:00Z');
  const fourth = {...first, workoutDay: '2027-01-06', workoutExpiry: '2027-01-07T03:00:00Z'};
  await push(fourth);
  const elapsed = notifications.at(-1).options;
  assert.equal(elapsed.actions[0].title, 'Não vou hoje');
  workerNow = Date.parse(fourth.workoutExpiry);
  await skip(elapsed);
  assert.equal(attendanceWrites, 1);
  assert.equal(closed, 2);
  context.self.Notification.maxActions = 0;
  await push({...first, workoutDay: '2027-01-07'});
  assert.equal(notifications.at(-1).options.actions, undefined);
  await push({...first, workoutDay: '2027-02-30'});
  assert.equal(notifications.at(-1).options.actions, undefined);
  console.log('Offline cache, push consent and date-scoped reminder actions passed.');
})().catch(error => { console.error(error); process.exitCode = 1; });
