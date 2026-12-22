-- Aimely QQ 登录绑定表 (2026-12-22)
-- openid 唯一 + user_id 唯一: 一个 QQ 只能绑一个账号, 一个账号只能绑一个 QQ。
-- 只允许 service_role (Edge Function qq-login) 读写; 开 RLS 且不建任何 policy,
-- anon/authenticated 客户端查不到 openid, 不下发给其他用户。
create table if not exists public.qq_bindings (
  openid text primary key,
  user_id uuid not null unique references auth.users(id) on delete cascade,
  created_at timestamptz not null default now()
);

alter table public.qq_bindings enable row level security;

revoke all on public.qq_bindings from anon, authenticated;
