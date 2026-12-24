import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
import {stripTypeScriptTypes} from 'node:module';
import vm from 'node:vm';

const vercel = 'https://miau-treino.vercel.app';
const pages = 'https://claralimasilva.github.io';
const cronHeader = 'x-miau-treino-push-cron';
const user = '00000000-0000-4000-8000-000000000001';
const registration = '00000000-0000-4000-8000-000000000002';
const revision='00000000-0000-4000-8000-000000000004';
const anotherUser = '00000000-0000-4000-8000-000000000003';
function token(payload, signature = 'synthetic-signature') {
  const claims = Buffer.from(JSON.stringify(payload)).toString('base64url');
  return 'synthetic-header.' + claims + '.' + signature;
}
const traditionalToken = token({sub: user});
const oauthToken = token({sub: user, client_id: 'synthetic-oauth-client'});
const mismatchedToken = token({sub: anotherUser});
const malformedToken = 'synthetic-malformed';
const forgedToken = token({sub: user}, 'synthetic-forged-signature');
const authVerified = new Set([traditionalToken, oauthToken, mismatchedToken, malformedToken]);
const env = {
  SUPABASE_URL: 'https://db.invalid',
  SUPABASE_SERVICE_ROLE_KEY: 'synthetic-service',
  MIAU_TREINO_VAPID_PUBLIC: 'synthetic-public',
  MIAU_TREINO_VAPID_PRIVATE: 'synthetic-private',
  MIAU_TREINO_VAPID_SUBJECT: 'mailto:test@example.com',
  MIAU_TREINO_PUSH_CRON_SECRET: 'synthetic-cron'.repeat(3),
  MIAU_TREINO_PUSH_ENABLED: 'true',
};

let handler;
const calls = [];
const delivered = [];
let jobs = [];
let activeVersion=true;
let rowOwner=user,expectedPilotSelect=false;
let failAfterRenewal=0,storedRevision=revision,cleanupDeletes=0;
const renewedRevision='00000000-0000-4000-8000-000000000005';
const mockFetch = async (input, options) => {
  const url = new URL(input);
  calls.push({url, options});
  if (url.pathname === '/auth/v1/user') {
    return authVerified.has(options.headers.Authorization?.slice(7)) && options.headers.Authorization.startsWith('Bearer ')
      ? Response.json({id: user})
      : Response.json({}, {status: 401});
  }
  if (url.pathname.endsWith('/miau_treino_register_push_with_revision')) {
    assert.equal(JSON.parse(options.body).actor, user);
    return Response.json({id: registration, registration_revision:revision});
  }
  if (url.pathname.endsWith('/miau_treino_claim_push_with_day')) return Response.json(jobs);
  if (url.pathname.endsWith('/miau_treino_web_push') && !options.method) {
    assert.equal(url.searchParams.get('id'), 'eq.' + registration);
    assert.equal(url.searchParams.get('select'), expectedPilotSelect?'id,user_id':'id');
    assert.equal(url.searchParams.get('registration_revision'), jobs[0].registration_revision===null?'is.null':'eq.'+revision);
    return Response.json(activeVersion ? [{id: registration,...(expectedPilotSelect?{user_id:rowOwner}:{})}] : []);
  }
  if (options.method === 'DELETE') {
    assert.equal(url.searchParams.get('id'), 'eq.' + registration);
    if(url.searchParams.has('user_id')){
      assert.equal(url.searchParams.get('user_id'), 'eq.' + user);
      assert.equal(url.searchParams.get('registration_revision'),null);
    }else{
      const expected=jobs[0].registration_revision===null?'is.null':'eq.'+jobs[0].registration_revision;
      assert.equal(url.searchParams.get('registration_revision'),expected);
      const stored=storedRevision===null?'is.null':'eq.'+storedRevision;
      if(stored===expected)cleanupDeletes++;
    }
    return new Response(null, {status: 204});
  }
  assert.fail('Unexpected service request to ' + url.pathname);
};

const source = readFileSync(new URL('../supabase/functions/miau-treino-web-push/index.ts', import.meta.url), 'utf8')
  .replace('import webpush from "npm:web-push@3.6.7";', '');
