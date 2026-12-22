// GymCats social Web Push; reminders remain on their existing service.
import webpush from "npm:web-push@3.6.7";
const env = (key: string) => Deno.env.get(key) ?? "";
const base = env("SUPABASE_URL");
const publicKey = env("MIAU_TREINO_VAPID_PUBLIC");
const privateKey = env("MIAU_TREINO_VAPID_PRIVATE");
const subject = env("MIAU_TREINO_VAPID_SUBJECT");
const cronSecret = env("GYMIAU_WEB_PUSH_DISPATCH_TOKEN");
const origin = "https://miau-treino.vercel.app";
const cors = {"Access-Control-Allow-Origin":origin,"Access-Control-Allow-Headers":"authorization, apikey, content-type","Access-Control-Allow-Methods":"GET, POST, OPTIONS","Cache-Control":"no-store"};
const uuid = /^[0-9a-f]{8}(?:-[0-9a-f]{4}){3}-[0-9a-f]{12}$/;
const reply = (status:number, body:unknown) => Response.json(body,{status,headers:cors});
const configured = () => /^[a-f0-9]{64}$/.test(cronSecret) && !!publicKey && !!privateKey && !!subject;
const enabled = () => configured() && env("GYMIAU_WEB_PUSH_ENABLED")==="true";
function sameSecret(a:string,b:string) {
 let diff=a.length^b.length;
 for(let i=0;i<b.length;i++) diff|=(a.charCodeAt(i)||0)^b.charCodeAt(i);
 return b.length===64 && diff===0;
}
export function safeEndpoint(value:unknown): value is string {
 if(typeof value!=="string"||value.length>2048)return false;
 try {const u=new URL(value),h=u.hostname;
  return u.protocol==="https:"&&!u.username&&!u.password&&!u.port&&!u.search&&!u.hash&&u.pathname.length>1
   && (h==="fcm.googleapis.com"||h==="updates.push.services.mozilla.com"||h==="web.push.apple.com"||h.endsWith(".push.apple.com"));
 } catch{return false;}
}
async function rpc(name:string,body:unknown,authorization?:string){
 const key=authorization?env("SUPABASE_ANON_KEY"):env("SUPABASE_SERVICE_ROLE_KEY");
 const r=await fetch(base+"/rest/v1/rpc/"+name,{method:"POST",headers:{apikey:key,Authorization:authorization??"Bearer "+key,"Content-Type":"application/json"},body:JSON.stringify(body),redirect:"error",signal:AbortSignal.timeout(8000)});
 if(!r.ok)throw new Error("rpc");
 return r.json();
}
async function actor(request:Request){
 const authorization=request.headers.get("Authorization")??"";
 if(!authorization.startsWith("Bearer ")||authorization.length>8192)return null;
 const r=await fetch(base+"/auth/v1/user",{headers:{apikey:env("SUPABASE_ANON_KEY"),Authorization:authorization},redirect:"error",signal:AbortSignal.timeout(8000)});
 if(!r.ok)return null;
 const value=await r.json();
 return typeof value.id==="string"&&uuid.test(value.id)&&value.is_anonymous!==true?{id:value.id,authorization}:null;
}
async function readBody(request:Request){
 const reader=request.body?.getReader();if(!reader)throw new Error("body");
 const chunks:Uint8Array[]=[];let size=0;
 while(true){const {done,value}=await reader.read();if(done)break;size+=value.length;if(size>8192){await reader.cancel();throw new Error("body");}chunks.push(value);}
 const bytes=new Uint8Array(size);let offset=0;for(const chunk of chunks){bytes.set(chunk,offset);offset+=chunk.length;}
 return JSON.parse(new TextDecoder().decode(bytes));
}
type Claim={job_id:number;claim_id:string};
type Target={registration_id:string;endpoint:string;p256dh:string;auth_key:string;notice_id:string;expires_at:string};
async function finish(job:Claim,result:string,endpoint:string|null=null){
 await rpc("gymiau_web_push_finish",{p_job:job.job_id,p_claim:job.claim_id,p_result:result,p_endpoint:endpoint});
}
async function deliver(job:Claim){
 const rows=await rpc("gymiau_web_push_target",{p_job:job.job_id,p_claim:job.claim_id}) as Target[];
 if(rows.length!==1){await finish(job,"failed");return "cancelled";}
 const t=rows[0];
 const expires=Math.min(Date.parse(t.expires_at),Date.now()+900000);
 const ttl=Math.floor((expires-Date.now())/1000);
 if(!safeEndpoint(t.endpoint)||!uuid.test(t.registration_id)||!uuid.test(t.notice_id)||!(ttl>0)){await finish(job,"failed");return "invalid";}
 try {
   await webpush.sendNotification({endpoint:t.endpoint,keys:{p256dh:t.p256dh,auth:t.auth_key}},
     JSON.stringify({kind:"gymiau-notice",id:t.registration_id,notice:t.notice_id,expires}),
     {vapidDetails:{subject,publicKey,privateKey},TTL:ttl,urgency:"normal",timeout:8000});
   await finish(job,"sent");return "sent";
 } catch(error) {
   const code=(error as {statusCode?:number})?.statusCode;
   if(code===404||code===410){await finish(job,"expired",t.endpoint);return "expired";}
   const result=!code||code===429||code>=500?"retry":"failed";
   await finish(job,result);return result;
 }
}
Deno.serve(async request=>{
 if(request.method==="OPTIONS")return new Response(null,{status:204,headers:cors});
 const cron=request.headers.get("x-gymiau-web-push-cron");
 if(cron!==null){
  if(request.method!=="POST"||!sameSecret(cron,cronSecret))return reply(403,{error:"forbidden"});
  if(!configured())return reply(503,{error:"configuration"});
  if(request.headers.get("X-Miau-Check")==="readiness"){
    try {webpush.setVapidDetails(subject,publicKey,privateKey);return reply(200,{ready:true});}
    catch{return reply(503,{error:"configuration"});}
  }
  if(!enabled())return reply(503,{error:"disabled"});
  try {
    await rpc("gymiau_web_push_collect",{});
    const jobs=await rpc("gymiau_web_push_claim",{p_limit:10}) as Claim[];
    const counts:Record<string,number>={};
    for(let i=0;i<jobs.length;i+=2){
      const results=await Promise.all(jobs.slice(i,i+2).map(j=>deliver(j).catch(()=>"deferred")));
      for(const result of results)counts[result]=(counts[result]??0)+1;
    }
    return reply(200,{claimed:jobs.length,counts});
  }catch{return reply(503,{error:"unavailable"});}
 }
 if(request.headers.get("Origin")!==origin)return reply(403,{error:"forbidden"});
 try {
  const user=await actor(request);if(!user)return reply(401,{error:"unauthorized"});
  if(request.method==="GET")return enabled()?reply(200,{publicKey}):reply(503,{error:"disabled"});
  if(request.method!=="POST")return reply(405,{error:"method"});
  const body=await readBody(request);
  if(body.expected_user!==user.id)return reply(403,{error:"forbidden"});
  if(body.operation==="disable"&&typeof body.id==="string"&&uuid.test(body.id)){
   const result=await rpc("gymiau_set_web_push",{p_expected_user:user.id,p_id:body.id,p_endpoint:null,p_p256dh:null,p_auth:null},user.authorization);
   return reply(200,result);
  }
  if(!enabled())return reply(503,{error:"disabled"});
  const sub=body.subscription;
  if(body.operation!=="register"||!safeEndpoint(sub?.endpoint)||typeof sub?.keys?.p256dh!=="string"||
   !/^[A-Za-z0-9_-]{87}$/.test(sub.keys.p256dh)||typeof sub?.keys?.auth!=="string"||!/^[A-Za-z0-9_-]{22}$/.test(sub.keys.auth))
   return reply(400,{error:"invalid"});
  return reply(200,await rpc("gymiau_set_web_push",{p_expected_user:user.id,p_id:null,p_endpoint:sub.endpoint,p_p256dh:sub.keys.p256dh,p_auth:sub.keys.auth},user.authorization));
 }catch{return reply(400,{error:"request_failed"});}
});
