begin;
create table if not exists public.rt_ending_state (
 id integer primary key check(id=1),
 ending text check(ending in ('destroy','preserve')),
 title text not null default '', content text not null default '',
 published boolean not null default false
);
insert into public.rt_ending_state(id) values(1) on conflict do nothing;
alter table public.rt_ending_state enable row level security;
revoke all on public.rt_ending_state from public, anon, authenticated;
create or replace function public.rt_admin_get_ending() returns jsonb language plpgsql security definer set search_path='' as $$
begin
 if not public.rt_is_admin() then raise exception '관리자 권한 필요'; end if;
 return (select to_jsonb(s) from public.rt_ending_state s where id=1);
end $$;
create or replace function public.rt_admin_set_ending(p_ending text,p_title text,p_content text,p_published boolean) returns void language plpgsql security definer set search_path='' as $$
begin
 if not public.rt_is_admin() then raise exception '관리자 권한 필요'; end if;
 if p_ending is null or p_ending not in ('destroy','preserve') or p_published is null then raise exception '엔딩 선택 필요'; end if;
 if p_published and (coalesce(trim(p_title),'')='' or coalesce(trim(p_content),'')='') then raise exception '제목과 지문을 입력하세요'; end if;
 update public.rt_ending_state set ending=p_ending,title=coalesce(p_title,''),content=coalesce(p_content,''),published=p_published where id=1;
end $$;
create or replace function public.rt_get_ending() returns jsonb language plpgsql security definer set search_path='' as $$
begin
 if not exists(select 1 from public.rt_players where user_id=auth.uid() and approved) then return null; end if;
 return (select jsonb_build_object('ending',ending,'title',title,'content',content) from public.rt_ending_state where id=1 and published);
end $$;
revoke all on function public.rt_admin_get_ending(), public.rt_admin_set_ending(text,text,text,boolean), public.rt_get_ending() from public, anon;
grant execute on function public.rt_admin_get_ending(), public.rt_admin_set_ending(text,text,text,boolean), public.rt_get_ending() to authenticated;
commit;
