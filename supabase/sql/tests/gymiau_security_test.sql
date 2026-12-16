-- Batch 12 regression: group-local removal, server-side authorization and retry.
begin;
set local role authenticated;
do $$
declare
 a uuid:='00000000-0000-0000-0000-000000000001';
 b uuid:='00000000-0000-0000-0000-000000000002';
 c uuid:='00000000-0000-0000-0000-000000000003';
 g uuid:='00000000-0000-0000-0000-000000000051';
 h uuid:='00000000-0000-0000-0000-000000000052';
 p uuid:='00000000-0000-0000-0000-000000000053';
 r jsonb; code text; path text; archive text;
begin
 perform set_config('request.jwt.claim.sub',b::text,true);
 perform public.gymiau_action(b,'profile','{"name":"Admin"}');
 r:=public.gymiau_action(b,'create',jsonb_build_object('id',g,'name','Moderated'));
 code:=r->'groups'->0->>'invite';
 perform set_config('request.jwt.claim.sub',c::text,true);
 perform public.gymiau_action(c,'profile','{"name":"Member"}');
 perform public.gymiau_action(c,'join',jsonb_build_object('code',code));
 perform set_config('request.jwt.claim.sub',a::text,true);
 perform public.gymiau_action(a,'profile','{"name":"Author"}');
 perform public.gymiau_action(a,'join',jsonb_build_object('code',code));
 perform public.gymiau_action(a,'create',jsonb_build_object('id',h,'name','Other'));
 r:=public.gymiau_post_action(a,'reserve',jsonb_build_object('id',p,'kind','photo','mime','image/jpeg'));
 path:=r->>'path'; archive:=r->>'archive_path';
 insert into storage.objects(bucket_id,name) values('gymiau-posts',path),('gymiau-posts',archive);
 perform public.gymiau_post_action(a,'publish',jsonb_build_object('id',p));
 perform set_config('request.jwt.claim.sub',c::text,true);
 if not exists(select 1 from storage.objects where name=path) then raise exception 'Member denied'; end if;
 begin
   perform public.gymiau_moderate_post(c,g,p);
   raise exception 'Member moderated';
 exception when insufficient_privilege then null; end;
 begin
   perform public.gymiau_moderate_post(b,g,p);
   raise exception 'Actor spoofed';
 exception when insufficient_privilege then null; end;
 perform set_config('request.jwt.claim.sub',b::text,true);
 begin
   perform public.gymiau_moderate_post(b,h,p);
   raise exception 'Unrelated group moderated';
 exception when insufficient_privilege then null; end;
 perform public.gymiau_moderate_post(b,g,p);
 perform public.gymiau_moderate_post(b,g,p);
 if jsonb_array_length(public.gymiau_group_feed(b,g)->'posts')<>0 then
   raise exception 'Moderated post visible'; end if;
 if exists(select 1 from storage.objects where name in (path,archive)) then raise exception 'Admin retains media'; end if;
 perform set_config('request.jwt.claim.sub',c::text,true);
 if exists(select 1 from storage.objects where name in (path,archive)) then raise exception 'Member retains media'; end if;
 perform set_config('request.jwt.claim.sub',a::text,true);
 if jsonb_array_length(public.gymiau_group_feed(a,h)->'posts')<>1 then raise exception 'Other group lost post'; end if;
 if not exists(select 1 from storage.objects where name=path) then raise exception 'Author lost media'; end if;
 r:=public.gymiau_post_action(a,'publish',jsonb_build_object('id',p));
 if (r->>'groups')::int<>1 then raise exception 'Retry restored moderated group'; end if;
end $$;
rollback;
