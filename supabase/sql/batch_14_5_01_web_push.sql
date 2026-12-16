-- Miau Treino only. No client grants; Edge Function authenticates the actor.
begin;
create table public.miau_treino_web_push (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users(id) on delete cascade,
  endpoint text not null unique check (length(endpoint) between 20 and 2048),
  p256dh text not null check (p256dh ~ '^[A-Za-z0-9_-]{87}$'),
  auth_key text not null check (auth_key ~ '^[A-Za-z0-9_-]{22}$'),
  minute integer not null check (minute between 0 and 1439),
  days integer[] not null check (cardinality(days) between 1 and 7 and days <@ array[1,2,3,4,5,6,7]),
  tz text not null check (length(tz) between 1 and 100),
  expires_at timestamptz not null default (now() + interval '30 days'),
  last_day date
);
alter table public.miau_treino_web_push enable row level security;
revoke all on public.miau_treino_web_push from public, anon, authenticated;
grant select, insert, update, delete on public.miau_treino_web_push to service_role;
create index miau_treino_web_push_user on public.miau_treino_web_push(user_id);
create index miau_treino_web_push_expiry on public.miau_treino_web_push(expires_at);

create function public.miau_treino_register_push(
  actor uuid, ep text, pk text, ak text, workout_minute integer,
  workout_days integer[], timezone_name text
) returns jsonb language plpgsql security invoker set search_path = '' as $$
declare
  result jsonb;
begin
  if actor is null or not exists (
    select 1 from pg_catalog.pg_timezone_names where name = timezone_name
  ) then
    raise exception 'invalid subscription' using errcode = '22023';
  end if;
  -- Serialize the per-account device quota.
  perform pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended(actor::text, 1415));
  delete from public.miau_treino_web_push where user_id = actor and expires_at <= now();
  if not exists (
    select 1 from public.miau_treino_web_push where user_id = actor and endpoint = ep
  ) and (select count(*) from public.miau_treino_web_push where user_id = actor) >= 5 then
    raise exception 'device limit' using errcode = '22023';
  end if;
  insert into public.miau_treino_web_push as p
    (user_id, endpoint, p256dh, auth_key, minute, days, tz)
    values (actor, ep, pk, ak, workout_minute, workout_days, timezone_name)
    on conflict (endpoint) do update set
      p256dh = excluded.p256dh, auth_key = excluded.auth_key,
      minute = excluded.minute, days = excluded.days, tz = excluded.tz,
      expires_at = now() + interval '30 days'
    where p.user_id = actor
    returning jsonb_build_object('id', p.id, 'expires', p.expires_at) into result;
  if result is null then
    raise exception 'endpoint unavailable' using errcode = '42501';
  end if;
  return result;
end;
$$;

-- Claim each local workout date at most once, even with concurrent cron runs.
-- A 10-minute window tolerates a delayed 5-minute invocation, including midnight.
-- Claim-before-send favors no duplicate reminders over retrying ambiguous sends.
create function public.miau_treino_claim_push()
returns table(id uuid, endpoint text, p256dh text, auth_key text)
language plpgsql security invoker set search_path = '' as $$
begin
  delete from public.miau_treino_web_push p where p.expires_at <= now();
  return query
  with due as (
    select p.id, day_choice.workout_day
    from public.miau_treino_web_push p
    cross join lateral (select (now() + interval '1 hour') at time zone p.tz as local_time) t
    cross join lateral (
      select candidate.workout_day
      from (values (t.local_time::date), (t.local_time::date - 1)) candidate(workout_day)
      where extract(isodow from candidate.workout_day)::integer = any(p.days)
        and t.local_time >= candidate.workout_day + make_interval(mins => p.minute)
        and t.local_time < candidate.workout_day + make_interval(mins => p.minute + 10)
        and p.last_day is distinct from candidate.workout_day
      limit 1
    ) day_choice
    where p.expires_at > now()
    order by p.id
    limit 40
    for update of p skip locked
  )
  update public.miau_treino_web_push p set last_day = due.workout_day
  from due where p.id = due.id
  returning p.id, p.endpoint, p.p256dh, p.auth_key;
end;
$$;

revoke all on function public.miau_treino_register_push(uuid,text,text,text,integer,integer[],text) from public, anon, authenticated;
revoke all on function public.miau_treino_claim_push() from public, anon, authenticated;
grant execute on function public.miau_treino_register_push(uuid,text,text,text,integer,integer[],text) to service_role;
grant execute on function public.miau_treino_claim_push() to service_role;
commit;
