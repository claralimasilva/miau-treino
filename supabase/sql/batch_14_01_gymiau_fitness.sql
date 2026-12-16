begin;
alter table gymiau_private.posts add column fitness_groups uuid[], add column fitness_day date;
alter table gymiau_private.posts add constraint gymiau_fitness_scope check (
  (fitness_groups is null and fitness_day is null) or
  (fitness_groups is not null and fitness_day is not null and kind='workout'
   and session_id ~ '^fitness:[0-9a-f]{64}$' and cardinality(fitness_groups) between 1 and 30));
create or replace function gymiau_private.scrub_deleted_post()
returns trigger language plpgsql set search_path='' as $fn$
begin
  if new.author_id is null then
    new.deleted_at:=coalesce(new.deleted_at,now()); new.session_id:=null; new.kind:='photo';
  end if;
  if new.deleted_at is not null then
    new.caption:=''; new.fitness_groups:=null; new.fitness_day:=null;
  end if;
  return new;
end;
$fn$;
create or replace function gymiau_private.post_action(expected_user uuid, operation text, payload jsonb)
returns jsonb language plpgsql security definer set search_path=''
as $fn$
declare
 actor uuid:=auth.uid();
 pid uuid;
 gid uuid;
 session_key text;
 media_type text;
 post_kind text;
 label text;
 p gymiau_private.posts%rowtype;
 result jsonb;
begin
 if actor is null or actor is distinct from expected_user
    or not exists(select 1 from auth.users u where u.id=actor) then
   raise exception 'Invalid actor' using errcode='42501';
 end if;
 if operation is null or jsonb_typeof(payload) is distinct from 'object'
    or octet_length(payload::text)>4096 then
   raise exception 'Invalid payload' using errcode='22023';
 end if;
 if operation='reserve' then
   pid:=(payload->>'id')::uuid;
   post_kind:=payload->>'kind';
   media_type:=payload->>'mime';
   session_key:=payload->>'session';
   label:=coalesce(payload->>'caption','');
   if pid is null or post_kind is null or post_kind not in ('photo','workout')
      or media_type is null or media_type not in ('image/jpeg','image/png')
      or (post_kind='workout') is distinct from (session_key is not null)
      or char_length(label)>500 then
     raise exception 'Invalid post' using errcode='22023';
   end if;
   if session_key like 'fitness:%' then raise exception 'Use fitness API' using errcode='22023'; end if;
   -- Serialize reservations for the same author and enforce quota even on abandoned drafts.
   perform 1 from gymiau_private.profiles where user_id=actor for update;
   if not found then raise exception 'Profile required' using errcode='42501'; end if;
   select * into p from gymiau_private.posts
     where author_id=actor and (id=pid or (session_key is not null and session_id=session_key))
     order by created_at,id limit 1 for update;
   if not found then
     if not exists(select 1 from gymiau_private.members where user_id=actor) then
       raise exception 'Join a group first' using errcode='42501';
     end if;
     if (select count(*) from gymiau_private.posts where author_id=actor
         and created_at>now()-interval '24 hours')>=20 then
       raise exception 'Daily upload limit' using errcode='22023';
     end if;
     insert into gymiau_private.posts(id,author_id,object_path,kind,session_id,mime,caption)
       values(pid,actor,actor::text||'/'||pid::text||case when media_type='image/png' then '.png' else '.jpg' end,
       post_kind,session_key,media_type,label) returning * into p;
   elsif p.kind<>post_kind or p.session_id is distinct from session_key then
     raise exception 'Conflicting post identity' using errcode='22023';
   end if;
 elsif operation in ('publish','edit','delete') then
   pid:=(payload->>'id')::uuid;
   select * into p from gymiau_private.posts where id=pid and author_id=actor for update;
   if not found then raise exception 'Post unavailable' using errcode='42501'; end if;
   if operation='delete' then
     update gymiau_private.posts set deleted_at=coalesce(deleted_at,now())
       where id=p.id returning * into p;
   elsif p.deleted_at is not null then
     raise exception 'Post deleted' using errcode='22023';
   elsif operation='edit' then
     label:=coalesce(payload->>'caption','');
     update gymiau_private.posts set caption=label where id=p.id returning * into p;
   elsif p.published_at is null then
     if p.fitness_groups is not null then raise exception 'Use fitness API' using errcode='42501'; end if;
     if p.created_at<=now()-interval '24 hours' then
       raise exception 'Draft expired' using errcode='22023';
     end if;
     if not exists(select 1 from storage.objects o where o.bucket_id='gymiau-posts' and o.name=p.object_path)
        or not exists(select 1 from storage.objects o where o.bucket_id='gymiau-posts' and o.name=p.archive_path) then
       raise exception 'Upload missing' using errcode='22023';
     end if;
     insert into gymiau_private.post_groups(post_id,group_id)
       select p.id,m.group_id from gymiau_private.members m where m.user_id=actor
       on conflict do nothing;
     if not found then raise exception 'Join a group first' using errcode='42501'; end if;
     update gymiau_private.posts set published_at=now() where id=p.id returning * into p;
   end if;
 elsif operation='mine' then
   return jsonb_build_object('posts',coalesce((
     select jsonb_agg(to_jsonb(q) order by coalesce(q.published_at,q.created_at) desc,q.id desc) from (
       select post.id,case when post.archived_at is null then post.object_path else post.archive_path end as object_path,post.caption,post.kind,post.published_at,post.created_at,
         exists(select 1 from storage.objects o where o.bucket_id='gymiau-posts' and o.name=case when post.archived_at is null then post.object_path else post.archive_path end)
         and exists(select 1 from storage.objects o where o.bucket_id='gymiau-posts' and o.name=post.archive_path) as uploaded
       from gymiau_private.posts post
       where post.author_id=actor and post.deleted_at is null
       order by coalesce(post.published_at,post.created_at) desc,post.id desc
       limit 20 offset greatest(0,least(coalesce((payload->>'offset')::int,0),100000))
     ) q),'[]'::jsonb));
 elsif operation='feed' then
   gid:=(payload->>'group')::uuid;
   if not exists(select 1 from gymiau_private.members where group_id=gid and user_id=actor) then
     raise exception 'Group unavailable' using errcode='42501';
   end if;
   return jsonb_build_object('posts',coalesce((
     select jsonb_agg(to_jsonb(q) order by q.published_at desc,q.id desc) from (
       select post.id,case when post.archived_at is null then post.object_path else post.archive_path end as object_path,post.caption,post.kind,post.published_at,
         a.display_name as author_name,post.author_id=actor as mine
       from gymiau_private.posts post
       join gymiau_private.post_groups pg on pg.post_id=post.id
       join gymiau_private.profiles a on a.user_id=post.author_id
       where pg.group_id=gid and post.published_at is not null and post.deleted_at is null
       order by post.published_at desc,post.id desc limit 30
     ) q),'[]'::jsonb));
 else
   raise exception 'Invalid operation' using errcode='22023';
 end if;
 select jsonb_build_object('id',p.id,'path',p.object_path,'archive_path',p.archive_path,'mime',p.mime,
    'published',p.published_at is not null,'deleted',p.deleted_at is not null,
    'groups',(select count(*) from gymiau_private.post_groups pg where pg.post_id=p.id)) into result;
 return result;
