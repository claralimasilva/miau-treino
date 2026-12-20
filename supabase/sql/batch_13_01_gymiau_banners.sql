-- Group banners: immutable versions, private media and deferred API cleanup.
begin;
insert into storage.buckets(id,name,public,file_size_limit,allowed_mime_types)
 values('gymiau-banners','gymiau-banners',false,262144,array['image/jpeg']);
-- Keep retired versions even after a group is deleted until Storage API cleanup.
create table gymiau_private.group_banners (
 id uuid primary key,
 group_id uuid not null,
 uploader uuid references auth.users(id) on delete set null,
 path text generated always as (group_id::text||'/'||id::text||'.jpg') stored unique,
 state text not null default 'draft' check(state in ('draft','current','retired')),
 created_at timestamptz not null default now()
);
create unique index gymiau_current_banner on gymiau_private.group_banners(group_id) where state='current';
create unique index gymiau_draft_banner on gymiau_private.group_banners(group_id) where state='draft';
create index gymiau_banner_quota on gymiau_private.group_banners(group_id,created_at);
alter table gymiau_private.group_banners enable row level security;
revoke all on gymiau_private.group_banners from public,anon,authenticated;

create function gymiau_private.banner_access(object_name text, writing boolean)
returns boolean language sql stable security definer set search_path=''
as $fn$
 select exists(select 1 from gymiau_private.group_banners b
   join gymiau_private.groups g on g.id=b.group_id
   join gymiau_private.members m on m.group_id=g.id and m.user_id=auth.uid()
   join auth.users u on u.id=m.user_id
   where b.path=object_name and (
     (not writing and b.state='current') or
     (writing and b.state='draft' and b.uploader=u.id and g.owner_id=u.id
       and b.created_at>now()-interval '24 hours')
   ));
$fn$;
revoke all on function gymiau_private.banner_access(text,boolean) from public,anon,authenticated;
grant execute on function gymiau_private.banner_access(text,boolean) to authenticated;
create policy gymiau_banner_read on storage.objects for select to authenticated
 using (bucket_id='gymiau-banners'
   and storage.allow_any_operation(array['object.get_authenticated','object.get_authenticated_info'])
   and gymiau_private.banner_access(name,false));
create policy gymiau_banner_upload on storage.objects for insert to authenticated
 with check (bucket_id='gymiau-banners' and gymiau_private.banner_access(name,true));

create function gymiau_private.banner_action(expected_user uuid, operation text,
 group_id uuid default null, banner_id uuid default null)
returns jsonb language plpgsql security definer set search_path=''
as $fn$
declare actor uuid:=auth.uid(); item gymiau_private.group_banners%rowtype;
begin
 if actor is null or actor is distinct from expected_user
    or not exists(select 1 from auth.users where id=actor) then
   raise exception 'Invalid actor' using errcode='42501';
 end if;
 if operation='list' then
   return coalesce((select jsonb_object_agg(b.group_id,b.path)
     from gymiau_private.group_banners b join gymiau_private.members m
     on m.group_id=b.group_id and m.user_id=actor
     where b.state='current'),'{}'::jsonb);
 end if;
 -- Lock the same group row as membership/transfer operations.
 perform 1 from gymiau_private.groups g where g.id=banner_action.group_id
   and g.owner_id=actor and exists(select 1 from gymiau_private.members m
      where m.group_id=g.id and m.user_id=actor) for update;
 if not found then raise exception 'Not administrator' using errcode='42501'; end if;
 if operation='remove' then
   update gymiau_private.group_banners b set state='retired'
     where b.group_id=banner_action.group_id and b.state in ('draft','current');
   return '{}'::jsonb;
 end if;
 if banner_id is null then raise exception 'Banner ID required' using errcode='22023'; end if;
 select * into item from gymiau_private.group_banners b where b.id=banner_id for update;
 if found then
   if item.group_id<>banner_action.group_id or item.uploader is distinct from actor
      or item.state='retired' then
     raise exception 'Invalid banner' using errcode='42501';
   end if;
   if item.state='current' then
     return jsonb_build_object('path',item.path,'published',true);
   end if;
 elsif operation='reserve' then
   if (select count(*) from gymiau_private.group_banners b
       where b.group_id=banner_action.group_id and b.created_at>now()-interval '24 hours')>=5 then
     raise exception 'Daily banner limit' using errcode='22023';
   end if;
   update gymiau_private.group_banners b set state='retired'
     where b.group_id=banner_action.group_id and b.state='draft';
   insert into gymiau_private.group_banners(id,group_id,uploader)
     values(banner_id,banner_action.group_id,actor) returning * into item;
 else raise exception 'Invalid banner' using errcode='22023';
 end if;
 if item.created_at<=now()-interval '24 hours' then
   raise exception 'Banner expired' using errcode='22023';
 end if;
 if operation='reserve' then
   return jsonb_build_object('path',item.path,'published',false);
 elsif operation='publish' then
   if not exists(select 1 from storage.objects o where o.bucket_id='gymiau-banners' and o.name=item.path) then
     raise exception 'Upload missing' using errcode='22023';
   end if;
   update gymiau_private.group_banners b set state='retired'
     where b.group_id=banner_action.group_id and b.state='current';
   update gymiau_private.group_banners b set state='current' where b.id=item.id;
   return jsonb_build_object('path',item.path,'published',true);
 end if;
 raise exception 'Invalid operation' using errcode='22023';
