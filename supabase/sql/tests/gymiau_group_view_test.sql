begin;
set local role authenticated;
do $test$
declare
 a uuid:='00000000-0000-0000-0000-000000000001';
 b uuid:='00000000-0000-0000-0000-000000000002';
 g uuid:='00000000-0000-0000-0000-000000000081';
 h uuid:='00000000-0000-0000-0000-000000000082';
 p uuid:='00000000-0000-0000-0000-000000000083';
 r jsonb; code text;
begin
 perform set_config('request.jwt.claim.sub',a::text,true);
 perform public.gymiau_action(a,'profile','{"name":"Owner"}');
 r:=public.gymiau_action(a,'create',jsonb_build_object('id',g,'name','Private'));
 code:=r->'groups'->0->>'invite';
 perform set_config('request.jwt.claim.sub',b::text,true);
 perform public.gymiau_action(b,'profile','{"name":"Member"}');
 perform public.gymiau_action(b,'join',jsonb_build_object('code',code));
 r:=public.gymiau_group_view(b,g);
 if (r->>'member_count')::int<>2 or (r->>'owner')::boolean or r->>'invite' is not null then
   raise exception 'Incorrect group header'; end if;
 perform public.gymiau_action(b,'create',jsonb_build_object('id',h,'name','Other'));
 perform set_config('request.jwt.claim.sub',a::text,true);
 r:=public.gymiau_post_action(a,'reserve',jsonb_build_object('id',p,'kind','photo','mime','image/jpeg','caption','Original'));
 insert into storage.objects(bucket_id,name) values('gymiau-posts',r->>'path'),('gymiau-posts',r->>'archive_path');
 perform public.gymiau_post_action(a,'publish',jsonb_build_object('id',p));
 perform set_config('request.jwt.claim.sub',b::text,true);
 r:=public.gymiau_group_view(b,g,p);
 if r->>'caption'<>'Original' then raise exception 'Post detail missing'; end if;
 begin
   perform public.gymiau_group_view(b,h,p);
   raise exception 'Cross-group detail accessible';
 exception when insufficient_privilege then null; end;
 begin
   perform public.gymiau_group_view(a,g,p);
   raise exception 'Spoofed actor';
 exception when insufficient_privilege then null; end;
 perform set_config('request.jwt.claim.sub',a::text,true);
 perform public.gymiau_moderate_post(a,g,p);
 begin
   perform public.gymiau_group_view(a,g,p);
   raise exception 'Moderated detail still visible to author in group';
 exception when insufficient_privilege then null; end;
 perform set_config('request.jwt.claim.sub',b::text,true);
 perform public.gymiau_action(b,'leave',jsonb_build_object('id',g));
 begin
   perform public.gymiau_group_view(b,g);
   raise exception 'Former member sees header';
 exception when insufficient_privilege then null; end;
end $test$;
rollback;
