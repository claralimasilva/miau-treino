-- Exercise retention boundaries and private authorization with a disposable DB.
begin;
do $$
declare
 a uuid:='00000000-0000-0000-0000-000000000001';
 g uuid:='00000000-0000-0000-0000-000000000041';
 p uuid:='00000000-0000-0000-0000-000000000051';
 recent uuid:='00000000-0000-0000-0000-000000000052';
 token text; path text; small text; r jsonb;
begin
 if has_function_privilege('authenticated','public.gymiau_maintenance(text,text,uuid)','execute') or
    has_function_privilege('anon','public.gymiau_maintenance(text,text,uuid)','execute') then
   raise exception 'Maintenance exposed';
 end if;
 select k.token into token from gymiau_private.maintenance_key k;
 perform set_config('request.jwt.claim.sub',a::text,true);
 perform public.gymiau_action(a,'profile','{"name":"A"}');
 perform public.gymiau_action(a,'create',jsonb_build_object('id',g,'name','G'));
 r:=public.gymiau_post_action(a,'reserve',jsonb_build_object('id',p,'kind','photo','mime','image/png'));
 path:=r->>'path'; small:=r->>'archive_path';
 insert into storage.objects(bucket_id,name) values('gymiau-posts',path),('gymiau-posts',small);
 perform public.gymiau_post_action(a,'publish',jsonb_build_object('id',p));
 begin
   perform public.gymiau_maintenance(token,'switch',p);
   raise exception 'Early archival allowed';
 exception when invalid_parameter_value then null;
 end;
 update gymiau_private.posts set published_at=now()-interval '60 days' where id=p;
 r:=public.gymiau_maintenance(token,'list');
 if not exists(select 1 from jsonb_array_elements(r) x where x->>'id'=p::text and x->>'action'='archive') then
   raise exception 'Due archive missing';
 end if;
 delete from storage.objects where name=small;
 begin
   perform public.gymiau_maintenance(token,'switch',p);
   raise exception 'Missing archive accepted';
 exception when invalid_parameter_value then null;
 end;
 insert into storage.objects(bucket_id,name) values('gymiau-posts',small);
 perform public.gymiau_maintenance(token,'switch',p);
 perform public.gymiau_maintenance(token,'switch',p);
 r:=public.gymiau_post_action(a,'feed',jsonb_build_object('group',g));
 if r->'posts'->0->>'object_path'<>small then raise exception 'Feed did not switch'; end if;
 if gymiau_private.media_access(path,'read') then raise exception 'Retired original still readable'; end if;
 if not gymiau_private.media_access(small,'read') then raise exception 'Archive inaccessible'; end if;
 delete from storage.objects where name=path;
 r:=public.gymiau_maintenance(token,'list');
 if exists(select 1 from jsonb_array_elements(r) x where x->>'id'=p::text) then raise exception 'Already-cleaned archive returned'; end if;
 perform public.gymiau_post_action(a,'reserve',jsonb_build_object('id',recent,'kind','photo','mime','image/png'));
 update gymiau_private.posts set created_at=now()-interval '25 hours' where id=recent;
 perform public.gymiau_maintenance(token,'list');
 if not exists(select 1 from gymiau_private.posts where id=recent and deleted_at is not null) then
   raise exception 'Expired draft retained';
 end if;
 begin
   perform public.gymiau_maintenance('bad','list');
   raise exception 'Wrong token accepted';
 exception when insufficient_privilege then null;
 end;
end $$;
rollback;