end;
$fn$;
revoke all on function gymiau_private.banner_action(uuid,text,uuid,uuid) from public,anon,authenticated;
grant execute on function gymiau_private.banner_action(uuid,text,uuid,uuid) to authenticated;
create function public.gymiau_banner_action(expected_user uuid,operation text,
 group_id uuid default null,banner_id uuid default null)
returns jsonb language sql security invoker set search_path=''
as $fn$ select gymiau_private.banner_action(expected_user,operation,group_id,banner_id); $fn$;
revoke all on function public.gymiau_banner_action(uuid,text,uuid,uuid) from public,anon,authenticated;
grant execute on function public.gymiau_banner_action(uuid,text,uuid,uuid) to authenticated;

-- Keep the existing groups API compatible; add only authorized paths.
create or replace function public.gymiau_action(expected_user uuid,operation text,payload jsonb)
returns jsonb language plpgsql security invoker set search_path=''
as $fn$
declare result jsonb; banners jsonb;
begin
 result:=gymiau_private.action(expected_user,operation,payload);
 if result ? 'groups' then
   banners:=gymiau_private.banner_action(expected_user,'list');
   result:=jsonb_set(result,'{groups}',coalesce((
     select jsonb_agg(x.value||jsonb_build_object('banner_path',banners->>(x.value->>'id'))
       order by x.ordinality)
     from jsonb_array_elements(result->'groups') with ordinality x(value,ordinality)
   ),'[]'::jsonb));
 end if;
 return result;
end;
$fn$;
revoke all on function public.gymiau_action(uuid,text,jsonb) from public,anon,authenticated;
grant execute on function public.gymiau_action(uuid,text,jsonb) to authenticated;

create function gymiau_private.banner_cleanup(token_arg text)
returns jsonb language plpgsql security definer set search_path=''
as $fn$
begin
 if token_arg is null or not exists(select 1 from gymiau_private.maintenance_key k where k.token=token_arg) then
   raise exception 'Maintenance denied' using errcode='42501';
 end if;
 update gymiau_private.group_banners b set state='retired'
   where b.id in (select x.id from gymiau_private.group_banners x
     where x.state<>'retired' and (
       not exists(select 1 from gymiau_private.groups g where g.id=x.group_id)
       or (x.state='draft' and (x.created_at<=now()-interval '24 hours'
           or not exists(select 1 from gymiau_private.groups g
             where g.id=x.group_id and g.owner_id=x.uploader))))
     order by x.created_at limit 100 for update skip locked);
 return coalesce((select jsonb_agg(q.path) from (
   select b.path from gymiau_private.group_banners b
   where b.state='retired' and exists(select 1 from storage.objects o
     where o.bucket_id='gymiau-banners' and o.name=b.path)
   order by b.created_at,b.id limit 25
 ) q),'[]'::jsonb);
end;
$fn$;
revoke all on function gymiau_private.banner_cleanup(text) from public,anon,authenticated;
grant execute on function gymiau_private.banner_cleanup(text) to service_role;
create function public.gymiau_banner_cleanup(token_arg text)
returns jsonb language sql security invoker set search_path=''
as $fn$ select gymiau_private.banner_cleanup(token_arg); $fn$;
revoke all on function public.gymiau_banner_cleanup(text) from public,anon,authenticated;
grant execute on function public.gymiau_banner_cleanup(text) to service_role;
commit;
