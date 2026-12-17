-- 修复支付宝/微信下单「数据库请求失败 HTTP 403」(2026-12-17 真机)
-- 根因: pay_orders 建表时未给 service_role 表级授权, 新版 Supabase 建表不再
-- 自动 grant; Edge Function 用 service_role 插入订单被 PostgREST 42501 拒绝。
-- check_couple_code 有单独 grant 所以校验能过, 卡在建单这一步。
-- 在 Supabase aimely 项目 SQL Editor 执行一次即可, 不需要发新版 App。
grant select, insert, update on public.pay_orders to service_role;
-- member-email 函数同样直读 outbox 表, 一并补授权防同类 403
grant select, insert, update on public.member_email_outbox to service_role;
