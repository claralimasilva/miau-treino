-- Stage a separate Web Push dispatcher inactive. No credentials or sends.
begin;
create or replace function gymiau_private.dispatch_web_push()
returns void language plpgsql security invoker set search_path='' as $dispatch$
declare dispatch_token text;
begin
  if not exists(select 1 from gymiau_private.web_push_gate where singleton and enabled) then return; end if;
  select decrypted_secret into strict dispatch_token from vault.decrypted_secrets
    where name='gymiau_web_push_dispatch_token';
  if dispatch_token is null or dispatch_token !~ '^[a-f0-9]{64}$' then
    raise exception 'GymCats Web Push credential unavailable';
  end if;
  perform net.http_post(
    url:='https://gpdlrimrskohvgcanuod.supabase.co/functions/v1/gymiau-web-push',
    body:='{}'::jsonb,
    headers:=pg_catalog.jsonb_build_object('Content-Type','application/json','x-gymiau-web-push-cron',dispatch_token),
    timeout_milliseconds:=55000
  );
end
$dispatch$;
revoke all on function gymiau_private.dispatch_web_push() from public,anon,authenticated,service_role;
do $schedule$
declare
  existing cron.job%rowtype;
  new_id bigint;
  expected_command constant text := 'select gymiau_private.dispatch_web_push();';
begin
  select * into existing from cron.job where jobname='gymiau-web-push-minute';
  if found then
    if existing.command<>expected_command or existing.schedule<>'* * * * *' then
      raise exception 'Unexpected GymCats Web Push scheduler';
    end if;
    return;
  end if;
  new_id:=cron.schedule('gymiau-web-push-minute','* * * * *',expected_command);
  perform cron.alter_job(new_id,active:=false);
end
$schedule$;
commit;
