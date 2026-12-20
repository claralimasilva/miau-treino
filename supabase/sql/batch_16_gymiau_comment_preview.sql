-- Rollback: restore the two original function definitions from batch_18_01 only;
-- then drop reactions.page_cursor (which drops its index). Never rerun CREATE TABLE.
begin;
-- The client calls its cursor field before_user; keep the shape but never return an auth UUID.
alter table gymiau_private.reactions
  add column page_cursor uuid not null default pg_catalog.gen_random_uuid();
create unique index gymiau_reactions_page_idx
  on gymiau_private.reactions(post_id,group_id,updated_at desc,page_cursor desc);
create or replace function gymiau_private.interaction_summary(actor uuid,gid uuid,pid uuid)
returns jsonb language sql stable set search_path=''
as $fn$
  select jsonb_build_object(
    'reactions',coalesce((select jsonb_object_agg(q.reaction,q.total)
      from (select r.reaction,count(*) as total from gymiau_private.reactions r
        where r.post_id=pid and r.group_id=gid group by r.reaction) q),'{}'::jsonb),
    'my_reaction',(select r.reaction from gymiau_private.reactions r
      where r.post_id=pid and r.group_id=gid and r.user_id=actor),
    'comment_count',(select count(*) from gymiau_private.comments c
      where c.post_id=pid and c.group_id=gid and c.deleted_at is null),
    'recent_comments',coalesce((
      select jsonb_agg(to_jsonb(q) order by q.created_at desc,q.id desc)
      from (
        select c.id,c.body,c.created_at,p.display_name as author_name
        from gymiau_private.comments c
        join gymiau_private.profiles p on p.user_id=c.user_id
        where c.post_id=pid and c.group_id=gid and c.deleted_at is null
        order by c.created_at desc,c.id desc limit 3
      ) q
    ),'[]'::jsonb));
$fn$;

create or replace function gymiau_private.post_interaction(expected_user uuid, group_id uuid, post_id uuid,
  operation text, payload jsonb default '{}'::jsonb)
returns jsonb language plpgsql security definer set search_path=''
as $fn$
declare
  actor uuid:=auth.uid();
  gid uuid:=group_id;
  pid uuid:=post_id;
  cid uuid;
  label text;
  choice text;
  cursor_time timestamptz;
  cursor_id uuid;
  owner boolean;
  rate gymiau_private.interaction_rate%rowtype;
  result jsonb;
