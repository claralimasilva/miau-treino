-- Candidate for review. Apply before deploying the updated reminder function.
-- Keep the original claim RPC and its limits. The nested call holds the row
-- locks until this transaction ends, so the returned date belongs to this claim.
begin;
set local lock_timeout = '2s';
set local statement_timeout = '15s';
-- No default/backfill: existing rows remain legacy until renewed.
alter table public.miau_treino_web_push add column registration_revision uuid;

create function public.miau_treino_registration_revision()
returns trigger language plpgsql security invoker set search_path = '' as $$
begin
  new.registration_revision := pg_catalog.gen_random_uuid();
  return new;
end;
$$;
revoke all on function public.miau_treino_registration_revision() from public, anon, authenticated;
-- Every register/upsert, including older Edge builds, rotates revision.
-- Claim writes only last_day and therefore never rotates it.
create trigger miau_treino_registration_revision
before insert or update of endpoint, p256dh, auth_key, minute, days, tz, expires_at
on public.miau_treino_web_push for each row
execute function public.miau_treino_registration_revision();

create function public.miau_treino_register_push_with_revision(
  actor uuid, ep text, pk text, ak text, workout_minute integer,
  workout_days integer[], timezone_name text
) returns jsonb language plpgsql security invoker set search_path = '' as $$
declare
  result jsonb;
  revision uuid;
begin
  result := public.miau_treino_register_push(actor, ep, pk, ak, workout_minute, workout_days, timezone_name);
  select p.registration_revision into strict revision from public.miau_treino_web_push p
    where p.id = (result->>'id')::uuid;
  return result || jsonb_build_object('registration_revision', revision);
end;
$$;
revoke all on function public.miau_treino_register_push_with_revision(uuid,text,text,text,integer,integer[],text) from public, anon, authenticated;
grant execute on function public.miau_treino_register_push_with_revision(uuid,text,text,text,integer,integer[],text) to service_role;

create function public.miau_treino_claim_push_with_day()
returns table(id uuid, endpoint text, p256dh text, auth_key text, workout_day date, workout_day_end timestamptz, registration_revision uuid)
language plpgsql security invoker set search_path = '' as $$
declare
  claimed record;
begin
  for claimed in select * from public.miau_treino_claim_push() loop
    return query
    select claimed.id, claimed.endpoint, claimed.p256dh, claimed.auth_key, p.last_day,
           (p.last_day + 1)::timestamp at time zone p.tz,
           p.registration_revision
    from public.miau_treino_web_push p
    where p.id = claimed.id;
  end loop;
end;
$$;

revoke all on function public.miau_treino_claim_push_with_day() from public, anon, authenticated;
grant execute on function public.miau_treino_claim_push_with_day() to service_role;
commit;
