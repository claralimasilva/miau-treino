-- CANDIDATO DESCARTÁVEL, depois de ISOLATION_CANDIDATE.sql.
-- Não aplicar, expor ou ativar em produção.
begin;

create table miau_treino_lane_candidate.import_receipt (
  user_id uuid primary key references auth.users(id) on delete cascade,
  kind text not null check (kind in ('created', 'imported')),
  initial_revision uuid not null,
  source_revision bigint,
  source_updated_at timestamptz,
  source_digest bytea,
  recorded_at timestamptz not null default pg_catalog.clock_timestamp(),
  check (
    (kind = 'created' and source_revision is null and source_updated_at is null and source_digest is null)
    or
    (kind = 'imported' and source_revision is not null and source_revision > 0
      and source_updated_at is not null and source_digest is not null
      and octet_length(source_digest) = 32)
  )
);
alter table miau_treino_lane_candidate.import_receipt enable row level security;
revoke all on miau_treino_lane_candidate.import_receipt from public, anon, authenticated, service_role;
revoke all on schema miau_treino_lane_candidate from public, anon, authenticated, service_role;

-- Hold the V2 writer fence during the initial enumeration and trigger creation.
lock table public.miau_treino_backups_v2 in share row exclusive mode;

-- No client-visible grant to the receipt. Its existence, not the state of the
-- V2 row, closes initialization. Existing V2 rows are marked before the gate opens.
insert into miau_treino_lane_candidate.import_receipt(user_id, kind, initial_revision)
select user_id, 'created', revision from public.miau_treino_backups_v2;

-- The existing treino_v2_revision BEFORE INSERT trigger sorts before "zz_".
-- Serialize direct creation and the import RPC before touching the V2 unique key.
-- Keep the first durable receipt through any subsequent DELETE/recreate.
create function miau_treino_lane_candidate.record_v2_creation()
returns trigger language plpgsql security definer set search_path = '' as $$
begin
  if auth.uid() is not null and
    (auth.uid() <> new.user_id or miau_oauth_private.app_allowed('miau-treino') is not true) then
    raise exception 'import scope denied' using errcode = '42501';
  end if;
  perform pg_catalog.pg_advisory_xact_lock(
    pg_catalog.hashtextextended('miau-treino-import-v1:' || new.user_id::text, 20261225));
  insert into miau_treino_lane_candidate.import_receipt(user_id, kind, initial_revision)
  values (new.user_id, 'created', new.revision)
  on conflict (user_id) do nothing;
  return new;
end
$$;
revoke all on function miau_treino_lane_candidate.record_v2_creation() from public, anon, authenticated, service_role;
create trigger zz_treino_v2_import_receipt before insert on public.miau_treino_backups_v2
for each row execute function miau_treino_lane_candidate.record_v2_creation();

-- Deliberately private SECURITY DEFINER, needed for the protected receipt
-- (not an RLS bypass grant to the app). Fixture admin owns it; production
-- would need independently reviewed least-privilege owner and live session gate.
create function miau_treino_lane_candidate.import_v1_once(
  expected_revision bigint, expected_updated_at timestamptz,
  expected_payload jsonb, confirm_import boolean
)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare
  owner_id uuid := auth.uid();
  receipt miau_treino_lane_candidate.import_receipt%rowtype;
  source_row public.miau_backups%rowtype;
  source_hash bytea;
  new_revision uuid;
  promoted jsonb;
