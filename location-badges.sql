-- Preserve existing map visibility and access checks; expose only condition flags.
begin;
create or replace function public.rt_get_map_with_badges()
returns jsonb language plpgsql security definer set search_path = '' as $$
declare m jsonb;
begin
  if auth.uid() is null then raise exception '로그인이 필요합니다.'; end if;
  m := to_jsonb(public.rt_get_map());
  return jsonb_set(m, '{locations}', coalesce((
    select jsonb_agg(v.loc || jsonb_build_object(
      'has_assimilation_condition', coalesce(l.min_assimilation,0)>0 or coalesce(l.max_assimilation,100)<100,
      'has_erosion_condition', coalesce(l.min_erosion,0)>0
    ) order by v.ord)
    from jsonb_array_elements(m->'locations') with ordinality as v(loc,ord)
    left join public.rt_locations l on l.id::text=v.loc->>'id'
  ), '[]'::jsonb));
end;
$$;
revoke all on function public.rt_get_map_with_badges() from public, anon;
grant execute on function public.rt_get_map_with_badges() to authenticated;
commit;
