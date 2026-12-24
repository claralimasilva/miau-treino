-- Candidate for review. Apply before deploying the updated reminder function.
-- Keep the original claim RPC and its limits. The nested call holds the row
-- locks until this transaction ends, so the returned date belongs to this claim.
begin;
create function public.miau_treino_claim_push_with_day()
returns table(id uuid, endpoint text, p256dh text, auth_key text, workout_day date, workout_day_end timestamptz)
language plpgsql security invoker set search_path = '' as $$
declare
  claimed record;
begin
  for claimed in select * from public.miau_treino_claim_push() loop
    return query
    select claimed.id, claimed.endpoint, claimed.p256dh, claimed.auth_key, p.last_day,
           (p.last_day + 1)::timestamp at time zone p.tz
    from public.miau_treino_web_push p
    where p.id = claimed.id;
  end loop;
end;
$$;

revoke all on function public.miau_treino_claim_push_with_day() from public, anon, authenticated;
grant execute on function public.miau_treino_claim_push_with_day() to service_role;
commit;
