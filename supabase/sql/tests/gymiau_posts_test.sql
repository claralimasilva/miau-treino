-- Run after the Batch 9 tests (which roll back) and Storage fixture.
begin;
set local role authenticated;
do $$
declare
 a uuid:='00000000-0000-0000-0000-000000000001';
 b uuid:='00000000-0000-0000-0000-000000000002';
 c uuid:='00000000-0000-0000-0000-000000000003';
 g uuid:='00000000-0000-0000-0000-000000000021';
 h uuid:='00000000-0000-0000-0000-000000000022';
 j uuid:='00000000-0000-0000-0000-000000000023';
 p uuid:='00000000-0000-0000-0000-000000000031';
 q uuid:='00000000-0000-0000-0000-000000000032';
 code_g text; code_h text; code_j text; path text; archive text; r jsonb;
begin
 perform set_config('request.jwt.claim.sub',a::text,true);
 perform public.gymiau_action(a,'profile','{"name":"A"}');
 r:=public.gymiau_action(a,'create',jsonb_build_object('id',g,'name','One'));
 code_g:=r->'groups'->0->>'invite';
 r:=public.gymiau_action(a,'create',jsonb_build_object('id',h,'name','Two'));
 select x->>'invite' into code_h from jsonb_array_elements(r->'groups') x where x->>'id'=h::text;
 perform set_config('request.jwt.claim.sub',b::text,true);
 perform public.gymiau_action(b,'profile','{"name":"B"}');
 perform public.gymiau_action(b,'join',jsonb_build_object('code',code_g));
 perform set_config('request.jwt.claim.sub',c::text,true);
 perform public.gymiau_action(c,'profile','{"name":"C"}');
 r:=public.gymiau_action(c,'create',jsonb_build_object('id',j,'name','Three'));
 code_j:=r->'groups'->0->>'invite';
 perform set_config('request.jwt.claim.sub',a::text,true);
 r:=public.gymiau_post_action(a,'reserve',jsonb_build_object('id',p,'kind','workout','session','local-record-1','mime','image/png','caption','Finished'));
 path:=r->>'path';
 archive:=r->>'archive_path';
 begin
   perform public.gymiau_post_action(a,'publish',jsonb_build_object('id',p));
   raise exception 'Published without upload';
 exception when invalid_parameter_value then null;
 end;
 insert into storage.objects(bucket_id,name) values('gymiau-posts',path),('gymiau-posts',archive);
 perform set_config('request.jwt.claim.sub',b::text,true);
 if exists(select 1 from storage.objects where name=path) then raise exception 'Draft visible'; end if;
 perform set_config('request.jwt.claim.sub',a::text,true);
 r:=public.gymiau_post_action(a,'publish',jsonb_build_object('id',p));
 if (r->>'groups')::int<>2 then raise exception 'Not distributed to all groups'; end if;
 r:=public.gymiau_post_action(a,'reserve',jsonb_build_object('id',q,'kind','workout','session','local-record-1','mime','image/png'));
 if r->>'id'<>p::text or not (r->>'published')::boolean then raise exception 'Duplicate workout'; end if;
 perform public.gymiau_action(a,'join',jsonb_build_object('code',code_j));
 r:=public.gymiau_post_action(a,'publish',jsonb_build_object('id',p));
 if (r->>'groups')::int<>2 then raise exception 'Retry changed destination groups'; end if;
 r:=public.gymiau_post_action(a,'feed',jsonb_build_object('group',j));
 if jsonb_array_length(r->'posts')<>0 then raise exception 'Retroactive distribution'; end if;
 perform public.gymiau_post_action(a,'edit',jsonb_build_object('id',p,'caption','Edited'));
 r:=public.gymiau_post_action(a,'feed',jsonb_build_object('group',h));
 if r->'posts'->0->>'caption'<>'Edited' then raise exception 'Edit missing'; end if;
 perform set_config('request.jwt.claim.sub',b::text,true);
 if not exists(select 1 from storage.objects where name=path) then raise exception 'Member cannot read'; end if;
 begin
   perform public.gymiau_post_action(b,'delete',jsonb_build_object('id',p));
   raise exception 'Non-author delete';
 exception when insufficient_privilege then null;
 end;
 r:=public.gymiau_group_feed(b,g);
 if jsonb_array_length(r->'posts')<>1 or r->'posts'->0->>'author_name'<>'A'
   or r->'posts'->0->>'caption'<>'Edited'
   or r->'posts'->0->>'kind'<>'workout'
   or (r->'posts'->0->>'mine')::boolean then raise exception 'Incorrect feed metadata'; end if;
 r:=public.gymiau_group_feed(b,g,(r->'posts'->0->>'published_at')::timestamptz,p);
 if jsonb_array_length(r->'posts')<>0 then raise exception 'Cursor repeated item'; end if;
 begin
   perform public.gymiau_group_feed(b,h);
   raise exception 'Unrelated feed accessible';
 exception when insufficient_privilege then null;
 end;
 r:=public.gymiau_post_action(b,'feed',jsonb_build_object('group',g));
 if jsonb_array_length(r->'posts')<>1 then raise exception 'Missing post'; end if;
 perform public.gymiau_action(b,'leave',jsonb_build_object('id',g));
 if exists(select 1 from storage.objects where name=path) then raise exception 'Former member can read'; end if;
 begin
   perform public.gymiau_group_feed(b,g);
   raise exception 'Former member can read feed';
 exception when insufficient_privilege then null;
 end;
 perform set_config('request.jwt.claim.sub',c::text,true);
 if exists(select 1 from storage.objects where name=path) then raise exception 'Unrelated group can read'; end if;
 perform set_config('request.jwt.claim.sub',a::text,true);
 perform public.gymiau_post_action(a,'delete',jsonb_build_object('id',p));
 delete from storage.objects where name in (path,archive);
 if exists(select 1 from storage.objects where name=path) then raise exception 'Delete failed'; end if;
 r:=public.gymiau_post_action(a,'feed',jsonb_build_object('group',h));
 if jsonb_array_length(r->'posts')<>0 then raise exception 'Deleted post visible'; end if;
