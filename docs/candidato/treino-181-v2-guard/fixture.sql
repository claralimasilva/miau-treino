-- Synthetic disposable harness: actual production column types and trigger
-- semantics; no production data, credentials, auth claims or network.
create role anon;
create role authenticated;
create role service_role bypassrls;
create schema auth;
create table auth.users(id uuid primary key);
create function auth.uid() returns uuid language sql stable
as $$select nullif(current_setting('request.jwt.claim.sub',true),'')::uuid$$;
create schema miau_oauth_private;
create function miau_oauth_private.app_allowed(text) returns boolean language sql stable
as $$select $1 = any(string_to_array(current_setting('test.allowed_apps',true), ','))$$;
grant usage on schema auth,miau_oauth_private to authenticated;
create table public.miau_backups(
 user_id uuid not null references auth.users(id) on delete cascade,
 app_id text not null check(app_id in ('miauboxd','miau-treino','miau-croche','miau-remedios','miau-notas','miau-agenda','miau-xadrez','miau-magic')),
 revision bigint not null check(revision > 0),
 payload jsonb not null check(jsonb_typeof(payload)='object' and octet_length(payload::text)<=10485760),
 updated_at timestamptz not null,
 primary key(user_id,app_id)
);
create function public.miau_backup_revision() returns trigger language plpgsql set search_path='' as $$
begin if tg_op='INSERT' then new.revision:=1; else new.revision:=old.revision+1; end if;
new.updated_at:=now(); return new; end;$$;
create trigger miau_backup_revision before insert or update on public.miau_backups
for each row execute function public.miau_backup_revision();
create schema miauboxd_private;
create function miauboxd_private.guard_legacy_backup() returns trigger language plpgsql
set search_path='' as $$
begin
 if new.app_id='miauboxd' and new.payload #> '{library,entries}' @> '[{"kind":"book"}]'::jsonb then
   raise exception 'Books must be written through the Miauboxd books backup protocol' using errcode='22023';
 end if;
 return new;
end;$$;
create trigger miauboxd_legacy_backup_no_inline_books before insert or update of payload on public.miau_backups
for each row execute function miauboxd_private.guard_legacy_backup();
alter table public.miau_backups enable row level security;
grant select,insert,update,delete on public.miau_backups to authenticated, service_role;
create policy miau_backup_select on public.miau_backups for select to authenticated using ((select auth.uid())=user_id);
create policy miau_backup_insert on public.miau_backups for insert to authenticated with check ((select auth.uid())=user_id);
create policy miau_backup_update on public.miau_backups for update to authenticated using ((select auth.uid())=user_id) with check ((select auth.uid())=user_id);
create policy miau_backup_delete on public.miau_backups for delete to authenticated using ((select auth.uid())=user_id);
create policy miau_oauth_pilot_guard on public.miau_backups as restrictive for all to authenticated using(miau_oauth_private.app_allowed(app_id)) with check(miau_oauth_private.app_allowed(app_id));
insert into auth.users values ('11111111-1111-1111-1111-111111111111'), ('22222222-2222-2222-2222-222222222222');
insert into public.miau_backups(user_id,app_id,payload) values
 ('11111111-1111-1111-1111-111111111111','miau-treino','{"format":"miau-treino-backup","version":1,"data":{"history":[]}}'),
 ('11111111-1111-1111-1111-111111111111','miau-croche','{"version":1}'),
 ('22222222-2222-2222-2222-222222222222','miau-treino','{"version":1}');
