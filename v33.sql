begin;
alter table public.rt_store add column if not exists assigned_days integer[];
do $$ declare f record; s text; begin
for f in select p.oid,p.proname from pg_proc p join pg_namespace n on n.oid=p.pronamespace where n.nspname='public' and p.proname in ('rt_get_store','rt_buy_item') loop
 s:=pg_get_functiondef(f.oid);
 s:=replace(s,'rt_day_allowed(s.open_day,s.close_day)','rt_day_allowed(s.open_day,s.close_day,s.assigned_days)');
 s:=replace(s,'rt_day_allowed(v_store.open_day,v_store.close_day)','rt_day_allowed(v_store.open_day,v_store.close_day,v_store.assigned_days)');
 execute s;
end loop; end $$;
create or replace function public.rt_admin_assign_store_days(p_ids uuid[],p_days integer[],p_mode text) returns void language plpgsql security definer set search_path=public as $$
begin
 if not coalesce(public.rt_is_admin(),false) then raise exception '관리자 권한 필요'; end if;
 if p_mode is null or p_mode not in ('add','replace','remove') or p_days is null or exists(select 1 from unnest(p_days) d where d is null or d not between 1 and 7) then raise exception '잘못된 일차'; end if;
 update rt_store set assigned_days=rt_merge_days(rt_days(open_day,close_day,assigned_days),p_days,p_mode),open_day=null,close_day=null where id=any(p_ids);
end $$;
revoke all on function public.rt_admin_assign_store_days(uuid[],integer[],text) from public,anon;
grant execute on function public.rt_admin_assign_store_days(uuid[],integer[],text) to authenticated;
commit;
notify pgrst,'reload schema';
