-- REVIEW CANDIDATE ONLY. Do not apply to production without explicit approval.
-- Exclusive to miau-treino. Protects official CAS clients from ABA and V2 downgrade.
-- Does not distinguish an intentional authenticated owner's DELETE from an
-- arbitrary direct authenticated DELETE. Existing RLS/ACL/FK remain unchanged.
begin;
set local lock_timeout = '2s';
set local statement_timeout = '15s';
lock table public.miau_backups in share row exclusive mode;

-- Historical revisions began at 1, incremented by 1 per update. Allocate a
-- disjoint-in-practice high band, still lossless in JSON/JavaScript/Dart Web.
-- Cannot prove absence of previously deleted revisions using live rows alone.
-- If legacy revisions may ever have reached this band, do not deploy.
-- Before deployment reserve [4503599627370496,4503600627370495] in the
-- independent external ledger (see README); this SQL cannot verify that ledger.
-- Never reopen after restore/failover until a fresh disjoint range is reserved.
do $preflight$
begin
  -- Fail closed if trigger metadata changed since read-only review.
  if not exists (
    select 1 from pg_catalog.pg_trigger
    where tgrelid = 'public.miau_backups'::pg_catalog.regclass
      and tgname = 'miau_backup_revision'
      and tgfoid = 'public.miau_backup_revision()'::pg_catalog.regprocedure
      and tgtype = 23 and tgenabled in ('O','A') and not tgisinternal
  ) or exists (
    select 1 from pg_catalog.pg_trigger
    where tgrelid = 'public.miau_backups'::pg_catalog.regclass
      and not tgisinternal and (tgtype & 2) <> 0 and (tgtype & 20) <> 0
      and tgname not in ('miau_backup_revision','miauboxd_legacy_backup_no_inline_books')
  ) then
    raise exception 'Treino backup trigger metadata changed; re-review required'
      using errcode = '23514';
  end if;
  if exists (
    select 1 from public.miau_backups
    where app_id = 'miau-treino' and revision >= 4503599627370496
  ) then
    raise exception 'Treino revision band overlaps existing revisions'
      using errcode = '23514';
  end if;
end;
$preflight$;

create schema miau_treino_backup_private;
revoke all on schema miau_treino_backup_private from public, anon, authenticated, service_role;
create sequence miau_treino_backup_private.revision
  as bigint start with 4503599627370496 minvalue 4503599627370496
  -- First reserved block: exactly 1,000,000,000 values (inclusive).
  maxvalue 4503600627370495 increment by 1 cache 1 no cycle;
revoke all on sequence miau_treino_backup_private.revision
  from public, anon, authenticated, service_role;

-- Definer solely to call private nextval; no row lookups, no DML, no auth
-- elevation on caller's table statement. Not in exposed schema; no EXECUTE
-- grant to API roles. Trigger executes with RLS of original table statement.
create function miau_treino_backup_private.guard_and_revision()
returns trigger
language plpgsql
security definer
set search_path = ''
as $guard$
begin
  if tg_op = 'UPDATE' then
    if old.app_id is distinct from new.app_id
       and (old.app_id = 'miau-treino' or new.app_id = 'miau-treino')
    then
      raise exception 'Não é permitido mover backup entre aplicativos'
        using errcode = '23514';
    end if;
    if old.app_id = 'miau-treino'
       and old.payload -> 'version' = '2'::jsonb
       and new.payload -> 'version' is distinct from '2'::jsonb
    then
      raise exception 'Backup do Miau Treino já usa V2; atualização incompatível'
        using errcode = '23514';
    end if;
  end if;
  if new.app_id = 'miau-treino' then
    new.revision := pg_catalog.nextval('miau_treino_backup_private.revision'::pg_catalog.regclass);
  end if;
  return new;
end;
$guard$;
revoke all on function miau_treino_backup_private.guard_and_revision()
  from public, anon, authenticated, service_role;

-- Alphabetically AFTER miau_backup_revision. Other BEFORE trigger only
-- applies to Miauboxd and does not modify revision. Recheck exact ordering
-- on production before applying; never recycle a retired range or drop guard.
create trigger zz_miau_treino_guard_backup_revision
before insert or update on public.miau_backups
for each row execute function miau_treino_backup_private.guard_and_revision();
commit;
