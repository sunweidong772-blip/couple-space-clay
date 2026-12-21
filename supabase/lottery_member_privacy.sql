-- Aimely 抽奖防循环 + 敏感功能会员门控 + 数据删除 (2026-12-21)
-- 前置: server_ledger / admin_ban_member / consent / couple_sync / feature_state
-- 部署顺序: 本文件最后执行; 若重跑上述旧文件, 必须再跑本文件恢复覆盖定义。
-- 奖池 12 格概率合计 100: Plus1天4 补签1张12 积分20:18 差一点34
--   主题体验3天6 Plus3天2 补签2张4 相框体验3天6 双倍积分卡5
--   成就徽章5 抽奖次数1:3 Plus7天1。积分期望 3.6 + 次数期望 0.9,
--   远低于 30 积分换次数成本, 不再无限循环; 每日抽奖上限 10,
--   每日 30 积分换抽奖次数上限 5。

alter table public.user_assets
  add column if not exists lottery_inventory jsonb not null default '{}'::jsonb;

create or replace function public._is_couple_member(p_uid uuid)
returns boolean language sql security definer set search_path = public as $$
  select exists (
    select 1 from public.couple_members m
    join public.pair_codes pc on pc.code = m.couple_code
    where pc.bound_user_id is not null
      and (pc.user_id = p_uid or pc.bound_user_id = p_uid)
      and m.member_until > now())
$$;
revoke all on function public._is_couple_member(uuid) from public, anon, authenticated;

create or replace function public._today_count(p_uid uuid, p_reasons text[])
returns int language sql security definer set search_path = public as $$
  select count(*)::int from public.points_ledger
   where user_id = p_uid and reason = any(p_reasons)
     and (created_at at time zone 'Asia/Shanghai')::date
       = (now() at time zone 'Asia/Shanghai')::date
$$;
revoke all on function public._today_count(uuid, text[]) from public, anon, authenticated;

create or replace function public.get_my_assets()
returns jsonb language plpgsql security definer set search_path = public as $$
declare uid uuid := auth.uid(); a public.user_assets; m record; bound_code text;
begin
  if uid is null then raise exception 'NOT_LOGGED_IN'; end if;
  perform public._assert_not_banned();
  a := public._assets(uid);
  bound_code := public._bound_couple_code(uid);
  if bound_code is not null then
    perform public._apply_pending_grants(uid, bound_code);
  end if;
  select plan, member_until into m from public.couple_members
    where couple_code in (select pc.code from public.pair_codes pc
                          where pc.user_id = uid or pc.bound_user_id = uid)
    order by member_until desc limit 1;
  return jsonb_build_object('points', a.points, 'makeupCards', a.makeup_cards,
    'lotteryTickets', a.lottery_tickets,
    'lotteryInventory', coalesce(a.lottery_inventory, '{}'::jsonb),
    'lotteryDrawsToday', public._today_count(uid, array['lottery','lottery-ticket']),
    'lotteryExchangesToday', public._today_count(uid, array['exchange-lottery']),
    -- 已领任务以服务端账本为准: 退出重登/换机后客户端恢复已领取, 不重复发
    'claimedTasks', coalesce((select jsonb_agg(substring(idem_key from 6))
      from public.points_ledger where user_id = uid and reason = 'task'
        and idem_key like 'task-%'), '[]'::jsonb),
    -- 双方签到以服务端为准: 成就/365连续天数实时真实进度, 本地丢数据也不归零
    'myCheckins', coalesce((select jsonb_agg(to_char(day,'YYYY-MM-DD') order by day)
      from public.server_checkins where user_id = uid), '[]'::jsonb),
    'partnerCheckins', coalesce((select jsonb_agg(to_char(day,'YYYY-MM-DD') order by day)
      from public.server_checkins
      where user_id = public._couple_partner(uid)), '[]'::jsonb),
    'memberPlan', coalesce(m.plan, ''), 'memberUntil', m.member_until);
end $$;

