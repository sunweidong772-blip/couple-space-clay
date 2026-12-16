-- Aimely 会员兑换码表 + 情侣会员表
-- 在 Supabase Dashboard → SQL Editor 执行一次。
-- 发码示例: insert into redeem_codes(code, days, plan) values ('AIMELY-XXXX-XXXX', 30, 'month');

create table if not exists public.redeem_codes (
  code text primary key,
  days int not null check (days > 0),
  plan text not null default 'month' check (plan in ('month','quarter','year')),
  used_by uuid references auth.users(id),
  used_couple_code text,
  used_at timestamptz,
  expires_at timestamptz,
  created_at timestamptz not null default now()
);

create table if not exists public.couple_members (
  couple_code text primary key,
  plan text not null,
  member_until timestamptz not null,
  updated_at timestamptz not null default now()
);

alter table public.redeem_codes enable row level security;
alter table public.couple_members enable row level security;
-- 不建任何 policy: 只有 service role (Edge Function) 能读写, 客户端直连查不到码。
