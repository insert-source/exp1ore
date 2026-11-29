begin;
create or replace function public.rt_admin_reset_schedule(p_start date) returns void
language plpgsql security definer set search_path='' as $$
begin
 if not public.rt_is_admin() then raise exception '관리자 권한 필요'; end if;
 if p_start is null then raise exception '시작일 필요'; end if;
 insert into public.rt_day_schedule(day,opens_at,closes_at)
 select d, (p_start+d-1)::timestamp at time zone 'Asia/Seoul', (p_start+d)::timestamp at time zone 'Asia/Seoul'
 from generate_series(1,7) d
 on conflict(day) do update set opens_at=excluded.opens_at,closes_at=excluded.closes_at;
 update public.rt_settings set day_schedule_enabled=true,day_override=null where id=1;
end $$;
revoke all on function public.rt_admin_reset_schedule(date) from public;
grant execute on function public.rt_admin_reset_schedule(date) to authenticated;
create or replace function public.rt_can_explore() returns boolean
language sql stable security definer set search_path='' as $$
 select coalesce((select exploration_open and case
 when day_override is not null then true
 when day_schedule_enabled then exists(select 1 from public.rt_day_schedule where day=public.rt_current_day() and now()>=opens_at and now()<closes_at)
 else (exploration_starts_at is null or now()>=exploration_starts_at) and (exploration_ends_at is null or now()<exploration_ends_at) end from public.rt_settings where id=1),false)
$$;
commit;
