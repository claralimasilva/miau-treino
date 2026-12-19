-- Staged. Apply only after local verification; no cron, webhook or secrets here.
begin;

create table gymiau_private.android_push_devices (
  device_id uuid primary key,
  user_id uuid not null references auth.users(id) on delete cascade,
  token text not null unique check (length(token) between 20 and 4096),
  started_at timestamptz not null default clock_timestamp(),
  expires_at timestamptz not null default (clock_timestamp() + interval '45 days')
);
create index gymiau_android_push_devices_user_idx on gymiau_private.android_push_devices(user_id);
alter table gymiau_private.android_push_devices enable row level security;
revoke all on gymiau_private.android_push_devices from public, anon, authenticated;

create table gymiau_private.android_push_jobs (
  id bigint generated always as identity primary key,
  notice_id uuid not null references gymiau_private.notices(id) on delete cascade,
  device_id uuid not null references gymiau_private.android_push_devices(device_id) on delete cascade,
  next_at timestamptz not null default clock_timestamp(),
  claim_id uuid,
  attempts smallint not null default 0,
  done boolean not null default false,
  unique(notice_id, device_id)
);
create index gymiau_android_push_jobs_ready_idx on gymiau_private.android_push_jobs(next_at,id) where not done;
create index gymiau_android_push_jobs_device_idx on gymiau_private.android_push_jobs(device_id);
alter table gymiau_private.android_push_jobs enable row level security;
revoke all on gymiau_private.android_push_jobs from public, anon, authenticated;

create function gymiau_private.set_android_push(
  p_expected_user uuid, p_device uuid, p_token text
) returns boolean language plpgsql security definer set search_path=''
as $fn$
begin
  if auth.uid() is null or auth.uid() is distinct from p_expected_user
    or not miau_oauth_private.app_allowed('miau-treino') or p_device is null
  then raise exception 'Push unavailable' using errcode='42501'; end if;
  if p_token is null then
    delete from gymiau_private.android_push_devices
      where device_id=p_device and user_id=p_expected_user;
    return true;
  end if;
  if length(p_token) not between 20 and 4096 or p_token !~ '^[A-Za-z0-9_:.-]+$'
  then raise exception 'Invalid device token' using errcode='22023'; end if;

  insert into gymiau_private.android_push_devices (device_id,user_id,token)
  values (p_device,p_expected_user,p_token)
  on conflict (device_id) do update
  set token=excluded.token, expires_at=excluded.expires_at
  where android_push_devices.user_id=excluded.user_id;
  return found;
end;
$fn$;
revoke all on function gymiau_private.set_android_push(uuid,uuid,text) from public,anon,authenticated;
grant execute on function gymiau_private.set_android_push(uuid,uuid,text) to authenticated;
create function public.gymiau_set_android_push(p_expected_user uuid,p_device uuid,p_token text)
returns boolean language sql security invoker set search_path=''
as $fn$ select gymiau_private.set_android_push(p_expected_user,p_device,p_token); $fn$;
revoke all on function public.gymiau_set_android_push(uuid,uuid,text) from public,anon,authenticated;
grant execute on function public.gymiau_set_android_push(uuid,uuid,text) to authenticated;

