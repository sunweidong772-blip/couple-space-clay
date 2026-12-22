-- 虚拟支付体验档: 已上线库约束升级(幂等)
alter table public.pay_orders drop constraint if exists pay_orders_plan_check;
alter table public.pay_orders add constraint pay_orders_plan_check check (plan in ('month','quarter','year','trial'));
-- Aimely 微信支付订单表（Cloudflare Worker 用，Supabase aimely 项目 SQL Editor 执行一次）
-- 前置：已执行 server_ledger.sql / admin_ban_member.sql（couple_members 与 _grant_member_days）
-- 只有 Worker 的 service_role 能读写；anon/authenticated 全部拒绝。
create table if not exists public.pay_orders (
  order_no text primary key,
  openid text not null,
  couple_code text not null,
  plan text not null check (plan in ('month','quarter','year','trial')),
  price_fen int not null check (price_fen > 0),
  status text not null default 'pending' check (status in ('pending','paid')),
  transaction_id text,
  member_until timestamptz,
  created_at timestamptz not null default now(),
  paid_at timestamptz
);
create index if not exists pay_orders_couple_idx
  on public.pay_orders(couple_code, created_at desc);
alter table public.pay_orders enable row level security;
-- 无 policy = 客户端不能直接读写，只能 service_role / 下方 RPC

-- 幂等开通：行锁，订单只开通一次；重复回调/查单直接回已有结果。
-- 套餐天数与服务端 PLANS 一致：体验1 / 初心月30 / 心动季90 / 四季365，续费顺延叠加。
-- 已上线库需另执行: alter table public.pay_orders drop constraint pay_orders_plan_check;
--   alter table public.pay_orders add constraint pay_orders_plan_check
--     check (plan in ('month','quarter','year','trial')); 并重跑本文件 pay_mark_paid。
create or replace function public.pay_mark_paid(p_order_no text, p_transaction_id text)
returns jsonb language plpgsql security definer set search_path = public as $$
declare o public.pay_orders; until timestamptz; days int;
begin
  select * into o from public.pay_orders where order_no = p_order_no for update;
  if not found then return jsonb_build_object('ok', false, 'msg', '订单不存在'); end if;
  if o.status = 'paid' then
    return jsonb_build_object('ok', true, 'alreadyPaid', true,
      'memberUntil', o.member_until);
  end if;
  days := case o.plan when 'trial' then 1 when 'month' then 30 when 'quarter' then 90 else 365 end;
  until := public._grant_member_days(o.couple_code,
    case when o.plan = 'trial' then 'month' else o.plan end, days);
  update public.pay_orders
     set status = 'paid', transaction_id = nullif(p_transaction_id, ''),
         paid_at = now(), member_until = until
   where order_no = p_order_no;
  return jsonb_build_object('ok', true, 'alreadyPaid', false,
    'memberUntil', until);
end $$;
revoke all on function public.pay_mark_paid(text, text)
  from public, anon, authenticated;
grant execute on function public.pay_mark_paid(text, text) to service_role;
grant select, insert, update on public.pay_orders to service_role;
