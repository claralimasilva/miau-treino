import {readFileSync} from 'node:fs';
import {stripTypeScriptTypes} from 'node:module';
import vm from 'node:vm';
import assert from 'node:assert/strict';
const env={SUPABASE_URL:'https://db.invalid',SUPABASE_ANON_KEY:'synthetic-anon',SUPABASE_SERVICE_ROLE_KEY:'synthetic-service',MIAU_TREINO_VAPID_PUBLIC:'synthetic-public',MIAU_TREINO_VAPID_PRIVATE:'synthetic-private',MIAU_TREINO_VAPID_SUBJECT:'mailto:test@example.com',GYMIAU_WEB_PUSH_DISPATCH_TOKEN:'a'.repeat(64),GYMIAU_WEB_PUSH_ENABLED:'false'};
const user='00000000-0000-4000-8000-000000000001',notice='00000000-0000-4000-8000-000000000002',registration='00000000-0000-4000-8000-000000000003';
let handler, fetches=[],sent=[];
const mockFetch=async (url,options)=>{
 fetches.push({url:String(url),body:options?.body});
 const name=String(url).split('/').pop();
 if(name==='user')return Response.json({id:user});
 if(name==='gymiau_web_push_claim')return Response.json([{job_id:1,claim_id:notice}]);
 if(name==='gymiau_web_push_target')return Response.json([{registration_id:registration,notice_id:notice,endpoint:'https://web.push.apple.com/test',p256dh:'A'.repeat(87),auth_key:'B'.repeat(22),expires_at:new Date(Date.now()+600000).toISOString()}]);
 return Response.json(true);
};
const source=readFileSync(new URL('../supabase/functions/gymiau-web-push/index.ts',import.meta.url),'utf8')
 .replace('import webpush from "npm:web-push@3.6.7";','')
 .replace('export function safeEndpoint','function safeEndpoint');
const js=stripTypeScriptTypes(source,{mode:'transform'});
const sandbox={Deno:{env:{get:key=>env[key]},serve:fn=>handler=fn},webpush:{setVapidDetails(){},sendNotification:async (sub,payload,opts)=>{sent.push(JSON.parse(payload));}},fetch:mockFetch,Request,Response,URL,AbortSignal,TextDecoder,Uint8Array,Date,Number,JSON,RegExp};
vm.createContext(sandbox);vm.runInContext(js,sandbox);
const endpoint=sandbox.safeEndpoint;
for(const x of ['https://web.push.apple.com/test','https://fcm.googleapis.com/test','https://updates.push.services.mozilla.com/test']) assert.equal(endpoint(x),true);
for(const x of ['http://web.push.apple.com/test','https://web.push.apple.com.evil.com/test','https://user@web.push.apple.com/test','https://127.0.0.1/x','https://web.push.apple.com/test?q=x'])assert.equal(endpoint(x),false);
const req=(headers={},body={},method='POST')=>new Request('https://edge.invalid/',{method,headers,...(method==='POST'?{body:JSON.stringify(body)}:{})});
let res=await handler(req({'x-gymiau-web-push-cron':'bad'}));assert.equal(res.status,403);assert.equal(fetches.length,0);
res=await handler(req({'x-gymiau-web-push-cron':env.GYMIAU_WEB_PUSH_DISPATCH_TOKEN}));assert.equal(res.status,503);assert.equal(fetches.length,0);
res=await handler(req({'x-gymiau-web-push-cron':env.GYMIAU_WEB_PUSH_DISPATCH_TOKEN,'X-Miau-Check':'readiness'}));assert.equal(res.status,200);assert.equal(fetches.length,0);
res=await handler(req({Origin:'https://example.com',Authorization:'Bearer synthetic'}));assert.equal(res.status,403);assert.equal(fetches.length,0);
env.GYMIAU_WEB_PUSH_ENABLED='true';
res=await handler(req({'x-gymiau-web-push-cron':env.GYMIAU_WEB_PUSH_DISPATCH_TOKEN}));
assert.equal(res.status,200);assert.equal(sent.length,1);assert.deepEqual(Object.keys(sent[0]).sort(),['expires','id','kind','notice']);
assert.equal(sent[0].notice,notice);
console.log('Edge mocks passed: allowlist, gate/forged dispatch denied, readiness no calls, opaque delivery only.');