-- Additive Treino scope only. No change to legacy login or other apps.
do $patch$
declare
  ddl text:=pg_catalog.pg_get_functiondef('miau_oauth_private.pre_request()'::regprocedure);
  anchor constant text:=$anchor$if miau_oauth_private.app_allowed('miau-treino') and
      coalesce(route, '') in (
        '/rpc/gymiau_list_notices',$anchor$;
begin
  if strpos(ddl,'/rpc/gymiau_set_android_push')>0
    or length(ddl)-length(replace(ddl,anchor,''))<>length(anchor)
  then raise exception 'Unexpected Treino OAuth guard; review before deployment'; end if;
  execute replace(ddl,anchor,anchor||E'\n        ''/rpc/gymiau_set_android_push'',');
end;
$patch$;

create function public.gymiau_android_push_collect()
returns integer language plpgsql security definer set search_path=''
as $fn$
declare changed integer;
begin
  delete from gymiau_private.android_push_jobs where next_at < clock_timestamp() - interval '1 day';
  delete from gymiau_private.android_push_devices where expires_at <= clock_timestamp();
  insert into gymiau_private.android_push_jobs(notice_id,device_id)
  select n.id,d.device_id
  from gymiau_private.android_push_devices d
  join gymiau_private.notices n on n.recipient_id=d.user_id and n.created_at>d.started_at
  where n.created_at>clock_timestamp()-interval '15 min'
    and n.read_at is null
    and gymiau_private.notice_visible_group(n) is not null
    and not exists (select 1 from gymiau_private.android_push_jobs j where j.notice_id=n.id and j.device_id=d.device_id)
  order by n.created_at,n.id limit 500
  on conflict do nothing;
  get diagnostics changed=row_count;
  return changed;
end;
$fn$;

create function public.gymiau_android_push_claim(p_limit int)
returns table(job_id bigint,claim_id uuid)
language sql security definer set search_path=''
as $fn$
  with candidates as (
    select j.id from gymiau_private.android_push_jobs j
    where not j.done and j.next_at<=clock_timestamp() and j.attempts<4
    order by j.next_at,j.id
    for update skip locked limit least(greatest(coalesce(p_limit,1),1),20)
  )
  update gymiau_private.android_push_jobs j
  set next_at=clock_timestamp()+interval '2 min', claim_id=gen_random_uuid(), attempts=j.attempts+1
  from candidates c where j.id=c.id
  returning j.id,j.claim_id;
$fn$;

create function public.gymiau_android_push_target(p_job bigint,p_claim uuid)
returns table(user_id uuid,device_id uuid,token text,event_key uuid,kind text,expires_at timestamptz)
language sql stable security definer set search_path=''
as $fn$
  select d.user_id,d.device_id,d.token,n.id,n.kind,n.created_at+interval '15 min'
  from gymiau_private.android_push_jobs j
  join gymiau_private.android_push_devices d on d.device_id=j.device_id
  join gymiau_private.notices n on n.id=j.notice_id and n.recipient_id=d.user_id
  where j.id=p_job and j.claim_id=p_claim and not j.done and j.next_at>now()
    and d.expires_at>now() and n.created_at>d.started_at and n.read_at is null
    and n.created_at>now()-interval '15 min' and gymiau_private.notice_visible_group(n) is not null;
$fn$;

create function public.gymiau_android_push_finish(p_job bigint,p_claim uuid,p_result text,p_token text)
returns boolean language plpgsql security definer set search_path=''
as $fn$
declare current_device uuid;
begin
  if p_result is null or p_result not in ('sent','retry','failed','expired') then
    raise exception 'Unknown delivery result' using errcode='22023';
  end if;
  update gymiau_private.android_push_jobs j
  set done=p_result<>'retry' or j.attempts>=4, claim_id=null
  where j.id=p_job and j.claim_id=p_claim and not j.done
  returning j.device_id into current_device;
  if current_device is null then return false; end if;
  if p_result='expired' then
    delete from gymiau_private.android_push_devices d
    where d.device_id=current_device and d.token=p_token;
  end if;
  return true;
end;
$fn$;

revoke all on function public.gymiau_android_push_collect(),public.gymiau_android_push_claim(int),
  public.gymiau_android_push_target(bigint,uuid),public.gymiau_android_push_finish(bigint,uuid,text,text)
from public,anon,authenticated;
grant execute on function public.gymiau_android_push_collect(),public.gymiau_android_push_claim(int),
  public.gymiau_android_push_target(bigint,uuid),public.gymiau_android_push_finish(bigint,uuid,text,text)
to service_role;
commit;
