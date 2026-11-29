begin;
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
 select coalesce(array_agg(id),'{}'::uuid[]) into ids from rt_investigation_results where case p_mode when 'delete' then id=any(p_ids) when 'target' then investigation_id in(select (x->>'investigation_id')::uuid from jsonb_array_elements(p_rows) x) when 'day' then open_day=p_day else true end;
 if exists(select 1 from rt_discoveries where result_id=any(ids)) or exists(select 1 from rt_documents where required_result_id=any(ids)) or exists(select 1 from rt_clues where source_result_id=any(ids)) then raise exception '발견 기록 또는 기밀문서/공동 단서 연결이 있어 삭제할 수 없습니다. 개별 수정하세요.'; end if;
 delete from rt_investigation_results where id=any(ids);
 if p_mode<>'delete' then
 for r in select value from jsonb_array_elements(p_rows) loop
 insert into rt_investigation_results select (jsonb_populate_record(null::rt_investigation_results,r||jsonb_build_object('id',gen_random_uuid(),'created_at',now()))).*;
 end loop;
 end if;
 return cardinality(ids);
end $$;
revoke all on function public.rt_admin_replace_results(text,jsonb,uuid[],integer) from public,anon;
grant execute on function public.rt_admin_replace_results(text,jsonb,uuid[],integer) to authenticated;
commit;