begin
  if owner_id is null or miau_oauth_private.app_allowed('miau-treino') is not true then
    raise exception 'import scope denied' using errcode = '42501';
  end if;
  if confirm_import is not true or expected_revision is null or expected_revision <= 0
    or expected_updated_at is null or expected_payload is null
    or pg_catalog.jsonb_typeof(expected_payload) is distinct from 'object'
    or expected_payload->>'format' is distinct from 'miau-treino-backup'
    or expected_payload->'version' is distinct from '1'::jsonb
    or pg_catalog.jsonb_typeof(expected_payload #> '{data,history}') is distinct from 'array'
    or pg_catalog.octet_length(expected_payload::text) > 10485760
    or pg_catalog.jsonb_path_exists(expected_payload, 'lax $.**.activeSession', '{}'::jsonb, true)
    or pg_catalog.jsonb_path_exists(expected_payload, 'lax $.**.setDrafts', '{}'::jsonb, true) then
    raise exception 'invalid confirmed V1 snapshot' using errcode = '22023';
  end if;
  source_hash := pg_catalog.sha256(pg_catalog.convert_to(expected_payload::text, 'UTF8'));
  perform pg_catalog.pg_advisory_xact_lock(
    pg_catalog.hashtextextended('miau-treino-import-v1:' || owner_id::text, 20261225));

  select * into receipt from miau_treino_lane_candidate.import_receipt where user_id = owner_id;
  if found then
    if receipt.kind = 'imported' and receipt.source_revision = expected_revision
      and receipt.source_updated_at = expected_updated_at and receipt.source_digest = source_hash then
      -- This is historical receipt, NEVER permission to recreate deleted V2 or
      -- a claim that the initial revision is still current. Client must fetch V2.
      return pg_catalog.jsonb_build_object('status', 'already_imported',
        'initial_revision', receipt.initial_revision);
    end if;
    raise exception 'V2 initialization already recorded' using errcode = '23505';
  end if;

  -- Lock the exact committed V1 row while matching EVERY consented field.
  -- V1 stays byte-for-byte unchanged. If the old client updates/deletes it
  -- first, READ COMMITTED rechecks after the lock and refuses the old consent.
  select * into source_row from public.miau_backups
    where user_id = owner_id and app_id = 'miau-treino' for share;
  if not found or source_row.revision is distinct from expected_revision
    or source_row.updated_at is distinct from expected_updated_at
    or source_row.payload is distinct from expected_payload then
    raise exception 'V1 snapshot changed' using errcode = '40001';
  end if;
  if exists (select 1 from public.miau_treino_backups_v2 where user_id = owner_id) then
    raise exception 'V2 already present' using errcode = '23505';
  end if;

  -- The only supported operation here is a lossless server-side copy of the
  -- reviewed V1 envelope. Never trust a replacement/merged payload.
  promoted := pg_catalog.jsonb_set(source_row.payload, '{version}', '2'::jsonb, false);
  insert into public.miau_treino_backups_v2(user_id, payload)
    values (owner_id, promoted) returning revision into new_revision;

  -- BEFORE INSERT recorded this exact initial revision in the same transaction.
  update miau_treino_lane_candidate.import_receipt set kind='imported',
    source_revision=expected_revision, source_updated_at=expected_updated_at,
    source_digest=source_hash
    where user_id=owner_id and kind='created' and initial_revision=new_revision;
  if not found then
    raise exception 'receipt creation failed' using errcode = '40001';
  end if;
  return pg_catalog.jsonb_build_object('status', 'imported', 'initial_revision', new_revision);
end
$$;
revoke all on function miau_treino_lane_candidate.import_v1_once(bigint, timestamptz, jsonb, boolean)
from public, anon, authenticated, service_role;

-- Only this narrowly scoped invoker wrapper would be exposed in a later gate.
create function public.treino_import_v1_once(
  expected_revision bigint, expected_updated_at timestamptz,
  expected_payload jsonb, confirm_import boolean
)
returns jsonb language sql security invoker set search_path = '' as $$
  select miau_treino_lane_candidate.import_v1_once($1, $2, $3, $4)
$$;
revoke all on function public.treino_import_v1_once(bigint, timestamptz, jsonb, boolean)
from public, anon, authenticated, service_role;
grant usage on schema miau_treino_lane_candidate to authenticated;
grant execute on function miau_treino_lane_candidate.import_v1_once(bigint, timestamptz, jsonb, boolean)
to authenticated;
grant execute on function public.treino_import_v1_once(bigint, timestamptz, jsonb, boolean)
to authenticated;
commit;
