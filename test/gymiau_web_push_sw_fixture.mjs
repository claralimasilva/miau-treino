import {readFileSync} from 'node:fs';
import vm from 'node:vm';
import assert from 'node:assert/strict';
import {randomUUID} from 'node:crypto';
const handlers={},entries=new Map(),notifications=[];
const client={id:'window',url:'https://miau-treino.vercel.app/',focus:async()=>{},postMessage(){}};
const cache={match:async key=>{const value=entries.get(key);return value?new Response(value):undefined;},
 put:async(key,response)=>{entries.set(key,await response.text());},delete:async key=>entries.delete(key)};
const self={registration:{scope:client.url,showNotification:async(title,opts)=>notifications.push({title,...opts}),getNotifications:async()=>[]},
 clients:{matchAll:async()=>[client],openWindow:async()=>client},addEventListener:(type,fn)=>(handlers[type]??=[]).push(fn)};
const source=readFileSync(new URL('../web/miau-sw.js',import.meta.url),'utf8').replace('__MIAU_BUILD__','fixture').replace('__MIAU_FILES__','[]');
const ctx=vm.createContext({self,caches:{open:async()=>cache},Response,Request,URL,Date,JSON,Number,Array,Set,Promise,Math,crypto:{randomUUID},fetch:async()=>new Response('')});
vm.runInContext(source,ctx);
async function dispatch(type,event){const pending=[];for(const h of handlers[type]??[])h({...event,waitUntil:p=>pending.push(p)});await Promise.all(pending);}
async function message(data){let result;await dispatch('message',{data,ports:[{postMessage:value=>{result=value;}}],source:client});return result;}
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
assert.deepEqual(Object.keys(notifications[0].data).sort(),['id','kind','notice']);
await dispatch('notificationclick',{notification:{data:notifications[0].data,close(){}}});
let route=await message({type:'GYMIAU_TAKE_NOTICE'});assert.equal(route.owner,a);assert.equal(route.notice,notice);
assert.equal(await message({type:'GYMIAU_TAKE_NOTICE'}),null);
let old=await message({type:'GYMIAU_PREPARE',owner:a});
await message({type:'GYMIAU_CLEAR'});
assert.equal(await message({type:'GYMIAU_COMMIT',owner:a,id,expires,epoch:old}),false);
await dispatch('push',{data:{json:()=>payload}});assert.equal(notifications.length,1);
assert.ok(entries.has(reminderKey),'disabling social preserves independent reminder consent');
console.log('Service worker mocks passed: denied unconsented push, wrong owner, dedupe, opaque notice, one-use route, late-commit rejection and independent reminder.');
