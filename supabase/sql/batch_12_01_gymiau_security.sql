-- Batch 12: group-local moderation and stronger private media checks.
begin;
create function gymiau_private.moderate_post(expected_user uuid, group_id uuid, post_id uuid)
returns jsonb language plpgsql security definer set search_path=''
as $fn$
declare actor uuid:=auth.uid();
begin
  if actor is null or actor is distinct from expected_user
    or not exists(select 1 from auth.users u where u.id=actor) then
    raise exception 'Invalid actor' using errcode='42501';
  end if;
  -- Serialize with invite rotation, membership changes and ownership transfers.
  perform 1 from gymiau_private.groups g
    where g.id=moderate_post.group_id and g.owner_id=actor
      and exists(select 1 from gymiau_private.members m
        where m.group_id=g.id and m.user_id=actor) for update;
  if not found then raise exception 'Not administrator' using errcode='42501'; end if;
  -- Remove only the association, never the author's post or another group's copy.
  delete from gymiau_private.post_groups pg
    where pg.group_id=moderate_post.group_id and pg.post_id=moderate_post.post_id;
  return jsonb_build_object('ok',true);
end;
$fn$;
revoke all on function gymiau_private.moderate_post(uuid,uuid,uuid) from public,anon,authenticated;
grant execute on function gymiau_private.moderate_post(uuid,uuid,uuid) to authenticated;
create function public.gymiau_moderate_post(expected_user uuid,group_id uuid,post_id uuid)
returns jsonb language sql security invoker set search_path=''
as $fn$ select gymiau_private.moderate_post(expected_user,group_id,post_id); $fn$;
revoke all on function public.gymiau_moderate_post(uuid,uuid,uuid) from public,anon,authenticated;
grant execute on function public.gymiau_moderate_post(uuid,uuid,uuid) to authenticated;

-- Keep owner access for managing their own media. Other readers need a current
-- membership AND an extant post-group association on every authenticated read.
create or replace function gymiau_private.media_access(path text, mode text)
returns boolean language sql stable security definer set search_path=''
as $fn$
  select auth.uid() is not null
    and exists(select 1 from auth.users u where u.id=auth.uid())
    and exists(
      select 1 from gymiau_private.posts p
      where path in (p.object_path,p.archive_path) and p.author_id is not null
        and (
          (mode='upload' and p.author_id=auth.uid() and p.published_at is null
            and p.deleted_at is null and p.created_at>now()-interval '24 hours'
            and exists(select 1 from gymiau_private.members m where m.user_id=auth.uid()))
          or (mode='delete' and p.author_id=auth.uid() and p.deleted_at is not null)
          or (mode='read' and (
            (p.author_id=auth.uid() and p.deleted_at is not null)
            or (p.deleted_at is null and (p.archived_at is null or path=p.archive_path) and (
              p.author_id=auth.uid() or (p.published_at is not null and exists(
                select 1 from gymiau_private.post_groups pg
                join gymiau_private.members m on m.group_id=pg.group_id
                where pg.post_id=p.id and m.user_id=auth.uid()
              ))
            ))
          ))
        )
    );
$fn$;
revoke all on function gymiau_private.media_access(text,text) from public,anon,authenticated;
grant execute on function gymiau_private.media_access(text,text) to authenticated;
commit;
