begin;
set local role authenticated;
do $$
declare
 a uuid:='00000000-0000-0000-0000-000000000001';
 b uuid:='00000000-0000-0000-0000-000000000002';
 c uuid:='00000000-0000-0000-0000-000000000003';
 g uuid:='00000000-0000-0000-0000-000000000071';
 first_id uuid:='00000000-0000-0000-0000-000000000072';
 second_id uuid:='00000000-0000-0000-0000-000000000073';
 r jsonb; code text; first_path text; second_path text;
begin
 perform set_config('request.jwt.claim.sub',a::text,true);
 perform public.gymiau_action(a,'profile','{"name":"Admin"}');
 r:=public.gymiau_action(a,'create',jsonb_build_object('id',g,'name','Banner group'));
 code:=r->'groups'->0->>'invite';
 r:=public.gymiau_banner_action(a,'reserve',g,first_id);
 first_path:=r->>'path';
 insert into storage.objects(bucket_id,name) values('gymiau-banners',first_path);
 if exists(select 1 from storage.objects where bucket_id='gymiau-banners' and name=first_path) then
   raise exception 'Draft readable'; end if;
 perform public.gymiau_banner_action(a,'publish',g,first_id);
 perform set_config('request.jwt.claim.sub',b::text,true);
 perform public.gymiau_action(b,'profile','{"name":"Member"}');
 perform public.gymiau_action(b,'join',jsonb_build_object('code',code));
 if not exists(select 1 from storage.objects where name=first_path) then raise exception 'Member denied'; end if;
 if public.gymiau_banner_action(b,'list')->>g::text is distinct from first_path then raise exception 'Missing banner'; end if;
 begin
   perform public.gymiau_banner_action(b,'remove',g);
   raise exception 'Member removed banner';
 exception when insufficient_privilege then null; end;
 perform set_config('request.jwt.claim.sub',c::text,true);
 if exists(select 1 from storage.objects where name=first_path) then raise exception 'Outsider reads banner'; end if;
 begin
   insert into storage.objects(bucket_id,name) values('gymiau-banners',g::text||'/'||second_id::text||'.jpg');
   raise exception 'Unreserved upload allowed';
 exception when insufficient_privilege then null; end;
 perform set_config('request.jwt.claim.sub',a::text,true);
 r:=public.gymiau_banner_action(a,'reserve',g,second_id);
 second_path:=r->>'path';
 if not exists(select 1 from storage.objects where name=first_path) then raise exception 'Old banner lost before replacement'; end if;
 insert into storage.objects(bucket_id,name) values('gymiau-banners',second_path);
 perform public.gymiau_banner_action(a,'publish',g,second_id);
 if exists(select 1 from storage.objects where name=first_path) then raise exception 'Old banner accessible'; end if;
 if not exists(select 1 from storage.objects where name=second_path) then raise exception 'New banner missing'; end if;
 perform set_config('request.jwt.claim.sub',b::text,true);
 perform public.gymiau_action(b,'leave',jsonb_build_object('id',g));
 if exists(select 1 from storage.objects where name=second_path) then raise exception 'Former member reads banner'; end if;
 perform set_config('request.jwt.claim.sub',a::text,true);
 perform public.gymiau_banner_action(a,'remove',g);
 if exists(select 1 from storage.objects where name=second_path) then raise exception 'Removed banner readable'; end if;
end $$;
reset role;
do $$
declare token text; paths jsonb;
begin
 select k.token into token from gymiau_private.maintenance_key k;
 paths:=gymiau_private.banner_cleanup(token);
 if jsonb_array_length(paths)<>2 then raise exception 'Retired banners not scheduled for cleanup'; end if;
end $$;
rollback;
