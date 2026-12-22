-- GymCats Web Push is separate from reminders and Android. Disabled by default.
begin;
create table gymiau_private.web_push_gate(
 singleton boolean primary key default true check(singleton),
 enabled boolean not null default false,
 pilot_uid uuid,
 cutoff_at timestamptz not null default clock_timestamp()
);
insert into gymiau_private.web_push_gate(singleton) values(true);
create table gymiau_private.web_push_devices(
 id uuid primary key default gen_random_uuid(),
 user_id uuid not null references auth.users(id) on delete cascade,
 endpoint text not null unique check(length(endpoint) between 20 and 2048 and endpoint ~ '^https://(fcm[.]googleapis[.]com|updates[.]push[.]services[.]mozilla[.]com|([a-z0-9-]+[.])*push[.]apple[.]com)/[^?#[:space:]]+$'),
 p256dh text not null check(p256dh ~ '^[A-Za-z0-9_-]{87}$'),
 auth_key text not null check(auth_key ~ '^[A-Za-z0-9_-]{22}$'),
 started_at timestamptz not null default clock_timestamp(),
 expires_at timestamptz not null default clock_timestamp()+interval '30 days'
);
create index gymiau_web_push_devices_user_idx on gymiau_private.web_push_devices(user_id);
create table gymiau_private.web_push_jobs(
 id bigint generated always as identity primary key,
 notice_id uuid not null references gymiau_private.notices(id) on delete cascade,
 device_id uuid not null references gymiau_private.web_push_devices(id) on delete cascade,
 next_at timestamptz not null default clock_timestamp(),
 claim_id uuid,
 attempts smallint not null default 0,
 done boolean not null default false,
 unique(notice_id,device_id)
);
create index gymiau_web_push_jobs_ready_idx on gymiau_private.web_push_jobs(next_at,id) where not done;
alter table gymiau_private.web_push_gate enable row level security;
alter table gymiau_private.web_push_devices enable row level security;
alter table gymiau_private.web_push_jobs enable row level security;
revoke all on gymiau_private.web_push_gate,gymiau_private.web_push_devices,gymiau_private.web_push_jobs from public,anon,authenticated;

create function gymiau_private.set_web_push(p_expected_user uuid,p_id uuid,p_endpoint text,p_p256dh text,p_auth text)
returns jsonb language plpgsql security definer set search_path='' as $fn$
declare d gymiau_private.web_push_devices;
begin
 if auth.uid() is null or auth.uid() is distinct from p_expected_user
   or coalesce(auth.jwt()->>'is_anonymous','false') <> 'false'
   or not miau_oauth_private.app_allowed('miau-treino') then
   raise exception 'Push unavailable' using errcode='42501';
 end if;
 if p_endpoint is null then
   delete from gymiau_private.web_push_devices where id=p_id and user_id=p_expected_user;
   return '{"ok":true}'::jsonb;
 end if;
 if not exists(select 1 from gymiau_private.web_push_gate where singleton and enabled and (pilot_uid is null or pilot_uid=p_expected_user)) then
   raise exception 'Push unavailable' using errcode='42501';
 end if;
 -- Per-user cap, serialized registration, and globally unique endpoint ownership.
 perform pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended(p_expected_user::text,164));
 delete from gymiau_private.web_push_devices where user_id=p_expected_user and expires_at<=clock_timestamp();
 select * into d from gymiau_private.web_push_devices where endpoint=p_endpoint for update;
 if found then
   if d.user_id<>p_expected_user then raise exception 'Push unavailable' using errcode='42501'; end if;
   if d.p256dh is distinct from p_p256dh or d.auth_key is distinct from p_auth then
     -- Rotate identity and cutoff for a new encryption key; stale jobs cascade.
     delete from gymiau_private.web_push_devices where id=d.id;
   else
     update gymiau_private.web_push_devices set expires_at=clock_timestamp()+interval '30 days'
       where id=d.id returning * into d;
     return pg_catalog.jsonb_build_object('id',d.id,'expires',d.expires_at);
   end if;
 end if;
 if (select count(*) from gymiau_private.web_push_devices where user_id=p_expected_user)>=5 then
   raise exception 'Push unavailable' using errcode='42501';
 end if;
 insert into gymiau_private.web_push_devices(user_id,endpoint,p256dh,auth_key)
 values(p_expected_user,p_endpoint,p_p256dh,p_auth) returning * into d;
 return pg_catalog.jsonb_build_object('id',d.id,'expires',d.expires_at);
