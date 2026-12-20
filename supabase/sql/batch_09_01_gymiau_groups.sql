-- Gymiau, Batch 9. Test in an isolated database before hosted deployment.
-- The existing Miau backup and Miauboxd schemas are not changed.
begin;
create schema gymiau_private;
revoke all on schema gymiau_private from public, anon, authenticated;
grant usage on schema gymiau_private to authenticated;

create table gymiau_private.profiles (
  user_id uuid primary key references auth.users(id) on delete cascade,
  display_name text not null check (char_length(btrim(display_name)) between 1 and 60),
  avatar bytea check (octet_length(avatar)=16384)
);
create table gymiau_private.groups (
  id uuid primary key default gen_random_uuid(),
  owner_id uuid references auth.users(id) on delete set null,
  name text not null check (char_length(btrim(name)) between 1 and 80),
  invite uuid not null unique default gen_random_uuid(),
  created_at timestamptz not null default now()
);
create table gymiau_private.members (
  group_id uuid not null references gymiau_private.groups(id) on delete cascade,
  user_id uuid not null references gymiau_private.profiles(user_id) on delete cascade,
  joined_at timestamptz not null default now(),
  primary key (group_id,user_id)
);
create index gymiau_groups_owner_idx on gymiau_private.groups(owner_id);
create index gymiau_members_user_idx on gymiau_private.members(user_id,group_id);
alter table gymiau_private.profiles enable row level security;
alter table gymiau_private.groups enable row level security;
alter table gymiau_private.members enable row level security;
revoke all on all tables in schema gymiau_private from public,anon,authenticated;
-- Deleting the shared account must not destroy groups with surviving members.
-- The FK clears the owner and this private trigger elects the oldest remaining member.
create function gymiau_private.replace_deleted_owner()
returns trigger language plpgsql security definer set search_path=''
as $fn$
declare successor uuid;
begin
  select m.user_id into successor
    from gymiau_private.members m
    join auth.users u on u.id=m.user_id
    where m.group_id=new.id and m.user_id<>old.owner_id
    order by m.joined_at,m.user_id limit 1;
  if successor is null then
    delete from gymiau_private.groups where id=new.id;
  else
    update gymiau_private.groups set owner_id=successor,invite=gen_random_uuid()
      where id=new.id;
  end if;
  return null;
end;
$fn$;
revoke all on function gymiau_private.replace_deleted_owner() from public,anon,authenticated;
create trigger gymiau_owner_deleted after update of owner_id on gymiau_private.groups
  for each row when (old.owner_id is not null and new.owner_id is null)
  execute function gymiau_private.replace_deleted_owner();
-- No direct client access. Authorization is centralized in the narrowly scoped RPC.
create function gymiau_private.action(expected_user uuid, operation text, payload jsonb)
returns jsonb language plpgsql security definer set search_path=''
as $fn$
declare
  actor uuid := auth.uid();
  target uuid;
  gid uuid;
  group_name text;
  person_name text;
  owner uuid;
  result jsonb;
