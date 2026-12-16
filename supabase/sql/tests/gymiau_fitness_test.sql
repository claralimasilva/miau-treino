begin;
set local role authenticated;
do $$
declare
 a uuid:='00000000-0000-0000-0000-000000000001';
 b uuid:='00000000-0000-0000-0000-000000000002';
 g uuid:='00000000-0000-0000-0000-000000000021';
 h uuid:='00000000-0000-0000-0000-000000000022';
 p uuid:='00000000-0000-0000-0000-000000000031';
 q uuid:='00000000-0000-0000-0000-000000000032';
 body jsonb; r jsonb; path text; archive text;
begin
 perform set_config('request.jwt.claim.sub',a::text,true);
 perform public.gymiau_action(a,'profile','{"name":"A"}');
 perform public.gymiau_action(a,'create',jsonb_build_object('id',g,'name','Selected'));
 perform public.gymiau_action(a,'create',jsonb_build_object('id',h,'name','Unselected'));
 body:=jsonb_build_object('id',p,'kind','workout','session','fitness:'||repeat('a',64),
   'mime','image/png','groups',jsonb_build_array(g),'started_at',now());
 begin
   perform public.gymiau_post_action(a,'reserve',body);
   raise exception 'Legacy reservation accepted fitness key';
 exception when invalid_parameter_value then null;
 end;
 r:=public.gymiau_fitness_action(a,'reserve',body);
 path:=r->>'path'; archive:=r->>'archive_path';
 begin
   perform public.gymiau_fitness_action(a,'reserve',body||jsonb_build_object('groups',jsonb_build_array(h)));
   raise exception 'Destinations changed on retry';
 exception when invalid_parameter_value then null;
 end;
 insert into storage.objects(bucket_id,name) values('gymiau-posts',path),('gymiau-posts',archive);
 begin
   perform public.gymiau_post_action(a,'publish',jsonb_build_object('id',p));
   raise exception 'Legacy publish bypassed scope';
 exception when insufficient_privilege then null;
 end;
 r:=public.gymiau_fitness_action(a,'publish',jsonb_build_object('id',p));
 if (r->>'groups')::int<>1 then raise exception 'Wrong destinations'; end if;
 r:=public.gymiau_group_feed(a,h);
 if jsonb_array_length(r->'posts')<>0 then raise exception 'Unselected group received post'; end if;
 r:=public.gymiau_group_ranking(a,g,'all');
 if (r->'rows'->0->>'days')::int<>1 then raise exception 'Fitness not counted'; end if;
 r:=public.gymiau_fitness_action(a,'reserve',body||jsonb_build_object('id',q));
 if r->>'id'<>p::text or not (r->>'published')::boolean then raise exception 'Duplicate fitness post'; end if;
 perform set_config('request.jwt.claim.sub',b::text,true);
 begin
   perform public.gymiau_fitness_action(a,'reserve',body);
   raise exception 'Cross-account access';
 exception when insufficient_privilege then null;
 end;
 perform set_config('request.jwt.claim.sub',a::text,true);
 perform public.gymiau_post_action(a,'delete',jsonb_build_object('id',p));
 r:=public.gymiau_fitness_action(a,'reserve',body);
 if not (r->>'deleted')::boolean then raise exception 'Deleted session resurrected'; end if;
end $$;
rollback;
