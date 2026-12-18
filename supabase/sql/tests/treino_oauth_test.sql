-- Verify the staged OAuth candidate and Batch 18 route in the disposable CI database.
begin;
grant execute on function miau_oauth_private.pre_request() to authenticated;
set local role authenticated;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000001',true);
select set_config('request.jwt.claims','{"client_id":"093ea7f5-4a7c-493a-9030-93d99788a374","session_id":"10000000-0000-0000-0000-000000000001"}',true);
select set_config('request.path','/rpc/gymiau_post_interaction',true);
do $$ begin
  if miau_oauth_private.app_allowed('miau-treino') then raise exception 'disabled client allowed'; end if;
  begin perform miau_oauth_private.pre_request(); raise exception 'disabled route allowed'; exception when insufficient_privilege then null; end;
end $$;
reset role;
update miau_oauth_private.clients set enabled=true where app_id='miau-treino';
set local role authenticated;
do $$ declare route text; n integer; begin
  if not miau_oauth_private.app_allowed('miau-treino') then raise exception 'valid Treino denied'; end if;
  if miau_oauth_private.app_allowed('miauboxd') then raise exception 'wrong app allowed'; end if;
  if public.gymiau_list_notices('00000000-0000-0000-0000-000000000001') is distinct from '[]'::jsonb
    or public.gymiau_read_notice('00000000-0000-0000-0000-000000000001','00000000-0000-0000-0000-0000000000ff')
  then raise exception 'Valid Treino OAuth notice RPC result invalid'; end if;
  select count(*) into n from public.miau_backups;
  if n<>1 then raise exception 'backup isolation failed: %', n; end if;
  foreach route in array array['/miau_backups','/rpc/gymiau_action','/rpc/gymiau_group_view','/rpc/gymiau_group_ranking','/rpc/gymiau_post_action','/rpc/gymiau_group_feed','/rpc/gymiau_moderate_post','/rpc/gymiau_banner_action','/rpc/gymiau_fitness_action','/rpc/gymiau_post_interaction','/rpc/gymiau_list_notices','/rpc/gymiau_read_notice'] loop
    perform set_config('request.path',route,true);
    perform miau_oauth_private.pre_request();
  end loop;
  foreach route in array array['/miauboxd_social_profiles','/rpc/miauboxd_award_cast_vote','/miau_treino_web_push','/rpc/miau_treino_register_push','/rpc/gymiau_post_interaction_extra','/rpc/gymiau_list_notices_extra','/rpc/unapproved',''] loop
    perform set_config('request.path',route,true);
    begin perform miau_oauth_private.pre_request(); raise exception 'unexpected route allowed: %',route; exception when insufficient_privilege then null; end;
  end loop;
  begin
    insert into public.miau_backups values ('00000000-0000-0000-0000-000000000003','miau-treino','{}');
    raise exception 'cross-user insert allowed';
  exception when insufficient_privilege then null; end;
  begin
    insert into public.miau_backups values ('00000000-0000-0000-0000-000000000001','miau-remedios','{}');
    raise exception 'cross-app insert allowed';
  exception when insufficient_privilege then null; end;
end $$;
-- Mismatched subject/session and revoked consent are denied.
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000002',true);
select set_config('request.path','/rpc/gymiau_post_interaction',true);
do $$ begin
  if miau_oauth_private.app_allowed('miau-treino') then raise exception 'wrong subject allowed'; end if;
  begin perform miau_oauth_private.pre_request(); raise exception 'wrong subject route allowed'; exception when insufficient_privilege then null; end;
end $$;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000001',true);
reset role;
update auth.oauth_consents set revoked_at=now() where client_id='093ea7f5-4a7c-493a-9030-93d99788a374';
set local role authenticated;
do $$ begin
  if miau_oauth_private.app_allowed('miau-treino') then raise exception 'revoked consent allowed'; end if;
  begin perform miau_oauth_private.pre_request(); raise exception 'revoked consent route allowed'; exception when insufficient_privilege then null; end;
end $$;
-- Existing Miauboxd and ordinary login continue working.
select set_config('request.jwt.claims','{"client_id":"47128ba6-85fd-4eae-b1b3-fba54ce7138a","session_id":"10000000-0000-0000-0000-000000000002"}',true);
select set_config('request.path','/miauboxd_social_profiles',true);
select miau_oauth_private.pre_request();
select set_config('request.path','/rpc/gymiau_action',true);
do $$ begin begin perform miau_oauth_private.pre_request(); raise exception 'Miauboxd accessed Gymiau'; exception when insufficient_privilege then null; end; end $$;
select set_config('request.path','/rpc/gymiau_post_interaction',true);
do $$ begin begin perform miau_oauth_private.pre_request(); raise exception 'Miauboxd accessed Gymiau interactions'; exception when insufficient_privilege then null; end; end $$;
select set_config('request.path','/rpc/gymiau_list_notices',true);
do $$ begin begin perform miau_oauth_private.pre_request(); raise exception 'Miauboxd accessed Gymiau notices'; exception when insufficient_privilege then null; end; end $$;
select set_config('request.path','/rpc/gymiau_read_notice',true);
do $$ begin begin perform miau_oauth_private.pre_request(); raise exception 'Miauboxd marked Gymiau notice read'; exception when insufficient_privilege then null; end; end $$;
do $$ begin
  begin perform public.gymiau_list_notices('00000000-0000-0000-0000-000000000001');
    raise exception 'Miauboxd called Gymiau notice list RPC directly';
  exception when insufficient_privilege then null; end;
  begin perform public.gymiau_read_notice('00000000-0000-0000-0000-000000000001','00000000-0000-0000-0000-0000000000ff');
    raise exception 'Miauboxd called Gymiau notice read RPC directly';
  exception when insufficient_privilege then null; end;
end $$;
select set_config('request.jwt.claims','{}',true);
select miau_oauth_private.pre_request();
do $$ begin if (select count(*) from public.miau_backups)<>2 then raise exception 'ordinary session regression'; end if; end $$;
rollback;
