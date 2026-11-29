-- V37: content DAY gating independent of automatic exploration scheduling.
begin;
create or replace function public.rt_current_day() returns integer
language sql stable security definer set search_path='' as $$
 select coalesce(day_override,case when day_schedule_enabled then
 (select max(day) from public.rt_day_schedule where opens_at <= now()) end,1)
 from public.rt_settings where id=1
$$;
create or replace function public.rt_day_allowed(a integer,b integer) returns boolean
language sql stable security definer set search_path='' as $$
 select coalesce((a is null or public.rt_current_day()>=a) and
 (b is null or public.rt_current_day()<b),false)
$$;
create or replace function public.rt_day_allowed(a integer,b integer,c integer[]) returns boolean
language sql stable security definer set search_path='' as $$
 select coalesce(case when c is null then public.rt_day_allowed(a,b)
 else public.rt_current_day()=any(c) end,false)
$$;
-- Fix the target-list predicate inadvertently reverted by V30's link patch.
do $$ declare s text; begin
 select pg_get_functiondef('public.rt_get_location_detail(uuid)'::regprocedure) into s;
 s:=replace(s,'and is_active = true and public.rt_day_allowed(open_day,close_day) and public.rt_day_allowed(v_location.open_day,v_location.close_day,v_location.assigned_days)',
 'and is_active = true and public.rt_day_allowed(open_day,close_day,assigned_days) and public.rt_day_allowed(v_location.open_day,v_location.close_day,v_location.assigned_days)');
 execute s;
end $$;
commit;
-- Verify current day and counts (admin SQL editor).
select public.rt_current_day() as current_day;
select name,open_day,close_day,assigned_days,public.rt_day_allowed(open_day,close_day,assigned_days) as day_allowed from public.rt_locations order by open_day nulls first,name;