create or replace function public.exchange_item(p_kind text, p_idem text, p_couple_code text)
returns jsonb language plpgsql security definer set search_path = public as $$
declare uid uuid := auth.uid(); a public.user_assets; price int; bal int;
begin
  if uid is null then raise exception 'NOT_LOGGED_IN'; end if;
  perform public._assert_not_banned();
  price := case p_kind when 'lottery' then 30 when 'makeup' then 50
                       when 'month' then 520 else null end;
  if price is null then raise exception 'KIND_INVALID'; end if;
  if exists (select 1 from public.points_ledger
             where user_id = uid and idem_key = p_idem) then
    a := public._assets(uid);
    return jsonb_build_object('ok', true, 'already', true, 'points', a.points,
      'makeupCards', a.makeup_cards, 'lotteryTickets', a.lottery_tickets,
      'lotteryInventory', coalesce(a.lottery_inventory, '{}'::jsonb));
  end if;
  if p_kind = 'lottery'
     and public._today_count(uid, array['exchange-lottery']) >= 5 then
    raise exception 'LOTTERY_EXCHANGE_DAILY_LIMIT';
  end if;
  bal := public._ledger(uid, -price, 'exchange-' || p_kind, p_idem);
  if p_kind = 'lottery' then
    update public.user_assets set lottery_tickets = lottery_tickets + 1 where user_id = uid;
  elsif p_kind = 'makeup' then
    update public.user_assets set makeup_cards = makeup_cards + 1 where user_id = uid;
  elsif p_kind = 'month' then
    insert into public.couple_members(couple_code, plan, member_until)
      values (p_couple_code, 'month', now() + interval '30 days')
      on conflict (couple_code) do update
        set plan = 'month',
            member_until = greatest(public.couple_members.member_until, now())
                           + interval '30 days';
  end if;
  a := public._assets(uid);
  return jsonb_build_object('ok', true, 'points', bal,
    'makeupCards', a.makeup_cards, 'lotteryTickets', a.lottery_tickets,
    'lotteryInventory', coalesce(a.lottery_inventory, '{}'::jsonb),
    'lotteryExchangesToday', public._today_count(uid, array['exchange-lottery']));
end $$;

create or replace function public.lottery_draw(p_idem text, p_couple_code text)
returns jsonb language plpgsql security definer set search_path = public as $$
declare uid uuid := auth.uid(); a public.user_assets; roll int; prize int;
  inv jsonb;