begin
  if actor is null or actor is distinct from expected_user
    or not miau_oauth_private.app_allowed('miau-treino')
    or not exists(select 1 from auth.users u where u.id=actor)
    or not exists(select 1 from gymiau_private.members m where m.group_id=gid and m.user_id=actor)
    or not exists(select 1 from gymiau_private.post_groups pg
      join gymiau_private.posts p on p.id=pg.post_id
      where pg.group_id=gid and pg.post_id=pid and p.deleted_at is null and p.published_at is not null)
  then raise exception 'Publication unavailable' using errcode='42501'; end if;
  if operation is null or jsonb_typeof(payload) is distinct from 'object'
    or octet_length(payload::text)>4096
    or operation not in ('summary','list','reaction_list','react','comment','edit','delete')
  then raise exception 'Invalid interaction' using errcode='22023'; end if;

  if operation='summary' then
    return gymiau_private.interaction_summary(actor,gid,pid);
  elsif operation='reaction_list' then
    cursor_time:=(payload->>'before_time')::timestamptz;
    cursor_id:=(payload->>'before_user')::uuid;
    if (cursor_time is null)<>(cursor_id is null) then
      raise exception 'Invalid cursor' using errcode='22023';
    end if;
    with limited as (
      select r.updated_at,r.page_cursor,r.reaction,p.display_name as author_name
      from gymiau_private.reactions r
      join gymiau_private.profiles p on p.user_id=r.user_id
      where r.post_id=pid and r.group_id=gid
        and (cursor_time is null or (r.updated_at,r.page_cursor)<(cursor_time,cursor_id))
      order by r.updated_at desc,r.page_cursor desc limit 21
    ), numbered as (
      select *,row_number() over (order by updated_at desc,page_cursor desc) as n
      from limited
    )
    select jsonb_build_object(
      'reactors',coalesce(jsonb_agg(
        jsonb_build_object('author_name',author_name,'reaction',reaction,'updated_at',updated_at)
        order by n) filter (where n<=20),'[]'::jsonb),
      'next_cursor',case when count(*)>20 then
        (jsonb_agg(jsonb_build_object('before_time',updated_at,'before_user',page_cursor))
          filter (where n=20))->0
      else null end)
    into result from numbered;
    return result;
  elsif operation='list' then
    if payload->>'order'='asc' then
      cursor_time:=(payload->>'after_time')::timestamptz;
      cursor_id:=(payload->>'after_id')::uuid;
      if (cursor_time is null)<>(cursor_id is null) then
        raise exception 'Invalid cursor' using errcode='22023';
      end if;
      select coalesce(jsonb_agg(to_jsonb(q) order by q.created_at asc,q.id asc),'[]'::jsonb)
        into result from (
          select c.id,c.body,c.created_at,c.edited_at,p.display_name as author_name,
            replace(encode(p.avatar,'base64'),chr(10),'') as author_avatar,
            c.user_id=actor as mine
          from gymiau_private.comments c join gymiau_private.profiles p on p.user_id=c.user_id
          where c.post_id=pid and c.group_id=gid and c.deleted_at is null
            and (cursor_time is null or (c.created_at,c.id)>(cursor_time,cursor_id))
          order by c.created_at asc,c.id asc limit 20
        ) q;
    else
      cursor_time:=(payload->>'before_time')::timestamptz;
      cursor_id:=(payload->>'before_id')::uuid;
      if (cursor_time is null)<>(cursor_id is null) then
        raise exception 'Invalid cursor' using errcode='22023';
      end if;
      select coalesce(jsonb_agg(to_jsonb(q) order by q.created_at desc,q.id desc),'[]'::jsonb)
        into result from (
          select c.id,c.body,c.created_at,c.edited_at,p.display_name as author_name,
            replace(encode(p.avatar,'base64'),chr(10),'') as author_avatar,
            c.user_id=actor as mine
          from gymiau_private.comments c join gymiau_private.profiles p on p.user_id=c.user_id
          where c.post_id=pid and c.group_id=gid and c.deleted_at is null
            and (cursor_time is null or (c.created_at,c.id)<(cursor_time,cursor_id))
          order by c.created_at desc,c.id desc limit 20
        ) q;
    end if;
    return gymiau_private.interaction_summary(actor,gid,pid)||jsonb_build_object('comments',result,
      'comment_order',case when payload->>'order'='asc' then 'asc' else 'desc' end);
  end if;

  -- Serialize writes per actor and verify membership/post again under row locks.
  perform 1 from gymiau_private.members m where m.group_id=gid and m.user_id=actor for key share;
  if not found then raise exception 'Group unavailable' using errcode='42501'; end if;
  perform 1 from gymiau_private.post_groups pg where pg.post_id=pid and pg.group_id=gid for key share;
  if not found then raise exception 'Publication unavailable' using errcode='42501'; end if;

  if operation in ('comment','edit','delete') then
    cid:=(payload->>'id')::uuid;
    if cid is null then raise exception 'Invalid comment' using errcode='22023'; end if;
  end if;
  if operation in ('comment','edit') then
    label:=btrim(payload->>'body');
    if label is null or char_length(label) not between 1 and 500 then
      raise exception 'Invalid comment' using errcode='22023'; end if;
  end if;
  if operation='react' then
    choice:=payload->>'reaction';
    if choice is not null and choice not in ('like','love','strength','celebrate','funny','impressed')
      then raise exception 'Invalid reaction' using errcode='22023'; end if;
  end if;

  insert into gymiau_private.interaction_rate(user_id) values(actor) on conflict do nothing;
  select * into rate from gymiau_private.interaction_rate where user_id=actor for update;
  if rate.started_at <= now()-interval '1 minute' then
    rate.started_at:=now(); rate.writes:=0; rate.comments:=0;
  end if;
  -- A repeated comment request with the same UUID never changes its body or resurrects a tombstone.
  if operation='comment' and exists(select 1 from gymiau_private.comments c where c.id=cid) then
    if not exists(select 1 from gymiau_private.comments c
      where c.id=cid and c.user_id=actor and c.group_id=gid and c.post_id=pid)
      then raise exception 'Invalid comment' using errcode='42501'; end if;
    return gymiau_private.interaction_summary(actor,gid,pid);
  end if;
  if rate.writes>=30 or (operation='comment' and rate.comments>=8) then
    raise exception 'Interaction rate limit' using errcode='22023';
  end if;
  update gymiau_private.interaction_rate set started_at=rate.started_at,
    writes=rate.writes+1,comments=rate.comments+case when operation='comment' then 1 else 0 end
    where user_id=actor;

  if operation='react' then
    if choice is null then
      delete from gymiau_private.reactions r where r.post_id=pid and r.group_id=gid and r.user_id=actor;
    else
      insert into gymiau_private.reactions(post_id,group_id,user_id,reaction) values(pid,gid,actor,choice)
      on conflict on constraint reactions_pkey do update set reaction=excluded.reaction,updated_at=now();
    end if;
  elsif operation='comment' then
    insert into gymiau_private.comments(id,post_id,group_id,user_id,body) values(cid,pid,gid,actor,label);
  elsif operation='edit' then
    update gymiau_private.comments c set body=label,edited_at=now()
      where c.id=cid and c.post_id=pid and c.group_id=gid and c.user_id=actor and c.deleted_at is null;
    if not found then raise exception 'Comment unavailable' using errcode='42501'; end if;
  else
    select g.owner_id=actor into owner from gymiau_private.groups g where g.id=gid;
    update gymiau_private.comments c set body='',deleted_at=coalesce(c.deleted_at,now())
      where c.id=cid and c.post_id=pid and c.group_id=gid and (c.user_id=actor or owner);
    if not found then raise exception 'Comment unavailable' using errcode='42501'; end if;
  end if;
  return gymiau_private.interaction_summary(actor,gid,pid);
end;
$fn$;
commit;
