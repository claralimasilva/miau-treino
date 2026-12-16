-- Batch 12: retain deletion tombstones for idempotency, not private captions.
begin;
create function gymiau_private.scrub_deleted_post()
returns trigger language plpgsql set search_path=''
as $fn$
begin
  if new.author_id is null then
    new.deleted_at:=coalesce(new.deleted_at,now());
    -- No account remains to retry the workout; discard its local session key.
    new.session_id:=null;
    new.kind:='photo';
  end if;
  if new.deleted_at is not null then
    new.caption:='';
  end if;
  return new;
end;
$fn$;
revoke all on function gymiau_private.scrub_deleted_post() from public,anon,authenticated;
create trigger gymiau_scrub_deleted_post before update of deleted_at,author_id
  on gymiau_private.posts for each row
  execute function gymiau_private.scrub_deleted_post();

create function gymiau_private.unlink_deleted_post()
returns trigger language plpgsql set search_path=''
as $fn$
begin
  if new.deleted_at is not null then
    delete from gymiau_private.post_groups where post_id=new.id;
  end if;
  return null;
end;
$fn$;
revoke all on function gymiau_private.unlink_deleted_post() from public,anon,authenticated;
create trigger gymiau_unlink_deleted_post after update of deleted_at,author_id
  on gymiau_private.posts for each row
  execute function gymiau_private.unlink_deleted_post();

-- Clean historical tombstones, preserving object paths for Storage API cleanup.
update gymiau_private.posts set deleted_at=coalesce(deleted_at,now())
  where deleted_at is not null or author_id is null;

-- Limit fan-out and group creation via membership, even when clients bypass UI.
-- Existing memberships remain intact. Repeated joins are still idempotent.
create function gymiau_private.check_member_quota()
returns trigger language plpgsql set search_path=''
as $fn$
begin
  perform 1 from gymiau_private.groups where id=new.group_id for update;
  perform 1 from gymiau_private.profiles where user_id=new.user_id for update;
  if exists(select 1 from gymiau_private.members
    where group_id=new.group_id and user_id=new.user_id) then
    return new;
  end if;
  if (select count(*) from gymiau_private.members where user_id=new.user_id)>=30
    or (select count(*) from gymiau_private.members where group_id=new.group_id)>=100 then
    raise exception 'Gymiau group limit' using errcode='22023';
  end if;
  return new;
end;
$fn$;
revoke all on function gymiau_private.check_member_quota() from public,anon,authenticated;
create trigger gymiau_member_quota before insert on gymiau_private.members
  for each row execute function gymiau_private.check_member_quota();
commit;