end $$;
rollback;

-- Separate fixture transaction: 25 posts with identical publication timestamps.
-- Seed directly as the database owner to avoid the daily upload quota.
begin;
set local role authenticated;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000001',true);
select public.gymiau_action('00000000-0000-0000-0000-000000000001','profile','{"name":"Pagination"}');
select public.gymiau_action('00000000-0000-0000-0000-000000000001','create','{"id":"00000000-0000-0000-0000-000000000041","name":"Pagination"}');
reset role;
insert into gymiau_private.posts(id,author_id,object_path,kind,mime,published_at)
select ('00000000-0000-0000-0000-'||lpad(i::text,12,'0'))::uuid,
  '00000000-0000-0000-0000-000000000001',
  '00000000-0000-0000-0000-000000000001/'||('00000000-0000-0000-0000-'||lpad(i::text,12,'0'))||'.jpg',
  'photo','image/jpeg',now()
from generate_series(101,125) i;
insert into gymiau_private.post_groups(post_id,group_id)
select id,'00000000-0000-0000-0000-000000000041' from gymiau_private.posts
where author_id='00000000-0000-0000-0000-000000000001';
set local role authenticated;
do $$
declare
 a uuid:='00000000-0000-0000-0000-000000000001';
 g uuid:='00000000-0000-0000-0000-000000000041';
 first_page jsonb;
 second_page jsonb;
 last_row jsonb;
begin
 first_page:=public.gymiau_group_feed(a,g)->'posts';
 if jsonb_array_length(first_page)<>20 then raise exception 'First page size'; end if;
 last_row:=first_page->19;
 second_page:=public.gymiau_group_feed(a,g,(last_row->>'published_at')::timestamptz,(last_row->>'id')::uuid)->'posts';
 if jsonb_array_length(second_page)<>5 then raise exception 'Second page size'; end if;
 if exists(select 1 from jsonb_array_elements(first_page) x
   join jsonb_array_elements(second_page) y on x->>'id'=y->>'id') then
   raise exception 'Overlapping cursor pages';
 end if;
 if first_page->0->>'id'<>'00000000-0000-0000-0000-000000000125'
    or second_page->4->>'id'<>'00000000-0000-0000-0000-000000000101' then
    raise exception 'Incorrect tie-break ordering';
 end if;
end $$;
rollback;
