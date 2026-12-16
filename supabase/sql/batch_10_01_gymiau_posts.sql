-- Batch 10: private media and atomic multi-group publishing.
-- Apply only after batch 09 and disposable database tests.
begin;
insert into storage.buckets(id,name,public,file_size_limit,allowed_mime_types)
values ('gymiau-posts','gymiau-posts',false,2097152,array['image/jpeg','image/png']);

create table gymiau_private.posts (
  id uuid primary key,
  author_id uuid references auth.users(id) on delete set null,
  object_path text not null unique,
  archive_path text generated always as (left(object_path,length(object_path)-4)||'-small.jpg') stored unique,
  archived_at timestamptz,
  caption text not null default '' check(char_length(caption)<=500),
  kind text not null check(kind in ('photo','workout')),
  session_id text check(char_length(session_id) between 1 and 128),
  mime text not null check(mime in ('image/jpeg','image/png')),
  created_at timestamptz not null default now(),
  published_at timestamptz,
  deleted_at timestamptz,
  check ((kind='workout')=(session_id is not null))
);
create unique index gymiau_post_session_unique
  on gymiau_private.posts(author_id,session_id) where session_id is not null;
create index gymiau_post_author_idx on gymiau_private.posts(author_id,created_at);
create table gymiau_private.post_groups (
  post_id uuid not null references gymiau_private.posts(id) on delete cascade,
  group_id uuid not null references gymiau_private.groups(id) on delete cascade,
  primary key(post_id,group_id)
);
create index gymiau_post_groups_group_idx on gymiau_private.post_groups(group_id,post_id);
alter table gymiau_private.posts enable row level security;
alter table gymiau_private.post_groups enable row level security;
revoke all on gymiau_private.posts,gymiau_private.post_groups from public,anon,authenticated;

