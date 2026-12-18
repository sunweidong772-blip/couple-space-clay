-- Aimely 后台: 退款回收会员天数 + 退款台账 + 作废未用兑换码
-- 钱的退回走各支付渠道(支付宝商家后台/API、微信虚拟支付后台、兑换码线下转账),
-- 本文件只负责: 退钱后把对应会员天数从 couple_members 扣回并记台账, 防退了钱还白用。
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
           member_until_before, member_until_after, reason, refunded_by, created_at
    from public.refund_records order by created_at desc
    limit least(coalesce(p_limit,100), 500)) t), '[]'::jsonb);
end $$;

grant execute on function public.admin_refund_member(text,int,text,text,int,text) to authenticated;
grant execute on function public.admin_void_redeem_code(text) to authenticated;
grant execute on function public.admin_list_refunds(int) to authenticated;