begin
  if uid is null then raise exception 'NOT_LOGGED_IN'; end if;
  perform public._assert_not_banned();
  if exists (select 1 from public.points_ledger
             where user_id = uid and idem_key = p_idem) then
    raise exception 'ALREADY_DRAWN';
  end if;
  if public._today_count(uid, array['lottery','lottery-ticket']) >= 10 then
    raise exception 'LOTTERY_DAILY_LIMIT';
  end if;
  a := public._assets(uid);
  if a.lottery_tickets > 0 then
    update public.user_assets set lottery_tickets = lottery_tickets - 1
      where user_id = uid;
    perform public._ledger(uid, 0, 'lottery-ticket', p_idem);
  else
    perform public._ledger(uid, -50, 'lottery', p_idem);
  end if;
  roll := floor(random() * 100)::int;
  prize := case
    when roll < 4 then 0    -- Plus 1天 4%
    when roll < 16 then 1   -- 补签卡1张 12%
    when roll < 34 then 2   -- 积分20 18%
    when roll < 68 then 3   -- 差一点点 34%
    when roll < 74 then 4   -- 主题体验3天 6%
    when roll < 76 then 5   -- Plus 3天 2%
    when roll < 80 then 6   -- 补签卡2张 4%
    when roll < 86 then 7   -- 相框体验3天 6%
    when roll < 91 then 8   -- 双倍积分卡 5%
    when roll < 96 then 9   -- 成就徽章 5%
    when roll < 99 then 10  -- 抽奖次数1 3%
    else 11 end;            -- Plus 7天 1%
  a := public._assets(uid);
  inv := coalesce(a.lottery_inventory, '{}'::jsonb);
  if prize in (0, 5, 11) then
    if p_couple_code is null or length(p_couple_code) = 0 then
      raise exception 'COUPLE_CODE_REQUIRED';
    end if;
    perform public._grant_member_days(p_couple_code, 'month',
      case prize when 0 then 1 when 5 then 3 else 7 end);
  elsif prize = 1 then
    update public.user_assets set makeup_cards = makeup_cards + 1 where user_id = uid;
  elsif prize = 6 then
    update public.user_assets set makeup_cards = makeup_cards + 2 where user_id = uid;
  elsif prize = 2 then
    perform public._ledger(uid, 20, 'lottery-prize', p_idem || '-prize');
  elsif prize = 10 then
    update public.user_assets set lottery_tickets = lottery_tickets + 1 where user_id = uid;
  elsif prize = 4 then
    inv := jsonb_set(inv, '{themeTrialUntil}', to_jsonb(
      greatest(now(), coalesce((inv->>'themeTrialUntil')::timestamptz, now()))
      + interval '3 days'));
    update public.user_assets set lottery_inventory = inv where user_id = uid;
  elsif prize = 7 then
    inv := jsonb_set(inv, '{frameTrialUntil}', to_jsonb(
      greatest(now(), coalesce((inv->>'frameTrialUntil')::timestamptz, now()))
      + interval '3 days'));
    update public.user_assets set lottery_inventory = inv where user_id = uid;
  elsif prize = 8 then
    inv := jsonb_set(inv, '{doubleCards}',
      to_jsonb(coalesce((inv->>'doubleCards')::int, 0) + 1));
    update public.user_assets set lottery_inventory = inv where user_id = uid;
  elsif prize = 9 then
    -- 成就徽章: 重复抽中升级(1心动收藏家 2甜蜜搭档 3心有灵犀
    -- 4形影不离 5天生一对 6白头偕老), 只进成就图鉴, 不佩戴不挂名字旁
    inv := jsonb_set(inv, '{titleLevel}', to_jsonb(
      least(coalesce((inv->>'titleLevel')::int, 0) + 1, 6)));
    inv := jsonb_set(inv, '{title}', to_jsonb(
      (array['心动收藏家','甜蜜搭档','心有灵犀','形影不离','天生一对','白头偕老'])
        [(inv->>'titleLevel')::int]));
    update public.user_assets set lottery_inventory = inv where user_id = uid;
  end if;
  a := public._assets(uid);
  return jsonb_build_object('ok', true, 'prize', prize, 'points', a.points,
    'makeupCards', a.makeup_cards, 'lotteryTickets', a.lottery_tickets,
    'lotteryInventory', coalesce(a.lottery_inventory, '{}'::jsonb),
    'lotteryDrawsToday', public._today_count(uid, array['lottery','lottery-ticket']));
end $$;

-- 双倍积分卡: 次日签到自动消耗一张, 当日基础+齐签积分翻倍 (只翻自己的)
create or replace function public.server_checkin(p_couple_code text)
returns jsonb language plpgsql security definer set search_path = public as $$
declare uid uuid := auth.uid(); d date := (now() at time zone 'Asia/Shanghai')::date;
  inserted int; bal int; is_member boolean; mult int := 1; a public.user_assets;
begin
  if uid is null then raise exception 'NOT_LOGGED_IN'; end if;
  perform public._assert_not_banned();
  insert into public.server_checkins(user_id, day, couple_code)
    values (uid, d, p_couple_code) on conflict do nothing;
  get diagnostics inserted = row_count;
  if inserted = 0 then
    return jsonb_build_object('ok', true, 'already', true,
      'points', (public._assets(uid)).points);
  end if;
  select exists (select 1 from public.couple_members
                 where couple_code = p_couple_code and member_until > now())
    into is_member;
  a := public._assets(uid);
  if coalesce((a.lottery_inventory->>'doubleCards')::int, 0) > 0 then
    mult := 2;
    update public.user_assets
       set lottery_inventory = jsonb_set(lottery_inventory, '{doubleCards}',
             to_jsonb((lottery_inventory->>'doubleCards')::int - 1))
     where user_id = uid;
  end if;
  bal := public._ledger(uid, (case when is_member then 10 else 5 end) * mult,
                        'checkin', 'checkin-' || d::text);
  if (select count(distinct user_id) from public.server_checkins
      where couple_code = p_couple_code and day = d) >= 2 then
    bal := public._ledger(uid, (case when is_member then 20 else 10 end) * mult,
                          'checkin-both', 'checkin-both-' || d::text);
    perform public._ledger(sc.user_id,
                           case when is_member then 20 else 10 end,
                           'checkin-both', 'checkin-both-' || d::text)
      from public.server_checkins sc
     where sc.couple_code = p_couple_code and sc.day = d
       and sc.user_id <> uid;
  end if;
  a := public._assets(uid);
  return jsonb_build_object('ok', true, 'already', false, 'points', bal,
    'doubleUsed', mult = 2,
    'lotteryInventory', coalesce(a.lottery_inventory, '{}'::jsonb));
