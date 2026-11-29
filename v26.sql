begin;

alter table public.rt_settings add column if not exists day_schedule_enabled boolean not null default false, add column if not exists day_override integer check(day_override between 1 and 7);

create table if not exists public.rt_day_schedule (day integer primary key check(day between 1 and 7), opens_at timestamptz not null, closes_at timestamptz not null, check(opens_at < closes_at));

alter table public.rt_day_schedule enable row level security;

drop policy if exists rt_day_admin on public.rt_day_schedule;

create policy rt_day_admin on public.rt_day_schedule for all to authenticated using (public.rt_is_admin()) with check (public.rt_is_admin());

grant select,insert,update,delete on public.rt_day_schedule to authenticated;

alter table public.rt_locations add column if not exists open_day integer check(open_day between 1 and 7), add column if not exists close_day integer check(close_day between 1 and 7 and (open_day is null or close_day > open_day));

alter table public.rt_location_links add column if not exists open_day integer check(open_day between 1 and 7), add column if not exists close_day integer check(close_day between 1 and 7 and (open_day is null or close_day > open_day));

alter table public.rt_investigations add column if not exists open_day integer check(open_day between 1 and 7), add column if not exists close_day integer check(close_day between 1 and 7 and (open_day is null or close_day > open_day));

alter table public.rt_investigation_results add column if not exists open_day integer check(open_day between 1 and 7), add column if not exists close_day integer check(close_day between 1 and 7 and (open_day is null or close_day > open_day));

alter table public.rt_store add column if not exists open_day integer check(open_day between 1 and 7), add column if not exists close_day integer check(close_day between 1 and 7 and (open_day is null or close_day > open_day));

alter table public.rt_documents add column if not exists open_day integer check(open_day between 1 and 7), add column if not exists close_day integer check(close_day between 1 and 7 and (open_day is null or close_day > open_day));

create or replace function public.rt_current_day() returns integer language sql stable security definer set search_path='' as $$ select case when day_schedule_enabled then coalesce(day_override,(select max(day) from public.rt_day_schedule where opens_at <= now()),0) else 0 end from public.rt_settings where id=1 $$;
create or replace function public.rt_day_allowed(a integer,b integer) returns boolean language sql stable security definer set search_path='' as $$ select coalesce((select not day_schedule_enabled or ((a is null or public.rt_current_day() >= a) and (b is null or public.rt_current_day() < b)) from public.rt_settings where id=1),false) $$;
create or replace function public.rt_can_explore() returns boolean language sql stable security definer set search_path='' as $$ select coalesce((select exploration_open and case when day_schedule_enabled then exists(select 1 from public.rt_day_schedule where day=public.rt_current_day() and now()>=opens_at and now()<closes_at) else (exploration_starts_at is null or now()>=exploration_starts_at) and (exploration_ends_at is null or now()<exploration_ends_at) end from public.rt_settings where id=1),false) $$;


CREATE OR REPLACE FUNCTION public.rt_get_map()
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare

    v_player public.rt_players%rowtype;
    v_settings public.rt_settings%rowtype;

    v_locations jsonb;
    v_links jsonb;
    v_players jsonb;

begin

    if not public.rt_is_player() then
        raise exception '접근 권한이 없습니다.';
    end if;

    select *
    into v_player
    from public.rt_players
    where user_id = auth.uid();

    select *
    into v_settings
    from public.rt_settings
    where id = 1;

    -- 공개된 장소

    select coalesce(
        jsonb_agg(
            jsonb_build_object(
                'id', l.id,
                'name', l.name,
                'x', l.x,
                'y', l.y,
                'image_url', l.image_url,
                'is_unlocked', l.is_unlocked,
                'is_start', l.is_start,

                'is_current',
                    l.id = v_player.current_location_id,

                'can_enter',
                    l.is_unlocked and public.rt_day_allowed(l.open_day,l.close_day)

                    and v_player.assimilation
                        between l.min_assimilation
                        and l.max_assimilation

                    and v_settings.erosion
                        >= l.min_erosion
            )
            order by l.created_at, l.id
        ),
        '[]'::jsonb
    )
    into v_locations

    from public.rt_locations l
    where (l.is_visible = true and public.rt_day_allowed(l.open_day,l.close_day)) or l.id=v_player.current_location_id;


    -- 공개된 장소 간 연결선

    select coalesce(
        jsonb_agg(
            jsonb_build_object(
                'id', link.id,
                'from_location_id',
                    link.from_location_id,
                'to_location_id',
                    link.to_location_id,
                'bidirectional',
                    link.bidirectional,
                'ap_cost',
                    coalesce(
                        link.ap_cost,
                        v_settings.move_ap_cost
                    )
            )
        ),
        '[]'::jsonb
    )
    into v_links

    from public.rt_location_links link

    join public.rt_locations a
        on a.id = link.from_location_id

    join public.rt_locations b
        on b.id = link.to_location_id

    where link.is_active = true and public.rt_day_allowed(link.open_day,link.close_day)
    and ((a.is_visible = true and public.rt_day_allowed(a.open_day,a.close_day)) or a.id=v_player.current_location_id)
    and ((b.is_visible = true and public.rt_day_allowed(b.open_day,b.close_day)) or b.id=v_player.current_location_id);


    -- 지도에 표시되는 연구원

    select coalesce(
        jsonb_agg(
            jsonb_build_object(
                'user_id', p.user_id,
                'player_name', p.player_name,
                'avatar_url', p.avatar_url,
                'current_location_id',
                    p.current_location_id,
                'is_me', p.user_id = auth.uid()
            )
            order by p.player_name
        ),
        '[]'::jsonb
    )
    into v_players

    from public.rt_players p

    join public.rt_locations l
        on l.id = p.current_location_id

    where p.approved = true
    and ((l.is_visible = true and public.rt_day_allowed(l.open_day,l.close_day)) or p.user_id=auth.uid());


    return jsonb_build_object(
        'locations', v_locations,
        'links', v_links,
        'players', v_players,
        'current_location_id',
            v_player.current_location_id,
        'ap', v_player.ap,
        'assimilation', v_player.assimilation,
        'erosion', v_settings.erosion,
        'exploration_open',
            public.rt_can_explore(),
        'exploration_starts_at',
            v_settings.exploration_starts_at,
        'exploration_ends_at',
            v_settings.exploration_ends_at
    );

