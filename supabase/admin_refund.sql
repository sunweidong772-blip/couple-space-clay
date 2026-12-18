-- Aimely 后台: 退款/补天数 + 台账 + 作废未用兑换码
-- 东东定版政策(2026-12-18): 没到账/重复支付不退钱, 后台自动补对应天数;
-- 想退款按剩余天数比例退(应退=实付*剩余/套餐总天数), 退后回收全部剩余天数。
-- 钱的退回走各支付渠道(支付宝商家后台、微信虚拟支付后台、兑换码线下转账)。
-- pay_orders 状态约束补 refunded(旧约束不允许, 标退款会报错)
alter table public.pay_orders drop constraint if exists pay_orders_status_check;
alter table public.pay_orders add constraint pay_orders_status_check
  check (status in ('pending','paid','refunded','closed','failed','cancelled'));
create table if not exists public.refund_records (
  id uuid primary key default gen_random_uuid(),
  email text,
  couple_code text,
  channel text not null default 'other'
    check (channel in ('alipay','wechat_vpay','redeem_code','points','other')),
  order_no text not null default '',
  amount_fen int,
  days_revoked int not null default 0,
  member_until_before timestamptz,
  member_until_after timestamptz,
  reason text not null default '',
  refunded_by text,
  created_at timestamptz not null default now()
);
alter table public.refund_records add column if not exists action text not null default 'refund';
alter table public.refund_records add column if not exists days_added int not null default 0;
alter table public.refund_records add column if not exists total_days int;
alter table public.refund_records add column if not exists remaining_days numeric;
create index if not exists refund_records_created_idx
  on public.refund_records(created_at desc);
alter table public.refund_records enable row level security;
-- 无 policy = 客户端不能直接读写, 只能走下方 security definer RPC

-- 退款回收: 按用户邮箱找绑定情侣码, 从到期日往前扣 p_days 天(最低扣到现在=立即失效)。
-- p_order_no 非空且 pay_orders 有此已支付订单时, 一并把订单标 refunded 防重复退/查单复活。
create or replace function public.admin_refund_member(
  p_email text, p_days int, p_channel text default 'other',
  p_order_no text default '', p_amount_fen int default null,
  p_reason text default '')
returns jsonb language plpgsql security definer set search_path = public as $$
declare u auth.users; admin_em text; code text;
        before_until timestamptz; after_until timestamptz; order_marked boolean := false;
begin
  if not public._is_admin() then raise exception 'NOT_ADMIN'; end if;
  if p_days is null or p_days < 0 or p_days > 36500 then raise exception 'DAYS_RANGE'; end if;
  if p_channel not in ('alipay','wechat_vpay','redeem_code','points','other')
    then raise exception 'CHANNEL_INVALID'; end if;
  u := public._admin_target_user(p_email);
  select email into admin_em from auth.users where id = auth.uid();
  code := public._bound_couple_code(u.id);
  if code is not null then
    select member_until into before_until from public.couple_members
      where couple_code = code for update;
    if before_until is not null and p_days > 0 then
      update public.couple_members
        set member_until = greatest(now(), before_until - make_interval(days => p_days)),
            updated_at = now()
        where couple_code = code
        returning member_until into after_until;
    else
      after_until := before_until;
    end if;
  end if;
  if coalesce(trim(p_order_no),'') <> '' and to_regclass('public.pay_orders') is not null then
    update public.pay_orders set status = 'refunded'
      where order_no = trim(p_order_no) and status = 'paid';
    order_marked := found;
  end if;
  insert into public.refund_records(email, couple_code, channel, order_no,
    amount_fen, days_revoked, member_until_before, member_until_after, reason, refunded_by)
  values (u.email, code, p_channel, left(trim(coalesce(p_order_no,'')),100),
    p_amount_fen, p_days, before_until, after_until,
    left(trim(coalesce(p_reason,'')),200), admin_em);
  return jsonb_build_object('ok', true, 'email', u.email, 'coupleCode', code,
    'daysRevoked', p_days, 'memberUntilBefore', before_until,
    'memberUntilAfter', after_until, 'orderMarkedRefunded', order_marked);