-- Policies on storage use this narrow, private helper. No public media URLs.
create function gymiau_private.media_access(path text, mode text)
returns boolean language sql stable security definer set search_path=''
as $fn$
  select auth.uid() is not null and exists(
    select 1 from gymiau_private.posts p
    where path in (p.object_path,p.archive_path) and p.author_id is not null
      and (
        (mode='upload' and p.author_id=auth.uid() and p.published_at is null
          and p.deleted_at is null and p.created_at>now()-interval '24 hours')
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

create policy gymiau_media_upload on storage.objects for insert to authenticated
  with check(bucket_id='gymiau-posts' and gymiau_private.media_access(name,'upload'));
create policy gymiau_media_read on storage.objects for select to authenticated
  using(bucket_id='gymiau-posts' and gymiau_private.media_access(name,'read'));
create policy gymiau_media_delete on storage.objects for delete to authenticated
  using(bucket_id='gymiau-posts' and gymiau_private.media_access(name,'delete'));

create function gymiau_private.post_action(expected_user uuid, operation text, payload jsonb)
returns jsonb language plpgsql security definer set search_path=''
as $fn$
declare
 actor uuid:=auth.uid();
 pid uuid;
 gid uuid;
 session_key text;
 media_type text;
 post_kind text;
 label text;
 p gymiau_private.posts%rowtype;
 result jsonb;
begin
 if actor is null or actor is distinct from expected_user
    or not exists(select 1 from auth.users u where u.id=actor) then
   raise exception 'Invalid actor' using errcode='42501';
 end if;
 if operation is null or jsonb_typeof(payload) is distinct from 'object'
    or octet_length(payload::text)>4096 then
   raise exception 'Invalid payload' using errcode='22023';
 end if;
 if operation='reserve' then
   pid:=(payload->>'id')::uuid;
   post_kind:=payload->>'kind';
   media_type:=payload->>'mime';
   session_key:=payload->>'session';
   label:=coalesce(payload->>'caption','');
   if pid is null or post_kind is null or post_kind not in ('photo','workout')
      or media_type is null or media_type not in ('image/jpeg','image/png')
      or (post_kind='workout') is distinct from (session_key is not null)
      or char_length(label)>500 then
     raise exception 'Invalid post' using errcode='22023';
   end if;
   -- Serialize reservations for the same author and enforce quota even on abandoned drafts.
   perform 1 from gymiau_private.profiles where user_id=actor for update;
   if not found then raise exception 'Profile required' using errcode='42501'; end if;
   select * into p from gymiau_private.posts
     where author_id=actor and (id=pid or (session_key is not null and session_id=session_key))
     order by created_at,id limit 1 for update;
   if not found then
     if not exists(select 1 from gymiau_private.members where user_id=actor) then
       raise exception 'Join a group first' using errcode='42501';
     end if;
     if (select count(*) from gymiau_private.posts where author_id=actor
         and created_at>now()-interval '24 hours')>=20 then
       raise exception 'Daily upload limit' using errcode='22023';
     end if;
     insert into gymiau_private.posts(id,author_id,object_path,kind,session_id,mime,caption)
       values(pid,actor,actor::text||'/'||pid::text||case when media_type='image/png' then '.png' else '.jpg' end,
       post_kind,session_key,media_type,label) returning * into p;
   elsif p.kind<>post_kind or p.session_id is distinct from session_key then
     raise exception 'Conflicting post identity' using errcode='22023';
   end if;
 elsif operation in ('publish','edit','delete') then
   pid:=(payload->>'id')::uuid;
   select * into p from gymiau_private.posts where id=pid and author_id=actor for update;
   if not found then raise exception 'Post unavailable' using errcode='42501'; end if;
   if operation='delete' then
     update gymiau_private.posts set deleted_at=coalesce(deleted_at,now())
       where id=p.id returning * into p;
   elsif p.deleted_at is not null then
     raise exception 'Post deleted' using errcode='22023';
   elsif operation='edit' then
     label:=coalesce(payload->>'caption','');
     update gymiau_private.posts set caption=label where id=p.id returning * into p;
   elsif p.published_at is null then
     if p.created_at<=now()-interval '24 hours' then
       raise exception 'Draft expired' using errcode='22023';
     end if;
     if not exists(select 1 from storage.objects o where o.bucket_id='gymiau-posts' and o.name=p.object_path)
        or not exists(select 1 from storage.objects o where o.bucket_id='gymiau-posts' and o.name=p.archive_path) then
       raise exception 'Upload missing' using errcode='22023';
     end if;
     insert into gymiau_private.post_groups(post_id,group_id)
       select p.id,m.group_id from gymiau_private.members m where m.user_id=actor
       on conflict do nothing;
     if not found then raise exception 'Join a group first' using errcode='42501'; end if;
     update gymiau_private.posts set published_at=now() where id=p.id returning * into p;
   end if;
 elsif operation='mine' then
   return jsonb_build_object('posts',coalesce((
     select jsonb_agg(to_jsonb(q) order by coalesce(q.published_at,q.created_at) desc,q.id desc) from (
       select post.id,case when post.archived_at is null then post.object_path else post.archive_path end as object_path,post.caption,post.kind,post.published_at,post.created_at,
         exists(select 1 from storage.objects o where o.bucket_id='gymiau-posts' and o.name=case when post.archived_at is null then post.object_path else post.archive_path end)
         and exists(select 1 from storage.objects o where o.bucket_id='gymiau-posts' and o.name=post.archive_path) as uploaded
       from gymiau_private.posts post
       where post.author_id=actor and post.deleted_at is null
       order by coalesce(post.published_at,post.created_at) desc,post.id desc
       limit 20 offset greatest(0,least(coalesce((payload->>'offset')::int,0),100000))
     ) q),'[]'::jsonb));
 elsif operation='feed' then
   gid:=(payload->>'group')::uuid;
   if not exists(select 1 from gymiau_private.members where group_id=gid and user_id=actor) then
     raise exception 'Group unavailable' using errcode='42501';
   end if;
   return jsonb_build_object('posts',coalesce((
     select jsonb_agg(to_jsonb(q) order by q.published_at desc,q.id desc) from (
       select post.id,case when post.archived_at is null then post.object_path else post.archive_path end as object_path,post.caption,post.kind,post.published_at,
         a.display_name as author_name,post.author_id=actor as mine
       from gymiau_private.posts post
       join gymiau_private.post_groups pg on pg.post_id=post.id
       join gymiau_private.profiles a on a.user_id=post.author_id
       where pg.group_id=gid and post.published_at is not null and post.deleted_at is null
       order by post.published_at desc,post.id desc limit 30
     ) q),'[]'::jsonb));
 else
   raise exception 'Invalid operation' using errcode='22023';
 end if;
 select jsonb_build_object('id',p.id,'path',p.object_path,'archive_path',p.archive_path,'mime',p.mime,
    'published',p.published_at is not null,'deleted',p.deleted_at is not null,
    'groups',(select count(*) from gymiau_private.post_groups pg where pg.post_id=p.id)) into result;
 return result;
end;
$fn$;
revoke all on function gymiau_private.post_action(uuid,text,jsonb) from public,anon,authenticated;
grant execute on function gymiau_private.post_action(uuid,text,jsonb) to authenticated;
create function public.gymiau_post_action(expected_user uuid,operation text,payload jsonb)
returns jsonb language sql security invoker set search_path=''
as $fn$ select gymiau_private.post_action(expected_user,operation,payload); $fn$;
revoke all on function public.gymiau_post_action(uuid,text,jsonb) from public,anon,authenticated;
grant execute on function public.gymiau_post_action(uuid,text,jsonb) to authenticated;
commit;