begin
  if actor is null or actor is distinct from expected_user
    or not exists(select 1 from auth.users u where u.id=actor) then
    raise exception 'Invalid actor' using errcode='42501';
  end if;
  if operation is null or jsonb_typeof(payload) is distinct from 'object' or octet_length(payload::text) > (case when operation='avatar' then 24000 else 4096 end) then
    raise exception 'Invalid payload' using errcode='22023';
  end if;
  if operation='profile' then
    person_name := btrim(payload->>'name');
    if person_name is null or char_length(person_name) not between 1 and 60 then
      raise exception 'Invalid name' using errcode='22023';
    end if;
    insert into gymiau_private.profiles(user_id,display_name)
      values(actor,person_name) on conflict(user_id) do update
      set display_name=excluded.display_name;
  elsif operation <> 'list' then
    if not exists(select 1 from gymiau_private.profiles p where p.user_id=actor) then
      raise exception 'Profile required' using errcode='42501';
    end if;
    if operation='avatar' then
      if payload->>'rgba' is null then
        update gymiau_private.profiles set avatar=null where user_id=actor;
      else
        update gymiau_private.profiles set avatar=decode(payload->>'rgba','base64') where user_id=actor;
      end if;
    elsif operation='create' then
      group_name := btrim(payload->>'name');
      if group_name is null or char_length(group_name) not between 1 and 80 then
        raise exception 'Invalid group name' using errcode='22023';
      end if;
      gid := (payload->>'id')::uuid;
      if gid is null then raise exception 'Invalid group ID' using errcode='22023'; end if;
      insert into gymiau_private.groups(id,owner_id,name) values(gid,actor,group_name)
        on conflict(id) do nothing;
      if not exists(select 1 from gymiau_private.groups g where g.id=gid and g.owner_id=actor) then
        raise exception 'Invalid group' using errcode='42501';
      end if;
      insert into gymiau_private.members(group_id,user_id) values(gid,actor) on conflict do nothing;
    elsif operation='join' then
      select g.id into gid from gymiau_private.groups g where g.invite=(payload->>'code')::uuid for update;
      if not found then raise exception 'Invalid invitation' using errcode='22023'; end if;
      insert into gymiau_private.members(group_id,user_id) values(gid,actor) on conflict do nothing;
    elsif operation in ('rotate','leave','remove','members','transfer') then
      gid := (payload->>'id')::uuid;
      select g.owner_id into owner from gymiau_private.groups g
        where g.id=gid and exists(select 1 from gymiau_private.members m
          where m.group_id=g.id and m.user_id=actor) for update;
      if not found then raise exception 'Group unavailable' using errcode='42501'; end if;
      if operation='members' then
        return jsonb_build_object('members',coalesce((
          select jsonb_agg(jsonb_build_object('id',p.user_id,'name',p.display_name,
            'owner',p.user_id=owner,'avatar',replace(encode(p.avatar,'base64'), chr(10),'')) order by m.joined_at,p.user_id)
          from gymiau_private.members m join gymiau_private.profiles p on p.user_id=m.user_id
          where m.group_id=gid),'[]'::jsonb));
      elsif operation='rotate' then
        if owner<>actor then raise exception 'Not administrator' using errcode='42501'; end if;
        update gymiau_private.groups set invite=gen_random_uuid() where id=gid;
      elsif operation='transfer' then
        target := (payload->>'user')::uuid;
        if owner<>actor or target is null or target=actor
          or not exists(select 1 from gymiau_private.members m
            where m.group_id=gid and m.user_id=target) then
          raise exception 'Not authorized' using errcode='42501';
        end if;
        update gymiau_private.groups set owner_id=target,invite=gen_random_uuid() where id=gid;
      elsif operation='remove' then
        target := (payload->>'user')::uuid;
        if owner<>actor or target is null or target=owner then
          raise exception 'Not authorized' using errcode='42501';
        end if;
        delete from gymiau_private.members where group_id=gid and user_id=target;
        if found then
          update gymiau_private.groups set invite=gen_random_uuid() where id=gid;
        end if;
      elsif owner=actor then
        if exists(select 1 from gymiau_private.members m where m.group_id=gid and m.user_id<>actor) then
          raise exception 'Owner cannot leave a nonempty group' using errcode='22023';
        end if;
        delete from gymiau_private.groups where id=gid;
      else
        delete from gymiau_private.members where group_id=gid and user_id=actor;
      end if;
    else
      raise exception 'Invalid operation' using errcode='22023';
    end if;
  end if;
  select jsonb_build_object('name',(select p.display_name from gymiau_private.profiles p where p.user_id=actor),
    'avatar',(select replace(encode(p.avatar,'base64'),chr(10),'') from gymiau_private.profiles p where p.user_id=actor),
    'groups',coalesce((
      select jsonb_agg(jsonb_build_object('id',g.id,'name',g.name,'owner',g.owner_id=actor,
        'invite',case when g.owner_id=actor then g.invite else null end) order by g.created_at,g.id)
      from gymiau_private.groups g join gymiau_private.members m on m.group_id=g.id
      where m.user_id=actor),'[]'::jsonb)) into result;
  return result;
end;
$fn$;
revoke all on function gymiau_private.action(uuid,text,jsonb) from public,anon,authenticated;
grant execute on function gymiau_private.action(uuid,text,jsonb) to authenticated;
create function public.gymiau_action(expected_user uuid, operation text, payload jsonb)
returns jsonb language sql security invoker set search_path=''
as $fn$ select gymiau_private.action(expected_user,operation,payload); $fn$;
revoke all on function public.gymiau_action(uuid,text,jsonb) from public,anon,authenticated;
grant execute on function public.gymiau_action(uuid,text,jsonb) to authenticated;
commit;
