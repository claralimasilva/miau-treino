begin;
do $$
declare
  a uuid := '00000000-0000-0000-0000-000000000001';
  b uuid := '00000000-0000-0000-0000-000000000002';
  ep text := 'https://web.push.apple.com/test-device';
  local_time timestamp := (now() + interval '1 hour') at time zone 'America/Fortaleza';
  minute_now integer := extract(hour from local_time)::int * 60 + extract(minute from local_time)::int;
  day_now integer := extract(isodow from local_time)::int;
  result jsonb;
  first_revision uuid;
begin
  if has_table_privilege('authenticated','public.miau_treino_web_push','SELECT') or
     has_table_privilege('anon','public.miau_treino_web_push','INSERT') or
     has_function_privilege('authenticated','public.miau_treino_claim_push()','EXECUTE') or
     has_function_privilege('authenticated','public.miau_treino_claim_push_with_day()','EXECUTE') or
     has_function_privilege('anon','public.miau_treino_claim_push_with_day()','EXECUTE') or
     not has_function_privilege('service_role','public.miau_treino_claim_push_with_day()','EXECUTE') or
     has_function_privilege('authenticated','public.miau_treino_register_push_with_revision(uuid,text,text,text,integer,integer[],text)','EXECUTE') or
     not has_function_privilege('service_role','public.miau_treino_register_push_with_revision(uuid,text,text,text,integer,integer[],text)','EXECUTE') or
     has_function_privilege('anon','public.miau_treino_register_push(uuid,text,text,text,integer,integer[],text)','EXECUTE') then
    raise exception 'unexpected browser privileges';
  end if;
  result := public.miau_treino_register_push_with_revision(a, ep, repeat('A',87), repeat('B',22), minute_now, array[day_now], 'America/Fortaleza');
  if result->>'id' is null or result->>'registration_revision' is null then raise exception 'registration failed'; end if;
  first_revision := (result->>'registration_revision')::uuid;
  result := public.miau_treino_register_push_with_revision(a, ep, repeat('A',87), repeat('B',22), minute_now, array[day_now], 'America/Fortaleza');
  if (result->>'registration_revision')::uuid = first_revision then raise exception 'same-transaction identical registration did not rotate'; end if;
  begin
    perform public.miau_treino_register_push(b, ep, repeat('A',87), repeat('B',22), minute_now, array[day_now], 'America/Fortaleza');
    raise exception 'cross-account endpoint takeover';
  exception when insufficient_privilege then null;
  end;
  if (select count(*) from public.miau_treino_claim_push_with_day() j
      where j.id = (result->>'id')::uuid and j.workout_day = local_time::date
        and j.workout_day_end = (local_time::date + 1)::timestamp at time zone 'America/Fortaleza'
        and j.registration_revision = (result->>'registration_revision')::uuid) <> 1 then
    raise exception 'due reminder missing';
  end if;
  if (select registration_revision from public.miau_treino_web_push where id=(result->>'id')::uuid) is distinct from (result->>'registration_revision')::uuid then raise exception 'claim unexpectedly rotated revision'; end if;
  -- A civil date can have 23 or 25 hours. The end of day is always
  -- the next local midnight in the registration's timezone.
  if ((date '2026-03-09')::timestamp at time zone 'America/New_York') -
     ((date '2026-03-08')::timestamp at time zone 'America/New_York') <> interval '23 hours'
     or ((date '2026-11-02')::timestamp at time zone 'America/New_York') -
     ((date '2026-11-01')::timestamp at time zone 'America/New_York') <> interval '25 hours' then
    raise exception 'incorrect DST civil day';
  end if;
  if (select count(*) from public.miau_treino_claim_push_with_day()) <> 0 then
    raise exception 'duplicate reminder';
  end if;
  update public.miau_treino_web_push set expires_at = now() - interval '1 second';
  perform public.miau_treino_claim_push();
  if exists (select 1 from public.miau_treino_web_push) then raise exception 'expired device retained'; end if;
end $$;
rollback;
