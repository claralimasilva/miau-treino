import {PGlite} from '@electric-sql/pglite';
import {readFileSync} from 'node:fs';
import assert from 'node:assert/strict';
const db=new PGlite();
await db.exec(`
create role anon; create role authenticated; create role service_role;
create schema auth; create schema gymiau_private; create schema miau_oauth_private;
create table auth.users(id uuid primary key);
create function auth.jwt() returns jsonb language sql stable as $$ select current_setting('request.jwt.claims',true)::jsonb $$;
create function auth.uid() returns uuid language sql stable as $$ select (auth.jwt()->>'sub')::uuid $$;
create function miau_oauth_private.app_allowed(app text) returns boolean language sql stable as $$ select coalesce(auth.jwt()->>'test_app',app)=app $$;
create function miau_oauth_private.pre_request() returns void language plpgsql set search_path='' as $fn$
declare route text:=current_setting('request.path',true);
begin
  if auth.jwt()->>'client_id' is null then return;end if;
  -- Exact routes used by Miau Treino; ownership/membership checks remain in place.
  if miau_oauth_private.app_allowed('miau-treino') and route='/rpc/gymiau_list_notices' then return;end if;
  raise insufficient_privilege;
end
$fn$;
create table gymiau_private.notices(id uuid primary key default gen_random_uuid(),recipient_id uuid,created_at timestamptz,read_at timestamptz,visible bool not null default true);
create function gymiau_private.notice_visible_group(n gymiau_private.notices) returns uuid language sql stable as $$ select case when n.visible then n.id else null end $$;
`);
await db.exec(readFileSync(new URL('../supabase/sql/batch_20_01_gymiau_web_push.sql',import.meta.url),'utf8'));
const A='00000000-0000-4000-8000-000000000001',B='00000000-0000-4000-8000-000000000002';
const ep='https://web.push.apple.com/test-a',pk='A'.repeat(87),ak='B'.repeat(22);
let n=0;
async function who(user,app='miau-treino',anonymous=false){
 await db.query("select set_config('request.jwt.claims',$1,false)",[JSON.stringify({sub:user,client_id:'fixture',test_app:app,is_anonymous:anonymous})]);
}
async function register(user,ep1=ep){return (await db.query('select public.gymiau_set_web_push($1,null,$2,$3,$4) r',[user,ep1,pk,ak])).rows[0].r;}
async function rejected(p){await assert.rejects(p);n++;}
await db.query('insert into auth.users values($1),($2)',[A,B]);
await who(A);await rejected(register(A));
await db.query('update gymiau_private.web_push_gate set enabled=true,pilot_uid=$1,cutoff_at=clock_timestamp()',[A]);
await who(B);await rejected(register(B));
await who(A,'miauboxd');await rejected(register(A));
await who(A,'miau-treino',true);await rejected(register(A));
await who(A);await rejected(register(B));await rejected(register(A,'https://example.com/no'));
const receipt=await register(A);assert.ok(receipt.id);n++;
assert.equal((await register(A)).id,receipt.id);n++;
await db.query("insert into gymiau_private.notices(recipient_id,created_at) values($1,clock_timestamp()-interval '1 minute'),($1,clock_timestamp()+interval '1 second'),($2,clock_timestamp()+interval '1 second')",[A,B]);
assert.equal((await db.query('select public.gymiau_web_push_collect() n')).rows[0].n,1);n++;
assert.equal((await db.query('select public.gymiau_web_push_collect() n')).rows[0].n,0);n++;
const job=(await db.query('select * from public.gymiau_web_push_claim(10)')).rows[0];
assert.ok(job.claim_id);n++;
const rows=(await db.query('select * from public.gymiau_web_push_target($1,$2)',[job.job_id,job.claim_id])).rows;
assert.equal(rows.length,1);n++;
assert.equal((await db.query('select public.gymiau_notice_group($1,$2) g',[A,rows[0].notice_id])).rows[0].g, rows[0].notice_id);n++;
await who(B);assert.equal((await db.query('select public.gymiau_notice_group($1,$2) g',[B,rows[0].notice_id])).rows[0].g,null);n++;
await rejected(db.query('select public.gymiau_notice_group($1,$2) g',[A,rows[0].notice_id]));await who(A);
await db.query('update gymiau_private.notices set visible=false where id=$1',[rows[0].notice_id]);
assert.equal((await db.query('select * from public.gymiau_web_push_target($1,$2)',[job.job_id,job.claim_id])).rows.length,0);n++;
assert.equal((await db.query('select public.gymiau_notice_group($1,$2) g',[A,rows[0].notice_id])).rows[0].g,null);n++;
await db.query('update gymiau_private.notices set visible=true where id=$1',[rows[0].notice_id]);
await db.query('update gymiau_private.web_push_gate set enabled=false');
assert.equal((await db.query('select * from public.gymiau_web_push_target($1,$2)',[job.job_id,job.claim_id])).rows.length,0);n++;
assert.equal((await db.query('select public.gymiau_web_push_collect() n')).rows[0].n,0);n++;
await who(A);
await db.query('select public.gymiau_set_web_push($1,$2,null,null,null)',[A,receipt.id]);
assert.equal((await db.query('select count(*)::int n from gymiau_private.web_push_devices')).rows[0].n,0);n++;
await db.exec(`
create schema cron;create schema vault;create schema net;
create table cron.job(jobid bigint generated always as identity,jobname text,schedule text,command text,active bool default true);
create function cron.schedule(job_name text,schedule text,command text) returns bigint language sql as $fixture$ insert into cron.job(jobname,schedule,command) values(job_name,schedule,command) returning jobid $fixture$;
create function cron.alter_job(job_id bigint,active boolean) returns void language sql as $fixture$ update cron.job j set active=alter_job.active where j.jobid=job_id $fixture$;
create table vault.decrypted_secrets(name text,decrypted_secret text);
create table net.fixture_calls(id bigint generated always as identity);
create function net.http_post(url text,body jsonb,headers jsonb,timeout_milliseconds integer) returns bigint language sql as $fixture$ insert into net.fixture_calls default values returning id $fixture$;
`);
const scheduler=readFileSync(new URL('../supabase/sql/hosted/batch_20_02_gymiau_web_push_dispatch.sql',import.meta.url),'utf8');
await db.exec(scheduler);await db.exec(scheduler);
assert.equal((await db.query("select count(*)::int n from cron.job where jobname='gymiau-web-push-minute' and not active")).rows[0].n,1);n++;
await db.query('select gymiau_private.dispatch_web_push()');
assert.equal((await db.query('select count(*)::int n from net.fixture_calls')).rows[0].n,0);n++;
console.log(n+' synthetic checks passed');
await db.close();