const js = stripTypeScriptTypes(source, {mode: 'transform'});
function loadEdge(overrides={},pilotSelect=false){
 expectedPilotSelect=pilotSelect;
 const sandbox = vm.createContext({
  Deno: {env: {get: key => overrides[key]??env[key]}, serve: fn => { handler = fn; }},
  webpush: {async sendNotification(_, body) {
    if(failAfterRenewal){storedRevision=renewedRevision;throw Object.assign(new Error('synthetic expired delivery'),{statusCode:failAfterRenewal})}
    delivered.push(JSON.parse(body));
  }},
  fetch: mockFetch, Request, Response, Headers, URL, AbortSignal, TextDecoder, atob,
});
vm.runInContext(js, sandbox);
}
loadEdge();

function request(method, headers = {}, body) {
  return handler(new Request('https://edge.invalid/', {
    method, headers, ...(body ? {body: JSON.stringify(body)} : {}),
  }));
}
function expectOrigin(response, origin) {
  assert.equal(response.headers.get('Access-Control-Allow-Origin'), origin);
  assert.equal(response.headers.get('Vary'), 'Origin');
  assert.equal(response.headers.get('Cache-Control'), 'no-store');
}

const workoutReminder = {
  operation: 'register', expected_user: user, minute: 480, days: [1, 4],
  timezone: 'America/Fortaleza',
  subscription: {
    endpoint: 'https://web.push.apple.com/test',
    keys: {p256dh: 'A'.repeat(87), auth: 'B'.repeat(22)},
  },
};

for (const origin of [vercel, pages]) {
  const before = calls.length;
  const options = await request('OPTIONS', {
    Origin: origin,
    'Access-Control-Request-Method': 'POST',
    'Access-Control-Request-Headers': 'authorization,apikey,content-type',
  });
  assert.equal(options.status, 204);
  expectOrigin(options, origin);
  assert.match(options.headers.get('Access-Control-Allow-Headers'), /authorization, apikey, content-type/);
  assert.match(options.headers.get('Access-Control-Allow-Methods'), /POST/);
  const get = await request('GET', {Origin: origin});
  assert.equal(get.status, 200);
  expectOrigin(get, origin);
  assert.equal((await get.json()).publicKey, env.MIAU_TREINO_VAPID_PUBLIC);
  assert.equal(calls.length, before);

  const headers = {Origin: origin, Authorization: 'Bearer ' + traditionalToken};
  const register = await request('POST', headers, workoutReminder);
  assert.equal(register.status, 200);
  expectOrigin(register, origin);
  const disable = await request('POST', headers, {
    operation: 'disable', expected_user: user, id: registration,
  });
  assert.equal(disable.status, 200);
  expectOrigin(disable, origin);
}

const beforeRejected = calls.length;
for (const origin of ['https://miau-treino.vercel.app.example.com', 'null', 'http://miau-treino.vercel.app']) {
  for (const method of ['OPTIONS', 'GET', 'POST']) {
    const rejected = await request(method, {Origin: origin});
    assert.equal(rejected.status, 403);
    expectOrigin(rejected, null);
  }
}
const originlessPost = await request('POST', {Authorization: 'Bearer ' + traditionalToken}, workoutReminder);
assert.equal(originlessPost.status, 403);
expectOrigin(originlessPost, null);
const badCron = await request('POST', {[cronHeader]: 'wrong'});
assert.equal(badCron.status, 403);
assert.equal(calls.length, beforeRejected);