end $$;

-- 敏感远程命令: 双方同意 + Aimely Plus 双重门控 (服务端真执行)
create or replace function public.send_command(
  p_command text, p_payload jsonb default '{}'::jsonb)
returns jsonb language plpgsql security definer set search_path = public as $$
declare uid uuid := auth.uid(); partner uuid; new_id bigint; consent_key text;
begin
  partner := public._feature_partner(uid);
  if p_command is null
     or p_command not in ('lock','screenshot','speak','emoji_bomb','voice') then
    raise exception 'INVALID_COMMAND';
  end if;
  if p_payload is not null and jsonb_typeof(p_payload) <> 'object' then
    raise exception 'PAYLOAD_FORMAT';
  end if;
  if pg_column_size(coalesce(p_payload, '{}'::jsonb)) > 524288 then
    raise exception 'PAYLOAD_TOO_LARGE';
  end if;
  if p_command = 'speak'
     and length(coalesce(p_payload->>'text', '')) > 500 then
    raise exception 'PAYLOAD_TOO_LARGE';
  end if;
  consent_key := case p_command
                   when 'lock' then '远程锁屏'
                   when 'screenshot' then '实时截屏'
                   when 'voice' then '录音播报'
                   else null end;
  if consent_key is not null then
    if not public._is_couple_member(uid) then
      raise exception 'MEMBER_REQUIRED';
    end if;
    if not ((public._consent_enabled(uid, consent_key)
               or (p_command = 'voice' and public._consent_enabled(uid, '语音播报')))
              and (public._consent_enabled(partner, consent_key)
               or (p_command = 'voice' and public._consent_enabled(partner, '语音播报')))) then
      raise exception 'CONSENT_REQUIRED';
    end if;
  end if;
  if (select count(*) from public.couple_commands
       where sender = uid and created_at > now() - interval '1 minute') >= 30 then
    raise exception 'RATE_LIMITED';
  end if;
  insert into public.couple_commands(sender, recipient, command, payload)
  values (uid, partner, p_command, coalesce(p_payload, '{}'::jsonb))
  returning id into new_id;
  return jsonb_build_object('ok', true, 'id', new_id, 'status', 'pending');
end $$;

-- 定位提醒建围栏: Aimely Plus 门控 (删除/查看不受限, 过期可清理)
create or replace function public.upsert_geofence(
  p_id bigint default null, p_name text default null,
  p_lat double precision default null, p_lng double precision default null,
  p_radius double precision default null, p_enabled boolean default true)
returns jsonb language plpgsql security definer set search_path = public as $$
declare uid uuid := auth.uid(); partner uuid; r public.couple_geofences;
begin
  partner := public._feature_partner(uid);
  if not public._is_couple_member(uid) then
    raise exception 'MEMBER_REQUIRED';
  end if;
  if p_name is null or length(trim(p_name)) = 0 or length(trim(p_name)) > 64 then
    raise exception 'INVALID_NAME';
  end if;
  if p_lat is null or p_lat not between -90 and 90
     or p_lng is null or p_lng not between -180 and 180
     or p_radius is null or p_radius not between 10 and 100000 then
    raise exception 'INVALID_GEOFENCE';
  end if;
  if p_id is not null then
    if exists (select 1 from public.couple_geofences
                where owner = uid and name = trim(p_name) and id <> p_id) then
      raise exception 'GEOFENCE_NAME_TAKEN';
    end if;
    update public.couple_geofences
       set name = trim(p_name), lat = p_lat, lng = p_lng,
           radius = p_radius, enabled = coalesce(p_enabled, true),
           updated_at = now()
     where id = p_id and owner = uid
     returning * into r;
    if r.id is null then raise exception 'GEOFENCE_NOT_FOUND'; end if;
  else
    if not exists (select 1 from public.couple_geofences
                    where owner = uid and name = trim(p_name))
       and (select count(*) from public.couple_geofences where owner = uid) >= 50 then
      raise exception 'GEOFENCE_LIMIT';
    end if;
    insert into public.couple_geofences(owner, name, lat, lng, radius, enabled)
    values (uid, trim(p_name), p_lat, p_lng, p_radius, coalesce(p_enabled, true))
    on conflict (owner, name) do update
      set lat = excluded.lat, lng = excluded.lng, radius = excluded.radius,
          enabled = excluded.enabled, updated_at = now()
    returning * into r;
  end if;
  return jsonb_build_object('ok', true, 'id', r.id, 'owner', r.owner,
    'name', r.name, 'lat', r.lat, 'lng', r.lng, 'radius', r.radius,
    'enabled', r.enabled, 'mine', true,
    'created_at', r.created_at, 'updated_at', r.updated_at);
