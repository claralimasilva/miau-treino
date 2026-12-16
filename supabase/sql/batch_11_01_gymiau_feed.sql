begin;
create function gymiau_private.group_feed(expected_user uuid, group_id uuid,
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
        p.author_id=actor as mine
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
revoke all on function gymiau_private.group_feed(uuid,uuid,timestamptz,uuid) from public,anon,authenticated;
grant execute on function gymiau_private.group_feed(uuid,uuid,timestamptz,uuid) to authenticated;
create function public.gymiau_group_feed(expected_user uuid, group_id uuid,
  before_time timestamptz default null,before_id uuid default null)
returns jsonb language sql stable security invoker set search_path=''
as $fn$ select gymiau_private.group_feed(expected_user,group_id,before_time,before_id); $fn$;
revoke all on function public.gymiau_group_feed(uuid,uuid,timestamptz,uuid) from public,anon,authenticated;
grant execute on function public.gymiau_group_feed(uuid,uuid,timestamptz,uuid) to authenticated;
commit;
