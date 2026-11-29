begin;
create or replace function public.rt_admin_reorder_investigation(p_kind text,p_parent uuid,p_ids uuid[])
returns void language plpgsql security definer set search_path = public as $$
declare n integer; matched integer;
begin
 if not coalesce(public.rt_is_admin(),false) then raise exception '관리자 권한 필요'; end if;
 if p_parent is null or p_ids is null or cardinality(p_ids)=0 then raise exception '잘못된 순서'; end if;
 if p_kind='investigations' then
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
commit;
notify pgrst,'reload schema';
