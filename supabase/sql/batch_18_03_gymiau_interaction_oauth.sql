-- Extend only the staged Treino OAuth route list. Review live definition before rollout.
begin;
do $patch$
declare
  ddl text := pg_catalog.pg_get_functiondef('miau_oauth_private.pre_request()'::regprocedure);
  anchor constant text := $anchor$if miau_oauth_private.app_allowed('miau-treino') and
      coalesce(route, '') in (
        '/miau_backups',$anchor$;
  added constant text := $anchor$if miau_oauth_private.app_allowed('miau-treino') and
      coalesce(route, '') in (
        '/rpc/gymiau_post_interaction',
        '/miau_backups',$anchor$;
begin
  if pg_catalog.to_regprocedure('public.gymiau_post_interaction(uuid,uuid,uuid,text,jsonb)') is null then
    raise exception 'Install Gymiau interactions RPC before OAuth route';
  end if;
  if strpos(ddl, added) > 0 then
    if length(ddl)-length(replace(ddl, '''/rpc/gymiau_post_interaction''', '')) <> length('''/rpc/gymiau_post_interaction''') then
      raise exception 'Duplicate Gymiau OAuth interaction route; review guard manually';
    end if;
    return;
  end if;
  if strpos(ddl, '''/rpc/gymiau_post_interaction''') > 0 or
     length(ddl)-length(replace(ddl, anchor, '')) <> length(anchor) then
    raise exception 'Unexpected pre_request definition; review OAuth guard manually';
  end if;
  execute replace(ddl, anchor, added);
end;
$patch$;
commit;