end;
$fn$;
revoke all on function gymiau_private.post_action(uuid,text,jsonb) from public,anon,authenticated;
grant execute on function gymiau_private.post_action(uuid,text,jsonb) to authenticated;

create function gymiau_private.fitness_action(expected_user uuid, operation text, payload jsonb)
returns jsonb language plpgsql security definer set search_path='' as $fn$
declare
 actor uuid:=auth.uid(); pid uuid; session_key text; occurred timestamptz;
 selected uuid[]; permitted uuid[]; p gymiau_private.posts%rowtype;
begin
 if actor is null or actor is distinct from expected_user
    or not exists(select 1 from auth.users where id=actor) then
   raise exception 'Invalid actor' using errcode='42501';
 end if;
 if operation is null or jsonb_typeof(payload) is distinct from 'object'
    or octet_length(payload::text)>4096 then raise exception 'Invalid payload' using errcode='22023'; end if;
 pid:=(payload->>'id')::uuid;
 if pid is null then raise exception 'Invalid id' using errcode='22023'; end if;
 if operation='reserve' then
   session_key:=payload->>'session'; occurred:=(payload->>'started_at')::timestamptz;
   if session_key is null or session_key !~ '^fitness:[0-9a-f]{64}$'
      or occurred is null or occurred>now() or occurred<now()-interval '7 days'
      or jsonb_typeof(payload->'groups') is distinct from 'array' then
     raise exception 'Invalid fitness session' using errcode='22023';
   end if;
   select array_agg(distinct x::uuid order by x::uuid) into selected from jsonb_array_elements_text(payload->'groups') x;
   if coalesce(cardinality(selected),0) not between 1 and 30 or array_position(selected,null) is not null
      or cardinality(selected)<>jsonb_array_length(payload->'groups') then
     raise exception 'Invalid destinations' using errcode='22023';
   end if;
   perform 1 from gymiau_private.profiles where user_id=actor for update;
   if not found then raise exception 'Profile required' using errcode='42501'; end if;
   select * into p from gymiau_private.posts where author_id=actor and session_id=session_key for update;
   if not found then
     select array_agg(m.group_id order by m.group_id) into permitted from gymiau_private.members m
       where m.user_id=actor and m.group_id=any(selected) and m.joined_at<=occurred;
     if permitted is distinct from selected then raise exception 'Group unavailable at activity date' using errcode='42501'; end if;
     if (select count(*) from gymiau_private.posts where author_id=actor and created_at>now()-interval '24 hours')>=20 then
       raise exception 'Daily upload limit' using errcode='22023';
     end if;
     insert into gymiau_private.posts(id,author_id,object_path,kind,session_id,mime,caption,fitness_groups,fitness_day)
     values(pid,actor,actor::text||'/'||pid::text||'.png','workout',session_key,'image/png',
       'Check-in importado do Samsung Health. Não verificado de forma independente.',selected,
       (occurred at time zone 'America/Fortaleza')::date) returning * into p;
   elsif p.deleted_at is null and (p.fitness_groups is null or
     (p.published_at is null and p.fitness_groups is distinct from selected)) then
     raise exception 'Conflicting destinations' using errcode='22023';
   end if;
 elsif operation='publish' then
   select * into p from gymiau_private.posts where id=pid and author_id=actor for update;
   if not found or p.fitness_groups is null or p.deleted_at is not null then raise exception 'Fitness draft unavailable' using errcode='42501'; end if;
   if p.published_at is null then
     if p.created_at<=now()-interval '24 hours' then raise exception 'Draft expired' using errcode='22023'; end if;
     perform 1 from gymiau_private.members m where m.user_id=actor and m.group_id=any(p.fitness_groups) and m.joined_at<=p.created_at for share;
     select array_agg(m.group_id order by m.group_id) into permitted from gymiau_private.members m
       where m.user_id=actor and m.group_id=any(p.fitness_groups) and m.joined_at<=p.created_at;
     if permitted is distinct from p.fitness_groups then raise exception 'Destinations changed' using errcode='42501'; end if;
     if not exists(select 1 from storage.objects where bucket_id='gymiau-posts' and name=p.object_path)
       or not exists(select 1 from storage.objects where bucket_id='gymiau-posts' and name=p.archive_path) then
       raise exception 'Upload missing' using errcode='22023';
     end if;
     insert into gymiau_private.post_groups(post_id,group_id) select p.id,x from unnest(p.fitness_groups) x;
     update gymiau_private.posts set published_at=now() where id=p.id returning * into p;
   end if;
 else raise exception 'Invalid operation' using errcode='22023'; end if;
 return jsonb_build_object('id',p.id,'path',p.object_path,'archive_path',p.archive_path,'mime',p.mime,
   'published',p.published_at is not null,'deleted',p.deleted_at is not null,
   'groups',(select count(*) from gymiau_private.post_groups where post_id=p.id));
