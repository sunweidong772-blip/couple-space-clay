-- 小方块工作室官网实时客服: 会话 + 消息 (仅 Edge Function service_role 访问)
create table if not exists public.support_sessions (
  id uuid primary key default gen_random_uuid(),
  code text not null unique,
  visitor_secret_hash text not null,
  nickname text not null default '访客',
  contact text not null default '',
  status text not null default 'open',
  created_at timestamptz not null default now(),
  last_visitor_at timestamptz,
  last_agent_at timestamptz
);
create table if not exists public.support_messages (
  id bigint generated always as identity primary key,
  session_id uuid not null references public.support_sessions(id) on delete cascade,
  sender text not null check (sender in ('visitor','agent','system')),
  content text not null check (char_length(content) between 1 and 1000),
  feishu_message_id text,
  created_at timestamptz not null default now()
);
create index if not exists support_messages_session_idx on public.support_messages(session_id, id);
create index if not exists support_messages_feishu_idx on public.support_messages(feishu_message_id);
alter table public.support_sessions enable row level security;
alter table public.support_messages enable row level security;
-- 不建 anon/authenticated 策略: 前端只能经 Edge Function (service_role) 访问
revoke all on public.support_sessions from anon, authenticated;
revoke all on public.support_messages from anon, authenticated;
grant all on public.support_sessions to service_role;
grant all on public.support_messages to service_role;
grant usage, select on all sequences in schema public to service_role;
create table if not exists public.feishu_discovered_chat (
  id int primary key,
  chat_id text not null,
  updated_at timestamptz not null default now()
);
alter table public.feishu_discovered_chat enable row level security;
revoke all on public.feishu_discovered_chat from anon, authenticated;
grant all on public.feishu_discovered_chat to service_role;
