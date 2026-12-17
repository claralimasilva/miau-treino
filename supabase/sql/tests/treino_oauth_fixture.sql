-- Disposable CI ONLY: emulate the existing hosted OAuth guard and claims.
create function auth.jwt() returns jsonb language sql stable
as $$ select coalesce(nullif(current_setting('request.jwt.claims', true),''),'{}')::jsonb $$;
create table auth.sessions(id uuid primary key,user_id uuid not null,oauth_client_id uuid,not_after timestamptz);
create table auth.oauth_consents(user_id uuid not null,client_id uuid not null,revoked_at timestamptz,primary key(user_id,client_id));
create schema miau_oauth_private;
create table miau_oauth_private.clients(client_id uuid primary key,app_id text not null,enabled boolean not null default false, constraint clients_app_id_check check (app_id = 'miauboxd' or (app_id = 'miau-remedios' and client_id = 'f590cad9-3865-4b04-bd93-b539bae0d34f'::uuid)));
create function miau_oauth_private.app_allowed(required_app text) returns boolean
language sql stable security definer set search_path to '' as $$
  select case when (select auth.jwt()->>'client_id') is null then true
  else exists (
    select 1 from miau_oauth_private.clients c
    join auth.sessions s on s.oauth_client_id=c.client_id
    join auth.oauth_consents g on g.client_id=c.client_id and g.user_id=s.user_id
    where c.enabled and c.app_id=required_app
      and c.client_id::text=(select auth.jwt()->>'client_id')
      and s.id::text=(select auth.jwt()->>'session_id')
      and s.user_id=(select auth.uid())
      and (s.not_after is null or s.not_after>now())
      and g.revoked_at is null
  ) end
$$;
grant usage on schema miau_oauth_private to authenticated;
revoke all on function miau_oauth_private.app_allowed(text) from public;
grant execute on function miau_oauth_private.app_allowed(text) to authenticated;
create table public.miau_backups(user_id uuid not null,app_id text not null,payload jsonb,primary key(user_id,app_id));
alter table public.miau_backups enable row level security;
grant select,insert,update,delete on public.miau_backups to authenticated;
create policy backup_owner on public.miau_backups for all to authenticated using (auth.uid()=user_id) with check (auth.uid()=user_id);
create policy miau_oauth_pilot_guard on public.miau_backups as restrictive for all to authenticated
using (miau_oauth_private.app_allowed(app_id)) with check (miau_oauth_private.app_allowed(app_id));
create policy miau_oauth_pilot_guard on storage.objects as restrictive for all to authenticated
using ((select auth.jwt()->>'client_id') is null) with check ((select auth.jwt()->>'client_id') is null);
insert into miau_oauth_private.clients values ('47128ba6-85fd-4eae-b1b3-fba54ce7138a','miauboxd',true);
insert into auth.sessions values
 ('10000000-0000-0000-0000-000000000001','00000000-0000-0000-0000-000000000001','093ea7f5-4a7c-493a-9030-93d99788a374',null),
 ('10000000-0000-0000-0000-000000000002','00000000-0000-0000-0000-000000000001','47128ba6-85fd-4eae-b1b3-fba54ce7138a',null);
insert into auth.oauth_consents values
 ('00000000-0000-0000-0000-000000000001','093ea7f5-4a7c-493a-9030-93d99788a374',null),
 ('00000000-0000-0000-0000-000000000001','47128ba6-85fd-4eae-b1b3-fba54ce7138a',null);
insert into public.miau_backups values
 ('00000000-0000-0000-0000-000000000001','miau-treino','{}'),
 ('00000000-0000-0000-0000-000000000002','miau-treino','{}'),
 ('00000000-0000-0000-0000-000000000001','miauboxd','{}');
