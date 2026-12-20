-- Private daily maintenance. Only the service role can call the RPC.
-- Storage bytes are removed by the Edge Function through the Storage API.
begin;
create table gymiau_private.maintenance_key (
  singleton boolean primary key default true check(singleton),
  token text not null
);
insert into gymiau_private.maintenance_key(token)
values(gen_random_uuid()::text||gen_random_uuid()::text);
alter table gymiau_private.maintenance_key enable row level security;
revoke all on gymiau_private.maintenance_key from public,anon,authenticated;
grant usage on schema gymiau_private to service_role;

create function gymiau_private.maintenance(token_arg text, operation text, post_id uuid default null)
returns jsonb language plpgsql security definer set search_path=''
as $fn$
declare item gymiau_private.posts%rowtype;
begin
 if token_arg is null or not exists(select 1 from gymiau_private.maintenance_key k where k.token=token_arg) then
   raise exception 'Maintenance denied' using errcode='42501';
 end if;
 if operation='list' then
   -- Tombstone expired drafts and deleted accounts before any file removal.
   update gymiau_private.posts set deleted_at=now()
     where id in (select p.id from gymiau_private.posts p
       where p.deleted_at is null and (p.author_id is null or
         (p.published_at is null and p.created_at<=now()-interval '24 hours'))
       order by p.created_at,p.id limit 100 for update skip locked);
   return coalesce((select jsonb_agg(to_jsonb(q)) from (
     select p.id,p.object_path,p.archive_path,p.kind,
       case when p.deleted_at is not null or p.author_id is null then 'delete'
       else 'archive' end as action
     from gymiau_private.posts p
     where (
       (p.deleted_at is not null or p.author_id is null)
       and exists(select 1 from storage.objects o where o.bucket_id='gymiau-posts'
         and o.name in (p.object_path,p.archive_path))
     ) or (
       p.deleted_at is null and p.author_id is not null
       and p.published_at<=now()-interval '60 days'
       and exists(select 1 from storage.objects o where o.bucket_id='gymiau-posts' and o.name=p.object_path)
       and exists(select 1 from storage.objects o where o.bucket_id='gymiau-posts' and o.name=p.archive_path)
     )
     order by coalesce(p.deleted_at,p.published_at),p.id limit 25
   ) q),'[]'::jsonb);
 elsif operation='switch' then
   select * into item from gymiau_private.posts p where p.id=post_id for update;
   if not found or item.deleted_at is not null or item.author_id is null
      or item.published_at is null or item.published_at>now()-interval '60 days'
      or not exists(select 1 from storage.objects o where o.bucket_id='gymiau-posts' and o.name=item.archive_path) then
     raise exception 'Archive not eligible' using errcode='22023';
   end if;
   update gymiau_private.posts set archived_at=coalesce(archived_at,now()) where id=item.id;
   return jsonb_build_object('path',item.object_path);
 else
   raise exception 'Invalid maintenance operation' using errcode='22023';
 end if;
end;
$fn$;
revoke all on function gymiau_private.maintenance(text,text,uuid) from public,anon,authenticated;
grant execute on function gymiau_private.maintenance(text,text,uuid) to service_role;
create function public.gymiau_maintenance(token_arg text,operation text,post_id uuid default null)
returns jsonb language sql security invoker set search_path=''
as $fn$ select gymiau_private.maintenance(token_arg,operation,post_id); $fn$;
revoke all on function public.gymiau_maintenance(text,text,uuid) from public,anon,authenticated;
grant execute on function public.gymiau_maintenance(text,text,uuid) to service_role;
commit;
