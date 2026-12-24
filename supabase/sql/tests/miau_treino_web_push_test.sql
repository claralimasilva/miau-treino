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
begin
  if has_table_privilege('authenticated','public.miau_treino_web_push','SELECT') or
     has_table_privilege('anon','public.miau_treino_web_push','INSERT') or
     has_function_privilege('authenticated','public.miau_treino_claim_push()','EXECUTE') or
     has_function_privilege('authenticated','public.miau_treino_claim_push_with_day()','EXECUTE') or
     has_function_privilege('anon','public.miau_treino_claim_push_with_day()','EXECUTE') or
     not has_function_privilege('service_role','public.miau_treino_claim_push_with_day()','EXECUTE') or
     has_function_privilege('anon','public.miau_treino_register_push(uuid,text,text,text,integer,integer[],text)','EXECUTE') then
    raise exception 'unexpected browser privileges';
  end if;
  result := public.miau_treino_register_push(a, ep, repeat('A',87), repeat('B',22), minute_now, array[day_now], 'America/Fortaleza');
  if result->>'id' is null then raise exception 'registration failed'; end if;
  begin
    perform public.miau_treino_register_push(b, ep, repeat('A',87), repeat('B',22), minute_now, array[day_now], 'America/Fortaleza');
    raise exception 'cross-account endpoint takeover';
  exception when insufficient_privilege then null;
  end;
  if (select count(*) from public.miau_treino_claim_push_with_day() j
      where j.id = (result->>'id')::uuid and j.workout_day = local_time::date) <> 1 then
    raise exception 'due reminder missing';
  end if;
  if (select count(*) from public.miau_treino_claim_push_with_day()) <> 0 then
    raise exception 'duplicate reminder';
  end if;
  update public.miau_treino_web_push set expires_at = now() - interval '1 second';
  perform public.miau_treino_claim_push();
  if exists (select 1 from public.miau_treino_web_push) then raise exception 'expired device retained'; end if;
end $$;
rollback;