end;
$function$
;

CREATE OR REPLACE FUNCTION public.rt_move_player(p_location_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare

    v_player public.rt_players%rowtype;
    v_location public.rt_locations%rowtype;
    v_settings public.rt_settings%rowtype;

    v_move_cost integer;
    v_new_ap integer;

begin
    perform set_config('rt.suppress_auto_log', 'on', true);


    if not public.rt_is_player() then
        raise exception '접근 권한이 없습니다.';
    end if;

    -- 동시 이동 요청 방지

    select *
    into v_player
    from public.rt_players
    where user_id = auth.uid()
    and approved = true
    for update;

    if not found then
        raise exception '연구원 정보를 찾을 수 없습니다.';
    end if;

    if not public.rt_can_explore() then
        raise exception '현재는 탐사 가능 시간이 아닙니다.';
    end if;

    if v_player.current_location_id is null then
        raise exception '시작 위치가 지정되지 않았습니다.';
    end if;

    if v_player.current_location_id = p_location_id then
        raise exception '이미 해당 장소에 있습니다.';
    end if;

    select *
    into v_settings
    from public.rt_settings
    where id = 1;

    select *
    into v_location
    from public.rt_locations
    where id = p_location_id
    and is_visible = true and public.rt_day_allowed(open_day,close_day)
    for share;

    if not found then
        raise exception '발견되지 않은 장소입니다.';
    end if;

    if not v_location.is_unlocked then
        raise exception '아직 진입할 수 없는 장소입니다.';
    end if;

    if v_player.assimilation
        not between v_location.min_assimilation
        and v_location.max_assimilation then

        
        if v_player.assimilation < v_location.min_assimilation then
            raise exception '동화율이 부족합니다.';
        else
            raise exception '동화율이 지나치게 높습니다.';
        end if;
        

    end if;

    if v_settings.erosion < v_location.min_erosion then
        raise exception '세계가 아직 충분히 침식되지 않았습니다.';
    end if;


    -- 연결 경로 확인

    select coalesce(
        ap_cost,
        v_settings.move_ap_cost
    )
    into v_move_cost

    from public.rt_location_links

    where is_active = true and public.rt_day_allowed(open_day,close_day)

    and (
        (
            from_location_id =
                v_player.current_location_id

            and to_location_id = p_location_id
        )

        or

        (
            bidirectional = true

            and to_location_id =
                v_player.current_location_id

            and from_location_id = p_location_id
        )
    )

    order by
        coalesce(
            ap_cost,
            v_settings.move_ap_cost
        ),
        id

    limit 1

    for share;

    if not found then
        raise exception '현재 위치에서 이동할 수 없는 장소입니다.';
    end if;

    if v_move_cost < 0 then
        raise exception '이동 비용 설정이 잘못되었습니다.';
    end if;

    if v_player.ap < v_move_cost then
        raise exception '행동력이 부족합니다.';
    end if;

    update public.rt_players

    set
        current_location_id = p_location_id,
        ap = ap - v_move_cost

    where user_id = auth.uid()

    returning ap into v_new_ap;

    

        perform public.rt_write_activity_log(
            auth.uid(),
            'move',
            '장소 이동',

            coalesce(
                (
                    select name
                    from public.rt_locations
                    where id = v_player.current_location_id
                ),
                '미지정'
            )

            || ' → '
            || v_location.name

            || case
                when v_move_cost > 0 then
                    chr(10)
                    || '행동력 '
                    || v_player.ap::text
                    || ' → '
                    || v_new_ap::text
                    || ' (-'
                    || v_move_cost::text
                    || ')'
                else ''
            end
        );

        perform set_config(
            'rt.suppress_auto_log', 'off', true
        );

        return jsonb_build_object(
        
        'success', true,
        'location_id', p_location_id,
        'location_name', v_location.name,
        'ap_cost', v_move_cost,
        'ap', v_new_ap
    );

end;
$function$
;

CREATE OR REPLACE FUNCTION public.rt_get_location_detail(p_location_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare

    v_player public.rt_players%rowtype;
    v_location public.rt_locations%rowtype;
    v_settings public.rt_settings%rowtype;

    v_players jsonb;
    v_investigations jsonb := '[]'::jsonb;

    v_move_cost integer;
    v_connected boolean := false;
    v_is_current boolean;
    v_can_enter boolean;

begin

    if not public.rt_is_player() then
        raise exception '접근 권한이 없습니다.';
    end if;

    select *
    into v_player
    from public.rt_players
    where user_id = auth.uid();

    select *
    into v_settings
    from public.rt_settings
    where id = 1;

    select *
    into v_location
    from public.rt_locations
    where id = p_location_id
    and ((is_visible = true and public.rt_day_allowed(open_day,close_day)) or id=v_player.current_location_id);

    if not found then
        raise exception '발견되지 않은 장소입니다.';
    end if;

    v_is_current := coalesce(
        v_player.current_location_id = p_location_id,
        false
    );

    v_can_enter :=
        v_location.is_unlocked and public.rt_day_allowed(v_location.open_day,v_location.close_day)

        and v_player.assimilation
            between v_location.min_assimilation
            and v_location.max_assimilation

        and v_settings.erosion
            >= v_location.min_erosion;


    -- 현재 장소와 연결 여부 및 이동 비용

    select coalesce(
        ap_cost,
        v_settings.move_ap_cost
    )
    into v_move_cost

    from public.rt_location_links

    where is_active = true and public.rt_day_allowed(open_day,close_day)

    and (
        (
            from_location_id =
                v_player.current_location_id

            and to_location_id = p_location_id
        )

        or

        (
            bidirectional = true

            and to_location_id =
                v_player.current_location_id

            and from_location_id = p_location_id
        )
    )

    order by
        coalesce(
            ap_cost,
            v_settings.move_ap_cost
        ),
        id

    limit 1;

    v_connected := found;


    -- 해당 장소에 있는 연구원

    select coalesce(
        jsonb_agg(
            jsonb_build_object(
                'user_id', user_id,
                'player_name', player_name,
                'avatar_url', avatar_url,
                'is_me', user_id = auth.uid()
            )
            order by player_name
        ),
        '[]'::jsonb
    )
    into v_players

    from public.rt_players

    where approved = true
    and current_location_id = p_location_id;


    -- 현재 위치에 있는 조사 대상만 공개

    if v_is_current then

        select coalesce(
            jsonb_agg(
                jsonb_build_object(
                    'id', id,
                    'name', name,
                    'description', description,
                    'image_url', image_url,
                    'ap_cost', ap_cost
                )
                order by sort_order, id
            ),
            '[]'::jsonb
        )
        into v_investigations

        from public.rt_investigations

        where location_id = p_location_id
        and is_active = true and public.rt_day_allowed(open_day,close_day) and public.rt_day_allowed(v_location.open_day,v_location.close_day);

    end if;


    return jsonb_build_object(
        'id', v_location.id,
        'name', v_location.name,

        'description',
            case
                when v_is_current
                    then v_location.description
                else ''
            end,

        'image_url', v_location.image_url,
        'is_current', v_is_current,
        'is_unlocked', v_location.is_unlocked,
        'is_connected', v_connected,
        'can_enter', v_can_enter,

        'can_move',
            not v_is_current
            and v_connected
            and v_can_enter
            and public.rt_can_explore()
            and v_player.ap >= coalesce(v_move_cost, 0),

        'move_cost', v_move_cost,
        'players', v_players,
        'investigations', v_investigations
    );

end;
$function$
;

CREATE OR REPLACE FUNCTION public.rt_investigate(p_investigation_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
    v_log_content text;
    v_consumed_item_name text;


    v_user_id uuid := auth.uid();

    v_player public.rt_players%rowtype;
    v_target public.rt_investigations%rowtype;
    v_result public.rt_investigation_results%rowtype;
    v_settings public.rt_settings%rowtype;

    v_required_quantity integer;
    v_new_ap integer;
    v_new_assimilation integer;
    v_new_erosion integer;

    v_message text;
    v_status text;

    v_reward_item_name text;
    v_unlocked_location_name text;

    v_result_found boolean := false;
    v_clue_added boolean := false;

    v_balance bigint;

begin
    perform set_config('rt.suppress_auto_log', 'on', true);


    if not public.rt_is_player() then
        raise exception '접근 권한이 없습니다.';
    end if;

    -- 동시 조사 및 아이템 사용 방지

    select *
    into v_player
    from public.rt_players
    where user_id = v_user_id
    and approved = true
    for update;

    if not found then
        raise exception '연구원 정보를 찾을 수 없습니다.';
    end if;

    -- 전체 침식률 및 공유 발견 동시 처리

    select *
    into v_settings
    from public.rt_settings
    where id = 1
    for update;

    if not public.rt_can_explore() then
        raise exception '현재는 탐사 가능 시간이 아닙니다.';
    end if;

    -- 조사 대상 확인

    select *
    into v_target
    from public.rt_investigations
    where id = p_investigation_id
    and is_active = true and public.rt_day_allowed(open_day,close_day)
    for update;

    if not found then
        raise exception '조사할 수 없는 대상입니다.';
    end if;

    if v_player.current_location_id
        is distinct from v_target.location_id then

        raise exception '현재 위치에서 조사할 수 없습니다.';

    end if;

    if not exists (
        select 1
        from public.rt_locations
        where id = v_target.location_id
        and is_visible = true
        and is_unlocked = true and public.rt_day_allowed(open_day,close_day)
    ) then
        raise exception '현재 조사할 수 없는 장소입니다.';
    end if;

    -- 행동력 확인

    if v_player.ap < v_target.ap_cost then
        raise exception '행동력이 부족합니다.';
    end if;

    -- 필요 아이템 확인

    if v_target.required_item_id is not null then

        select quantity
        into v_required_quantity

        from public.rt_inventory

        where user_id = v_user_id
        and item_id = v_target.required_item_id

        for update;

        if not found
           or v_required_quantity < 1 then

            raise exception '조사에 필요한 아이템이 없습니다.';

        end if;

    end if;

    -- 기본 행동력 차감

    v_new_ap := v_player.ap - v_target.ap_cost;

    v_new_assimilation := v_player.assimilation;

    v_new_erosion := v_settings.erosion;

    -- 성공 확률 판정

    if random() * 100 >= v_target.success_rate then

        v_status := 'failed';
        v_message := v_target.failure_message;

    else

        -- 조건에 맞는 미발견 지문 검색

        select r.*
        into v_result

        from public.rt_investigation_results r

        where r.investigation_id = p_investigation_id

        and r.is_active = true and public.rt_day_allowed(r.open_day,r.close_day)

        and v_player.assimilation
            between r.min_assimilation
            and r.max_assimilation

        and v_settings.erosion >= r.min_erosion

        and (

            r.depletion_type = 'repeatable'

            or

            (
                r.depletion_type = 'personal'

                and not exists (
                    select 1
                    from public.rt_discoveries d
                    where d.result_id = r.id
                    and d.user_id = v_user_id
                )
            )

            or

            (
                r.depletion_type = 'global'

                and not exists (
                    select 1
                    from public.rt_discoveries d
                    where d.result_id = r.id
                )
            )

        )

        order by

            case
                when v_target.result_mode = 'sequential'
                then r.sort_order
                else 0
            end,

            case
                when v_target.result_mode = 'random'
                then
                    -ln(greatest(random(), 0.000000000001))
                    / r.discovery_weight
                else 0
            end,

            r.id

        limit 1;

        v_result_found := found;

        if not v_result_found then

            v_status := 'empty';
            v_message := v_target.empty_message;

        else

            v_status := 'success';
            v_message := v_result.content;

        end if;

    end if;


    -- =====================================
    -- 조사 성공 보상
    -- =====================================

    if v_result_found then

        -- 발견 기록

        insert into public.rt_discoveries (
            user_id,
            result_id
        )
        values (
            v_user_id,
            v_result.id
        );

        -- 행동력 변화

        v_new_ap := greatest(
            0,
            least(
                v_settings.max_ap::bigint,
                v_new_ap::bigint + v_result.ap_change
            )
        );

        -- 동화율 변화

        v_new_assimilation := greatest(
            0,
            least(
                100,
                v_player.assimilation::bigint
                + v_result.assimilation_change
            )
        );

        -- 침식률 변화

        v_new_erosion := greatest(
            0,
            least(
                100,
                v_settings.erosion::bigint
                + v_result.erosion_change
            )
        );

        -- 필요 아이템 소모
        -- 지문 발견에 성공했을 때만 소모

        if v_target.required_item_id is not null
           and v_target.consume_required_item then

            update public.rt_inventory

            set quantity = quantity - 1

            where user_id = v_user_id
            and item_id = v_target.required_item_id;

            delete from public.rt_inventory

            where user_id = v_user_id
            and item_id = v_target.required_item_id
            and quantity = 0;

        end if;


        -- 아이템 보상

        if v_result.reward_item_id is not null then

            insert into public.rt_inventory (
                user_id,
                item_id,
                quantity
            )
            values (
                v_user_id,
                v_result.reward_item_id,
                v_result.reward_item_quantity
            )

            on conflict (user_id, item_id)

            do update set
                quantity =
                    rt_inventory.quantity
                    + excluded.quantity;

            select name
            into v_reward_item_name

            from public.rt_items

            where id = v_result.reward_item_id;

        end if;


        -- 화폐 보상

        if v_result.reward_money > 0 then

            update public.rt_wallets

            set
                other_income =
                    other_income + v_result.reward_money,

                updated_at = now()

            where user_id = v_user_id;

            if not found then
                raise exception '화폐 정보를 찾을 수 없습니다.';
            end if;

            insert into public.rt_transactions (
                user_id,
                transaction_type,
                amount,
                description
            )
            values (
                v_user_id,
                'investigation_reward',
                v_result.reward_money,
                v_target.name || ' 조사 보상'
            );

        end if;


        -- 전체 공유 단서 등록

        if v_result.visibility = 'global' then

            insert into public.rt_clues (
                source_result_id,
                title,
                content,
                image_url,
                discovered_by
            )
            values (
                v_result.id,
                coalesce(
                    nullif(v_result.title, ''),
                    v_target.name
                ),
                v_result.content,
                v_result.image_url,
                v_user_id
            )

            on conflict (source_result_id)
            do nothing;

            v_clue_added := found;

            if v_clue_added then

                insert into public.rt_logs (
                    log_type,
                    content
                )
                values (
                    'discovery',
                    '새로운 공유 단서가 ARCHIVE에 등록되었습니다.'
                );

            end if;

        end if;


        -- 신규 장소 발견

        if v_result.unlock_location_id is not null then

            update public.rt_locations

            set
                is_visible = true,
                is_unlocked = true

            where id = v_result.unlock_location_id

            and (
                is_visible = false
                or is_unlocked = false
            )

            returning name
            into v_unlocked_location_name;

            if found then

                insert into public.rt_logs (
                    log_type,
                    content
                )
                values (
                    'location',
                    '새로운 장소가 발견되었습니다: '
                    || v_unlocked_location_name
                );

            end if;

        end if;

    end if;


    -- =====================================
    -- 능력치 적용
    -- =====================================

    update public.rt_players

    set
        ap = v_new_ap,
        assimilation = v_new_assimilation

    where user_id = v_user_id;


    if v_new_erosion <> v_settings.erosion then

        update public.rt_settings

        set
            erosion = v_new_erosion,
            updated_at = now()

        where id = 1;

    end if;


    -- 개인 조사 기록

    

        v_log_content := coalesce(v_message, '');

        -- 행동력 변화

        if v_new_ap <> v_player.ap then

            v_log_content := v_log_content
                || chr(10) || chr(10)
                || '행동력 '
                || v_player.ap::text
                || ' → '
                || v_new_ap::text
                || ' ('
                || case
                    when v_new_ap > v_player.ap
                    then '+' else ''
                end
                || (v_new_ap - v_player.ap)::text
                || ')';

        end if;


        -- 동화율 변화

        if v_new_assimilation <> v_player.assimilation then

            v_log_content := v_log_content
                || chr(10)
                || '동화율 '
                || v_player.assimilation::text
                || '% → '
                || v_new_assimilation::text
                || '%';

        end if;


        -- 침식률 변화

        if v_new_erosion <> v_settings.erosion then

            v_log_content := v_log_content
                || chr(10)
                || '침식률 '
                || v_settings.erosion::text
                || '% → '
                || v_new_erosion::text
                || '%';

        end if;


        if v_result_found then

            -- 필요 아이템 소모 기록

            if v_target.required_item_id is not null
               and v_target.consume_required_item then

                select name
                into v_consumed_item_name
                from public.rt_items
                where id = v_target.required_item_id;

                v_log_content := v_log_content
                    || chr(10)
                    || coalesce(v_consumed_item_name, '필요 아이템')
                    || ' ×1 소모';

            end if;


            -- 아이템 보상 기록

            if v_reward_item_name is not null
               and v_result.reward_item_quantity > 0 then

                v_log_content := v_log_content
                    || chr(10)
                    || v_reward_item_name
                    || ' ×'
                    || v_result.reward_item_quantity::text
                    || ' 획득';

            end if;


            -- 화폐 보상 기록

            if v_result.reward_money > 0 then

                v_log_content := v_log_content
                    || chr(10)
                    || '소지금 +'
                    || to_char(
                        v_result.reward_money,
                        'FM999,999,999,999,999,999,990'
                    )
                    || ' G';

            end if;


            -- 신규 장소 해금 기록

            if v_unlocked_location_name is not null then

                v_log_content := v_log_content
                    || chr(10)
                    || '새로운 장소 발견: '
                    || v_unlocked_location_name;

            end if;

        end if;


        insert into public.rt_investigation_logs
         (
        user_id,
        investigation_id,
        result_text,
        result_image_url
    )
    values (
        v_user_id,
        p_investigation_id,
        v_log_content,
        case
            when v_result_found
            then v_result.image_url
            else null
        end
    );


    select balance
    into v_balance
    from public.rt_wallets
    where user_id = v_user_id;


    -- =====================================
    -- 조사 결과 반환
    -- =====================================

    

        perform set_config(
            'rt.suppress_auto_log',
            'off',
            true
        );

        return jsonb_build_object(
        

        'success', true,

        'status', v_status,

        'target_name', v_target.name,

        'title',
            case
                when v_result_found
                then v_result.title
                else null
            end,

        'content', v_message,

        'image_url',
            case
                when v_result_found
                then v_result.image_url
                else null
            end,

        'ap', v_new_ap,

        'ap_change',
            v_new_ap - v_player.ap,

        'assimilation', v_new_assimilation,

        'assimilation_change',
            v_new_assimilation - v_player.assimilation,

        'erosion', v_new_erosion,

        'erosion_change',
            v_new_erosion - v_settings.erosion,

        'reward_item_name', v_reward_item_name,

        'reward_item_quantity',
            case
                when v_reward_item_name is not null
                then v_result.reward_item_quantity
                else 0
            end,

        'reward_money',
            case
                when v_result_found
                then v_result.reward_money
                else 0
            end,

        'unlocked_location',
            v_unlocked_location_name,

        'clue_added', v_clue_added,

        'balance', v_balance

    );

end;
$function$
;

CREATE OR REPLACE FUNCTION public.rt_get_store()
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
begin

    if not public.rt_is_player()
       and not public.rt_is_admin() then
        raise exception '접근 권한이 없습니다.';
    end if;

    return coalesce(
        (
            select jsonb_agg(
                jsonb_build_object(
                    'store_id', s.id,
                    'item_id', i.id,
                    'name', i.name,
                    'description', i.description,
                    'image_url', i.image_url,
                    'item_type', i.item_type,
                    'ap_effect', i.ap_effect,
                    'assimilation_effect',
                        i.assimilation_effect,
                    'price', s.price,
                    'stock', s.stock,
                    'purchase_limit', s.purchase_limit,
                    'purchased_quantity',
                        coalesce(p.quantity, 0),
                    'transferable', i.transferable
                )
                order by s.sort_order, i.name
            )
            from public.rt_store s

            join public.rt_items i
                on i.id = s.item_id

            left join public.rt_store_purchases p
                on p.store_id = s.id
                and p.user_id = auth.uid()

            where s.is_active = true and public.rt_day_allowed(s.open_day,s.close_day)
        ),
        '[]'::jsonb
    );

end;
$function$
;

CREATE OR REPLACE FUNCTION public.rt_buy_item(p_store_id uuid, p_quantity integer DEFAULT 1)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare

    v_user_id uuid := auth.uid();

    v_store public.rt_store%rowtype;
    v_item public.rt_items%rowtype;

    v_balance bigint;
    v_total_price bigint;
    v_purchased integer;
    v_store_open boolean;

begin
    perform set_config('rt.suppress_auto_log', 'on', true);


    if not public.rt_is_player() then
        raise exception '승인된 연구원만 이용할 수 있습니다.';
    end if;

    if p_quantity is null
       or p_quantity < 1
       or p_quantity > 1000 then
        raise exception '올바른 구매 수량을 입력해주세요.';
    end if;

    select store_open
    into v_store_open
    from public.rt_settings
    where id = 1;

    if v_store_open is distinct from true then
        raise exception '현재 매점 운영 시간이 아닙니다.';
    end if;

    -- 연구원 단위 동시 요청 제어

    perform 1
    from public.rt_players
    where user_id = v_user_id
    and approved = true
    for update;

    if not found then
        raise exception '이용 권한이 없습니다.';
    end if;

    -- 상품 잠금

    select *
    into v_store
    from public.rt_store
    where id = p_store_id
    for update;

    if not found then
        raise exception '상품을 찾을 수 없습니다.';
    end if;

    if not v_store.is_active or not public.rt_day_allowed(v_store.open_day,v_store.close_day) then
        raise exception '판매 중인 상품이 아닙니다.';
    end if;

    select *
    into v_item
    from public.rt_items
    where id = v_store.item_id;

    if not found then
        raise exception '아이템을 찾을 수 없습니다.';
    end if;

    -- 재고 확인

    if v_store.stock is not null
       and v_store.stock < p_quantity then
        raise exception '재고가 부족합니다.';
    end if;

    -- 개인 구매 제한 확인

    select quantity
    into v_purchased
    from public.rt_store_purchases
    where user_id = v_user_id
    and store_id = p_store_id;

    v_purchased := coalesce(v_purchased, 0);

    if v_store.purchase_limit is not null
       and v_purchased::bigint + p_quantity
           > v_store.purchase_limit then

        raise exception '구매 가능 수량을 초과했습니다.';

    end if;

    -- 잔액 확인

    select balance
    into v_balance
    from public.rt_wallets
    where user_id = v_user_id
    for update;

    if not found then
        raise exception '화폐 정보를 찾을 수 없습니다.';
    end if;

    v_total_price := v_store.price * p_quantity;

    if v_balance < v_total_price then
        raise exception '보유 금액이 부족합니다.';
    end if;

    -- 화폐 차감

    update public.rt_wallets
    set
        total_spent = total_spent + v_total_price,
        updated_at = now()
    where user_id = v_user_id
    returning balance into v_balance;

    -- 재고 차감

    if v_store.stock is not null then

        update public.rt_store
        set stock = stock - p_quantity
        where id = p_store_id;

    end if;

    -- 인벤토리 추가

    insert into public.rt_inventory (
        user_id,
        item_id,
        quantity
    )
    values (
        v_user_id,
        v_item.id,
        p_quantity
    )
    on conflict (user_id, item_id)
    do update set
        quantity =
            rt_inventory.quantity
            + excluded.quantity;

    -- 누적 구매 기록

    insert into public.rt_store_purchases (
        user_id,
        store_id,
        quantity
    )
    values (
        v_user_id,
        p_store_id,
        p_quantity
    )
    on conflict (user_id, store_id)
    do update set
        quantity =
            rt_store_purchases.quantity
            + excluded.quantity;

    -- 내부 거래 기록

    insert into public.rt_transactions (
        user_id,
        transaction_type,
        amount,
        description
    )
    values (
        v_user_id,
        'store_purchase',
        -v_total_price,
        v_item.name || ' × ' || p_quantity::text
    );

    

        perform public.rt_write_activity_log(
            v_user_id,
            'purchase',
            '매점 구매',
            v_item.name
            || ' ×'
            || p_quantity::text
            || ' 구매'
            || chr(10)
            || '소지금 -'
            || to_char(
                v_total_price,
                'FM999,999,999,999,999,999,990'
            )
            || ' G'
        );

        perform set_config(
            'rt.suppress_auto_log', 'off', true
        );

        return jsonb_build_object(
        
        'success', true,
        'item_name', v_item.name,
        'quantity', p_quantity,
        'spent', v_total_price,
        'balance', v_balance
    );

end;
$function$
;

CREATE OR REPLACE FUNCTION public.rt_get_documents()
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare

    v_document record;

    v_allowed boolean;

    v_result jsonb := '[]'::jsonb;

begin

    if not public.rt_is_player() then

        raise exception '접근 권한이 없습니다.';

    end if;


    for v_document in

        select *

        from public.rt_documents

        where is_active = true and public.rt_day_allowed(open_day,close_day)

        order by sort_order, document_code

    loop

        v_allowed := public.rt_check_document_access(

            v_document.id,

            auth.uid()

        );


        -- HIDDEN 문서는 잠겨 있으면 목록에서 제외

        if not v_allowed

           and v_document.visibility = 'hidden' then

            continue;

        end if;


        v_result := v_result || jsonb_build_array(

            jsonb_build_object(

                'id', v_document.id,

                'document_code',
                    v_document.document_code,

                'title',

                    case

                        when v_allowed

                        then v_document.title

                        else '██████████'

                    end,

                'author',

                    case

                        when v_allowed

                        then v_document.author

                        else null

                    end,

                'security_level',
                    v_document.security_level,

                'document_date',

                    case

                        when v_allowed

                        then v_document.document_date

                        else null

                    end,

                'accessible', v_allowed,

                'status',

                    case

                        when v_allowed

                        then 'accessible'

                        else 'restricted'

                    end

            )

        );

    end loop;


    return v_result;

end;
$function$
;

CREATE OR REPLACE FUNCTION public.rt_read_document(p_document_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare

    v_document public.rt_documents%rowtype;

begin

    if not public.rt_is_player() then

        raise exception '접근 권한이 없습니다.';

    end if;


    if not public.rt_check_document_access(

        p_document_id,

        auth.uid()

    ) then

        raise exception 'ACCESS DENIED';

    end if;


    select *

    into v_document

    from public.rt_documents

    where id = p_document_id

      and is_active = true and public.rt_day_allowed(open_day,close_day);


    if not found then

        raise exception 'ACCESS DENIED';

    end if;


    return jsonb_build_object(

        'id', v_document.id,

        'document_code', v_document.document_code,

        'title', v_document.title,

        'author', v_document.author,

        'document_date', v_document.document_date,

        'security_level', v_document.security_level,

        'content', v_document.content,

        'image_url', v_document.image_url,

        'image_path', v_document.image_path,

        'access_type', v_document.access_type

    );

end;
$function$
;

CREATE OR REPLACE FUNCTION public.rt_check_document_access(p_document_id uuid, p_user_id uuid)
 RETURNS boolean
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare

    v_document public.rt_documents%rowtype;

    v_player public.rt_players%rowtype;

    v_erosion integer;

    v_conditions boolean[] := array[]::boolean[];

    v_allowed boolean;

begin

    select *

    into v_document

    from public.rt_documents

    where id = p_document_id

      and is_active = true and public.rt_day_allowed(open_day,close_day);


    if not found then

        return false;

    end if;


    select *

    into v_player

    from public.rt_players

    where user_id = p_user_id

      and approved = true;


    if not found then

        return false;

    end if;


    -- 기본 공개 문서

    if v_document.visibility = 'public' then

        return true;

    end if;


    -- 기존 영구 열람 권한 확인

    if v_document.access_type = 'permanent'

       and exists (

           select 1

           from public.rt_document_access

           where document_id = p_document_id

             and user_id = p_user_id

       ) then

        return true;

    end if;


    select erosion

    into v_erosion

    from public.rt_settings

    where id = 1;


    -- 동화율 조건
    -- 최소·최대 범위를 하나의 조건으로 처리

    if v_document.min_assimilation is not null

       or v_document.max_assimilation is not null then

        v_conditions := array_append(

            v_conditions,

            v_player.assimilation >=
                coalesce(v_document.min_assimilation, 0)

            and

            v_player.assimilation <=
                coalesce(v_document.max_assimilation, 100)

        );

    end if;


    -- 침식률 조건

    if v_document.min_erosion is not null

       or v_document.max_erosion is not null then

        v_conditions := array_append(

            v_conditions,

            v_erosion >=
                coalesce(v_document.min_erosion, 0)

            and

            v_erosion <=
                coalesce(v_document.max_erosion, 100)

        );

    end if;


    -- 아이템 소지 조건

    if v_document.required_item_id is not null then

        v_conditions := array_append(

            v_conditions,

            exists (

                select 1

                from public.rt_inventory

                where user_id = p_user_id

                  and item_id = v_document.required_item_id

                  and quantity > 0

            )

        );

    end if;


    -- 개인 조사 결과 발견 조건

    if v_document.required_result_id is not null then

        v_conditions := array_append(

            v_conditions,

            exists (

                select 1

                from public.rt_discoveries

                where user_id = p_user_id

                  and result_id =
                      v_document.required_result_id

            )

        );

    end if;


    -- 공동 조사 결과 공개 조건

    if v_document.required_clue_id is not null then

        v_conditions := array_append(

            v_conditions,

            exists (

                select 1

                from public.rt_clues

                where source_result_id =
                      v_document.required_clue_id

            )

        );

    end if;


    -- 현재 위치 조건

    if v_document.required_location_id is not null then

        v_conditions := array_append(

            v_conditions,

            coalesce(

                v_player.current_location_id =
                    v_document.required_location_id,

                false

            )

        );

    end if;


    -- 특정 연구원 조건

    if v_document.required_user_ids is not null then

        v_conditions := array_append(

            v_conditions,

            coalesce(

                p_user_id =
                    any(v_document.required_user_ids),

                false

            )

        );

    end if;


    -- 공개 시간 조건

    if v_document.available_at is not null then

        v_conditions := array_append(

            v_conditions,

            now() >= v_document.available_at

        );

    end if;


    -- 조건 없는 기밀 문서는 잠금 유지

    if cardinality(v_conditions) = 0 then

        return false;

    end if;


    -- AND / OR 판정

    if v_document.condition_mode = 'and' then

        select bool_and(coalesce(c, false))

        into v_allowed

        from unnest(v_conditions) as t(c);

    else

        select bool_or(coalesce(c, false))

        into v_allowed

        from unnest(v_conditions) as t(c);

    end if;


    -- 영구 열람 권한 저장

    if v_allowed

       and v_document.access_type = 'permanent' then

        insert into public.rt_document_access (

            document_id,

            user_id

        )

        values (

            p_document_id,

            p_user_id

        )

        on conflict (document_id, user_id)

        do nothing;

    end if;


    return coalesce(v_allowed, false);

end;
$function$
;

CREATE OR REPLACE FUNCTION public.rt_can_read_document_image(p_image_path text)
 RETURNS boolean
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare

    v_document_id uuid;

begin

    if auth.uid() is null then
        return false;
    end if;

    if public.rt_is_admin() then
        return true;
    end if;

    if not public.rt_is_player() then
        return false;
    end if;

    for v_document_id in

        select id

        from public.rt_documents

        where image_path = p_image_path

          and is_active = true and public.rt_day_allowed(open_day,close_day)

    loop

        if public.rt_check_document_access(
            v_document_id,
            auth.uid()
        ) then

            return true;

        end if;

    end loop;

    return false;

end;
$function$
;

CREATE OR REPLACE FUNCTION public.rt_get_settings()
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
    v_settings public.rt_settings%rowtype;
begin

    if not public.rt_is_player()
       and not public.rt_is_admin() then
        raise exception '접근 권한이 없습니다.';
    end if;

    select *
    into v_settings
    from public.rt_settings
    where id = 1;

    return jsonb_build_object(
        'site_name', v_settings.site_name,
        'erosion', v_settings.erosion,
        'max_ap', v_settings.max_ap,
        'move_ap_cost', v_settings.move_ap_cost,
        'tweet_reward', v_settings.tweet_reward,
        'current_day', public.rt_current_day(), 'exploration_open', public.rt_can_explore(),
        'store_open', v_settings.store_open
    );

end;
$function$
;

CREATE OR REPLACE FUNCTION public.rt_admin_save_investigation(p_target jsonb, p_results jsonb, p_deleted uuid[] DEFAULT '{}'::uuid[])
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
    v_id uuid;
    v_result_id uuid;
    v_row jsonb;
    v_target public.rt_investigations%rowtype;
    v_result public.rt_investigation_results%rowtype;
begin

    if not public.rt_is_admin() then
        raise exception '관리자 권한이 필요합니다.';
    end if;

    v_id := nullif(p_target->>'id', '')::uuid;

    v_target := jsonb_populate_record(
        null::public.rt_investigations,
        p_target
    );

    if v_id is null then

        insert into public.rt_investigations (
            location_id,
            name,
            description,
            image_url,
            ap_cost,
            success_rate,
            result_mode,
            required_item_id,
            consume_required_item,
            is_active, open_day, close_day,
            empty_message,
            failure_message,
            sort_order
        )
        values (
            v_target.location_id,
            v_target.name,
            v_target.description,
            v_target.image_url,
            v_target.ap_cost,
            v_target.success_rate,
            v_target.result_mode,
            v_target.required_item_id,
            v_target.consume_required_item,
            v_target.is_active, v_target.open_day, v_target.close_day,
            v_target.empty_message,
            v_target.failure_message,
            v_target.sort_order
        )
        returning id into v_id;

    else

        update public.rt_investigations
        set
            location_id = v_target.location_id,
            name = v_target.name,
            description = v_target.description,
            image_url = v_target.image_url,
            ap_cost = v_target.ap_cost,
            success_rate = v_target.success_rate,
            result_mode = v_target.result_mode,
            required_item_id = v_target.required_item_id,
            consume_required_item = v_target.consume_required_item,
            is_active = v_target.is_active, open_day=v_target.open_day, close_day=v_target.close_day,
            empty_message = v_target.empty_message,
            failure_message = v_target.failure_message,
            sort_order = v_target.sort_order
        where id = v_id;

        if not found then
            raise exception '조사 대상이 존재하지 않습니다.';
        end if;

    end if;


    delete from public.rt_investigation_results
    where investigation_id = v_id
      and id = any(p_deleted);


    for v_row in
        select value
        from jsonb_array_elements(p_results)
    loop

        v_result_id := nullif(v_row->>'id', '')::uuid;

        v_result := jsonb_populate_record(
            null::public.rt_investigation_results,
            v_row
        );

        if v_result_id is null then

            insert into public.rt_investigation_results (
                investigation_id,
                title,
                content,
                image_url,
                depletion_type,
                visibility,
                min_assimilation,
                max_assimilation,
                min_erosion,
                discovery_weight,
                reward_item_id,
                reward_item_quantity,
                reward_money,
                ap_change,
                assimilation_change,
                erosion_change,
                unlock_location_id,
                sort_order,
                is_active, open_day, close_day
            )
            values (
                v_id,
                v_result.title,
                v_result.content,
                v_result.image_url,
                v_result.depletion_type,
                v_result.visibility,
                v_result.min_assimilation,
                v_result.max_assimilation,
                v_result.min_erosion,
                v_result.discovery_weight,
                v_result.reward_item_id,
                v_result.reward_item_quantity,
                v_result.reward_money,
                v_result.ap_change,
                v_result.assimilation_change,
                v_result.erosion_change,
                v_result.unlock_location_id,
                v_result.sort_order,
                v_result.is_active, v_result.open_day, v_result.close_day
            );

        else

            update public.rt_investigation_results
            set
                title = v_result.title,
                content = v_result.content,
                image_url = v_result.image_url,
                depletion_type = v_result.depletion_type,
                visibility = v_result.visibility,
                min_assimilation = v_result.min_assimilation,
                max_assimilation = v_result.max_assimilation,
                min_erosion = v_result.min_erosion,
                discovery_weight = v_result.discovery_weight,
                reward_item_id = v_result.reward_item_id,
                reward_item_quantity = v_result.reward_item_quantity,
                reward_money = v_result.reward_money,
                ap_change = v_result.ap_change,
                assimilation_change = v_result.assimilation_change,
                erosion_change = v_result.erosion_change,
                unlock_location_id = v_result.unlock_location_id,
                sort_order = v_result.sort_order,
                is_active = v_result.is_active, open_day=v_result.open_day, close_day=v_result.close_day
            where id = v_result_id
              and investigation_id = v_id;

            if not found then
                raise exception '수정할 조사 결과가 존재하지 않습니다.';
            end if;

        end if;

    end loop;

    return jsonb_build_object(
        'success', true,
        'id', v_id
    );

end;
$function$
;

create or replace function public.rt_recover_locations() returns integer language plpgsql security definer set search_path='' as $$ declare dest uuid; n integer; begin if not public.rt_is_admin() then raise exception '관리자 권한이 필요합니다.'; end if; select id into dest from public.rt_locations where is_start and is_visible and is_unlocked and public.rt_day_allowed(open_day,close_day) order by created_at,id limit 1; if dest is null then raise exception '시작 장소를 설정하세요.'; end if; update public.rt_players p set current_location_id=dest where approved and (current_location_id is null or not exists(select 1 from public.rt_locations l where l.id=p.current_location_id)); get diagnostics n=row_count; return n; end $$;
create or replace function public.rt_before_location_delete() returns trigger language plpgsql security definer set search_path='' as $$ declare dest uuid; begin if exists(select 1 from public.rt_players where current_location_id=old.id) then select id into dest from public.rt_locations where id<>old.id and is_start and is_visible and is_unlocked and public.rt_day_allowed(open_day,close_day) order by created_at,id limit 1; if dest is null then raise exception '다른 시작 장소를 먼저 설정하세요.'; end if; update public.rt_players set current_location_id=dest where current_location_id=old.id; end if; return old; end $$;
drop trigger if exists rt_location_recover on public.rt_locations;
create trigger rt_location_recover before delete on public.rt_locations for each row execute function public.rt_before_location_delete();
revoke all on function public.rt_recover_locations() from public,anon; grant execute on function public.rt_recover_locations() to authenticated;
commit;