-- pay_orders 状态约束补 refunded(旧约束不允许, 标退款会报错)
alter table public.pay_orders drop constraint if exists pay_orders_status_check;
alter table public.pay_orders add constraint pay_orders_status_check
  check (status in ('pending','paid','refunded','closed','failed','cancelled'));
-- 自动核实回收: 渠道退款经查单核实后(aimely-reconcile), 按退款金额占实付比例
-- 自动扣天数(全额退扣全部天数; 部分退=退款金额/套餐总价×总天数, 四舍五入), 幂等只处理一次。
-- 仅 service_role 可调, 客户端/普通登录用户调不了。
create or replace function public.auto_refund_revoke(
  p_order_no text, p_refund_fen int, p_channel text default 'alipay')
returns jsonb language plpgsql security definer set search_path = public as $$
declare o record; total_days int; revoke_days int;
        before_until timestamptz; after_until timestamptz;
begin
  if p_refund_fen is null or p_refund_fen <= 0 then
    return jsonb_build_object('ok', false, 'reason', 'NO_REFUND');
  end if;
  select * into o from public.pay_orders
    where order_no = trim(p_order_no) for update;
  if o.order_no is null then
    return jsonb_build_object('ok', false, 'reason', 'ORDER_NOT_FOUND');
  end if;
  if o.status <> 'paid' then
    return jsonb_build_object('ok', true, 'alreadyHandled', true, 'status', o.status);
  end if;
  total_days := case o.plan when 'year' then 365 when 'quarter' then 90 when 'trial' then 1 else 30 end;
  revoke_days := least(total_days,
    round(total_days::numeric * least(p_refund_fen, o.price_fen) / o.price_fen)::int);
  select member_until into before_until from public.couple_members
    where couple_code = o.couple_code for update;
  if before_until is not null and revoke_days > 0 then
    update public.couple_members
      set member_until = greatest(now(), before_until - make_interval(days => revoke_days)),
          updated_at = now()
      where couple_code = o.couple_code
      returning member_until into after_until;
  else
    after_until := before_until;
  end if;
  update public.pay_orders set status = 'refunded' where order_no = o.order_no;
  insert into public.refund_records(email, couple_code, channel, order_no, amount_fen,
    days_revoked, days_added, action, total_days, remaining_days,
    member_until_before, member_until_after, reason, refunded_by)
  values (null, o.couple_code, p_channel, o.order_no, p_refund_fen,
    revoke_days, 0, 'auto_refund', total_days, null,
    before_until, after_until, '渠道退款查单核实后自动回收', 'auto-reconcile');
  return jsonb_build_object('ok', true, 'orderNo', o.order_no,
    'coupleCode', o.couple_code, 'refundFen', p_refund_fen,
    'daysRevoked', revoke_days, 'memberUntilBefore', before_until,
    'memberUntilAfter', after_until);
end $$;
revoke all on function public.auto_refund_revoke(text,int,text) from public, anon, authenticated;
grant execute on function public.auto_refund_revoke(text,int,text) to service_role;