end
$fn$;
revoke all on function gymiau_private.set_web_push(uuid,uuid,text,text,text) from public,anon,authenticated;
grant execute on function gymiau_private.set_web_push(uuid,uuid,text,text,text) to authenticated;
create function public.gymiau_set_web_push(p_expected_user uuid,p_id uuid,p_endpoint text,p_p256dh text,p_auth text)
returns jsonb language sql security invoker set search_path='' as $fn$
 select gymiau_private.set_web_push(p_expected_user,p_id,p_endpoint,p_p256dh,p_auth);
$fn$;
revoke all on function public.gymiau_set_web_push(uuid,uuid,text,text,text) from public,anon,authenticated;
grant execute on function public.gymiau_set_web_push(uuid,uuid,text,text,text) to authenticated;

-- Exact notice route, independent of whether Web Push delivery is enabled.
-- Does not expose a group that the current user cannot still see.
create function gymiau_private.resolve_notice_group(p_expected_user uuid,p_notice_id uuid)
returns uuid language plpgsql stable security definer set search_path='' as $fn$
declare answer uuid;
begin
 if auth.uid() is null or auth.uid() is distinct from p_expected_user
    or coalesce(auth.jwt()->>'is_anonymous','false') <> 'false'
    or not miau_oauth_private.app_allowed('miau-treino') then
   raise exception 'Notice unavailable' using errcode='42501';
 end if;
 select gymiau_private.notice_visible_group(n) into answer
   from gymiau_private.notices n
   where n.id=p_notice_id and n.recipient_id=p_expected_user;
 return answer;
end
$fn$;
revoke all on function gymiau_private.resolve_notice_group(uuid,uuid) from public,anon,authenticated;
grant execute on function gymiau_private.resolve_notice_group(uuid,uuid) to authenticated;
create function public.gymiau_notice_group(p_expected_user uuid,p_notice_id uuid)
returns uuid language sql stable security invoker set search_path='' as $fn$
 select gymiau_private.resolve_notice_group(p_expected_user,p_notice_id);
$fn$;
revoke all on function public.gymiau_notice_group(uuid,uuid) from public,anon,authenticated;
grant execute on function public.gymiau_notice_group(uuid,uuid) to authenticated;

-- Narrow OAuth addition, exact POST only; no changes to the reminders table.
do $scope$
declare
 ddl text:=pg_catalog.pg_get_functiondef('miau_oauth_private.pre_request()'::regprocedure);
 anchor constant text := '  -- Exact routes used by Miau Treino; ownership/membership checks remain in place.';
begin
 if pg_catalog.strpos(ddl,'GYMIAU_WEB_PUSH_OAUTH_V1')>0 or
    pg_catalog.length(ddl)-pg_catalog.length(pg_catalog.replace(ddl,anchor,''))<>pg_catalog.length(anchor) then
   raise exception 'Unexpected OAuth scope';
 end if;
 execute pg_catalog.replace(ddl,anchor,$new$  -- GYMIAU_WEB_PUSH_OAUTH_V1
  if route in ('/rpc/gymiau_set_web_push','/rpc/gymiau_notice_group') and current_setting('request.method',true)='POST'
     and miau_oauth_private.app_allowed('miau-treino') then return; end if;
$new$||anchor);
end
$scope$;