end $$;


-- 查会员剩余: 后台自动算比例退款/补天数前先看实数
create or replace function public.admin_member_status(p_email text)
returns jsonb language plpgsql security definer set search_path = public as $$
declare u auth.users; code text; m public.couple_members; remain numeric;
begin
  if not public._is_admin() then raise exception 'NOT_ADMIN'; end if;
  u := public._admin_target_user(p_email);
  code := public._bound_couple_code(u.id);
  if code is not null then
    select * into m from public.couple_members where couple_code = code;
  end if;
  remain := case when m.member_until is null then 0
    else greatest(0, extract(epoch from (m.member_until - now())) / 86400) end;
  return jsonb_build_object('ok', true, 'email', u.email, 'coupleCode', code,
    'plan', m.plan, 'memberUntil', m.member_until,
    'remainingDays', round(remain, 2),
    'pendingDays', coalesce((select sum(days) from public.direct_member_grants
                              where user_id = u.id and applied_at is null), 0));
end $$;

-- 没到账/重复支付: 不退钱, 自动补对应天数(已绑定立即顺延, 未绑定存待生效), 记台账
create or replace function public.admin_compensate_member(
  p_email text, p_plan text, p_days int, p_channel text default 'other',
  p_order_no text default '', p_reason text default '没到账/重复支付补天数')
returns jsonb language plpgsql security definer set search_path = public as $$
declare u auth.users; admin_em text; code text;
        before_until timestamptz; after_until timestamptz;
begin
  if not public._is_admin() then raise exception 'NOT_ADMIN'; end if;
  if p_plan not in ('month','quarter','year') then raise exception 'PLAN_INVALID'; end if;
  if p_days is null or p_days < 1 or p_days > 36500 then raise exception 'DAYS_RANGE'; end if;
  if p_channel not in ('alipay','wechat_vpay','redeem_code','points','other')
    then raise exception 'CHANNEL_INVALID'; end if;
  u := public._admin_target_user(p_email);
  select email into admin_em from auth.users where id = auth.uid();
  code := public._bound_couple_code(u.id);
  if code is not null then
    select member_until into before_until from public.couple_members where couple_code = code;
  end if;
  insert into public.direct_member_grants(user_id, email, plan, days, note, granted_by)
  values (u.id, u.email, p_plan, p_days,
          left('补天数:' || trim(coalesce(p_reason,'')), 200), admin_em);
  if code is not null then
    after_until := public._apply_pending_grants(u.id, code);
  end if;
  insert into public.refund_records(email, couple_code, channel, order_no, amount_fen,
    days_revoked, days_added, action, member_until_before, member_until_after, reason, refunded_by)
  values (u.email, code, p_channel, left(trim(coalesce(p_order_no,'')),100), 0,
    0, p_days, 'compensate', before_until, after_until,
    left(trim(coalesce(p_reason,'')),200), admin_em);
  return jsonb_build_object('ok', true, 'email', u.email, 'coupleCode', code,
    'daysAdded', p_days, 'applied', code is not null,
    'memberUntilBefore', before_until, 'memberUntilAfter', after_until,
    'pendingDays', coalesce((select sum(days) from public.direct_member_grants
                              where user_id = u.id and applied_at is null), 0));
end $$;

-- 想退款: 按剩余天数比例算应退金额(服务端实算防手算错), 回收全部剩余天数立即失效
create or replace function public.admin_refund_remaining(
  p_email text, p_total_days int, p_amount_fen int, p_channel text default 'other',
  p_order_no text default '', p_reason text default '按剩余天数比例退款')
returns jsonb language plpgsql security definer set search_path = public as $$
declare u auth.users; admin_em text; code text;
        before_until timestamptz; remain numeric; refund_fen int; order_marked boolean := false;
