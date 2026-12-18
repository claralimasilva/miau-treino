-- Gymiau in-app inbox. Register forward from deployment; no previews are backfilled.
begin;

create table gymiau_private.notices (
  id uuid primary key default pg_catalog.gen_random_uuid(),
  recipient_id uuid not null references auth.users(id) on delete cascade,
  actor_id uuid not null references auth.users(id) on delete cascade,
  post_id uuid not null references gymiau_private.posts(id) on delete cascade,
  kind text not null check (kind in ('comment','reaction','post')),
  -- Comment ID, reaction group ID, or post ID respectively.
  source_id uuid not null,
  created_at timestamptz not null default pg_catalog.clock_timestamp(),
  read_at timestamptz,
  check (recipient_id <> actor_id),
  unique (recipient_id,kind,post_id,actor_id,source_id),
  unique (id,recipient_id,post_id)
);
create index gymiau_notices_inbox_idx
  on gymiau_private.notices(recipient_id,created_at desc,id desc);
create index gymiau_notices_post_idx on gymiau_private.notices(post_id);
create index gymiau_notices_actor_idx on gymiau_private.notices(actor_id);
alter table gymiau_private.notices enable row level security;
revoke all on gymiau_private.notices from public,anon,authenticated;

-- Retain only the groups through which this recipient was eligible at event time.
-- Removing a membership permanently removes that audience link, even after rejoin.
create table gymiau_private.notice_targets (
  notice_id uuid not null,
  recipient_id uuid not null,
  post_id uuid not null,
  group_id uuid not null,
  primary key (notice_id,group_id),
  foreign key (notice_id,recipient_id,post_id)
    references gymiau_private.notices(id,recipient_id,post_id) on delete cascade,
  foreign key (group_id,recipient_id)
    references gymiau_private.members(group_id,user_id) on delete cascade,
  foreign key (post_id,group_id)
    references gymiau_private.post_groups(post_id,group_id) on delete cascade
);
create index gymiau_notice_targets_members_idx
  on gymiau_private.notice_targets(group_id,recipient_id);
create index gymiau_notice_targets_posts_idx
  on gymiau_private.notice_targets(post_id,group_id);
alter table gymiau_private.notice_targets enable row level security;
revoke all on gymiau_private.notice_targets from public,anon,authenticated;

create function gymiau_private.capture_post_notice()
returns trigger language plpgsql set search_path=''
as $fn$
begin
  if new.author_id is null or auth.uid() is distinct from new.author_id then
    return new;
  end if;
  with audience as materialized (
    select m.user_id,pg.group_id
    from gymiau_private.post_groups pg
    join gymiau_private.members m on m.group_id=pg.group_id
    where pg.post_id=new.id and m.user_id<>new.author_id
    order by m.user_id,m.group_id for key share of m
  ), added as (
    insert into gymiau_private.notices(recipient_id,actor_id,post_id,kind,source_id)
    select distinct a.user_id,new.author_id,new.id,'post',new.id from audience a
    on conflict (recipient_id,kind,post_id,actor_id,source_id) do nothing
    returning id,recipient_id,post_id
  )
  insert into gymiau_private.notice_targets(notice_id,recipient_id,post_id,group_id)
  select n.id,n.recipient_id,n.post_id,a.group_id
  from added n join audience a on a.user_id=n.recipient_id;
  return new;
end;
$fn$;
revoke all on function gymiau_private.capture_post_notice() from public,anon,authenticated;
create trigger gymiau_capture_post_notice
after update of published_at on gymiau_private.posts
for each row
when (old.published_at is null and new.published_at is not null and new.deleted_at is null)
execute function gymiau_private.capture_post_notice();

create function gymiau_private.capture_interaction_notice()
returns trigger language plpgsql set search_path=''
as $fn$
declare
  notice_kind text;
  source uuid;
begin
  if auth.uid() is distinct from new.user_id then
    return new;
  end if;
  if tg_table_name='comments' then
    if new.deleted_at is not null then
      return new;
    end if;
    notice_kind:='comment';
    source:=new.id;
  else
    notice_kind:='reaction';
    source:=new.group_id;
  end if;
  with added as (
    insert into gymiau_private.notices(recipient_id,actor_id,post_id,kind,source_id)
    select p.author_id,new.user_id,p.id,notice_kind,source
    from gymiau_private.posts p
    join gymiau_private.members m on m.group_id=new.group_id and m.user_id=p.author_id
    where p.id=new.post_id and p.author_id<>new.user_id
      and p.deleted_at is null and p.published_at is not null
    for key share of m
    on conflict (recipient_id,kind,post_id,actor_id,source_id) do nothing
    returning id,recipient_id,post_id
  )
  insert into gymiau_private.notice_targets(notice_id,recipient_id,post_id,group_id)
  select n.id,n.recipient_id,n.post_id,new.group_id from added n;
  return new;
end;
$fn$;
revoke all on function gymiau_private.capture_interaction_notice() from public,anon,authenticated;
create trigger gymiau_capture_comment_notice
after insert on gymiau_private.comments for each row
execute function gymiau_private.capture_interaction_notice();
create trigger gymiau_capture_reaction_notice
after insert on gymiau_private.reactions for each row
execute function gymiau_private.capture_interaction_notice();

