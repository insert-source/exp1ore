begin;
alter table public.rt_locations add column if not exists sort_order integer not null default 0;
update public.rt_locations set sort_order=-1 where name='임시 연구소' and sort_order=0;
alter table public.rt_locations add column if not exists assigned_days integer[];
alter table public.rt_investigations add column if not exists assigned_days integer[];
alter table public.rt_investigation_results add column if not exists assigned_days integer[];
create or replace function public.rt_days(a integer,b integer,c integer[]) returns integer[] language sql immutable as $$ select coalesce(c,array(select d from generate_series(1,7) d where (a is null or d>=a) and (b is null or d<b))) $$;
create or replace function public.rt_day_allowed(a integer,b integer,c integer[]) returns boolean language sql stable security definer set search_path='' as $$ select coalesce((select not day_schedule_enabled or case when c is null then public.rt_day_allowed(a,b) else public.rt_current_day()=any(c) end from public.rt_settings where id=1),false) $$;
-- Patch installed functions, preserving other fixes already applied to the database.
do $$ declare f record; s text; begin
for f in select p.oid,p.proname from pg_proc p join pg_namespace n on n.oid=p.pronamespace where n.nspname='public' and p.proname in ('rt_get_map','rt_move_player','rt_get_location_detail','rt_investigate','rt_recover_locations','rt_before_location_delete') loop
 s:=pg_get_functiondef(f.oid);
 s:=regexp_replace(s,'rt_day_allowed\(([a-z_]+)\.open_day,\s*\1\.close_day\)','rt_day_allowed(\1.open_day,\1.close_day,\1.assigned_days)','g');
 -- Links do not have a multi-day assignment column.
 s:=replace(s,'rt_day_allowed(link.open_day,link.close_day,link.assigned_days)','rt_day_allowed(link.open_day,link.close_day)');
 -- Unqualified calls on links are left unchanged; all other calls use the new column.
 s:=regexp_replace(s,'rt_day_allowed\(open_day,\s*close_day\)','rt_day_allowed(open_day,close_day,assigned_days)','g');
 if f.proname in ('rt_move_player','rt_get_location_detail') then
 s:=replace(s,'where is_active = true and public.rt_day_allowed(open_day,close_day,assigned_days)','where is_active = true and public.rt_day_allowed(open_day,close_day)');
 end if;
 execute s;
end loop; end $$;
create or replace function public.rt_merge_days(old_days integer[],new_days integer[],mode text) returns integer[] language sql immutable as $$ select array(select d from generate_series(1,7) d where case mode when 'replace' then d=any(new_days) when 'add' then d=any(old_days) or d=any(new_days) else d=any(old_days) and not d=any(new_days) end) $$;
create or replace function public.rt_admin_assign_days(p_locations uuid[],p_targets uuid[],p_results uuid[],p_days integer[],p_mode text,p_children boolean) returns integer language plpgsql security definer set search_path=public as $$
declare warnings integer; begin
if not coalesce(public.rt_is_admin(),false) then raise exception '관리자 권한 필요'; end if;
if p_mode is null or p_mode not in ('add','replace','remove') or p_days is null or exists(select 1 from unnest(p_days) d where d is null or d not between 1 and 7) then raise exception '잘못된 일차'; end if;
if p_children then
 select array(select distinct id from rt_investigations where id=any(p_targets) or location_id=any(p_locations)) into p_targets;
 select array(select distinct id from rt_investigation_results where id=any(p_results) or investigation_id=any(p_targets)) into p_results;
