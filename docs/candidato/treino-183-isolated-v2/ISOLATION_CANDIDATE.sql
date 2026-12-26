-- CANDIDATO ISOLADO. NÃO APLICAR EM PRODUÇÃO.
-- The legacy public.miau_backups relation is deliberately untouched.
create table public.miau_treino_backups_v2 (
  user_id uuid primary key references auth.users(id) on delete cascade,
  revision uuid not null default pg_catalog.gen_random_uuid(),
  payload jsonb not null check (
    jsonb_typeof(payload) = 'object'
    and coalesce(payload->>'format' = 'miau-treino-backup', false)
    and coalesce(payload->'version' = '2'::jsonb, false)
    and coalesce(jsonb_typeof(payload #> '{data,history}') = 'array', false)
    and octet_length(payload::text) <= 10485760
  ),
  updated_at timestamptz not null default now()
);
alter table public.miau_treino_backups_v2 enable row level security;
-- Supabase installations may grant service_role all privileges by default.
-- BYPASSRLS must not imply a direct write path into the candidate relation.
revoke all on public.miau_treino_backups_v2 from public, anon, authenticated, service_role;
grant select, insert, update, delete on public.miau_treino_backups_v2 to authenticated;
create policy treino_v2_owner on public.miau_treino_backups_v2
  for all to authenticated using ((select auth.uid()) = user_id)
  with check ((select auth.uid()) = user_id);
create policy treino_v2_app on public.miau_treino_backups_v2
  as restrictive for all to authenticated
  using (miau_oauth_private.app_allowed('miau-treino'))
  with check (miau_oauth_private.app_allowed('miau-treino'));

create schema miau_treino_lane_candidate;
create function miau_treino_lane_candidate.bump_revision()
returns trigger language plpgsql security invoker set search_path = '' as $$
begin
  new.revision := pg_catalog.gen_random_uuid();
  new.updated_at := pg_catalog.now();
  return new;
end
$$;
revoke all on function miau_treino_lane_candidate.bump_revision() from public;
create trigger treino_v2_revision before insert or update on public.miau_treino_backups_v2
for each row execute function miau_treino_lane_candidate.bump_revision();
