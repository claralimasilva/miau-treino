-- Staged, disabled. No credentials, no sends; execute only after review.
begin;
create table if not exists gymiau_private.android_push_dispatch_gate(
  singleton boolean primary key default true check(singleton),
  enabled boolean not null default false,
  cutoff_at timestamptz not null default clock_timestamp()
);
alter table gymiau_private.android_push_dispatch_gate enable row level security;
revoke all on gymiau_private.android_push_dispatch_gate from public,anon,authenticated;
insert into gymiau_private.android_push_dispatch_gate(singleton) values(true) on conflict do nothing;

-- Fail closed on source drift. Exact current prod definitions are the baseline.
do $patch$
declare
  before_collect constant text := $old_collect$CREATE OR REPLACE FUNCTION public.gymiau_android_push_collect()
 RETURNS integer
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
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
$function$
$old_collect$;
  after_collect constant text := $new_collect$CREATE OR REPLACE FUNCTION public.gymiau_android_push_collect()
 RETURNS integer
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare changed integer;
begin
  -- GYMIAU_ANDROID_PUSH_CUTOFF_V1
  if not exists(select 1 from gymiau_private.android_push_dispatch_gate where singleton and enabled) then return 0; end if;
  delete from gymiau_private.android_push_jobs where next_at < clock_timestamp() - interval '1 day';
  delete from gymiau_private.android_push_devices where expires_at <= clock_timestamp();
  insert into gymiau_private.android_push_jobs(notice_id,device_id)
  select n.id,d.device_id
  from gymiau_private.android_push_devices d
  join gymiau_private.notices n on n.recipient_id=d.user_id and n.created_at>d.started_at
  where n.created_at>clock_timestamp()-interval '15 min'
    and exists(select 1 from gymiau_private.android_push_dispatch_gate g where g.singleton and g.enabled and n.created_at>g.cutoff_at)
    and n.read_at is null
    and gymiau_private.notice_visible_group(n) is not null
    and not exists (select 1 from gymiau_private.android_push_jobs j where j.notice_id=n.id and j.device_id=d.device_id)
  order by n.created_at,n.id limit 500
  on conflict do nothing;
  get diagnostics changed=row_count;
  return changed;
end;
$function$
$new_collect$;
  before_target constant text := $old_target$CREATE OR REPLACE FUNCTION public.gymiau_android_push_target(p_job bigint, p_claim uuid)
 RETURNS TABLE(user_id uuid, device_id uuid, token text, event_key uuid, kind text, expires_at timestamp with time zone)
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
  select d.user_id,d.device_id,d.token,n.id,n.kind,n.created_at+interval '15 min'
  from gymiau_private.android_push_jobs j
  join gymiau_private.android_push_devices d on d.device_id=j.device_id
  join gymiau_private.notices n on n.id=j.notice_id and n.recipient_id=d.user_id
  where j.id=p_job and j.claim_id=p_claim and not j.done and j.next_at>now()
    and d.expires_at>now() and n.created_at>d.started_at and n.read_at is null
    and n.created_at>now()-interval '15 min' and gymiau_private.notice_visible_group(n) is not null;
$function$
$old_target$;
  after_target constant text := $new_target$CREATE OR REPLACE FUNCTION public.gymiau_android_push_target(p_job bigint, p_claim uuid)
 RETURNS TABLE(user_id uuid, device_id uuid, token text, event_key uuid, kind text, expires_at timestamp with time zone)
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
  select d.user_id,d.device_id,d.token,n.id,n.kind,n.created_at+interval '15 min'
  from gymiau_private.android_push_jobs j
  join gymiau_private.android_push_devices d on d.device_id=j.device_id
  join gymiau_private.notices n on n.id=j.notice_id and n.recipient_id=d.user_id
  where j.id=p_job and j.claim_id=p_claim and not j.done and j.next_at>now()
    and d.expires_at>now() and n.created_at>d.started_at and n.read_at is null
    -- GYMIAU_ANDROID_PUSH_CUTOFF_V1
    and exists(select 1 from gymiau_private.android_push_dispatch_gate g where g.singleton and g.enabled and n.created_at>g.cutoff_at)
    and n.created_at>now()-interval '15 min' and gymiau_private.notice_visible_group(n) is not null;
$function$
$new_target$;
  current_collect text := pg_catalog.pg_get_functiondef('public.gymiau_android_push_collect()'::regprocedure);
  current_target text := pg_catalog.pg_get_functiondef('public.gymiau_android_push_target(bigint,uuid)'::regprocedure);
begin
  if current_collect=before_collect then execute after_collect;
  elsif current_collect<>after_collect then raise exception 'Unexpected GymCats collect definition'; end if;
  if current_target=before_target then execute after_target;
  elsif current_target<>after_target then raise exception 'Unexpected GymCats target definition'; end if;
end
$patch$;

-- Cron does not expose the dispatch token. No network call when gate is off.
create or replace function gymiau_private.dispatch_android_push()
returns void language plpgsql security invoker set search_path=''
as $dispatch$
declare dispatch_token text;
begin
  if not exists(select 1 from gymiau_private.android_push_dispatch_gate where singleton and enabled) then return; end if;
  select decrypted_secret into strict dispatch_token from vault.decrypted_secrets
    where name='gymiau_android_push_dispatch_token';
  if dispatch_token is null or dispatch_token !~ '^[a-f0-9]{64}$' then raise exception 'GymCats dispatch credential unavailable'; end if;
  perform net.http_post(
    url:='https://gpdlrimrskohvgcanuod.supabase.co/functions/v1/gymiau-android-push',
    body:='{}'::jsonb,
    headers:=pg_catalog.jsonb_build_object('Content-Type','application/json','Authorization','Bearer '||dispatch_token),
    timeout_milliseconds:=55000
  );
end
$dispatch$;
revoke all on function gymiau_private.dispatch_android_push() from public,anon,authenticated,service_role;

do $schedule$
declare
  existing cron.job%rowtype;
  new_id bigint;
  expected_command constant text := 'select gymiau_private.dispatch_android_push();';
begin
  select * into existing from cron.job where jobname='gymiau-android-push-minute';
  if found then
    if existing.command<>expected_command or existing.schedule<>'* * * * *' then
      raise exception 'Unexpected existing GymCats dispatch scheduler';
    end if;
    return;
  end if;
  new_id:=cron.schedule('gymiau-android-push-minute','* * * * *',expected_command);
  perform cron.alter_job(new_id,active:=false);
end
$schedule$;
commit;
