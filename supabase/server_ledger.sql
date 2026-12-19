-- Aimely 服务端校验: 配对码登记/绑定 + 积分会员记账 (Supabase SQL Editor 执行一次)
-- 客户端只能调用 RPC, 不能直接写表; 本地改数据无效。

create table if not exists public.pair_codes (
  code text primary key check (code ~ '^[0-9]{6}$'),
  user_id uuid not null unique references auth.users(id) on delete cascade,
  bound_user_id uuid unique references auth.users(id) on delete set null,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);
create table if not exists public.user_assets (
  user_id uuid primary key references auth.users(id) on delete cascade,
  points int not null default 0 check (points >= 0),
  makeup_cards int not null default 0 check (makeup_cards >= 0),
  lottery_tickets int not null default 0 check (lottery_tickets >= 0),
  updated_at timestamptz not null default now()
);
create table if not exists public.points_ledger (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users(id) on delete cascade,
  delta int not null,
  reason text not null,
  idem_key text not null,
  balance_after int not null,
  created_at timestamptz not null default now(),
  unique (user_id, idem_key)
);
create table if not exists public.server_checkins (
  user_id uuid not null references auth.users(id) on delete cascade,
  day date not null,
  couple_code text not null,
  created_at timestamptz not null default now(),
  primary key (user_id, day)
);
alter table public.pair_codes enable row level security;
alter table public.user_assets enable row level security;
alter table public.points_ledger enable row level security;
alter table public.server_checkins enable row level security;
-- 无 policy = 客户端不能直接读写, 只能走下方 security definer RPC

create or replace function public._assets(p_user uuid)
returns public.user_assets language plpgsql security definer set search_path = public as $$
declare r public.user_assets;
begin
  insert into public.user_assets(user_id) values (p_user)
    on conflict (user_id) do nothing;
  select * into r from public.user_assets where user_id = p_user for update;
  return r;
end $$;

create or replace function public._ledger(p_user uuid, p_delta int, p_reason text, p_idem text)
returns int language plpgsql security definer set search_path = public as $$
declare a public.user_assets; existing int;
begin
  select balance_after into existing from public.points_ledger
    where user_id = p_user and idem_key = p_idem;
  if existing is not null then return existing; end if;
  a := public._assets(p_user);
  if a.points + p_delta < 0 then raise exception 'POINTS_NOT_ENOUGH'; end if;
  update public.user_assets set points = points + p_delta, updated_at = now()
    where user_id = p_user returning * into a;
  insert into public.points_ledger(user_id, delta, reason, idem_key, balance_after)
    values (p_user, p_delta, p_reason, p_idem, a.points)
    on conflict (user_id, idem_key) do nothing;
  return a.points;
end $$;

create or replace function public.register_pair_code(p_code text)
returns jsonb language plpgsql security definer set search_path = public as $$
declare uid uuid := auth.uid(); cur public.pair_codes;
begin
  if uid is null then raise exception 'NOT_LOGGED_IN'; end if;
  if p_code !~ '^[0-9]{6}$' then raise exception 'CODE_FORMAT'; end if;
  select * into cur from public.pair_codes where user_id = uid;
  if cur.code is not null and cur.bound_user_id is not null then
    raise exception 'ALREADY_BOUND';
  end if;
  if exists (select 1 from public.pair_codes where code = p_code and user_id <> uid) then
    raise exception 'CODE_TAKEN';
  end if;
  if cur.code is not null and cur.code <> p_code then
    delete from public.pair_codes where user_id = uid;
  end if;
  insert into public.pair_codes(code, user_id) values (p_code, uid)
    on conflict (code) do update
      set updated_at = now(), created_at = now();
  perform public._assets(uid);
  return jsonb_build_object('ok', true, 'code', p_code);
end $$;

create or replace function public.bind_pair_code(p_code text)
returns jsonb language plpgsql security definer set search_path = public as $$
declare uid uuid := auth.uid(); target public.pair_codes;
begin
  if uid is null then raise exception 'NOT_LOGGED_IN'; end if;
  select * into target from public.pair_codes where code = p_code for update;
  if target.code is null then raise exception 'CODE_NOT_FOUND'; end if;
  if target.bound_user_id is null
     and target.created_at < now() - interval '24 hours' then
    delete from public.pair_codes where code = p_code;
    raise exception 'CODE_EXPIRED';
  end if;
  if target.user_id = uid then raise exception 'CODE_IS_MINE'; end if;
  if target.bound_user_id is not null and target.bound_user_id <> uid then
    raise exception 'ALREADY_BOUND';
  end if;
  if exists (select 1 from public.pair_codes
             where (user_id = uid and bound_user_id is not null)
                or bound_user_id = uid) then
    raise exception 'ALREADY_BOUND';
  end if;
  update public.pair_codes set bound_user_id = uid, updated_at = now()
    where code = p_code;
  return jsonb_build_object('ok', true, 'code', p_code);
