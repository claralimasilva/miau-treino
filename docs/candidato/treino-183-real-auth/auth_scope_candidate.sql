-- Disposable-only scope shim around real GoTrue's migrations.
-- No auth rows, sessions or JWT user claims are fabricated here.
-- auth.uid()/jwt() read claims already authenticated by PostgREST, equivalent
-- to the Supabase SQL helpers; no test.allowed_apps or caller-controlled GUC.
create or replace function auth.jwt() returns jsonb language sql stable
set search_path='' as $fn$
  select coalesce(nullif(current_setting('request.jwt.claims',true),''),'{}')::jsonb
$fn$;
create or replace function auth.uid() returns uuid language sql stable
set search_path='' as $fn$
  select nullif(auth.jwt()->>'sub','')::uuid
$fn$;
grant usage on schema auth to authenticated, anon, service_role;
grant execute on function auth.uid(), auth.jwt() to authenticated, anon, service_role;

create schema miau_oauth_private;
create table miau_oauth_private.clients(
  client_id uuid primary key references auth.oauth_clients(id) on delete cascade,
  app_id text not null check(app_id in ('miau-treino','miau-croche')),
  enabled boolean not null default false
);
alter table miau_oauth_private.clients enable row level security;
revoke all on miau_oauth_private.clients from public, anon, authenticated, service_role;
grant usage on schema miau_oauth_private to authenticated, anon, service_role;

-- Same shape as the documented Conta Miau registry guard; normal non-OAuth
-- JWT retains legacy V1 semantics, never gains the new route via that bypass.
create function miau_oauth_private.app_allowed(required_app text)
returns boolean language sql stable security definer set search_path=''
as $fn$
  select case when auth.jwt()->>'client_id' is null then true else exists(
    select 1 from miau_oauth_private.clients c
    join auth.sessions s on s.oauth_client_id=c.client_id
    join auth.oauth_consents g on g.client_id=c.client_id and g.user_id=s.user_id
    where c.enabled and c.app_id=required_app
      and c.client_id::text=auth.jwt()->>'client_id'
      and s.id::text=auth.jwt()->>'session_id'
      and s.user_id=auth.uid()
      and (s.not_after is null or s.not_after>now())
      and g.revoked_at is null
  ) end
$fn$;
revoke all on function miau_oauth_private.app_allowed(text) from public,anon,service_role;
grant execute on function miau_oauth_private.app_allowed(text) to authenticated;

-- Only the specific disposable backup routes are exposed. This is not the
-- installed production hook and does not replace any live allowlist.
create function miau_oauth_private.pre_request()
returns void language plpgsql security invoker set search_path=''
as $fn$
declare
  route text:=current_setting('request.path',true);
  request_method text:=current_setting('request.method',true);
begin
  if auth.jwt()->>'role' is distinct from 'authenticated' or auth.uid() is null then
    raise insufficient_privilege using message='Fixture scope denied';
  end if;
  if route in ('/miau_treino_backups_v2','/rpc/treino_import_v1_once') then
    if auth.jwt()->>'client_id' is not null
       and auth.jwt()->>'session_id' is not null
       and miau_oauth_private.app_allowed('miau-treino') is true
       and ((route='/miau_treino_backups_v2' and request_method in ('GET','POST','PATCH','DELETE'))
         or (route='/rpc/treino_import_v1_once' and request_method='POST')) then return; end if;
    raise insufficient_privilege using message='Fixture scope denied';
  end if;
  if route='/miau_backups' and request_method in ('GET','POST','PATCH','DELETE')
     and (auth.jwt()->>'client_id' is null
       or miau_oauth_private.app_allowed('miau-treino') is true
       or miau_oauth_private.app_allowed('miau-croche') is true) then return; end if;
  raise insufficient_privilege using message='Fixture scope denied';
end
$fn$;
revoke all on function miau_oauth_private.pre_request() from public;
grant execute on function miau_oauth_private.pre_request() to authenticated,anon,service_role;
