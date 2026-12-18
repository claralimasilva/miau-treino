-- Include per-post summaries in the existing page/detail responses; no client N+1 requests.
begin;
create or replace function gymiau_private.group_feed(expected_user uuid, group_id uuid,
  before_time timestamptz default null, before_id uuid default null)
returns jsonb language plpgsql stable security definer set search_path=''
as $fn$
declare actor uuid:=auth.uid();
begin
  if actor is null or actor is distinct from expected_user
    or not exists(select 1 from auth.users u where u.id=actor)
    or not exists(select 1 from gymiau_private.members m
      where m.group_id=group_feed.group_id and m.user_id=actor) then
    raise exception 'Group unavailable' using errcode='42501';
  end if;
  if (before_time is null) <> (before_id is null) then
    raise exception 'Invalid cursor' using errcode='22023';
  end if;
  return jsonb_build_object('posts',coalesce((
    select jsonb_agg(to_jsonb(q) order by q.published_at desc,q.id desc) from (
      select p.id,case when p.archived_at is null then p.object_path
        else p.archive_path end as object_path,p.caption,p.kind,p.published_at,
        a.display_name as author_name,
        replace(encode(a.avatar,'base64'),chr(10),'') as author_avatar,
        p.author_id=actor as mine,
        gymiau_private.interaction_summary(actor,group_feed.group_id,p.id) as interactions
      from gymiau_private.post_groups pg
      join gymiau_private.posts p on p.id=pg.post_id
      join gymiau_private.profiles a on a.user_id=p.author_id
      where pg.group_id=group_feed.group_id and p.deleted_at is null
        and p.published_at is not null
        and (before_time is null or (p.published_at,p.id)<(before_time,before_id))
      order by p.published_at desc,p.id desc limit 20
    ) q),'[]'::jsonb));
end;
$fn$;
create or replace function gymiau_private.group_view(expected_user uuid, group_id uuid, post_id uuid default null)
returns jsonb language plpgsql stable security definer set search_path=''
as $fn$
declare actor uuid:=auth.uid(); result jsonb;
begin
 if actor is null or actor is distinct from expected_user
   or not exists(select 1 from auth.users where id=actor)
   or not exists(select 1 from gymiau_private.members m
     where m.group_id=group_view.group_id and m.user_id=actor) then
   raise exception 'Group unavailable' using errcode='42501';
 end if;
 if post_id is null then
   select jsonb_build_object('id',g.id,'name',g.name,'owner',g.owner_id=actor,
     'invite',case when g.owner_id=actor then g.invite else null end,
     'banner_path',b.path,'member_count',(select count(*) from gymiau_private.members m where m.group_id=g.id))
   into result from gymiau_private.groups g
   left join gymiau_private.group_banners b on b.group_id=g.id and b.state='current'
   where g.id=group_view.group_id;
 else
   select jsonb_build_object('id',p.id,'object_path',case when p.archived_at is null then p.object_path else p.archive_path end,
     'caption',p.caption,'kind',p.kind,'published_at',p.published_at,
     'author_name',a.display_name,'author_avatar',replace(encode(a.avatar,'base64'),chr(10),''),
     'mine',p.author_id=actor,'interactions',gymiau_private.interaction_summary(actor,group_view.group_id,p.id))
   into result from gymiau_private.post_groups pg
   join gymiau_private.posts p on p.id=pg.post_id
   join gymiau_private.profiles a on a.user_id=p.author_id
   where pg.group_id=group_view.group_id and pg.post_id=group_view.post_id
      and p.deleted_at is null and p.published_at is not null;
 end if;
 if result is null then raise exception 'Group or post unavailable' using errcode='42501'; end if;
 return result;
end;
$fn$;
commit;