-- A target is present only while the recipient remains a member and the post
-- still belongs to that group. Suppress deleted comments and withdrawn reactions.
create function gymiau_private.notice_visible_group(n gymiau_private.notices)
returns uuid language sql stable set search_path=''
as $fn$
  select t.group_id
  from gymiau_private.notice_targets t
  join gymiau_private.posts p on p.id=t.post_id
  join gymiau_private.profiles actor on actor.user_id=n.actor_id
  where t.notice_id=n.id and t.recipient_id=n.recipient_id
    and p.deleted_at is null and p.published_at is not null
    and (
      n.kind='post'
      or (n.kind='comment' and exists (
        select 1 from gymiau_private.comments c where c.id=n.source_id
          and c.group_id=t.group_id and c.post_id=t.post_id and c.deleted_at is null))
      or (n.kind='reaction' and exists (
        select 1 from gymiau_private.reactions r where r.user_id=n.actor_id
          and r.group_id=t.group_id and r.post_id=t.post_id))
    )
  order by t.group_id
  limit 1;
$fn$;
revoke all on function gymiau_private.notice_visible_group(gymiau_private.notices)
  from public,anon,authenticated;

create function gymiau_private.list_notices(expected_user uuid, page_limit int)
returns jsonb language plpgsql stable security definer set search_path=''
as $fn$
declare
  actor uuid:=auth.uid();
  result jsonb;
begin
  if actor is null or actor is distinct from expected_user
    or not miau_oauth_private.app_allowed('miau-treino')
    or not exists (select 1 from auth.users u where u.id=actor)
  then raise exception 'Notices unavailable' using errcode='42501'; end if;
  select coalesce(jsonb_agg(to_jsonb(q) order by q.created_at desc,q.id desc),'[]'::jsonb)
  into result
  from (
    select n.id,n.kind,author.display_name as actor_name,
      case when n.kind='post' then p.caption else null end as caption,
      eligible.group_id,n.post_id,n.created_at,n.read_at
    from gymiau_private.notices n
    join gymiau_private.profiles author on author.user_id=n.actor_id
    join gymiau_private.posts p on p.id=n.post_id
    cross join lateral (
      select gymiau_private.notice_visible_group(n) as group_id offset 0
    ) eligible
    where n.recipient_id=actor and eligible.group_id is not null
    order by n.created_at desc,n.id desc
    limit least(greatest(coalesce(page_limit,30),1),50)
  ) q;
  return result;
end;
$fn$;
revoke all on function gymiau_private.list_notices(uuid,int) from public,anon,authenticated;
grant execute on function gymiau_private.list_notices(uuid,int) to authenticated;

create function gymiau_private.read_notice(expected_user uuid, notice_id uuid)
returns boolean language plpgsql security definer set search_path=''
as $fn$
declare
  actor uuid:=auth.uid();
begin
  if actor is null or actor is distinct from expected_user
    or not miau_oauth_private.app_allowed('miau-treino')
    or not exists (select 1 from auth.users u where u.id=actor)
  then raise exception 'Notices unavailable' using errcode='42501'; end if;
  update gymiau_private.notices n
  set read_at=coalesce(n.read_at,pg_catalog.clock_timestamp())
  where n.id=notice_id and n.recipient_id=actor
    and gymiau_private.notice_visible_group(n) is not null;
  return found;
end;
$fn$;
revoke all on function gymiau_private.read_notice(uuid,uuid) from public,anon,authenticated;
grant execute on function gymiau_private.read_notice(uuid,uuid) to authenticated;

create function public.gymiau_list_notices(p_expected_user uuid,p_limit int default 30)
returns jsonb language sql stable security invoker set search_path=''
as $fn$ select gymiau_private.list_notices(p_expected_user,p_limit); $fn$;
revoke all on function public.gymiau_list_notices(uuid,int) from public,anon,authenticated;
grant execute on function public.gymiau_list_notices(uuid,int) to authenticated;

create function public.gymiau_read_notice(p_expected_user uuid,p_notice_id uuid)
returns boolean language sql security invoker set search_path=''
as $fn$ select gymiau_private.read_notice(p_expected_user,p_notice_id); $fn$;
revoke all on function public.gymiau_read_notice(uuid,uuid) from public,anon,authenticated;
grant execute on function public.gymiau_read_notice(uuid,uuid) to authenticated;

-- Add only these exact Treino endpoint paths, preserving all other live scopes.
do $patch$
declare
  ddl text:=pg_catalog.pg_get_functiondef('miau_oauth_private.pre_request()'::regprocedure);
  anchor constant text:=$anchor$if miau_oauth_private.app_allowed('miau-treino') and
      coalesce(route, '') in (
        '/rpc/gymiau_post_interaction',$anchor$;
  target constant text:=$anchor$if miau_oauth_private.app_allowed('miau-treino') and
      coalesce(route, '') in (
        '/rpc/gymiau_list_notices',
        '/rpc/gymiau_read_notice',
        '/rpc/gymiau_post_interaction',$anchor$;
begin
  if strpos(ddl,'/rpc/gymiau_list_notices')>0
    or strpos(ddl,'/rpc/gymiau_read_notice')>0
    or length(ddl)-length(replace(ddl,anchor,''))<>length(anchor)
  then raise exception 'Unexpected Treino OAuth guard; review before deployment'; end if;
  execute replace(ddl,anchor,target);
end;
$patch$;
commit;
