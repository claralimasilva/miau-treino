import {readFileSync} from 'node:fs';
import vm from 'node:vm';
import assert from 'node:assert/strict';
import {randomUUID} from 'node:crypto';
const handlers={},entries=new Map(),notifications=[];
const appUrl = 'https://miau-treino.vercel.app/';
const opens = [], focused = [], messages = [];
function appWindow(id, url = appUrl, focusFails = false) {
  return {
    id, url,
    async focus() {
      focused.push(id);
      if (focusFails) throw new Error('window no longer available');
      return this;
    },
    postMessage() { messages.push(id); },
  };
}
const client = appWindow('window');
const other = appWindow('other');
const cold = appWindow('cold');
let windows = [client];
let openedClient = cold;
const cache={match:async key=>{const value=entries.get(key);return value?new Response(value):undefined;},
 put:async(key,response)=>{entries.set(key,await response.text());},delete:async key=>entries.delete(key)};
const self={registration:{scope:client.url,showNotification:async(title,opts)=>notifications.push({title,...opts}),getNotifications:async()=>[]},
 clients:{matchAll:async()=>windows,openWindow:async url=>{opens.push(url);return openedClient;}},addEventListener:(type,fn)=>(handlers[type]??=[]).push(fn)};
const source=readFileSync(new URL('../web/miau-sw.js',import.meta.url),'utf8').replace('__MIAU_BUILD__','fixture').replace('__MIAU_FILES__','[]');
const ctx=vm.createContext({self,caches:{open:async()=>cache},Response,Request,URL,Date,JSON,Number,Array,Set,Promise,Math,crypto:{randomUUID},fetch:async()=>new Response('')});
vm.runInContext(source,ctx);
async function dispatch(type,event){const pending=[];for(const h of handlers[type]??[])h({...event,waitUntil:p=>pending.push(p)});await Promise.all(pending);}
async function message(data, source = client){let result;await dispatch('message',{data,ports:[{postMessage:value=>{result=value;}}],source});return result;}
const a='00000000-0000-4000-8000-000000000001',b='00000000-0000-4000-8000-000000000002',id='00000000-0000-4000-8000-000000000003',notice='00000000-0000-4000-8000-000000000004';
const expires=new Date(Date.now()+600000).toISOString(),payload={kind:'gymiau-notice',id,notice,expires:Date.now()+600000};
const reminderKey=new URL('__push_consent__',client.url).href;
entries.set(reminderKey,JSON.stringify({id:'reminder',expires}));
await dispatch('push',{data:{json:()=>payload}});assert.equal(notifications.length,0);
let epoch=await message({type:'GYMIAU_PREPARE',owner:a});
assert.equal(await message({type:'GYMIAU_COMMIT',owner:b,id,expires,epoch}),false);
assert.equal(await message({type:'GYMIAU_COMMIT',owner:a,id,expires,epoch}),true);
await dispatch('push',{data:{json:()=>payload}});
await dispatch('push',{data:{json:()=>payload}});
assert.equal(notifications.length,1);assert.equal(notifications[0].body,'Nova atividade no GymCats. Abra para conferir.');
assert.deepEqual(Object.keys(notifications[0].data).sort(), ['expires', 'id', 'kind', 'notice']);
const notificationData = notifications[0].data;
async function click(data = notificationData) {
  await dispatch('notificationclick', {notification: {data, close() {}}});
}

await click();
assert.deepEqual(focused, ['window']);
assert.deepEqual(messages, ['window']);
assert.equal(await message({type: 'GYMIAU_TAKE_NOTICE'}, other), null);
// The selected window may navigate away before requesting its ticket.
// A matching client id alone must not authorize a page outside the app shell.
assert.equal(
  await message({type: 'GYMIAU_TAKE_NOTICE'}, appWindow(client.id, appUrl + 'gymiau-invite.html')),
  null,
);
let route = await message({type: 'GYMIAU_TAKE_NOTICE'});
assert.equal(route.owner, a);
assert.equal(route.notice, notice);
assert.equal(await message({type: 'GYMIAU_TAKE_NOTICE'}), null);

windows = [
  appWindow('external', 'https://example.com/'),
  appWindow('invite', appUrl + 'gymiau-invite.html'),
  appWindow('closed', appUrl, true),
  other,
];
await click();
assert.deepEqual(focused, ['window', 'closed', 'other']);
assert.deepEqual(messages, ['window', 'other']);
assert.deepEqual(opens, []);
assert.equal(await message({type: 'GYMIAU_TAKE_NOTICE'}), null);
route = await message({type: 'GYMIAU_TAKE_NOTICE'}, other);
assert.equal(route.notice, notice);

for (const candidates of [[], [appWindow('closed', appUrl, true)]]) {
  windows = candidates;
  await click();
  assert.equal(opens.at(-1), appUrl);
  assert.equal(await message({type: 'GYMIAU_TAKE_NOTICE'}), null);
  route = await message({type: 'GYMIAU_TAKE_NOTICE'}, cold);
  assert.equal(route.notice, notice);
}
assert.equal(opens.length, 2);

// Some browsers cannot return a WindowClient for a newly opened app.
// An unbound ticket is still restricted to the actual app shell.
windows = [];
openedClient = null;
await click();
assert.equal(opens.at(-1), appUrl);
assert.equal(
  await message({type: 'GYMIAU_TAKE_NOTICE'}, appWindow('invite', appUrl + 'gymiau-invite.html')),
  null,
);
route = await message({type: 'GYMIAU_TAKE_NOTICE'}, cold);
assert.equal(route.notice, notice);
openedClient = cold;
assert.equal(opens.length, 3);

await click({...notificationData, expires: Date.now() - 1});
assert.equal(opens.length, 3);
assert.equal(await message({type: 'GYMIAU_TAKE_NOTICE'}, cold), null);

await click();
const replacementEpoch = await message({type: 'GYMIAU_PREPARE', owner: b});
const replacement = '00000000-0000-4000-8000-000000000005';
assert.equal(await message({type: 'GYMIAU_COMMIT', owner: b, id: replacement, expires, epoch: replacementEpoch}), true);
assert.equal(await message({type: 'GYMIAU_TAKE_NOTICE'}, cold), null);
let old=await message({type:'GYMIAU_PREPARE',owner:a});
await message({type:'GYMIAU_CLEAR'});
assert.equal(await message({type:'GYMIAU_COMMIT',owner:a,id,expires,epoch:old}),false);
await dispatch('push',{data:{json:()=>payload}});assert.equal(notifications.length,1);
assert.ok(entries.has(reminderKey),'disabling social preserves independent reminder consent');
console.log('Service worker mocks passed: denied unconsented push, wrong owner, dedupe, opaque notice, warm/cold navigation, exclusive ticket, expired/revoked route and independent reminder.');
