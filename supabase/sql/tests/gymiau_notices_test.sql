-- Test through the same authenticated RPCs as the app. Disposable DB only.
begin;
set local role authenticated;
do $test$
declare
  a constant uuid:='00000000-0000-0000-0000-000000000001';
  b constant uuid:='00000000-0000-0000-0000-000000000002';
  c constant uuid:='00000000-0000-0000-0000-000000000003';
  g constant uuid:='00000000-0000-0000-0000-000000000081';
  h constant uuid:='00000000-0000-0000-0000-000000000082';
  p constant uuid:='00000000-0000-0000-0000-000000000083';
  p2 constant uuid:='00000000-0000-0000-0000-000000000084';
  c1 constant uuid:='00000000-0000-0000-0000-000000000085';
  g_code text;
  h_code text;
  r jsonb;
  n jsonb;
  post_notice uuid;
  comment_notice uuid;
  first_read text;
begin
  if has_table_privilege('authenticated','gymiau_private.notices','SELECT,INSERT,UPDATE,DELETE')
    or has_table_privilege('authenticated','gymiau_private.notice_targets','SELECT,INSERT,UPDATE,DELETE')
    or has_function_privilege('anon','public.gymiau_list_notices(uuid,int)','EXECUTE')
    or has_function_privilege('anon','public.gymiau_read_notice(uuid,uuid)','EXECUTE')
  then raise exception 'Notices expose direct storage or anon RPC execution'; end if;
  perform set_config('request.jwt.claims','{}',true);
  perform set_config('request.jwt.claim.sub',a::text,true);
  perform public.gymiau_action(a,'profile','{"name":"Owner"}');
  g_code:=public.gymiau_action(a,'create',jsonb_build_object('id',g,'name','Group G'))->'groups'->0->>'invite';
  h_code:=(
    select x->>'invite' from jsonb_array_elements(
      public.gymiau_action(a,'create',jsonb_build_object('id',h,'name','Group H'))->'groups') x
    where x->>'id'=h::text
  );
  perform set_config('request.jwt.claim.sub',b::text,true);
  perform public.gymiau_action(b,'profile','{"name":"Reader"}');
  perform public.gymiau_action(b,'join',jsonb_build_object('code',g_code));
  perform public.gymiau_action(b,'join',jsonb_build_object('code',h_code));
  perform set_config('request.jwt.claim.sub',c::text,true);
  perform public.gymiau_action(c,'profile','{"name":"Outsider"}');
  perform set_config('request.jwt.claim.sub',a::text,true);
  r:=public.gymiau_post_action(a,'reserve',jsonb_build_object('id',p,'kind','photo','mime','image/jpeg','caption','Today’s workout'));
  insert into storage.objects(bucket_id,name) values('gymiau-posts',r->>'path'),('gymiau-posts',r->>'archive_path');
  perform set_config('request.jwt.claim.sub',b::text,true);
  if public.gymiau_list_notices(b) is distinct from '[]'::jsonb then raise exception 'Draft generated a notice'; end if;
  perform set_config('request.jwt.claim.sub',a::text,true);
  perform public.gymiau_post_action(a,'publish',jsonb_build_object('id',p));
  perform public.gymiau_post_action(a,'publish',jsonb_build_object('id',p));
  if public.gymiau_list_notices(a) is distinct from '[]'::jsonb then raise exception 'Author notified of own post'; end if;

  perform set_config('request.jwt.claim.sub',b::text,true);
  r:=public.gymiau_list_notices(b);
  n:=r->0;
  post_notice:=(n->>'id')::uuid;
  if jsonb_array_length(r) is distinct from 1 or post_notice is null
    or n->>'kind' is distinct from 'post' or n->>'actor_name' is distinct from 'Owner'
    or n->>'caption' is distinct from 'Today’s workout' or n->>'group_id' is distinct from g::text
    or n->>'post_id' is distinct from p::text or n->'read_at' is distinct from 'null'::jsonb
    or n-array['id','kind','actor_name','caption','group_id','post_id','created_at','read_at'] <> '{}'::jsonb
  then raise exception 'Invalid or duplicated post notice: %',r; end if;
  perform set_config('request.jwt.claim.sub',c::text,true);
  if public.gymiau_list_notices(c) is distinct from '[]'::jsonb
    or public.gymiau_read_notice(c,post_notice)
  then raise exception 'Outsider read a notice'; end if;
  begin
    perform public.gymiau_list_notices(b);
    raise exception 'Spoofed inbox actor';
  exception when insufficient_privilege then null; end;
  begin
    perform public.gymiau_read_notice(b,post_notice);
    raise exception 'Spoofed read actor';
  exception when insufficient_privilege then null; end;

  perform set_config('request.jwt.claim.sub',a::text,true);
  perform public.gymiau_post_interaction(a,g,p,'react','{"reaction":"love"}');
  perform public.gymiau_post_interaction(a,g,p,'comment',jsonb_build_object('id','00000000-0000-0000-0000-000000000086','body','Own comment'));
  if public.gymiau_list_notices(a) is distinct from '[]'::jsonb then raise exception 'Self-interaction generated a notice'; end if;
  perform set_config('request.jwt.claim.sub',b::text,true);
  perform public.gymiau_post_interaction(b,g,p,'react','{"reaction":"love"}');
  perform public.gymiau_post_interaction(b,g,p,'react','{"reaction":"like"}');
  perform public.gymiau_post_interaction(b,g,p,'react','{"reaction":"like"}');
  perform public.gymiau_post_interaction(b,g,p,'react','{"reaction":null}');
  perform public.gymiau_post_interaction(b,g,p,'react','{"reaction":"like"}');
  perform public.gymiau_post_interaction(b,g,p,'comment',jsonb_build_object('id',c1,'body','Private body'));
  perform public.gymiau_post_interaction(b,g,p,'comment',jsonb_build_object('id',c1,'body','Retry'));
  perform public.gymiau_post_interaction(b,g,p,'edit',jsonb_build_object('id',c1,'body','Edited body'));
  if jsonb_array_length(public.gymiau_list_notices(b)) is distinct from 1
  then raise exception 'Interactions notified someone other than the post author'; end if;

  perform set_config('request.jwt.claim.sub',a::text,true);
  r:=public.gymiau_list_notices(a);
  comment_notice:=(r->0->>'id')::uuid;
  if jsonb_array_length(r) is distinct from 2 or comment_notice is null
    or r->0->>'kind' is distinct from 'comment' or r->1->>'kind' is distinct from 'reaction'
    or r->0->>'actor_name' is distinct from 'Reader' or r->1->>'actor_name' is distinct from 'Reader'
    or r->0->'caption' is distinct from 'null'::jsonb or r->1->'caption' is distinct from 'null'::jsonb
    or r::text like '%Edited body%' or r::text like '%'||b::text||'%'
    or jsonb_array_length(public.gymiau_list_notices(a,1)) is distinct from 1
    or public.gymiau_list_notices(a,1)->0->>'id' is distinct from comment_notice::text
    or public.gymiau_read_notice(a,post_notice)
  then raise exception 'Invalid interaction notices or leakage: %',r; end if;
  if not public.gymiau_read_notice(a,comment_notice) then raise exception 'Could not mark own notice read'; end if;
  first_read:=public.gymiau_list_notices(a)->0->>'read_at';
  if first_read is null or not public.gymiau_read_notice(a,comment_notice)
    or public.gymiau_list_notices(a)->0->>'read_at' is distinct from first_read
    or public.gymiau_list_notices(a)->1->'read_at' is distinct from 'null'::jsonb
  then raise exception 'Read state not persisted idempotently'; end if;
  perform public.gymiau_post_interaction(a,g,p,'delete',jsonb_build_object('id',c1));
  if public.gymiau_read_notice(a,comment_notice)
    or jsonb_array_length(public.gymiau_list_notices(a)) is distinct from 1
  then raise exception 'Deleted comment notice still visible'; end if;

  perform set_config('request.jwt.claim.sub',b::text,true);
  perform public.gymiau_action(b,'leave',jsonb_build_object('id',g));
  n:=public.gymiau_list_notices(b)->0;
  if n->>'id' is distinct from post_notice::text or n->>'group_id' is distinct from h::text
  then raise exception 'Remaining cross-post target not preserved'; end if;
  perform set_config('request.jwt.claim.sub',a::text,true);
  if public.gymiau_list_notices(a) is distinct from '[]'::jsonb then raise exception 'Former member reaction leaked'; end if;
  perform set_config('request.jwt.claim.sub',b::text,true);
  perform public.gymiau_action(b,'join',jsonb_build_object('code',g_code));
  perform public.gymiau_action(b,'leave',jsonb_build_object('id',h));
  if public.gymiau_list_notices(b) is distinct from '[]'::jsonb
    or public.gymiau_read_notice(b,post_notice)
  then raise exception 'Leave or rejoin exposed a historical notice'; end if;

  perform set_config('request.jwt.claim.sub',c::text,true);
  perform public.gymiau_action(c,'join',jsonb_build_object('code',g_code));
  if public.gymiau_list_notices(c) is distinct from '[]'::jsonb then raise exception 'Late join backfilled notices'; end if;
  perform set_config('request.jwt.claim.sub',a::text,true);
  r:=public.gymiau_post_action(a,'reserve',jsonb_build_object('id',p2,'kind','photo','mime','image/jpeg','caption','Second'));
  insert into storage.objects(bucket_id,name) values('gymiau-posts',r->>'path'),('gymiau-posts',r->>'archive_path');
  perform public.gymiau_post_action(a,'publish',jsonb_build_object('id',p2));
  perform public.gymiau_post_action(a,'edit',jsonb_build_object('id',p2,'caption','Second edited'));
  perform set_config('request.jwt.claim.sub',c::text,true);
  r:=public.gymiau_list_notices(c);
  if jsonb_array_length(r) is distinct from 1 or r->0->>'caption' is distinct from 'Second edited'
  then raise exception 'New member missing eligible post or duplicate on edit'; end if;
  post_notice:=(r->0->>'id')::uuid;
  perform set_config('request.jwt.claim.sub',a::text,true);
  perform public.gymiau_post_action(a,'delete',jsonb_build_object('id',p2));
  perform set_config('request.jwt.claim.sub',c::text,true);
  if public.gymiau_list_notices(c) is distinct from '[]'::jsonb
    or public.gymiau_read_notice(c,post_notice)
  then raise exception 'Deleted post exposed an inbox preview'; end if;
end $test$;
rollback;
