-- Run in Supabase SQL Editor. Protect player_name on UPDATE, including direct RPC calls.
begin;
create or replace function public.rt_guard_player_name()
returns trigger language plpgsql security definer set search_path = '' as $$
begin
  if new.player_name is distinct from old.player_name
     and auth.uid() is not null
     and not coalesce(public.rt_is_admin(), false) then
    raise exception '연구원 이름은 관리자만 변경할 수 있습니다.';
  end if;
  return new;
end;
$$;
drop trigger if exists rt_guard_player_name on public.rt_players;
create trigger rt_guard_player_name before update of player_name on public.rt_players
for each row execute function public.rt_guard_player_name();
commit;