begin
  if not public._is_admin() then raise exception 'NOT_ADMIN'; end if;
  if p_total_days is null or p_total_days < 1 or p_total_days > 36500
    then raise exception 'TOTAL_DAYS_RANGE'; end if;
  if p_amount_fen is null or p_amount_fen < 0 then raise exception 'AMOUNT_RANGE'; end if;
  if p_channel not in ('alipay','wechat_vpay','redeem_code','points','other')
    then raise exception 'CHANNEL_INVALID'; end if;
  u := public._admin_target_user(p_email);
  select email into admin_em from auth.users where id = auth.uid();
  code := public._bound_couple_code(u.id);
  if code is null then raise exception 'NOT_BOUND'; end if;
  select member_until into before_until from public.couple_members
    where couple_code = code for update;
  if before_until is null or before_until <= now() then
    raise exception 'NO_ACTIVE_MEMBER';
  end if;
  remain := least(p_total_days::numeric,
                  extract(epoch from (before_until - now())) / 86400);
  refund_fen := round(p_amount_fen * remain / p_total_days);
  update public.couple_members set member_until = now(), updated_at = now()
    where couple_code = code;
  if coalesce(trim(p_order_no),'') <> '' and to_regclass('public.pay_orders') is not null then
    update public.pay_orders set status = 'refunded'
      where order_no = trim(p_order_no) and status = 'paid';
    order_marked := found;
  end if;
  insert into public.refund_records(email, couple_code, channel, order_no, amount_fen,
    days_revoked, days_added, action, total_days, remaining_days,
    member_until_before, member_until_after, reason, refunded_by)
  values (u.email, code, p_channel, left(trim(coalesce(p_order_no,'')),100), refund_fen,
    ceil(remain)::int, 0, 'refund_remaining', p_total_days, round(remain,2),
    before_until, now(), left(trim(coalesce(p_reason,'')),200), admin_em);
  return jsonb_build_object('ok', true, 'email', u.email, 'coupleCode', code,
    'totalDays', p_total_days, 'remainingDays', round(remain,2),
    'paidFen', p_amount_fen, 'refundFen', refund_fen,
    'memberUntilBefore', before_until, 'orderMarkedRefunded', order_marked);
end $$;

-- 兑换码退款: 未使用的码作废(过期时间设为现在), 防退钱后又被兑换; 已使用的走上面的扣天数
create or replace function public.admin_void_redeem_code(p_code text)
returns jsonb language plpgsql security definer set search_path = public as $$
declare r public.redeem_codes;
begin
  if not public._is_admin() then raise exception 'NOT_ADMIN'; end if;
  select * into r from public.redeem_codes where code = trim(p_code) for update;
  if r.code is null then raise exception 'CODE_NOT_FOUND'; end if;
  if r.used_at is not null then
    return jsonb_build_object('ok', false, 'code', r.code, 'used', true,
      'coupleCode', r.used_couple_code,
      'hint', '兑换码已使用, 请用退款回收扣天数');
  end if;
  update public.redeem_codes set expires_at = now() where code = r.code;
  return jsonb_build_object('ok', true, 'code', r.code, 'voided', true);
end $$;

create or replace function public.admin_list_refunds(p_limit int default 100)
returns jsonb language plpgsql security definer set search_path = public as $$
begin
  if not public._is_admin() then raise exception 'NOT_ADMIN'; end if;
  return coalesce((select jsonb_agg(row_to_json(t)) from (
    select email, couple_code, channel, order_no, amount_fen, days_revoked,
           action, days_added, total_days, remaining_days,
           member_until_before, member_until_after, reason, refunded_by, created_at
    from public.refund_records order by created_at desc
    limit least(coalesce(p_limit,100), 500)) t), '[]'::jsonb);
end $$;

grant execute on function public.admin_refund_member(text,int,text,text,int,text) to authenticated;
grant execute on function public.admin_void_redeem_code(text) to authenticated;
grant execute on function public.admin_list_refunds(int) to authenticated;
grant execute on function public.admin_member_status(text) to authenticated;
grant execute on function public.admin_compensate_member(text,text,int,text,text,text) to authenticated;
grant execute on function public.admin_refund_remaining(text,int,int,text,text,text) to authenticated;