end $$;

create or replace function public.unbind_pair_code()
returns jsonb language plpgsql security definer set search_path = public as $$
declare uid uuid := auth.uid();
begin
  if uid is null then raise exception 'NOT_LOGGED_IN'; end if;
  update public.pair_codes set bound_user_id = null, updated_at = now()
    where user_id = uid or bound_user_id = uid;
  return jsonb_build_object('ok', true);
end $$;

create or replace function public.get_my_assets()
returns jsonb language plpgsql security definer set search_path = public as $$
declare uid uuid := auth.uid(); a public.user_assets; m record;
begin
  if uid is null then raise exception 'NOT_LOGGED_IN'; end if;
  a := public._assets(uid);
  select plan, member_until into m from public.couple_members
    where couple_code in (select code from public.pair_codes
                          where user_id = uid or bound_user_id = uid)
    order by member_until desc limit 1;
  return jsonb_build_object('points', a.points, 'makeupCards', a.makeup_cards,
    'lotteryTickets', a.lottery_tickets,
    'memberPlan', coalesce(m.plan, ''), 'memberUntil', m.member_until);
end $$;

create or replace function public.server_checkin(p_couple_code text)
returns jsonb language plpgsql security definer set search_path = public as $$
declare uid uuid := auth.uid(); d date := (now() at time zone 'Asia/Shanghai')::date;
  inserted int; bal int; is_member boolean;
begin
  if uid is null then raise exception 'NOT_LOGGED_IN'; end if;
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
  bal := public._ledger(uid, case when is_member then 10 else 5 end,
                        'checkin', 'checkin-' || d::text);
  -- 双方齐签额外奖励, 幂等
  if (select count(distinct user_id) from public.server_checkins
      where couple_code = p_couple_code and day = d) >= 2 then
    -- 齐签奖励两个人各一份 (旧版只给后签的人, 先签的人永远拿不到)
    bal := public._ledger(uid, case when is_member then 20 else 10 end,
                          'checkin-both', 'checkin-both-' || d::text);
    perform public._ledger(sc.user_id,
                           case when is_member then 20 else 10 end,
                           'checkin-both', 'checkin-both-' || d::text)
      from public.server_checkins sc
     where sc.couple_code = p_couple_code and sc.day = d
       and sc.user_id <> uid;
  end if;
  return jsonb_build_object('ok', true, 'already', false, 'points', bal);
end $$;

create or replace function public.claim_task(p_task text, p_reward int)
returns jsonb language plpgsql security definer set search_path = public as $$
declare uid uuid := auth.uid(); bal int;
begin
  if uid is null then raise exception 'NOT_LOGGED_IN'; end if;
  if p_reward not in (5,10,20,30,50) then raise exception 'REWARD_INVALID'; end if;
  if p_task is null or char_length(p_task) < 3 or char_length(p_task) > 100
     or p_task ~ '[[:space:][:cntrl:]]' then raise exception 'TASK_INVALID'; end if;
  bal := public._ledger(uid, p_reward, 'task', 'task-' || p_task);
  return jsonb_build_object('ok', true, 'points', bal);
end $$;

create or replace function public.exchange_item(p_kind text, p_idem text, p_couple_code text)
returns jsonb language plpgsql security definer set search_path = public as $$
declare uid uuid := auth.uid(); a public.user_assets; price int; bal int;
begin
  if uid is null then raise exception 'NOT_LOGGED_IN'; end if;
  price := case p_kind when 'lottery' then 30 when 'makeup' then 50
                       when 'month' then 520 else null end; -- 兑换顺序: 抽奖次数30/补签卡50/会员520, 直接抽50
  if price is null then raise exception 'KIND_INVALID'; end if;
  if exists (select 1 from public.points_ledger
             where user_id = uid and idem_key = p_idem) then
    a := public._assets(uid);
    return jsonb_build_object('ok', true, 'already', true, 'points', a.points,
      'makeupCards', a.makeup_cards, 'lotteryTickets', a.lottery_tickets);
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
    'makeupCards', a.makeup_cards, 'lotteryTickets', a.lottery_tickets);