end;
$fn$;
revoke all on function gymiau_private.fitness_action(uuid,text,jsonb) from public,anon,authenticated;
grant execute on function gymiau_private.fitness_action(uuid,text,jsonb) to authenticated;
create function public.gymiau_fitness_action(expected_user uuid,operation text,payload jsonb)
returns jsonb language sql security invoker set search_path=''
as $fn$ select gymiau_private.fitness_action(expected_user,operation,payload); $fn$;
revoke all on function public.gymiau_fitness_action(uuid,text,jsonb) from public,anon,authenticated;
grant execute on function public.gymiau_fitness_action(uuid,text,jsonb) to authenticated;
create or replace function gymiau_private.group_ranking(expected_user uuid,group_id uuid,period text)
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
     select p.author_id,count(distinct coalesce(p.fitness_day,(p.published_at at time zone 'America/Fortaleza')::date))::int as days
     from gymiau_private.post_groups pg
     join gymiau_private.posts p on p.id=pg.post_id
     join gymiau_private.members m on m.group_id=pg.group_id and m.user_id=p.author_id
     where pg.group_id=group_ranking.group_id
       and p.deleted_at is null and p.published_at is not null
       and p.published_at<=now() and (start_day is null or coalesce(p.fitness_day,(p.published_at at time zone 'America/Fortaleza')::date)>=start_day)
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

commit;