const unauthenticated = await request('POST', {Origin: vercel}, workoutReminder);
assert.equal(unauthenticated.status, 401);
expectOrigin(unauthenticated, vercel);
// Auth's result is necessary but not sufficient: the bearer must also
// represent that returned user's traditional session, not an OAuth client.
for (const bearer of [oauthToken, mismatchedToken, malformedToken, forgedToken]) {
  for (const body of [workoutReminder, {
    operation: 'disable', expected_user: user, id: registration,
  }]) {
    const before = calls.length;
    const rejected = await request('POST', {
      Origin: vercel, Authorization: 'Bearer ' + bearer,
    }, body);
    assert.equal(rejected.status, 401);
    expectOrigin(rejected, vercel);
    assert.equal(calls.length, before + 1);
    assert.equal(calls.at(-1).url.pathname, '/auth/v1/user');
  }
}
const dispatch = await request('POST', {[cronHeader]: env.MIAU_TREINO_PUSH_CRON_SECRET});
assert.equal(dispatch.status, 200);
expectOrigin(dispatch, null);
assert.deepEqual(await dispatch.json(), {sent: 0, failed: 0});
assert.equal(calls.at(-1).url.pathname, '/rest/v1/rpc/miau_treino_claim_push_with_day');
jobs = [{
  id: registration, endpoint: 'https://web.push.apple.com/test',
  p256dh: 'A'.repeat(87), auth_key: 'B'.repeat(22), workout_day: '2027-01-01',
  workout_day_end: '2027-01-02T03:00:00Z', registration_revision:revision,
}];
const callCron=()=>request('POST', {[cronHeader]:env.MIAU_TREINO_PUSH_CRON_SECRET});
const legacy={kind:'miau-treino-reminder',id:registration};
const dated={...legacy,attendanceDay:'2027-01-01',attendanceExpiry:'2027-01-02T03:00:00Z',registrationRevision:revision};
let r=await callCron();assert.deepEqual(await r.json(),{sent:1,failed:0});assert.deepEqual(delivered.at(-1),legacy);
const pilot={MIAU_TREINO_ATTENDANCE_MODE:'pilot',MIAU_TREINO_ATTENDANCE_PILOT_UIDS:user};
loadEdge(pilot,true);
r=await callCron();assert.deepEqual(await r.json(),{sent:1,failed:0});assert.deepEqual(delivered.at(-1),dated);
rowOwner=anotherUser;r=await callCron();assert.deepEqual(delivered.at(-1),legacy);
rowOwner=user;
for(const setting of [
 {MIAU_TREINO_ATTENDANCE_MODE:'off',MIAU_TREINO_ATTENDANCE_PILOT_UIDS:user},
 {MIAU_TREINO_ATTENDANCE_MODE:'all',MIAU_TREINO_ATTENDANCE_PILOT_UIDS:user},
 {MIAU_TREINO_ATTENDANCE_MODE:'pilot',MIAU_TREINO_ATTENDANCE_PILOT_UIDS:''},
 {MIAU_TREINO_ATTENDANCE_MODE:'pilot',MIAU_TREINO_ATTENDANCE_PILOT_UIDS:user+',bad'},
 {MIAU_TREINO_ATTENDANCE_MODE:'pilot',MIAU_TREINO_ATTENDANCE_PILOT_UIDS:Array(9).fill(user).join(',')},
]){
 loadEdge(setting,false);await callCron();assert.deepEqual(delivered.at(-1),legacy);
}
// Rotate the pilot allowlist: previous UID is immediately legacy for new sends.
loadEdge({...pilot,MIAU_TREINO_ATTENDANCE_PILOT_UIDS:anotherUser},true);
await callCron();assert.deepEqual(delivered.at(-1),legacy);
rowOwner=anotherUser;await callCron();assert.deepEqual(delivered.at(-1),dated);
rowOwner=user;loadEdge(pilot,true);
activeVersion=false;
const previous=delivered.length;
assert.deepEqual(await (await callCron()).json(),{sent:0,failed:0});
assert.equal(delivered.length,previous);
activeVersion=true;jobs[0].registration_revision=null;
await callCron();assert.deepEqual(delivered.at(-1),legacy);
// A send starts under one version, then the endpoint renews under the same ID
// and upstream reports expiration. CAS cleanup must preserve the current row.
for(const [prior,status] of [[revision,410],[null,404]]) {
  jobs[0].registration_revision=prior;storedRevision=prior;failAfterRenewal=status;
  const resp=await request('POST',{[cronHeader]:env.MIAU_TREINO_PUSH_CRON_SECRET});
  assert.deepEqual(await resp.json(),{sent:0,failed:1});
  assert.equal(storedRevision,renewedRevision);assert.equal(cleanupDeletes,0);
  assert.equal(calls.at(-1).options.method,'DELETE');
}
failAfterRenewal=0;
console.log('Reminder Edge fixture passed: policy, registration, revocation, authentication, originless cron, pilot off/allowlist/rotation and CAS cleanup.');
