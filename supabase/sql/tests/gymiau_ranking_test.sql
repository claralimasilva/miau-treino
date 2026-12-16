begin;
set local role authenticated;
do $test$
declare
 a uuid:='00000000-0000-0000-0000-000000000001';
 b uuid:='00000000-0000-0000-0000-000000000002';
 c uuid:='00000000-0000-0000-0000-000000000003';
 g uuid:='00000000-0000-0000-0000-000000000091';
 h uuid:='00000000-0000-0000-0000-000000000092';
 code text;
begin
 perform set_config('request.jwt.claim.sub',a::text,true);
 perform public.gymiau_action(a,'profile','{"name":"Alice"}');
 code:=public.gymiau_action(a,'create',jsonb_build_object('id',g,'name','Rank'))->'groups'->0->>'invite';
 perform set_config('request.jwt.claim.sub',b::text,true);
 perform public.gymiau_action(b,'profile','{"name":"Bia"}');
 perform public.gymiau_action(b,'join',jsonb_build_object('code',code));
 perform public.gymiau_action(b,'create',jsonb_build_object('id',h,'name','Other'));
 perform set_config('request.jwt.claim.sub',c::text,true);
 perform public.gymiau_action(c,'profile','{"name":"Caio"}');
 perform public.gymiau_action(c,'join',jsonb_build_object('code',code));
end $test$;
reset role;
-- Distinct days; dates relative to the server calendar. Same-day duplicates,
-- outside each period, a draft, a deleted row, future timestamp and other group.
with clock as (select now() as t, (now() at time zone 'America/Fortaleza')::date as d),
fixtures(n,person,published,deleted,group_suffix) as (
 select v.* from clock cross join lateral (values
 (201,1,t,false,91),(202,1,t,false,91),
 (203,1,(d-400)::timestamp at time zone 'America/Fortaleza',false,91),
 (204,2,t,false,91),
 (205,3,t,true,91),(206,3,null::timestamptz,false,91),
 (207,3,t+interval '1 day',false,91),(208,2,(d-400)::timestamp at time zone 'America/Fortaleza',false,92)
 ) v
), inserted as (
 insert into gymiau_private.posts(id,author_id,object_path,kind,mime,published_at,deleted_at)
 select ('00000000-0000-0000-0000-'||lpad(n::text,12,'0'))::uuid,
   ('00000000-0000-0000-0000-'||lpad(person::text,12,'0'))::uuid,
   '00000000-0000-0000-0000-'||lpad(person::text,12,'0')||'/00000000-0000-0000-0000-'||lpad(n::text,12,'0')||'.jpg',
   'photo','image/jpeg',published,case when deleted then now() else null end
 from fixtures returning id
)
insert into gymiau_private.post_groups(post_id,group_id)
select i.id,('00000000-0000-0000-0000-'||lpad(f.group_suffix::text,12,'0'))::uuid
from inserted i join fixtures f on i.id=('00000000-0000-0000-0000-'||lpad(f.n::text,12,'0'))::uuid;
set local role authenticated;
do $test$
declare
 a uuid:='00000000-0000-0000-0000-000000000001';
 b uuid:='00000000-0000-0000-0000-000000000002';
 c uuid:='00000000-0000-0000-0000-000000000003';
 g uuid:='00000000-0000-0000-0000-000000000091';
 h uuid:='00000000-0000-0000-0000-000000000092';
 p uuid:='00000000-0000-0000-0000-000000000201';
 filter text; r jsonb; rows jsonb;
begin
 perform set_config('request.jwt.claim.sub',a::text,true);
 foreach filter in array array['week','month','year','all'] loop
   r:=public.gymiau_group_ranking(a,g,filter);
   rows:=r->'rows';
   if r->>'timezone'<>'America/Fortaleza' or jsonb_array_length(rows)<>3
     or rows->0->>'name'<>'Alice' or not (rows->0->>'mine')::boolean
     or (rows->0->>'days')::int<>(case when filter='all' then 2 else 1 end)
     or (rows->1->>'days')::int<>1
     or (rows->1->>'position')::int<>(case when filter='all' then 2 else 1 end)
     or (rows->2->>'days')::int<>0 or (rows->2->>'position')::int<>3 then
     raise exception 'Unexpected ranking for %: %',filter,r;
   end if;
 end loop;
 begin
   perform public.gymiau_group_ranking(a,h,'all');
   raise exception 'Cross-group ranking leaked';
 exception when insufficient_privilege then null; end;
 begin
   perform public.gymiau_group_ranking(b,g,'all');
   raise exception 'Spoofed actor';
 exception when insufficient_privilege then null; end;
 begin
   perform public.gymiau_group_ranking(a,g,'invalid');
   raise exception 'Invalid period accepted';
 exception when invalid_parameter_value then null; end;
 perform public.gymiau_moderate_post(a,g,p);
 if (public.gymiau_group_ranking(a,g,'all')->'rows'->0->>'days')::int<>2 then
   raise exception 'Same-day other post must still count'; end if;
 perform public.gymiau_moderate_post(a,g,'00000000-0000-0000-0000-000000000202');
 if (public.gymiau_group_ranking(a,g,'week')->'rows'->0->>'name')<>'Bia' then
   raise exception 'Moderation not reflected'; end if;
 perform set_config('request.jwt.claim.sub',b::text,true);
 perform public.gymiau_action(b,'leave',jsonb_build_object('id',g));
 begin
   perform public.gymiau_group_ranking(b,g,'all');
   raise exception 'Former member reads ranking';
 exception when insufficient_privilege then null; end;
 perform set_config('request.jwt.claim.sub',a::text,true);
 if jsonb_array_length(public.gymiau_group_ranking(a,g,'all')->'rows')<>2 then
   raise exception 'Former member still ranked'; end if;
end $test$;
rollback;
