begin;
set local role authenticated;
do $test$
declare
 a uuid:='00000000-0000-0000-0000-000000000001';
 b uuid:='00000000-0000-0000-0000-000000000002';
 g uuid:='00000000-0000-0000-0000-000000000091';
 h uuid:='00000000-0000-0000-0000-000000000092';
 p uuid:='00000000-0000-0000-0000-000000000093';
 c uuid:='00000000-0000-0000-0000-000000000094';
 r jsonb; invitation text;
begin
 perform set_config('request.jwt.claims','{}',true);
 perform set_config('request.jwt.claim.sub',a::text,true);
 perform public.gymiau_action(a,'profile','{"name":"Owner"}');
 r:=public.gymiau_action(a,'create',jsonb_build_object('id',g,'name','Private'));
 invitation:=r->'groups'->0->>'invite';
 perform public.gymiau_action(a,'create',jsonb_build_object('id',h,'name','Other'));
 perform set_config('request.jwt.claim.sub',b::text,true);
 perform public.gymiau_action(b,'profile','{"name":"Member"}');
 perform public.gymiau_action(b,'join',jsonb_build_object('code',invitation));
 perform set_config('request.jwt.claim.sub',a::text,true);
 r:=public.gymiau_post_action(a,'reserve',jsonb_build_object('id',p,'kind','photo','mime','image/jpeg','caption','Workout'));
 insert into storage.objects(bucket_id,name) values('gymiau-posts',r->>'path'),('gymiau-posts',r->>'archive_path');
 perform public.gymiau_post_action(a,'publish',jsonb_build_object('id',p));
 perform set_config('request.jwt.claim.sub',b::text,true);
 r:=public.gymiau_post_interaction(b,g,p,'react','{"reaction":"love"}');
 if r->>'my_reaction'<>'love' or (r->'reactions'->>'love')::int<>1 then raise exception 'Reaction missing'; end if;
 r:=public.gymiau_post_interaction(b,g,p,'react','{"reaction":"like"}');
 if r->>'my_reaction'<>'like' or r->'reactions'?'love' then raise exception 'Duplicate reaction'; end if;
 r:=public.gymiau_post_interaction(b,g,p,'comment',jsonb_build_object('id',c,'body','Great'));
 r:=public.gymiau_post_interaction(b,g,p,'comment',jsonb_build_object('id',c,'body','Retry'));
 if (r->>'comment_count')::int<>1 then raise exception 'Duplicate comment'; end if;
 r:=public.gymiau_group_feed(b,g);
 if (r->'posts'->0->'interactions'->>'comment_count')::int is distinct from 1
   or r->'posts'->0->'interactions'->>'my_reaction' is distinct from 'like' then
   raise exception 'Feed summary missing'; end if;
 r:=public.gymiau_group_view(b,g,p);
 if (r->'interactions'->>'comment_count')::int is distinct from 1 then raise exception 'Detail summary missing'; end if;
 r:=public.gymiau_post_interaction(b,g,p,'list');
 if r->'comments'->0->>'body'<>'Great' then raise exception 'Retry modified comment'; end if;
 begin
   perform public.gymiau_post_interaction(b,h,p,'list');
   raise exception 'Cross group allowed';
 exception when insufficient_privilege then null; end;
 begin
   perform public.gymiau_post_interaction(a,g,p,'summary');
   raise exception 'Spoofed identity allowed';
 exception when insufficient_privilege then null; end;
 perform set_config('request.jwt.claim.sub',a::text,true);
 r:=public.gymiau_post_interaction(a,h,p,'summary');
 if (r->>'comment_count')::int<>0 or r->'reactions'<>'{}'::jsonb then raise exception 'Cross group leak'; end if;
 begin
   perform public.gymiau_post_interaction(a,g,p,'edit',jsonb_build_object('id',c,'body','Forged'));
   raise exception 'Admin edited foreign comment';
 exception when insufficient_privilege then null; end;
 r:=public.gymiau_post_interaction(a,g,p,'delete',jsonb_build_object('id',c));
 if (r->>'comment_count')::int<>0 then raise exception 'Moderation failed'; end if;
 perform set_config('request.jwt.claim.sub',b::text,true);
 r:=public.gymiau_post_interaction(b,g,p,'comment',jsonb_build_object('id',c,'body','Resurrect'));
 if (r->>'comment_count')::int<>0 then raise exception 'Deleted comment resurrected'; end if;
 perform public.gymiau_action(b,'leave',jsonb_build_object('id',g));
 begin
   perform public.gymiau_post_interaction(b,g,p,'summary');
   raise exception 'Former member allowed';
 exception when insufficient_privilege then null; end;
 perform set_config('request.jwt.claim.sub',a::text,true);
 r:=public.gymiau_post_interaction(a,g,p,'summary');
 if r->'reactions'<>'{}'::jsonb then raise exception 'Former member reaction retained'; end if;
end $test$;
rollback;
