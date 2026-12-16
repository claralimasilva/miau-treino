-- Batch 12: quotas, tombstones, cleanup, and access after account deletion.
begin;
set local role authenticated;
do $$
declare
 a uuid:='00000000-0000-0000-0000-000000000001';
 g uuid:='00000000-0000-0000-0000-000000000061';
 p uuid; first_id uuid; r jsonb;
begin
 perform set_config('request.jwt.claim.sub',a::text,true);
 perform public.gymiau_action(a,'profile','{"name":"Quota"}');
 perform public.gymiau_action(a,'create',jsonb_build_object('id',g,'name','Quota'));
 for i in 1..20 loop
   p:=gen_random_uuid();
   if i=1 then first_id:=p; end if;
   perform public.gymiau_post_action(a,'reserve',jsonb_build_object('id',p,'kind','photo','mime','image/jpeg','caption','Private'));
 end loop;
 perform public.gymiau_post_action(a,'reserve',jsonb_build_object('id',first_id,'kind','photo','mime','image/jpeg'));
 perform public.gymiau_post_action(a,'delete',jsonb_build_object('id',first_id));
 begin
   perform public.gymiau_post_action(a,'reserve',jsonb_build_object('id',gen_random_uuid(),'kind','photo','mime','image/jpeg'));
   raise exception 'Daily quota bypassed by delete';
 exception when invalid_parameter_value then null; end;
 for i in 2..30 loop
   perform public.gymiau_action(a,'create',jsonb_build_object('id',gen_random_uuid(),'name','Quota'));
 end loop;
 r:=public.gymiau_action(a,'create',jsonb_build_object('id',g,'name','Quota'));
 if jsonb_array_length(r->'groups')<>30 then raise exception 'Group retry failed'; end if;
 begin
   perform public.gymiau_action(a,'create',jsonb_build_object('id',gen_random_uuid(),'name','Excess'));
   raise exception 'Group quota bypassed';
 exception when invalid_parameter_value then null; end;
end $$;
reset role;
do $$
begin
 if exists(select 1 from gymiau_private.posts where deleted_at is not null and caption<>'') then
   raise exception 'Deleted caption retained'; end if;
end $$;
delete from auth.users where id='00000000-0000-0000-0000-000000000001';
do $$
begin
 if exists(select 1 from gymiau_private.posts where author_id is null and (deleted_at is null or caption<>'' or session_id is not null)) then
   raise exception 'Deleted account data retained'; end if;
end $$;
rollback;
