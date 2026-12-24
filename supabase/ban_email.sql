-- Aimely 封禁通知邮件 + 申诉结果邮件 (2026-12-24 sun 要求)
-- 封禁 (admin_ban_user / cs_ban_user 都写 account_bans) 与申诉处理
-- (admin_review_appeal / cs_review_appeal / 直接解封结掉申诉) 时由触发器
-- 统一入队, 不漏任何入口; 发送由 Edge Function ban-email 完成
-- (复用欢迎邮件 SMTP secrets)。真邮箱才入队: QQ 首登合成邮箱
-- (*@qq.aimely.local) 收不到信直接跳过, 这类用户在 App 封禁页申诉。
-- 前置: 已执行 admin_ban_member.sql (account_bans / ban_appeals)。

create table if not exists public.ban_email_outbox (
  id uuid primary key default gen_random_uuid(),
  user_id uuid references auth.users(id) on delete cascade,
  kind text not null check (kind in ('banned','appeal_approved','appeal_rejected')),
  email text not null,
  reason text not null default '',        -- 封禁原因快照 (banned 用)
  review_note text not null default '',   -- 申诉处理备注快照 (appeal_* 用)
  event_at timestamptz not null default now(),  -- 封禁/处理时间快照
  created_at timestamptz not null default now(),
  sent_at timestamptz,
  attempts int not null default 0,
  last_error text
);
create index if not exists ban_email_outbox_pending_idx
  on public.ban_email_outbox(created_at) where sent_at is null;
alter table public.ban_email_outbox enable row level security;
-- 无 policy = 客户端不能直接读写, 只有 service_role 的邮件函数能处理
grant select, insert, update on public.ban_email_outbox to service_role;

-- 真邮箱判断: 合成邮箱/空/格式不对都不发
create or replace function public._is_real_email(p_email text) returns boolean
language sql immutable as $$
  select p_email is not null
     and lower(trim(p_email)) like '%_@_%._%'
     and lower(trim(p_email)) not like '%@qq.aimely.local'
$$;
revoke all on function public._is_real_email(text) from public, anon, authenticated;

-- 封禁入队: 新封禁 (insert) 或解封后再封 (unbanned_at 由有变无) 才发;
-- 已封禁状态下重复点封禁 (只刷新 banned_at/原因) 不重复发邮件骚扰用户。
create or replace function public._queue_ban_email()
returns trigger language plpgsql security definer set search_path = public as $$
begin
  if new.unbanned_at is not null then return new; end if;
  if tg_op = 'UPDATE' and old.unbanned_at is null then return new; end if;
  if not public._is_real_email(new.email) then return new; end if;
  insert into public.ban_email_outbox(user_id, kind, email, reason, event_at)
  values (new.user_id, 'banned', lower(trim(new.email)),
          coalesce(new.reason, ''), coalesce(new.banned_at, now()));
  return new;
end $$;
drop trigger if exists account_bans_email_notify on public.account_bans;
create trigger account_bans_email_notify
  after insert or update of unbanned_at on public.account_bans
  for each row execute function public._queue_ban_email();

-- 申诉结果入队: pending -> approved/rejected 时发一封结果邮件。
-- 直接解封 (admin_unban_user/cs_unban_user) 会把 pending 申诉结为 approved,
-- 同样走这里发「申诉已通过/已解封」, 不另发解封邮件避免双封。
-- 收件地址取当前 auth.users.email (申诉后绑了真邮箱也能收到), 合成邮箱跳过。
create or replace function public._queue_appeal_result_email()
returns trigger language plpgsql security definer set search_path = public as $$
declare em text;
begin
  if old.status <> 'pending' or new.status not in ('approved','rejected') then
    return new;
  end if;
  select email into em from auth.users where id = new.user_id;
  em := coalesce(em, new.email);
  if not public._is_real_email(em) then return new; end if;
  insert into public.ban_email_outbox(user_id, kind, email, review_note, event_at)
  values (new.user_id,
          case when new.status = 'approved' then 'appeal_approved' else 'appeal_rejected' end,
          lower(trim(em)), coalesce(new.review_note, ''),
          coalesce(new.reviewed_at, now()));
  return new;
end $$;
drop trigger if exists ban_appeals_email_notify on public.ban_appeals;
create trigger ban_appeals_email_notify
  after update of status on public.ban_appeals
  for each row execute function public._queue_appeal_result_email();

notify pgrst, 'reload schema';