create function public.gymiau_web_push_collect()
returns integer language plpgsql security definer set search_path='' as $fn$
declare changed integer;
begin
 if not exists(select 1 from gymiau_private.web_push_gate where singleton and enabled) then return 0; end if;
 delete from gymiau_private.web_push_jobs where next_at<clock_timestamp()-interval '1 day';
 delete from gymiau_private.web_push_devices where expires_at<=clock_timestamp();
 insert into gymiau_private.web_push_jobs(notice_id,device_id)
 select n.id,d.id from gymiau_private.notices n
 join gymiau_private.web_push_devices d on d.user_id=n.recipient_id and n.created_at>d.started_at
 join gymiau_private.web_push_gate g on g.singleton and g.enabled and (g.pilot_uid is null or g.pilot_uid=d.user_id) and n.created_at>g.cutoff_at
 where n.created_at>clock_timestamp()-interval '15 minutes' and n.read_at is null
   and gymiau_private.notice_visible_group(n) is not null
   and not exists(select 1 from gymiau_private.web_push_jobs j where j.notice_id=n.id and j.device_id=d.id)
 order by n.created_at,n.id limit 200 on conflict do nothing;
 get diagnostics changed=row_count;
 return changed;
end
$fn$;
create function public.gymiau_web_push_claim(p_limit integer)
returns table(job_id bigint,claim_id uuid) language sql security definer set search_path='' as $fn$
 with candidates as (
   select j.id from gymiau_private.web_push_jobs j
   where not j.done and j.attempts<4 and j.next_at<=clock_timestamp()
   and exists(select 1 from gymiau_private.web_push_gate where singleton and enabled)
   order by j.next_at,j.id for update skip locked limit least(greatest(coalesce(p_limit,1),1),10)
 )
 update gymiau_private.web_push_jobs j set next_at=clock_timestamp()+interval '3 minutes',
 claim_id=gen_random_uuid(),attempts=j.attempts+1 from candidates c where j.id=c.id returning j.id,j.claim_id;
$fn$;
create function public.gymiau_web_push_target(p_job bigint,p_claim uuid)
returns table(registration_id uuid,endpoint text,p256dh text,auth_key text,notice_id uuid,expires_at timestamptz)
language sql stable security definer set search_path='' as $fn$
 select d.id,d.endpoint,d.p256dh,d.auth_key,n.id,n.created_at+interval '15 minutes'
 from gymiau_private.web_push_jobs j
 join gymiau_private.web_push_devices d on d.id=j.device_id
 join gymiau_private.notices n on n.id=j.notice_id and n.recipient_id=d.user_id
 join gymiau_private.web_push_gate g on g.singleton and g.enabled and (g.pilot_uid is null or g.pilot_uid=d.user_id) and n.created_at>g.cutoff_at
 where j.id=p_job and j.claim_id=p_claim and not j.done and j.next_at>now()
 and d.expires_at>now() and n.created_at>d.started_at and n.read_at is null
 and n.created_at>now()-interval '15 minutes' and gymiau_private.notice_visible_group(n) is not null;
$fn$;
create function public.gymiau_web_push_finish(p_job bigint,p_claim uuid,p_result text,p_endpoint text)
returns boolean language plpgsql security definer set search_path='' as $fn$
declare device uuid;
begin
 if p_result is null or p_result not in ('sent','retry','failed','expired') then raise exception 'Invalid result'; end if;
 update gymiau_private.web_push_jobs j set done=p_result<>'retry' or attempts>=4,claim_id=null
 where j.id=p_job and j.claim_id=p_claim and not j.done returning device_id into device;
 if device is null then return false; end if;
 if p_result='expired' then delete from gymiau_private.web_push_devices where id=device and endpoint=p_endpoint; end if;
 return true;
end
$fn$;
revoke all on function public.gymiau_web_push_collect(),public.gymiau_web_push_claim(integer),
 public.gymiau_web_push_target(bigint,uuid),public.gymiau_web_push_finish(bigint,uuid,text,text)
 from public,anon,authenticated;
grant execute on function public.gymiau_web_push_collect(),public.gymiau_web_push_claim(integer),
 public.gymiau_web_push_target(bigint,uuid),public.gymiau_web_push_finish(bigint,uuid,text,text) to service_role;
commit;