end $$;

-- 同步通道敏感类型门控: usage_stats/app_open/call_log/screen_shot 需双方同意 + Plus;
-- 不满足直接返回 false 不落库, 改客户端也拿不到/发不出敏感数据。
create or replace function public.send_couple_message(
  p_mid text, p_type text, p_payload jsonb)
returns boolean language plpgsql security definer set search_path = public as $$
declare uid uuid := auth.uid(); partner uuid; consent_key text;
begin
  if uid is null then raise exception 'NOT_LOGGED_IN'; end if;
  perform public._assert_not_banned();
  if p_mid is null or length(p_mid) = 0 or length(p_mid) > 128 then
    return false;
  end if;
  if p_type is null or length(p_type) = 0 or length(p_type) > 64 then
    return false;
  end if;
  if pg_column_size(p_payload) >
     (case when p_type = 'screen_shot' then 2097152 else 524288 end) then
    return false;
  end if;
  partner := public._couple_partner(uid);
  if partner is null then return false; end if;
  consent_key := case p_type
                   when 'usage_stats' then 'App使用统计'
                   when 'app_open' then 'App使用统计'
                   when 'call_log' then '通话记录'
                   when 'screen_shot' then '实时截屏'
                   else null end;
  if consent_key is not null then
    if not public._is_couple_member(uid) then return false; end if;
    if not (public._consent_enabled(uid, consent_key)
            and public._consent_enabled(partner, consent_key)) then
      return false;
    end if;
  end if;
  if p_type in ('status', 'hello', 'checkin_state', 'profile',
                'consent_state', 'todo_state', 'wish_state',
                'album_ids', 'food_vote', 'mood', 'meet', 'jar',
                'avatar', 'member',
                'usage_stats', 'device_state', 'geofence_state',
                'typing', 'read_receipt', 'watch_state') then
    delete from public.couple_sync_messages
     where sender = uid and type = p_type;
  end if;
  if p_type = 'report' then
    delete from public.couple_sync_messages
     where sender = uid and type = 'report'
       and payload->>'text' = p_payload->>'text';
  end if;
  if p_type = 'ack' then
    delete from public.couple_sync_messages
     where sender = uid and type = 'ack'
       and payload->>'ackMid' = p_payload->>'ackMid';
  end if;
  insert into public.couple_sync_messages(sender, recipient, mid, type, payload)
  values (uid, partner, p_mid, p_type, p_payload)
  on conflict (sender, mid) do nothing;
  delete from public.couple_sync_messages
   where recipient = partner and created_at < now() - interval '7 days';
  return true;
end $$;

-- 删除我的共享数据: 同步消息/功能事件/命令/围栏/同意/签到全删, 账号保留
create or replace function public.delete_my_data()
returns jsonb language plpgsql security definer set search_path = public as $$
declare uid uuid := auth.uid();
begin
  if uid is null then raise exception 'NOT_LOGGED_IN'; end if;
  delete from public.couple_sync_messages where sender = uid or recipient = uid;
  delete from public.couple_feature_events where sender = uid or recipient = uid;
  delete from public.couple_commands where sender = uid or recipient = uid;
  delete from public.couple_geofences where owner = uid;
  delete from public.couple_consents where user_id = uid;
  delete from public.server_checkins where user_id = uid;
  return jsonb_build_object('ok', true);