end $$;

create or replace function public.lottery_draw(p_idem text, p_couple_code text)
returns jsonb language plpgsql security definer set search_path = public as $$
declare uid uuid := auth.uid(); a public.user_assets; roll int; prize int;
  prev jsonb;
begin
  if uid is null then raise exception 'NOT_LOGGED_IN'; end if;
  select balance_after into roll from public.points_ledger
    where user_id = uid and idem_key = p_idem;
  if roll is not null then raise exception 'ALREADY_DRAWN'; end if;
  a := public._assets(uid);
  if a.lottery_tickets > 0 then
    update public.user_assets set lottery_tickets = lottery_tickets - 1
      where user_id = uid;
    perform public._ledger(uid, 0, 'lottery-ticket', p_idem);
  else
    perform public._ledger(uid, -50, 'lottery', p_idem);
  end if;
  roll := floor(random() * 100)::int;
  prize := case when roll < 5 then 0 when roll < 20 then 1 when roll < 45 then 2
                when roll < 65 then 3 when roll < 80 then 4 when roll < 83 then 5
                when roll < 90 then 6 else 7 end;
  if prize = 1 then
    update public.user_assets set makeup_cards = makeup_cards + 1 where user_id = uid;
  elsif prize = 6 then
    update public.user_assets set makeup_cards = makeup_cards + 2 where user_id = uid;
  elsif prize in (2,4,7) then
    perform public._ledger(uid, case prize when 2 then 20 when 4 then 50 else 100 end,
                          'lottery-prize', p_idem || '-prize');
  elsif prize in (0,5) then
    insert into public.couple_members(couple_code, plan, member_until)
      values (p_couple_code, 'month',
              now() + (case prize when 0 then interval '1 day' else interval '3 days' end))
      on conflict (couple_code) do update
        set member_until = greatest(public.couple_members.member_until, now())
          + (case prize when 0 then interval '1 day' else interval '3 days' end);
  end if;
  a := public._assets(uid);
  return jsonb_build_object('ok', true, 'prize', prize, 'points', a.points,
    'makeupCards', a.makeup_cards, 'lotteryTickets', a.lottery_tickets);
end $$;

revoke all on function public._assets(uuid) from public, anon, authenticated;
revoke all on function public._ledger(uuid,int,text,text) from public, anon, authenticated;
grant execute on function public.register_pair_code(text) to authenticated;
grant execute on function public.bind_pair_code(text) to authenticated;
grant execute on function public.unbind_pair_code() to authenticated;
grant execute on function public.get_my_assets() to authenticated;
grant execute on function public.server_checkin(text) to authenticated;
grant execute on function public.claim_task(text,int) to authenticated;
grant execute on function public.exchange_item(text,text,text) to authenticated;
grant execute on function public.lottery_draw(text,text) to authenticated;

create or replace function public.server_makeup(p_couple_code text)
returns jsonb language plpgsql security definer set search_path = public as $$
declare uid uuid := auth.uid(); d date := (now() at time zone 'Asia/Shanghai')::date - 1;
  a public.user_assets; is_member boolean;
begin
  if uid is null then raise exception 'NOT_LOGGED_IN'; end if;
  if exists (select 1 from public.server_checkins where user_id = uid and day = d) then
    return jsonb_build_object('ok', true, 'already', true);
  end if;
  select exists (select 1 from public.couple_members
                 where couple_code = p_couple_code and member_until > now())
    into is_member;
  a := public._assets(uid);
  if not is_member then
    if a.makeup_cards > 0 then
      update public.user_assets set makeup_cards = makeup_cards - 1 where user_id = uid;
    else
      perform public._ledger(uid, -50, 'makeup', 'makeup-' || d::text);
    end if;
  end if;
  insert into public.server_checkins(user_id, day, couple_code)
    values (uid, d, p_couple_code) on conflict do nothing;
  a := public._assets(uid);
  return jsonb_build_object('ok', true, 'points', a.points,
    'makeupCards', a.makeup_cards, 'lotteryTickets', a.lottery_tickets);
end $$;
grant execute on function public.server_makeup(text) to authenticated;

create or replace function public.email_registered(p_email text)
returns boolean language sql security definer set search_path = public, auth as $$
  select exists (select 1 from auth.users where lower(email) = lower(trim(p_email)));
$$;
grant execute on function public.email_registered(text) to anon, authenticated;
