-- Group header and individual posts: always require current group membership.
begin;
create function gymiau_private.group_view(expected_user uuid, group_id uuid, post_id uuid default null)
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
     'mine',p.author_id=actor)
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
revoke all on function gymiau_private.group_view(uuid,uuid,uuid) from public,anon,authenticated;
grant execute on function gymiau_private.group_view(uuid,uuid,uuid) to authenticated;
create function public.gymiau_group_view(expected_user uuid,group_id uuid,post_id uuid default null)
returns jsonb language sql stable security invoker set search_path=''
as $fn$ select gymiau_private.group_view(expected_user,group_id,post_id); $fn$;
revoke all on function public.gymiau_group_view(uuid,uuid,uuid) from public,anon,authenticated;
grant execute on function public.gymiau_group_view(uuid,uuid,uuid) to authenticated;
commit;