end $$;

-- 注销账号: 真删 auth 用户 + 全部关联数据; 会员/积分随账号作废不可恢复。
-- 级联表(profiles/pair_codes/user_assets/points_ledger/server_checkins/
-- couple_consents/同步消息/功能事件/命令/围栏/account_bans/ban_appeals/
-- direct_member_grants/update_reminder_log)随 auth.users 删除自动清理;
-- pair_codes.bound_user_id 置空, 对方自动解绑。
-- 下面处理没有级联、会卡住注销或留下个人信息的残留:
--   profiles.invited_by / redeem_codes.used_by 无级联, 不置空注销直接报外键错;
--   couple_members/member_email_outbox 按情侣码存, 不删会员还挂在码上;
--   交易/退款/工单依法保留, 但邮箱与联系方式匿名化。
create or replace function public.delete_my_account()
returns jsonb language plpgsql security definer set search_path = public as $$
declare uid uuid := auth.uid(); uemail text; codes text[];
begin
  if uid is null then raise exception 'NOT_LOGGED_IN'; end if;
  select email into uemail from auth.users where id = uid;
  select array_agg(code) into codes from public.pair_codes
   where user_id = uid or bound_user_id = uid;
  perform public.delete_my_data();
  update public.profiles set invited_by = null where invited_by = uid;
  if to_regclass('public.redeem_codes') is not null then
    execute 'update public.redeem_codes set used_by = null where used_by = $1'
      using uid;
  end if;
  if codes is not null then
    delete from public.couple_members where couple_code = any(codes);
    if to_regclass('public.member_email_outbox') is not null then
      execute 'delete from public.member_email_outbox where couple_code = any($1)'
        using codes;
    end if;
    if to_regclass('public.pay_orders') is not null then
      -- 订单依法保留对账, 只抹掉与情侣码的关联
      execute 'update public.pay_orders set couple_code = '''' where couple_code = any($1)'
        using codes;
    end if;
    if to_regclass('public.refund_records') is not null then
      execute 'update public.refund_records set couple_code = null where couple_code = any($1)'
        using codes;
    end if;
  end if;
  if uemail is not null and uemail <> '' then
    if to_regclass('public.refund_records') is not null then
      execute 'update public.refund_records set email = null where email = $1'
        using uemail;
    end if;
    if to_regclass('public.support_tickets') is not null then
      execute 'update public.support_tickets set contact = '''', nickname = '''' where contact = $1'
        using uemail;
    end if;
    if to_regclass('public.support_sessions') is not null then
      execute 'update public.support_sessions set contact = '''', nickname = ''访客'' where contact = $1'
        using uemail;
    end if;
  end if;
  delete from auth.users where id = uid;
  return jsonb_build_object('ok', true);
end $$;

revoke all on function public.delete_my_data() from public, anon;
revoke all on function public.delete_my_account() from public, anon;
grant execute on function public.delete_my_data() to authenticated;
grant execute on function public.delete_my_account() to authenticated;
grant execute on function public.get_my_assets() to authenticated;
grant execute on function public.exchange_item(text,text,text) to authenticated;
grant execute on function public.lottery_draw(text,text) to authenticated;
grant execute on function public.server_checkin(text) to authenticated;
grant execute on function public.send_command(text,jsonb) to authenticated;
grant execute on function public.upsert_geofence(bigint,text,double precision,double precision,double precision,boolean) to authenticated;
grant execute on function public.send_couple_message(text,text,jsonb) to authenticated;

-- 旧 equip_title 保留兼容已部署客户端, 成就系统不再佩戴/调用;
-- 成就解锁(打卡/互动/抽奖等级/会员)客户端按真实数据判定进度。
create or replace function public.equip_title(p_title_id text)
returns jsonb language plpgsql security definer set search_path = public as $$
declare uid uuid := auth.uid(); inv jsonb;
begin
  if uid is null then raise exception 'NOT_LOGGED_IN'; end if;
  if p_title_id not in ('checkin7','checkin30','checkin100','checkin365','chat','watch','guardian','album','todo','diary','wish','days100','luck1','luck2','luck3','luck4','plus1','plus2','plus3','plus4') then
    raise exception 'TITLE_NOT_FOUND';
  end if;
  if p_title_id like 'plus%' and not public._is_couple_member(uid) then
    raise exception 'MEMBER_REQUIRED';
  end if;
  insert into public.user_assets(user_id) values (uid) on conflict (user_id) do nothing;
  update public.user_assets
     set lottery_inventory = jsonb_set(coalesce(lottery_inventory,'{}'::jsonb), '{equippedTitleId}', to_jsonb(p_title_id))
   where user_id = uid returning lottery_inventory into inv;
  return jsonb_build_object('lotteryInventory', inv);
