-- Aimely Plus 到账邮箱通知 (Supabase SQL Editor 执行一次)
-- 所有开通路径 (微信/支付宝支付、兑换码、520积分兑换、抽奖、后台直送)
-- 最终都写 couple_members, 这里用触发器统一入队, 不漏任何一种来源。
-- 发送由 Edge Function member-email 完成 (复用欢迎邮件的 SMTP secrets),
-- 各开通入口开通后会触发它发送; 发送失败留在队列里下次重试。
create table if not exists public.member_email_outbox (
  id uuid primary key default gen_random_uuid(),
  couple_code text not null,
  plan text not null,
  days_added int not null,
  member_until timestamptz not null,
  created_at timestamptz not null default now(),
  sent_at timestamptz,
  attempts int not null default 0,
  last_error text
);
create index if not exists member_email_outbox_pending_idx
  on public.member_email_outbox(created_at) where sent_at is null;
alter table public.member_email_outbox enable row level security;
-- 无 policy = 客户端不能直接读写, 只有 service_role 的邮件函数能处理

create or replace function public._queue_member_email()
returns trigger language plpgsql security definer set search_path = public as $$
declare base timestamptz; days int;
begin
  base := greatest(coalesce(old.member_until, now()), now());
  if new.member_until <= base then return new; end if;
  days := round(extract(epoch from (new.member_until - base)) / 86400)::int;
  if days < 1 then return new; end if;
  insert into public.member_email_outbox(couple_code, plan, days_added, member_until)
  values (new.couple_code, case when days = 1 then 'trial' else new.plan end, days, new.member_until);
  return new;
end $$;

drop trigger if exists couple_members_email_notify on public.couple_members;
create trigger couple_members_email_notify
  after insert or update of member_until on public.couple_members
  for each row execute function public._queue_member_email();

-- 后台直送给未绑定用户时先发一封"已送达, 绑定后生效", 标记防重复
do $$ begin
  if exists (select 1 from information_schema.tables
             where table_schema = 'public' and table_name = 'direct_member_grants') then
    alter table public.direct_member_grants
      add column if not exists notified_at timestamptz;
  end if;
end $$;

-- 收件人查询: service_role 新版密钥调 auth admin 可能失败, 走 security definer RPC
create or replace function public.member_recipients(p_code text)
returns text[] language sql security definer set search_path = public as $$
  select coalesce(array_agg(distinct u.email), '{}')
  from public.pair_codes pc
  join auth.users u on u.id in (pc.user_id, pc.bound_user_id)
  where pc.code = p_code and u.email is not null
    -- QQ 首登合成邮箱收不到信, 过滤掉免得发送失败反复重试;
    -- 用户绑定真邮箱 (bind-email) 后 auth.users.email 变真邮箱自动可达
    and lower(u.email) not like '%@qq.aimely.local';
$$;
revoke all on function public.member_recipients(text) from public, anon, authenticated;
grant execute on function public.member_recipients(text) to service_role;
notify pgrst, 'reload schema';
update public.member_email_outbox set attempts = 0 where sent_at is null;

-- service_role 直读管理员/绑定/直送表需表级授权 (RLS 绕过不等于有表权限);
-- 缺授权时邮件函数认不出管理员, 只按普通用户范围发, 后台却假报已发送。
grant select on public.admins to service_role;
grant select on public.pair_codes to service_role;
grant select, insert, update on public.member_email_outbox to service_role;
do $$ begin
  if exists (select 1 from information_schema.tables
             where table_schema='public' and table_name='direct_member_grants') then
    execute 'grant select, update on public.direct_member_grants to service_role';
  end if;
end $$;