end if;
update rt_locations set assigned_days=rt_merge_days(rt_days(open_day,close_day,assigned_days),p_days,p_mode),open_day=null,close_day=null where id=any(p_locations);
update rt_investigations set assigned_days=rt_merge_days(rt_days(open_day,close_day,assigned_days),p_days,p_mode),open_day=null,close_day=null where id=any(p_targets);
update rt_investigation_results set assigned_days=rt_merge_days(rt_days(open_day,close_day,assigned_days),p_days,p_mode),open_day=null,close_day=null where id=any(p_results);
select count(*) into warnings from (select i.id from rt_investigations i join rt_locations l on l.id=i.location_id where not rt_days(i.open_day,i.close_day,i.assigned_days)<@rt_days(l.open_day,l.close_day,l.assigned_days) union all select r.id from rt_investigation_results r join rt_investigations i on i.id=r.investigation_id join rt_locations l on l.id=i.location_id where not rt_days(r.open_day,r.close_day,r.assigned_days)<@rt_days(i.open_day,i.close_day,i.assigned_days) or not rt_days(r.open_day,r.close_day,r.assigned_days)<@rt_days(l.open_day,l.close_day,l.assigned_days)) q;
return warnings; end $$;
revoke all on function public.rt_admin_assign_days(uuid[],uuid[],uuid[],integer[],text,boolean) from public,anon;
grant execute on function public.rt_admin_assign_days(uuid[],uuid[],uuid[],integer[],text,boolean) to authenticated;
create or replace function public.rt_admin_reorder_investigation(p_kind text,p_parent uuid,p_ids uuid[])
returns void language plpgsql security definer set search_path = public as $$
declare n integer; matched integer;
begin
 if not coalesce(public.rt_is_admin(),false) then raise exception '관리자 권한 필요'; end if;
 if (p_parent is null and p_kind<>'locations') or p_ids is null or cardinality(p_ids)=0 then raise exception '잘못된 순서'; end if;
 if p_kind='locations' then
 lock table rt_locations in share row exclusive mode;
 select count(*),count(*) filter(where id=any(p_ids)) into n,matched from rt_locations;
 if n<>cardinality(p_ids) or matched<>n then raise exception '목록이 변경되었습니다. 새로고침하세요.'; end if;
 update rt_locations r set sort_order=u.ord::integer from unnest(p_ids) with ordinality u(id,ord) where r.id=u.id;
 elsif p_kind='investigations' then
 lock table rt_investigations in share row exclusive mode;
 select count(*),count(*) filter(where id=any(p_ids)) into n,matched from rt_investigations where location_id=p_parent;
 if n<>cardinality(p_ids) or matched<>n then raise exception '목록이 변경되었습니다. 새로고침하세요.'; end if;
 update rt_investigations r set sort_order=u.ord::integer from unnest(p_ids) with ordinality u(id,ord) where r.id=u.id and r.location_id=p_parent;
 elsif p_kind='investigation_results' then
 lock table rt_investigation_results in share row exclusive mode;
 select count(*),count(*) filter(where id=any(p_ids)) into n,matched from rt_investigation_results where investigation_id=p_parent;
 if n<>cardinality(p_ids) or matched<>n then raise exception '목록이 변경되었습니다. 새로고침하세요.'; end if;
 update rt_investigation_results r set sort_order=u.ord::integer from unnest(p_ids) with ordinality u(id,ord) where r.id=u.id and r.investigation_id=p_parent;
 else raise exception '잘못된 유형'; end if;
end; $$;
revoke all on function public.rt_admin_reorder_investigation(text,uuid,uuid[]) from public,anon;
grant execute on function public.rt_admin_reorder_investigation(text,uuid,uuid[]) to authenticated;

create or replace function public.rt_admin_replace_results(p_mode text,p_rows jsonb,p_ids uuid[],p_day integer)
returns integer language plpgsql security definer set search_path=public as $$
declare ids uuid[]; n integer; r jsonb;
begin
 if not coalesce(public.rt_is_admin(),false) then raise exception '관리자 권한 필요'; end if;
 if p_mode not in ('delete','target','day','all') or p_mode is null then raise exception '잘못된 모드'; end if;
 if jsonb_typeof(p_rows) is distinct from 'array' then raise exception '잘못된 데이터'; end if;
 if p_mode <> 'delete' and jsonb_array_length(p_rows) not between 1 and 500 then raise exception '1~500행 필요'; end if;
 if p_mode='day' and (p_day is null or p_day not between 1 and 7 or exists(select 1 from jsonb_array_elements(p_rows) x where (x->>'open_day')::int is distinct from p_day)) then raise exception 'DAY 불일치'; end if;
 lock table rt_investigation_results in share row exclusive mode;
 lock table rt_discoveries,rt_documents,rt_clues in share row exclusive mode;
 select coalesce(array_agg(id),'{}'::uuid[]) into ids from rt_investigation_results where case p_mode when 'delete' then id=any(p_ids) when 'target' then investigation_id in(select (x->>'investigation_id')::uuid from jsonb_array_elements(p_rows) x) when 'day' then public.rt_days(open_day,close_day,assigned_days)=array[p_day] else true end;
 if exists(select 1 from rt_discoveries where result_id=any(ids)) or exists(select 1 from rt_documents where required_result_id=any(ids)) or exists(select 1 from rt_clues where source_result_id=any(ids)) then raise exception '발견 기록 또는 기밀문서/공동 단서 연결이 있어 삭제할 수 없습니다. 개별 수정하세요.'; end if;
 delete from rt_investigation_results where id=any(ids);
 if p_mode<>'delete' then
 for r in select value from jsonb_array_elements(p_rows) loop
 insert into rt_investigation_results select (jsonb_populate_record(null::rt_investigation_results,r||jsonb_build_object('id',gen_random_uuid(),'created_at',now())||case when p_mode='day' then jsonb_build_object('assigned_days',array[p_day]) else '{}'::jsonb end)).*;
 end loop;
 end if;
 return cardinality(ids);
end $$;
revoke all on function public.rt_admin_replace_results(text,jsonb,uuid[],integer) from public,anon;
grant execute on function public.rt_admin_replace_results(text,jsonb,uuid[],integer) to authenticated;
commit;
notify pgrst,'reload schema';