end $$;
revoke all on function public.equip_title(text) from public, anon;
grant execute on function public.equip_title(text) to authenticated;

-- 任务奖励服务端防刷记账 (2026-12-21): 已领过只返回 already, 绝不二次发分;
-- 官方任务奖励以 official_tasks 表为准, 内置任务按前缀定额, 客户端传的
-- p_reward 不作数, 改包/重登/换机都刷不了。
create or replace function public.claim_task(p_task text, p_reward int)
returns jsonb language plpgsql security definer set search_path = public as $$
declare uid uuid := auth.uid(); bal int; reward int;
begin
  if uid is null then raise exception 'NOT_LOGGED_IN'; end if;
  perform public._assert_not_banned();
  if p_task is null or char_length(p_task) < 3 or char_length(p_task) > 100
     or p_task ~ '[[:space:][:cntrl:]]' then raise exception 'TASK_INVALID'; end if;
  -- 内置每日/每周任务定额 (与 App 活动中心一致)
  reward := case
    when p_task like 'daily-checkin-%' then 10
    when p_task like 'daily-vote-%' then 5
    when p_task like 'weekly-album-%' then 20
    when p_task like 'weekly-todo-%' then 20
    when p_task like 'weekly-streak-%' then 30
    when p_task like 'weekend-watch-%' then 30
    when p_task like 'anniversary-%' then 20
    when p_task like 'lottery-day-%' then 50
    else null end;
  if reward is null then
    -- 官方限时任务: 查表定额, 不存在/已结束/无积分一律拒绝
    select points into reward from public.official_tasks
     where id = p_task and active and (ends_at is null or ends_at > now());
    if reward is null or reward <= 0 then raise exception 'TASK_INVALID'; end if;
  end if;
  if exists (select 1 from public.points_ledger
             where user_id = uid and idem_key = 'task-' || p_task) then
    bal := (public._assets(uid)).points;
    return jsonb_build_object('ok', true, 'already', true, 'points', bal,
      'claimedTasks', coalesce((select jsonb_agg(substring(idem_key from 6))
        from public.points_ledger where user_id = uid and reason = 'task'
          and idem_key like 'task-%'), '[]'::jsonb));
  end if;
  bal := public._ledger(uid, reward, 'task', 'task-' || p_task);
  return jsonb_build_object('ok', true, 'already', false, 'points', bal,
    'reward', reward,
    'claimedTasks', coalesce((select jsonb_agg(substring(idem_key from 6))
      from public.points_ledger where user_id = uid and reason = 'task'
        and idem_key like 'task-%'), '[]'::jsonb));
end $$;
revoke all on function public.claim_task(text,int) from public, anon;
grant execute on function public.claim_task(text,int) to authenticated;

-- 双方签到实时查询: 成就页/365卡打开时拉最新, 连续天数按服务端真实记录算
create or replace function public.get_couple_checkins()
returns jsonb language plpgsql security definer set search_path = public as $$
declare uid uuid := auth.uid();
begin
  if uid is null then raise exception 'NOT_LOGGED_IN'; end if;
  perform public._assert_not_banned();
  return jsonb_build_object(
    'myCheckins', coalesce((select jsonb_agg(to_char(day,'YYYY-MM-DD') order by day)
      from public.server_checkins where user_id = uid), '[]'::jsonb),
    'partnerCheckins', coalesce((select jsonb_agg(to_char(day,'YYYY-MM-DD') order by day)
      from public.server_checkins
      where user_id = public._couple_partner(uid)), '[]'::jsonb));
end $$;
revoke all on function public.get_couple_checkins() from public, anon;
grant execute on function public.get_couple_checkins() to authenticated;
