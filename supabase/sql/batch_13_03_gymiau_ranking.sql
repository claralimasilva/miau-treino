-- One declared check-in day per current participant; server calendar in Fortaleza.
begin;
create function gymiau_private.group_ranking(expected_user uuid,group_id uuid,period text)
returns jsonb language plpgsql stable security definer set search_path=''
as $fn$
declare actor uuid:=auth.uid();
  local_now timestamp:=now() at time zone 'America/Fortaleza';
  start_day date; start_at timestamptz;
begin
 if actor is null or actor is distinct from expected_user
   or not exists(select 1 from auth.users u where u.id=actor)
   or not exists(select 1 from gymiau_private.members m
     where m.group_id=group_ranking.group_id and m.user_id=actor) then
   raise exception 'Group unavailable' using errcode='42501';
 end if;
 case period
   when 'week' then start_day:=date_trunc('week',local_now)::date;
   when 'month' then start_day:=date_trunc('month',local_now)::date;
   when 'year' then start_day:=date_trunc('year',local_now)::date;
   when 'all' then start_day:=null;
   else raise exception 'Invalid ranking period' using errcode='22023';
 end case;
 start_at:=start_day::timestamp at time zone 'America/Fortaleza';
 return jsonb_build_object('period',period,'timezone','America/Fortaleza',
   'start_date',start_day,'end_date',local_now::date,'rows',coalesce((
   with activity as (
     select p.author_id,count(distinct (p.published_at at time zone 'America/Fortaleza')::date)::int as days
     from gymiau_private.post_groups pg
     join gymiau_private.posts p on p.id=pg.post_id
     join gymiau_private.members m on m.group_id=pg.group_id and m.user_id=p.author_id
     where pg.group_id=group_ranking.group_id
       and p.deleted_at is null and p.published_at is not null
       and p.published_at<=now() and (start_at is null or p.published_at>=start_at)
     group by p.author_id
   ), scores as (
     select m.user_id, a.display_name as name,coalesce(d.days,0) as days,
       m.user_id=actor as mine
     from gymiau_private.members m
     join gymiau_private.profiles a on a.user_id=m.user_id
     join auth.users u on u.id=m.user_id
     left join activity d on d.author_id=m.user_id
     where m.group_id=group_ranking.group_id
   ), ranked as (
     select user_id,name,days,mine,rank() over(order by days desc)::int as position
     from scores
   )
   select jsonb_agg(jsonb_build_object('name',name,'days',days,'mine',mine,
     'position',position) order by position,lower(name),user_id) from ranked
 ),'[]'::jsonb));
end;
$fn$;
revoke all on function gymiau_private.group_ranking(uuid,uuid,text) from public,anon,authenticated;
grant execute on function gymiau_private.group_ranking(uuid,uuid,text) to authenticated;
create function public.gymiau_group_ranking(expected_user uuid,group_id uuid,period text)
returns jsonb language sql stable security invoker set search_path=''
as $fn$ select gymiau_private.group_ranking(expected_user,group_id,period); $fn$;
revoke all on function public.gymiau_group_ranking(uuid,uuid,text) from public,anon,authenticated;
grant execute on function public.gymiau_group_ranking(uuid,uuid,text) to authenticated;
commit;
