-- Run after auth_fixture.sql and batch_09_01_gymiau_groups.sql in a disposable DB.
begin;
do $$
begin
 if has_function_privilege('anon','public.gymiau_action(uuid,text,jsonb)','execute') then
   raise exception 'Anonymous execute allowed';
 end if;
 if has_table_privilege('authenticated','gymiau_private.groups','select') then
   raise exception 'Direct group access allowed';
 end if;
end $$;
set local role authenticated;
do $$
declare
 a uuid := '00000000-0000-0000-0000-000000000001';
 b uuid := '00000000-0000-0000-0000-000000000002';
 c uuid := '00000000-0000-0000-0000-000000000003';
 g uuid := '00000000-0000-0000-0000-000000000011';
 h uuid := '00000000-0000-0000-0000-000000000012';
 first_code text; second_code text; result jsonb;
begin
 perform set_config('request.jwt.claim.sub',a::text,true);
 perform public.gymiau_action(a,'profile','{"name":"A"}');
 result:=public.gymiau_action(a,'avatar',jsonb_build_object('rgba',encode(decode(repeat('00',16384),'hex'),'base64')));
 if length(decode(result->>'avatar','base64'))<>16384 then raise exception 'Avatar missing'; end if;
 begin
   perform public.gymiau_action(a,'avatar','{"rgba":"AAAA"}');
   raise exception 'Invalid avatar accepted';
 exception when check_violation then null;
 end;
 result:=public.gymiau_action(a,'create',jsonb_build_object('id',g,'name','A group'));
 first_code:=result->'groups'->0->>'invite';
 perform public.gymiau_action(a,'create',jsonb_build_object('id',h,'name','B group'));
 result:=public.gymiau_action(a,'list','{}');
 select item.value->>'invite' into second_code from jsonb_array_elements(result->'groups') as item(value) where item.value->>'id'=h::text;
 if jsonb_array_length(result->'groups')<>2 or first_code is null or second_code is null then
   raise exception 'Multiple groups failed';
 end if;
 perform set_config('request.jwt.claim.sub',b::text,true);
 perform public.gymiau_action(b,'profile','{"name":"B"}');
 result:=public.gymiau_action(b,'list','{}');
 if jsonb_array_length(result->'groups')<>0 then raise exception 'Group leak'; end if;
 begin
   perform public.gymiau_action(a,'list','{}');
   raise exception 'Impersonation accepted';
 exception when insufficient_privilege then null;
 end;
 begin
   perform public.gymiau_action(b,'members',jsonb_build_object('id',g));
   raise exception 'Nonmember access accepted';
 exception when insufficient_privilege then null;
 end;
 perform public.gymiau_action(b,'join',jsonb_build_object('code',first_code));
 result:=public.gymiau_action(b,'members',jsonb_build_object('id',g));
 if not exists(select 1 from jsonb_array_elements(result->'members') item(value)
   where item.value->>'id'=a::text and length(decode(item.value->>'avatar','base64'))=16384) then
   raise exception 'Member avatar missing';
 end if;
 perform public.gymiau_action(b,'join',jsonb_build_object('code',first_code));
 result:=public.gymiau_action(b,'join',jsonb_build_object('code',second_code));
 if jsonb_array_length(result->'groups')<>2 then raise exception 'Join or idempotency failed'; end if;
 if exists(select 1 from jsonb_array_elements(result->'groups') as item(value) where item.value->>'invite' is not null) then
   raise exception 'Invitation leak';
 end if;
 begin
   perform public.gymiau_action(b,'rotate',jsonb_build_object('id',g));
   raise exception 'Nonadministrator rotated invite';
 exception when insufficient_privilege then null;
 end;
 perform set_config('request.jwt.claim.sub',a::text,true);
 begin
   perform public.gymiau_action(a,'transfer',jsonb_build_object('id',g,'user',c));
   raise exception 'Nonmember transfer accepted';
 exception when insufficient_privilege then null;
 end;
 perform public.gymiau_action(a,'transfer',jsonb_build_object('id',h,'user',b));
 result:=public.gymiau_action(a,'list','{}');
 if exists(select 1 from jsonb_array_elements(result->'groups') item(value)
   where item.value->>'id'=h::text and (item.value->>'owner')::boolean) then
   raise exception 'Old owner retained rights';
 end if;
 perform set_config('request.jwt.claim.sub',b::text,true);
 result:=public.gymiau_action(b,'list','{}');
 if not exists(select 1 from jsonb_array_elements(result->'groups') item(value)
   where item.value->>'id'=h::text and (item.value->>'owner')::boolean
     and item.value->>'invite'<>second_code) then
   raise exception 'New owner or invite rotation failed';
 end if;
 perform public.gymiau_action(b,'transfer',jsonb_build_object('id',h,'user',a));
 perform set_config('request.jwt.claim.sub',a::text,true);
 result:=public.gymiau_action(a,'avatar','{}');
 if result->>'avatar' is not null then raise exception 'Avatar removal failed'; end if;
 perform public.gymiau_action(a,'rotate',jsonb_build_object('id',g));
 perform public.gymiau_action(a,'remove',jsonb_build_object('id',g,'user',b));
 perform set_config('request.jwt.claim.sub',c::text,true);
 perform public.gymiau_action(c,'profile','{"name":"C"}');
 begin
   perform public.gymiau_action(c,'join',jsonb_build_object('code',first_code));
   raise exception 'Revoked invitation accepted';
 exception when invalid_parameter_value then null;
 end;
 perform set_config('request.jwt.claim.sub',b::text,true);
 result:=public.gymiau_action(b,'list','{}');
 if jsonb_array_length(result->'groups')<>1 then raise exception 'Removal failed'; end if;
 perform public.gymiau_action(b,'leave',jsonb_build_object('id',h));
 result:=public.gymiau_action(b,'list','{}');
 if jsonb_array_length(result->'groups')<>0 then raise exception 'Leave failed'; end if;
 -- Rejoin one group, then simulate deleting its owner's shared account.
 perform set_config('request.jwt.claim.sub',a::text,true);
 result:=public.gymiau_action(a,'list','{}');
 select item.value->>'invite' into second_code from jsonb_array_elements(result->'groups') item(value) where item.value->>'id'=h::text;
 perform set_config('request.jwt.claim.sub',b::text,true);
 perform public.gymiau_action(b,'join',jsonb_build_object('code',second_code));
end $$;
reset role;
delete from auth.users where id='00000000-0000-0000-0000-000000000001';
do $$
begin
 if exists(select 1 from gymiau_private.groups where id='00000000-0000-0000-0000-000000000011') then
   raise exception 'Empty group retained';
 end if;
 if not exists(select 1 from gymiau_private.groups
   where id='00000000-0000-0000-0000-000000000012'
   and owner_id='00000000-0000-0000-0000-000000000002') then
   raise exception 'Surviving group lost its owner';
 end if;
 if exists(select 1 from gymiau_private.profiles where user_id='00000000-0000-0000-0000-000000000001') then
   raise exception 'Deleted profile retained';
 end if;
end $$;
rollback;
