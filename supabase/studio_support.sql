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
  sender text not null check (sender in ('visitor','agent','system','bot')),
  content text not null check (char_length(content) between 1 and 1000),
  feishu_message_id text,
  created_at timestamptz not null default now()
);
-- 小me(bot)消息: 工单提交提醒等以小me气泡显示
do $$ begin
  alter table public.support_messages drop constraint if exists support_messages_sender_check;
  alter table public.support_messages add constraint support_messages_sender_check
    check (sender in ('visitor','agent','system','bot'));
exception when others then null; end $$;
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
-- 人工客服: 工号/结束对话/评分 + 飞书回复去重(唯一索引防事件重试并发重复入库)
alter table public.support_sessions add column if not exists human_status text not null default 'bot';
alter table public.support_sessions add column if not exists agent_no text;
alter table public.support_sessions add column if not exists closed_by text;
alter table public.support_sessions add column if not exists closed_at timestamptz;
alter table public.support_sessions add column if not exists rating int;
alter table public.support_sessions add column if not exists rating_comment text not null default '';
alter table public.support_sessions add column if not exists rated_at timestamptz;
delete from public.support_messages a using public.support_messages b
  where a.sender='agent' and b.sender='agent'
    and a.feishu_message_id is not null
    and a.feishu_message_id=b.feishu_message_id and a.id>b.id;
create unique index if not exists support_messages_agent_feishu_uniq
  on public.support_messages(feishu_message_id)
  where sender='agent' and feishu_message_id is not null;

-- ===== 多人工客服: 每客服唯一工号(永不复用) + 绑定飞书成员 + 后台管理 =====
-- 新增客服流程: 后台建客服(定工号/姓名) -> 生成一次性绑定码 ->
-- 客服本人进飞书 Aimely客服群发「绑定客服 <绑定码>」-> 自动绑定其飞书
-- open_id。之后只有已绑定且启用中的客服能在群里回复/结束会话, 回复按
-- open_id 认人记工号; 转人工按在接会话数最少自动分配, 推送 @ 到本人。
create table if not exists public.support_agents (
  id uuid primary key default gen_random_uuid(),
  agent_no text not null unique check (agent_no ~ '^[0-9]{4,6}$'),
  display_name text not null default 'Aimely官方客服',
  feishu_open_id text unique,
  feishu_union_id text,
  status text not null default 'active' check (status in ('active','disabled')),
  accepting boolean not null default true,
  max_concurrent int not null default 5 check (max_concurrent between 1 and 50),
  bind_code_hash text,
  bound_at timestamptz,
  last_seen_at timestamptz,
  last_assigned_at timestamptz,
  note text not null default '',
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);
-- 未绑定成员候选: 群里发过消息的人自动记录, 后台可一键填入绑定
create table if not exists public.support_agent_candidates (
  feishu_open_id text primary key,
  feishu_union_id text,
  last_seen_at timestamptz not null default now(),
  last_text text not null default ''
);
alter table public.support_sessions add column if not exists assigned_agent_id uuid references public.support_agents(id);
alter table public.support_sessions add column if not exists assigned_at timestamptz;
alter table public.support_messages add column if not exists agent_id uuid references public.support_agents(id);
alter table public.support_agents enable row level security;
alter table public.support_agent_candidates enable row level security;
revoke all on public.support_agents from anon, authenticated;
revoke all on public.support_agent_candidates from anon, authenticated;
grant all on public.support_agents to service_role;
grant all on public.support_agent_candidates to service_role;
-- 首位客服种子(仅空表): 总经理工号 1314(东东本人), 后台生成绑定码后在飞书群绑定
insert into public.support_agents(agent_no, display_name, note)
select '1314','Aimely总经理','总经理, 后台生成绑定码后在飞书群发「绑定客服 绑定码」完成绑定'
where not exists (select 1 from public.support_agents);

create or replace function public.admin_list_agents()
returns jsonb language plpgsql security definer set search_path = public as $$
begin
  if not public._is_admin() then raise exception 'NOT_ADMIN'; end if;
  return jsonb_build_object(
    'agents', coalesce((select jsonb_agg(row_to_json(t) order by t.agent_no) from (
      select a.id, a.agent_no, a.display_name, a.feishu_open_id, a.status,
             a.accepting, a.max_concurrent, a.note, a.bound_at, a.last_seen_at,
             (a.bind_code_hash is not null) as has_bind_code, (a.password_hash is not null) as has_password,
             (select count(*) from public.support_sessions s
               where s.assigned_agent_id=a.id and s.human_status='human') as active_sessions,
             (select count(*) from public.support_sessions s
               where s.assigned_agent_id=a.id) as total_sessions,
             (select round(avg(s.rating)::numeric,2) from public.support_sessions s
               where s.assigned_agent_id=a.id and s.rating is not null) as avg_rating,
             (select count(*) from public.support_sessions s
               where s.assigned_agent_id=a.id and s.rating is not null) as rating_count
      from public.support_agents a) t), '[]'::jsonb),
    'candidates', coalesce((select jsonb_agg(row_to_json(c) order by c.last_seen_at desc) from (
      select feishu_open_id, last_seen_at, left(last_text,40) as last_text
      from public.support_agent_candidates
      where feishu_open_id not in (select feishu_open_id from public.support_agents where feishu_open_id is not null)
      order by last_seen_at desc limit 20) c), '[]'::jsonb));
end $$;

-- 新建/编辑客服; p_id 为空新建。工号唯一且不可改(改工号=新建, 旧号停用保留)
create or replace function public.admin_save_agent(
  p_id uuid, p_agent_no text, p_display_name text, p_feishu_open_id text,
  p_status text, p_accepting boolean, p_max_concurrent int, p_note text,
  p_gen_bind_code boolean default false)
returns jsonb language plpgsql security definer set search_path = public as $$
declare r public.support_agents; code text;
begin
  if not public._is_admin() then raise exception 'NOT_ADMIN'; end if;
  if coalesce(p_status,'active') not in ('active','disabled') then raise exception 'BAD_STATUS'; end if;
  if p_id is null then
    if coalesce(trim(p_agent_no),'') !~ '^[0-9]{4,6}$' then raise exception 'BAD_AGENT_NO'; end if;
    insert into public.support_agents(agent_no, display_name, feishu_open_id, status, accepting, max_concurrent, note, bound_at)
    values (trim(p_agent_no), coalesce(nullif(trim(p_display_name),''),'Aimely官方客服'),
            nullif(trim(coalesce(p_feishu_open_id,'')),''), coalesce(p_status,'active'),
            coalesce(p_accepting,true), least(greatest(coalesce(p_max_concurrent,5),1),50),
            coalesce(p_note,''),
            case when nullif(trim(coalesce(p_feishu_open_id,'')),'') is not null then now() end)
    returning * into r;
  else
    update public.support_agents set
      display_name=coalesce(nullif(trim(p_display_name),''),display_name),
      feishu_open_id=nullif(trim(coalesce(p_feishu_open_id,'')),''),
      bound_at=case when nullif(trim(coalesce(p_feishu_open_id,'')),'') is null then null
                    when feishu_open_id is distinct from nullif(trim(coalesce(p_feishu_open_id,'')),'') then now()
                    else bound_at end,
      status=coalesce(p_status,status), accepting=coalesce(p_accepting,accepting),
      max_concurrent=least(greatest(coalesce(p_max_concurrent,max_concurrent),1),50),
      note=coalesce(p_note,note), updated_at=now()
    where id=p_id returning * into r;
    if r.id is null then raise exception 'AGENT_NOT_FOUND'; end if;
  end if;
  if coalesce(p_gen_bind_code,false) then
    code := upper(substr(md5(random()::text||clock_timestamp()::text),1,8));
    update public.support_agents set bind_code_hash=encode(sha256(code::bytea),'hex'), updated_at=now() where id=r.id;
  end if;
  return jsonb_build_object('ok',true,'id',r.id,'agent_no',r.agent_no,'bind_code',code);
exception when unique_violation then
  raise exception 'AGENT_NO_OR_FEISHU_TAKEN';
end $$;
grant execute on function public.admin_list_agents() to authenticated;
grant execute on function public.admin_save_agent(uuid,text,text,text,text,boolean,int,text,boolean) to authenticated;

-- ===== 客服工单: 投诉/退款/故障/账号/支付/其他 =====
-- 来源: user(App提交) / feishu(客服群建单) / auto(关键词/低分自动建单)
create table if not exists public.support_tickets (
  id uuid primary key default gen_random_uuid(),
  ticket_no text not null unique,
  type text not null default 'other' check (type in ('complaint','refund','bug','account','payment','other')),
  title text not null,
  description text not null default '',
  status text not null default 'open' check (status in ('open','processing','resolved','closed')),
  priority text not null default 'normal' check (priority in ('low','normal','high','urgent')),
  source text not null default 'user' check (source in ('user','feishu','auto','admin')),
  session_id uuid references public.support_sessions(id) on delete set null,
  assigned_agent_id uuid references public.support_agents(id),
  nickname text not null default '',
  contact text not null default '',
  created_by_open_id text,
  feishu_message_id text unique,
  resolution text not null default '',
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  resolved_at timestamptz
);
create index if not exists support_tickets_status_idx on public.support_tickets(status, created_at desc);
create index if not exists support_tickets_session_idx on public.support_tickets(session_id, type);
alter table public.support_tickets enable row level security;
revoke all on public.support_tickets from anon, authenticated;
grant all on public.support_tickets to service_role;

create or replace function public.admin_list_tickets(p_status text default 'all', p_limit int default 100)
returns jsonb language plpgsql security definer set search_path = public as $$
begin
  if not public._is_admin() then raise exception 'NOT_ADMIN'; end if;
  return coalesce((select jsonb_agg(row_to_json(t)) from (
    select k.ticket_no, k.type, k.title, k.description, k.status, k.priority,
           k.source, k.nickname, k.contact, k.resolution, k.created_at,
           k.updated_at, k.resolved_at, a.agent_no as assigned_agent_no,
           s.code as session_code
    from public.support_tickets k
    left join public.support_agents a on a.id=k.assigned_agent_id
    left join public.support_sessions s on s.id=k.session_id
    where coalesce(p_status,'all')='all' or k.status=p_status
    order by case k.status when 'open' then 0 when 'processing' then 1 else 2 end,
             k.created_at desc
    limit least(coalesce(p_limit,100),500)) t), '[]'::jsonb);
end $$;

create or replace function public.admin_update_ticket(
  p_ticket_no text, p_status text, p_priority text,
  p_assigned_agent_no text, p_resolution text)
returns jsonb language plpgsql security definer set search_path = public as $$
declare r public.support_tickets; aid uuid;
begin
  if not public._is_admin() then raise exception 'NOT_ADMIN'; end if;
  if coalesce(p_status,'open') not in ('open','processing','resolved','closed') then raise exception 'BAD_STATUS'; end if;
  if nullif(trim(coalesce(p_assigned_agent_no,'')),'') is not null then
    select id into aid from public.support_agents where agent_no=trim(p_assigned_agent_no);
    if aid is null then raise exception 'AGENT_NOT_FOUND'; end if;
  end if;
  update public.support_tickets set
    status=coalesce(p_status,status),
    priority=coalesce(nullif(p_priority,''),priority),
    assigned_agent_id=coalesce(aid,assigned_agent_id),
    resolution=coalesce(p_resolution,resolution),
    resolved_at=case when p_status in ('resolved','closed') then coalesce(resolved_at,now())
                     when p_status in ('open','processing') then null else resolved_at end,
    updated_at=now()
  where ticket_no=trim(p_ticket_no) returning * into r;
  if r.id is null then raise exception 'TICKET_NOT_FOUND'; end if;
  return jsonb_build_object('ok',true,'ticket_no',r.ticket_no,'status',r.status);
end $$;
grant execute on function public.admin_list_tickets(text,int) to authenticated;
grant execute on function public.admin_update_ticket(text,text,text,text,text) to authenticated;

-- 投诉反馈联系方式 + SLA 超时跟进
alter table public.support_tickets add column if not exists contact_type text not null default '';
alter table public.support_tickets add column if not exists contact_value text not null default '';
alter table public.support_tickets add column if not exists sla_due_at timestamptz;
alter table public.support_tickets add column if not exists escalated_at timestamptz;
alter table public.support_tickets add column if not exists first_response_at timestamptz;
update public.support_tickets set sla_due_at = created_at + case when priority in ('urgent','high') then interval '30 minutes' else interval '4 hours' end
where sla_due_at is null;
create or replace function public.admin_list_tickets(p_status text default 'all', p_limit int default 100)
returns jsonb language plpgsql security definer set search_path = public as $$
begin
  if not public._is_admin() then raise exception 'NOT_ADMIN'; end if;
  return coalesce((select jsonb_agg(row_to_json(t)) from (
    select k.ticket_no, k.type, k.title, k.description, k.status, k.priority,
           k.source, k.nickname, k.contact, k.contact_type, k.contact_value,
           k.resolution, k.created_at, k.updated_at, k.resolved_at,
           k.sla_due_at, k.escalated_at,
           (k.status in ('open','processing') and k.sla_due_at < now()) as overdue,
           a.agent_no as assigned_agent_no, s.code as session_code
    from public.support_tickets k
    left join public.support_agents a on a.id=k.assigned_agent_id
    left join public.support_sessions s on s.id=k.session_id
    where coalesce(p_status,'all')='all' or k.status=p_status
    order by case when k.status in ('open','processing') and k.sla_due_at < now() then 0
                  when k.status='open' then 1 when k.status='processing' then 2 else 3 end,
             k.created_at desc
    limit least(coalesce(p_limit,100),500)) t), '[]'::jsonb);
end $$;

-- ===== 客服权限分级: 总经理(gm) > 主管(supervisor) > 见习客服(agent) =====
-- 总经理工号 1314(东东): 可直接接入任意会话、转接、结束、处理全部工单,
-- 后台全权(admins 表); 不参与日常自动分配, 只在见习客服解决不了时接入。
-- 主管: 可接入/转接/结束任意会话、处理全部工单; 不能改客服权限与后台全权项。
-- 见习客服: 只能回复/结束/转接自己接待(或未分配待认领)的会话, 只能处理
-- 自己负责(或未指派)的工单。权限在 studio-support 服务端强制校验。
alter table public.support_agents add column if not exists role text not null default 'agent'
  check (role in ('gm','supervisor','agent'));
-- 总经理只能有一位
create unique index if not exists support_agents_one_gm
  on public.support_agents(role) where role='gm';
-- 旧工号 1001/0001(东东) -> 总经理 1314(1314 未被占用时); 历史会话工号同步
do $$
declare gm_id uuid;
begin
  if not exists (select 1 from public.support_agents where agent_no='1314')
     and exists (select 1 from public.support_agents where agent_no in ('0001','1001')) then
    update public.support_agents
       set agent_no='1314', role='founder', display_name='Aimely创始人',
           accepting=false, max_concurrent=50,
           note='总经理, 后台生成绑定码后在飞书群发「绑定客服 绑定码」完成绑定',
           updated_at=now()
     where id=(select id from public.support_agents where agent_no in ('0001','1001')
               order by case agent_no when '0001' then 0 else 1 end limit 1)
     returning id into gm_id;
    update public.support_sessions set agent_no='1314' where assigned_agent_id=gm_id;
  elsif exists (select 1 from public.support_agents where agent_no='1314') then
    update public.support_agents set role='agent', updated_at=now()
     where role='gm' and agent_no<>'1314';
    update public.support_agents
       set role='founder', display_name='Aimely创始人', accepting=false,
           max_concurrent=50, updated_at=now()
     where agent_no='1314';
  end if;
end $$;

-- 列表带 role; 保存可设 role(仅后台管理员, 即总经理全权)
create or replace function public.admin_list_agents()
returns jsonb language plpgsql security definer set search_path = public as $$
begin
  if not public._is_admin() then raise exception 'NOT_ADMIN'; end if;
  return jsonb_build_object(
    'agents', coalesce((select jsonb_agg(row_to_json(t) order by t.agent_no) from (
      select a.id, a.agent_no, a.display_name, a.role, a.presence, a.feishu_open_id, a.status,
             a.accepting, a.max_concurrent, a.note, a.bound_at, a.last_seen_at,
             (a.bind_code_hash is not null) as has_bind_code, (a.password_hash is not null) as has_password,
             (select count(*) from public.support_sessions s
               where s.assigned_agent_id=a.id and s.human_status='human') as active_sessions,
             (select count(*) from public.support_sessions s
               where s.assigned_agent_id=a.id) as total_sessions,
             (select round(avg(s.rating)::numeric,2) from public.support_sessions s
               where s.assigned_agent_id=a.id and s.rating is not null) as avg_rating,
             (select count(*) from public.support_sessions s
               where s.assigned_agent_id=a.id and s.rating is not null) as rating_count
      from public.support_agents a) t), '[]'::jsonb),
    'candidates', coalesce((select jsonb_agg(row_to_json(c) order by c.last_seen_at desc) from (
      select feishu_open_id, last_seen_at, left(last_text,40) as last_text
      from public.support_agent_candidates
      where feishu_open_id not in (select feishu_open_id from public.support_agents where feishu_open_id is not null)
      order by last_seen_at desc limit 20) c), '[]'::jsonb));
end $$;

create or replace function public.admin_save_agent(
  p_id uuid, p_agent_no text, p_display_name text, p_feishu_open_id text,
  p_status text, p_accepting boolean, p_max_concurrent int, p_note text,
  p_gen_bind_code boolean default false, p_role text default 'agent')
returns jsonb language plpgsql security definer set search_path = public as $$
declare r public.support_agents; code text;
begin
  if not public._is_admin() then raise exception 'NOT_ADMIN'; end if;
  if coalesce(p_status,'active') not in ('active','disabled') then raise exception 'BAD_STATUS'; end if;
  if coalesce(p_role,'agent') not in ('gm','supervisor','agent') then raise exception 'BAD_ROLE'; end if;
  if p_id is null then
    -- 见习客服工号按顺序自动生成(1001起顺延, 跳过已占用含总经理1314), 不用填;
    -- 主管/总经理专属工号必须手动填
    if coalesce(p_role,'agent')='agent' and coalesce(trim(p_agent_no),'')='' then
      perform pg_advisory_xact_lock(1314001);
      select (coalesce(max(agent_no::int),1000)+1)::text into p_agent_no
        from public.support_agents
       where role='agent' and agent_no ~ '^[0-9]{4}$'
         and agent_no::int between 1001 and 9998;
      while exists (select 1 from public.support_agents where agent_no=p_agent_no) loop
        p_agent_no := (p_agent_no::int+1)::text;
      end loop;
    end if;
    if coalesce(trim(p_agent_no),'') !~ '^[0-9]{4,6}$' then raise exception 'BAD_AGENT_NO_MANUAL_REQUIRED_FOR_SUPERVISOR_GM'; end if;
    insert into public.support_agents(agent_no, display_name, role, feishu_open_id, status, accepting, max_concurrent, note, bound_at)
    values (trim(p_agent_no), coalesce(nullif(trim(p_display_name),''),'Aimely官方客服'),
            coalesce(p_role,'agent'),
            nullif(trim(coalesce(p_feishu_open_id,'')),''), coalesce(p_status,'active'),
            coalesce(p_accepting,true), least(greatest(coalesce(p_max_concurrent,5),1),50),
            coalesce(p_note,''),
            case when nullif(trim(coalesce(p_feishu_open_id,'')),'') is not null then now() end)
    returning * into r;
  else
    update public.support_agents set
      display_name=coalesce(nullif(trim(p_display_name),''),display_name),
      role=coalesce(p_role,role),
      feishu_open_id=nullif(trim(coalesce(p_feishu_open_id,'')),''),
      bound_at=case when nullif(trim(coalesce(p_feishu_open_id,'')),'') is null then null
                    when feishu_open_id is distinct from nullif(trim(coalesce(p_feishu_open_id,'')),'') then now()
                    else bound_at end,
      status=coalesce(p_status,status), accepting=coalesce(p_accepting,accepting),
      max_concurrent=least(greatest(coalesce(p_max_concurrent,max_concurrent),1),50),
      note=coalesce(p_note,note), updated_at=now()
    where id=p_id returning * into r;
    if r.id is null then raise exception 'AGENT_NOT_FOUND'; end if;
  end if;
  if coalesce(p_gen_bind_code,false) then
    code := upper(substr(md5(random()::text||clock_timestamp()::text),1,8));
    update public.support_agents set bind_code_hash=encode(sha256(code::bytea),'hex'), updated_at=now() where id=r.id;
  end if;
  return jsonb_build_object('ok',true,'id',r.id,'agent_no',r.agent_no,'role',r.role,'bind_code',code);
exception when unique_violation then
  raise exception 'AGENT_NO_OR_FEISHU_TAKEN_OR_GM_EXISTS';
end $$;
grant execute on function public.admin_save_agent(uuid,text,text,text,text,boolean,int,text,boolean,text) to authenticated;

-- 见习客服自动工号: admin_save_agent role=agent 且工号为空时 1001 起顺延生成

-- ===== 客服体系定版: 见习<高级<主管<总监<首席<创始人(东东1314最高,不可升降) =====
-- 好评自动升降(服务端评分时): 近累计>=10评均分>=4.8升一级(首席封顶),
-- >=5评均分<=3.2降一级(见习保底), 7天冷却; 创始人永不升降/停用/改号。
alter table public.support_agents drop constraint if exists support_agents_role_check;
alter table public.support_agents add column if not exists last_role_change_at timestamptz;
drop index if exists public.support_agents_one_gm;
update public.support_agents
   set role='founder', display_name='Aimely创始人', accepting=false,
       max_concurrent=50, updated_at=now()
 where agent_no='1314';
update public.support_agents set role='agent', updated_at=now() where role='gm';
alter table public.support_agents add constraint support_agents_role_check
  check (role in ('founder','chief','director','supervisor','senior','agent','specialist','senior_specialist'));
create unique index if not exists support_agents_one_founder
  on public.support_agents(role) where role='founder';

create or replace function public.admin_save_agent(
  p_id uuid, p_agent_no text, p_display_name text, p_feishu_open_id text,
  p_status text, p_accepting boolean, p_max_concurrent int, p_note text,
  p_gen_bind_code boolean default false, p_role text default 'agent')
returns jsonb language plpgsql security definer set search_path = public as $$
declare r public.support_agents; code text; old public.support_agents;
begin
  if not public._is_admin() then raise exception 'NOT_ADMIN'; end if;
  if coalesce(p_status,'active') not in ('active','disabled') then raise exception 'BAD_STATUS'; end if;
  if coalesce(p_role,'agent') not in ('founder','chief','director','supervisor','senior','agent')
    then raise exception 'BAD_ROLE'; end if;
  if p_id is not null then
    select * into old from public.support_agents where id=p_id;
    if old.id is null then raise exception 'AGENT_NOT_FOUND'; end if;
    -- 创始人1314最高不可升降: 等级/状态/工号不可改(只能绑定/改名/备注)
    if old.role='founder' and (coalesce(p_role,'founder')<>'founder'
       or coalesce(p_status,'active')<>'active') then
      raise exception 'FOUNDER_IMMUTABLE';
    end if;
  elsif coalesce(p_role,'agent')='founder' then
    raise exception 'FOUNDER_EXISTS_1314';
  end if;
  if p_id is null then
    if coalesce(p_role,'agent')='agent' and coalesce(trim(p_agent_no),'')='' then
      perform pg_advisory_xact_lock(1314001);
      select (coalesce(max(agent_no::int),1000)+1)::text into p_agent_no
        from public.support_agents
       where role='agent' and agent_no ~ '^[0-9]{4}$'
         and agent_no::int between 1001 and 9998;
      while exists (select 1 from public.support_agents where agent_no=p_agent_no) loop
        p_agent_no := (p_agent_no::int+1)::text;
      end loop;
    end if;
    if coalesce(trim(p_agent_no),'') !~ '^[0-9]{4,6}$'
      then raise exception 'BAD_AGENT_NO_MANUAL_REQUIRED_FOR_SENIOR_UP'; end if;
    insert into public.support_agents(agent_no, display_name, role, feishu_open_id, status, accepting, max_concurrent, note, bound_at)
    values (trim(p_agent_no), coalesce(nullif(trim(p_display_name),''),'Aimely官方客服'),
            coalesce(p_role,'agent'),
            nullif(trim(coalesce(p_feishu_open_id,'')),''), coalesce(p_status,'active'),
            coalesce(p_accepting,true), least(greatest(coalesce(p_max_concurrent,5),1),50),
            coalesce(p_note,''),
            case when nullif(trim(coalesce(p_feishu_open_id,'')),'') is not null then now() end)
    returning * into r;
  else
    update public.support_agents set
      display_name=coalesce(nullif(trim(p_display_name),''),display_name),
      role=case when old.role='founder' then 'founder' else coalesce(p_role,role) end,
      last_role_change_at=case when coalesce(p_role,role) is distinct from role then now() else last_role_change_at end,
      feishu_open_id=nullif(trim(coalesce(p_feishu_open_id,'')),''),
      bound_at=case when nullif(trim(coalesce(p_feishu_open_id,'')),'') is null then null
                    when feishu_open_id is distinct from nullif(trim(coalesce(p_feishu_open_id,'')),'') then now()
                    else bound_at end,
      status=coalesce(p_status,status), accepting=coalesce(p_accepting,accepting),
      max_concurrent=least(greatest(coalesce(p_max_concurrent,max_concurrent),1),50),
      note=coalesce(p_note,note), updated_at=now()
    where id=p_id returning * into r;
  end if;
  if coalesce(p_gen_bind_code,false) then
    code := upper(substr(md5(random()::text||clock_timestamp()::text),1,8));
    update public.support_agents set bind_code_hash=encode(sha256(code::bytea),'hex'), updated_at=now() where id=r.id;
  end if;
  return jsonb_build_object('ok',true,'id',r.id,'agent_no',r.agent_no,'role',r.role,'bind_code',code);
exception when unique_violation then
  raise exception 'AGENT_NO_OR_FEISHU_TAKEN_OR_FOUNDER_EXISTS';
end $$;
grant execute on function public.admin_save_agent(uuid,text,text,text,text,boolean,int,text,boolean,text) to authenticated;

-- 客服在线状态: online 在线接单 / busy 忙碌(跳过分配) / offline 下线(离线留言)
alter table public.support_agents add column if not exists presence text not null default 'online'
  check (presence in ('online','busy','offline'));

-- 飞书机器人通知引用映射: 转人工/工单等通知不是访客消息, 引用回复时靠此表定位会话/工单
create table if not exists public.support_feishu_refs (
  feishu_message_id text primary key,
  session_id uuid references public.support_sessions(id) on delete cascade,
  ticket_id uuid references public.support_tickets(id) on delete cascade,
  created_at timestamptz not null default now()
);
alter table public.support_feishu_refs enable row level security;
revoke all on public.support_feishu_refs from anon, authenticated;
grant all on public.support_feishu_refs to service_role;
-- 创始人兜底接待: 只有他一个客服时必须能接单
update public.support_agents set accepting = true where role in ('founder','gm');

-- 历史消息身份快照: 每条真人消息保存发送时工号/等级, 会话结束交回小me后头像名牌不变
alter table public.support_messages add column if not exists agent_no text;
alter table public.support_messages add column if not exists agent_role text;
update public.support_messages m
set agent_no = a.agent_no,
    agent_role = case when a.role = 'gm' then 'founder' else coalesce(a.role, 'agent') end
from public.support_agents a
where m.agent_id = a.id and (m.agent_no is null or m.agent_role is null);

-- 后台工单处理不依赖客服绑定: 管理员身份直接处理/已解决/关闭。
-- 负责工号找不到时不报错、不阻断状态更新(保留原负责客服); 处理说明同步进用户会话。
create or replace function public.admin_update_ticket(
  p_ticket_no text, p_status text, p_priority text,
  p_assigned_agent_no text, p_resolution text)
returns jsonb language plpgsql security definer set search_path = public as $$
declare r public.support_tickets; aid uuid; status_cn text;
begin
  if not public._is_admin() then raise exception '没有管理员权限，请用管理员账号登录后台'; end if;
  if coalesce(p_status,'open') not in ('open','processing','resolved','closed')
    then raise exception '工单状态不对，请刷新后台再试'; end if;
  select * into r from public.support_tickets where ticket_no=trim(p_ticket_no);
  if r.id is null then raise exception '没找到这张工单，请刷新后台再试'; end if;
  if not ((r.status='open' and p_status in ('processing','resolved','closed'))
       or (r.status='processing' and p_status in ('resolved','closed'))
       or (r.status='resolved' and p_status='closed')) then
    raise exception '%', case when r.status='closed' then '工单已关闭，是终态，不能再变更状态'
      when r.status='resolved' then '工单已解决，只能关闭，不能退回处理中'
      else '工单当前状态不能这样变更' end;
  end if;
  if nullif(trim(coalesce(p_assigned_agent_no,'')),'') is not null then
    select id into aid from public.support_agents where agent_no=trim(p_assigned_agent_no);
    -- aid 为空(工号不存在/未绑定)时不阻断: 管理员直接处理, 保留原负责客服
  end if;
  update public.support_tickets set
    status=coalesce(p_status,status),
    priority=coalesce(nullif(p_priority,''),priority),
    assigned_agent_id=coalesce(aid,assigned_agent_id),
    resolution=coalesce(p_resolution,resolution),
    first_response_at=coalesce(first_response_at,now()),
    resolved_at=case when p_status in ('resolved','closed') then coalesce(resolved_at,now())
                     when p_status in ('open','processing') then null else resolved_at end,
    updated_at=now()
  where ticket_no=trim(p_ticket_no) returning * into r;
  if r.id is null then raise exception '没找到这张工单，请刷新后台再试'; end if;
  status_cn := case r.status when 'open' then '待处理' when 'processing' then '处理中'
                 when 'resolved' then '已解决' else '已关闭' end;
  if r.session_id is not null then
    insert into public.support_messages(session_id, sender, content)
    values (r.session_id, 'system',
      left('您的工单 '||r.ticket_no||' 状态更新为「'||status_cn||'」'
           ||case when nullif(trim(coalesce(p_resolution,'')),'') is not null
                  then '：'||trim(p_resolution) else '' end, 1000));
  end if;
  return jsonb_build_object('ok',true,'ticket_no',r.ticket_no,'status',r.status);
end $$;
grant execute on function public.admin_update_ticket(text,text,text,text,text) to authenticated;

-- ===== 独立客服后台: 工号+密码登录 / 令牌 / 等级变更记录 =====
alter table public.support_agents add column if not exists password_salt text;
alter table public.support_agents add column if not exists password_hash text;
create table if not exists public.support_agent_sessions (
  token_hash text primary key,
  agent_id uuid not null references public.support_agents(id) on delete cascade,
  expires_at timestamptz not null,
  created_at timestamptz not null default now(),
  last_seen_at timestamptz not null default now()
);
create table if not exists public.support_role_changes (
  id bigint generated always as identity primary key,
  agent_id uuid not null references public.support_agents(id) on delete cascade,
  agent_no text not null,
  from_role text not null,
  to_role text not null,
  reason text not null default '',
  created_at timestamptz not null default now()
);
alter table public.support_agent_sessions enable row level security;
alter table public.support_role_changes enable row level security;
revoke all on public.support_agent_sessions from anon, authenticated;
revoke all on public.support_role_changes from anon, authenticated;
grant all on public.support_agent_sessions to service_role;
grant all on public.support_role_changes to service_role;
create or replace function public._log_agent_role_change()
returns trigger language plpgsql security definer set search_path=public as $$
begin
  if old.role is distinct from new.role then
    insert into public.support_role_changes(agent_id,agent_no,from_role,to_role,reason)
    values(new.id,new.agent_no,old.role,new.role,'等级变更');
  end if;
  return new;
end $$;
drop trigger if exists support_agents_role_log on public.support_agents;
create trigger support_agents_role_log after update of role on public.support_agents
for each row execute function public._log_agent_role_change();
-- 管理员给客服设/重置后台登录密码(初始密码); 明文不落库, 改密后旧令牌失效
create or replace function public.admin_set_agent_password(p_id uuid, p_password text)
returns jsonb language plpgsql security definer set search_path=public as $$
declare salt text; r public.support_agents;
begin
  if not public._is_admin() then raise exception '没有管理员权限'; end if;
  if length(coalesce(p_password,'')) < 8 then raise exception '客服密码至少8位'; end if;
  salt := md5(random()::text||clock_timestamp()::text||p_id::text);
  update public.support_agents set password_salt=salt,
    password_hash=encode(sha256((salt||p_password)::bytea),'hex'), updated_at=now()
  where id=p_id returning * into r;
  if r.id is null then raise exception '没找到这个客服'; end if;
  delete from public.support_agent_sessions where agent_id=r.id;
  return jsonb_build_object('ok',true,'agent_no',r.agent_no);
end $$;
grant execute on function public.admin_set_agent_password(uuid,text) to authenticated;

-- 客服等级可配置结构: 等级名/排序/头像/名牌/管理权限由配置表下发,
-- 网页/App/服务端不写死等级名单。当前生效旧六级; 七级(见习/专员/高级专员/
-- 主管/首席/总监/创始人)待东东确认预览后把 active 切换定版, 不提前接入。
create table if not exists public.support_role_config (
  role_key text primary key,
  label text not null,
  rank int not null,
  avatar text not null default 'cs-avatars/cs_avatar_agent_v2.png',
  plate text not null default '',
  can_manage boolean not null default false,
  is_founder boolean not null default false,
  active boolean not null default true,
  updated_at timestamptz not null default now()
);
alter table public.support_role_config enable row level security;
revoke all on public.support_role_config from anon, authenticated;
grant all on public.support_role_config to service_role;
insert into public.support_role_config(role_key,label,rank,avatar,plate,can_manage,is_founder,active) values
('agent','客服',1,'cs-avatars/cs_avatar_agent_v2.png','',false,false,true),
('senior','高级客服',2,'cs-avatars/cs_avatar_senior.png','高级客服',false,false,true),
('supervisor','主管',3,'cs-avatars/cs_avatar_supervisor_v2.png','主管',true,false,true),
('director','总监',4,'cs-avatars/cs_avatar_director_v2.png','总监',true,false,true),
('chief','首席客服',5,'cs-avatars/cs_avatar_chief_v2.png','首席客服',true,false,true),
('founder','创始人',6,'cs-avatars/cs_avatar_founder_v2.png','创始人',true,true,true),
('specialist','专员',2,'cs-avatars/cs_avatar_agent_v2.png','专员',false,false,false),
('senior_specialist','高级专员',3,'cs-avatars/cs_avatar_senior.png','高级专员',false,false,false)
on conflict (role_key) do nothing;

-- ===== 客服七级定版(东东权限表 2026-12-19) =====
-- 见习客服<客服专员<高级专员<主管<首席客服<总监<创始人1314
alter table public.support_agents add column if not exists group_key text not null default 'default';
alter table public.support_role_config add column if not exists permissions jsonb not null default '{}'::jsonb;
alter table public.support_role_config add column if not exists compensation_days int;
alter table public.support_role_config add column if not exists plate_color text not null default '#64748b';
alter table public.support_tickets add column if not exists locked_by uuid references public.support_agents(id);
alter table public.support_tickets add column if not exists locked_at timestamptz;
create table if not exists public.support_audit_logs (
  id bigint generated always as identity primary key,
  actor_agent_id uuid references public.support_agents(id) on delete set null,
  actor_agent_no text, actor_role text, action text not null,
  target_type text not null default '', target_id text not null default '',
  detail jsonb not null default '{}'::jsonb,
  created_at timestamptz not null default now()
);
create index if not exists support_audit_created_idx on public.support_audit_logs(created_at desc);
create table if not exists public.support_customer_notes (
  session_id uuid primary key references public.support_sessions(id) on delete cascade,
  tags text[] not null default '{}', remark text not null default '',
  updated_by uuid references public.support_agents(id) on delete set null,
  updated_at timestamptz not null default now()
);
create table if not exists public.support_channel_config (
  key text primary key, value jsonb not null default '{}'::jsonb,
  updated_by uuid references public.support_agents(id) on delete set null,
  updated_at timestamptz not null default now()
);
alter table public.support_audit_logs enable row level security;
alter table public.support_customer_notes enable row level security;
alter table public.support_channel_config enable row level security;
revoke all on public.support_audit_logs,public.support_customer_notes,public.support_channel_config from anon,authenticated;
grant all on public.support_audit_logs,public.support_customer_notes,public.support_channel_config to service_role;
-- 旧六级迁移: 高级客服 senior -> 高级专员 senior_specialist; 其余同名保留, 专员新增
alter table public.support_agents drop constraint if exists support_agents_role_check;
update public.support_agents set role='senior_specialist',updated_at=now() where role='senior';
update public.support_agents set role='founder',display_name='Aimely创始人',accepting=false,updated_at=now() where agent_no='1314';
update public.support_agents set role='agent',updated_at=now() where role='gm';
update public.support_messages set agent_role='senior_specialist' where agent_role='senior';
update public.support_messages set agent_role='founder' where agent_role='gm';
alter table public.support_agents add constraint support_agents_role_check
 check (role in ('agent','specialist','senior_specialist','supervisor','chief','director','founder'));
insert into public.support_role_config(role_key,label,rank,avatar,plate,can_manage,is_founder,active,compensation_days,plate_color,permissions) values
('agent','见习客服',1,'cs-avatars/cs_avatar_agent_v2.png','见习客服',false,false,true,0,'#f472b6','{"serve_own":true,"customer_view":true,"ticket_scope":"own","data_scope":"own"}'),
('specialist','客服专员',2,'cs-avatars/cs_avatar_specialist_v2.png','客服专员',false,false,true,0,'#34d399','{"serve_own":true,"customer_view":true,"ticket_scope":"related","tags":true,"data_scope":"own"}'),
('senior_specialist','高级专员',3,'cs-avatars/cs_avatar_senior_specialist_v2.png','高级专员',false,false,true,7,'#38bdf8','{"serve_own":true,"customer_view":true,"ticket_scope":"group","tags":true,"compensate":true,"quality":"mentor","data_scope":"group"}'),
('supervisor','主管',4,'cs-avatars/cs_avatar_supervisor_v2.png','主管',true,false,true,30,'#a78bfa','{"serve_own":true,"customer_view":true,"ticket_scope":"all","tags":true,"compensate":true,"quality":true,"takeover":true,"data_scope":"all"}'),
('chief','首席客服',5,'cs-avatars/cs_avatar_chief_v2.png','首席客服',true,false,true,90,'#fb7185','{"serve_own":true,"customer_view":true,"ticket_scope":"all","tags":true,"compensate":true,"quality":true,"takeover":true,"data_scope":"all","ban":true,"grant":true}'),
('director','总监',6,'cs-avatars/cs_avatar_director_v2.png','总监',true,false,true,365,'#1e3a5f','{"serve_own":true,"customer_view":true,"ticket_scope":"all","tags":true,"compensate":true,"quality":true,"takeover":true,"data_scope":"all","ban":true,"grant":true,"manage_agents":"supervisor_below","export":true,"channel":true,"locked":true}'),
('founder','创始人',7,'cs-avatars/cs_avatar_founder_v2.png','创始人',true,true,true,null,'#d97706','{"serve_own":false,"customer_view":true,"ticket_scope":"all","tags":true,"compensate":true,"quality":true,"takeover":true,"data_scope":"all","ban":true,"grant":true,"manage_agents":"all","export":true,"channel":true,"system":true,"locked":true}')
on conflict(role_key) do update set label=excluded.label,rank=excluded.rank,avatar=excluded.avatar,plate=excluded.plate,
 can_manage=excluded.can_manage,is_founder=excluded.is_founder,active=true,
 compensation_days=coalesce(public.support_role_config.compensation_days,excluded.compensation_days),
 plate_color=excluded.plate_color,permissions=excluded.permissions,updated_at=now();
update public.support_role_config set active=false where role_key in ('senior','gm');
-- admin_save_agent 七级版: 总监/创始人锁定停用与改号, 创始人不可升降
create or replace function public.admin_save_agent(
 p_id uuid,p_agent_no text,p_display_name text,p_feishu_open_id text,p_status text,
 p_accepting boolean,p_max_concurrent int,p_note text,p_gen_bind_code boolean default false,
 p_role text default 'agent')
returns jsonb language plpgsql security definer set search_path=public as $$
declare r public.support_agents; code text; old public.support_agents;
begin
 if not public._is_admin() then raise exception 'NOT_ADMIN'; end if;
 if coalesce(p_status,'active') not in ('active','disabled') then raise exception 'BAD_STATUS'; end if;
 if coalesce(p_role,'agent') not in ('agent','specialist','senior_specialist','supervisor','chief','director','founder')
  then raise exception 'BAD_ROLE'; end if;
 if p_id is not null then
  select * into old from public.support_agents where id=p_id;
  if old.id is null then raise exception 'AGENT_NOT_FOUND'; end if;
  if old.role='founder' and (coalesce(p_role,'founder')<>'founder' or coalesce(p_status,'active')<>'active')
   then raise exception 'FOUNDER_IMMUTABLE'; end if;
  if old.role='director' and coalesce(p_status,'active')<>'active'
   then raise exception 'DIRECTOR_LOCKED'; end if;
 elsif coalesce(p_role,'agent')='founder' then raise exception 'FOUNDER_EXISTS_1314'; end if;
 if p_id is null then
  if coalesce(p_role,'agent') in ('agent','specialist') and coalesce(trim(p_agent_no),'')='' then
   perform pg_advisory_xact_lock(1314001);
   select (coalesce(max(agent_no::int),1000)+1)::text into p_agent_no from public.support_agents
    where agent_no ~ '^[0-9]{4}$' and agent_no::int between 1001 and 9998;
   while exists(select 1 from public.support_agents where agent_no=p_agent_no) loop p_agent_no:=(p_agent_no::int+1)::text; end loop;
  end if;
  if coalesce(trim(p_agent_no),'') !~ '^[0-9]{4,6}$' then raise exception 'BAD_AGENT_NO_MANUAL_REQUIRED'; end if;
  insert into public.support_agents(agent_no,display_name,role,feishu_open_id,status,accepting,max_concurrent,note,bound_at)
  values(trim(p_agent_no),coalesce(nullif(trim(p_display_name),''),'Aimely官方客服'),coalesce(p_role,'agent'),
   nullif(trim(coalesce(p_feishu_open_id,'')),''),coalesce(p_status,'active'),coalesce(p_accepting,true),
   least(greatest(coalesce(p_max_concurrent,5),1),50),coalesce(p_note,''),
   case when nullif(trim(coalesce(p_feishu_open_id,'')),'') is not null then now() end) returning * into r;
 else
  update public.support_agents set
   display_name=coalesce(nullif(trim(p_display_name),''),display_name),
   role=case when old.role='founder' then 'founder' else coalesce(p_role,role) end,
   last_role_change_at=case when coalesce(p_role,role) is distinct from role then now() else last_role_change_at end,
   feishu_open_id=nullif(trim(coalesce(p_feishu_open_id,'')),''),
   bound_at=case when nullif(trim(coalesce(p_feishu_open_id,'')),'') is null then null
    when feishu_open_id is distinct from nullif(trim(coalesce(p_feishu_open_id,'')),'') then now() else bound_at end,
   status=coalesce(p_status,status),accepting=coalesce(p_accepting,accepting),
   max_concurrent=least(greatest(coalesce(p_max_concurrent,max_concurrent),1),50),
   note=coalesce(p_note,note),updated_at=now() where id=p_id returning * into r;
 end if;
 if coalesce(p_gen_bind_code,false) then
  code:=upper(substr(md5(random()::text||clock_timestamp()::text),1,8));
  update public.support_agents set bind_code_hash=encode(sha256(code::bytea),'hex'),updated_at=now() where id=r.id;
 end if;
 return jsonb_build_object('ok',true,'id',r.id,'agent_no',r.agent_no,'role',r.role,'bind_code',code);
exception when unique_violation then raise exception 'AGENT_NO_OR_FEISHU_TAKEN_OR_FOUNDER_EXISTS'; end $$;
grant execute on function public.admin_save_agent(uuid,text,text,text,text,boolean,int,text,boolean,text) to authenticated;

-- 封禁自动解绑通知: 另一方下次查绑定状态时拿到原因并同步本地状态
create table if not exists public.ban_unbind_notices (
  partner_user_id uuid primary key references auth.users(id) on delete cascade,
  couple_code text,
  created_at timestamptz not null default now(),
  notified_at timestamptz
);
alter table public.ban_unbind_notices enable row level security;
-- 无 policy = 客户端不能直接读写, 只能走 security definer RPC

-- 封禁时解除情侣绑定 (2026-12-24 修复: 此前只写封禁标记不解绑,
-- 另一方仍显示已绑定、双人同步照常, 封禁像没生效)。
-- 双方敏感权限同意一并清零; 会员留在原情侣码上不转移;
-- 解封不自动恢复绑定, 需重新配对。返回 {unbound, coupleCode}。
-- 注意: 本函数在 admin_ban_member.sql 与 studio_support.sql 各有一份
-- 相同定义 (两个文件独立部署), 改一处必须同步另一处。
create or replace function public._ban_unbind_partner(p_user uuid)
returns jsonb language plpgsql security definer set search_path = public as $$
declare pc public.pair_codes; partner uuid;
begin
  select * into pc from public.pair_codes
   where bound_user_id is not null
     and (user_id = p_user or bound_user_id = p_user)
   for update limit 1;
  if pc.code is null then
    return jsonb_build_object('unbound', false, 'coupleCode', null);
  end if;
  partner := case when pc.user_id = p_user then pc.bound_user_id else pc.user_id end;
  update public.pair_codes set bound_user_id = null, updated_at = now()
   where code = pc.code;
  -- 敏感权限同意双方清零, 解绑后任何一方都不能再触发远程功能
  update public.couple_consents set consent = '{}'::jsonb, updated_at = now()
   where user_id in (p_user, partner);
  insert into public.ban_unbind_notices(partner_user_id, couple_code, created_at, notified_at)
  values (partner, pc.code, now(), null)
  on conflict (partner_user_id) do update
    set couple_code = excluded.couple_code, created_at = now(), notified_at = null;
  return jsonb_build_object('unbound', true, 'coupleCode', pc.code);
end $$;
revoke all on function public._ban_unbind_partner(uuid) from public, anon, authenticated;

-- 客服后台专用(service_role): 封禁/解封/直送/补天数/退款回收, 权限与额度由 Edge Function 先校验并留痕
create or replace function public.cs_ban_user(p_email text,p_reason text,p_actor text)
returns jsonb language plpgsql security definer set search_path=public as $$
declare ju jsonb; uid uuid; uemail text; unb jsonb; begin
 ju:=public._cs_user_by_email(p_email); uid:=(ju->>'id')::uuid; uemail:=ju->>'email';
 if uid is null then raise exception '没找到这个注册邮箱，请核对用户在 App 注册用的邮箱（管理员邮箱如果没注册 App 也查不到）'; end if;
 if exists(select 1 from public.admins where lower(email)=lower(uemail)) then raise exception '管理员账号不能封禁'; end if;
 insert into public.account_bans(user_id,email,reason,banned_by,banned_at,unbanned_at,unbanned_by)
 values(uid,uemail,left(trim(coalesce(p_reason,'')),200),p_actor,now(),null,null)
 on conflict(user_id) do update set email=excluded.email,reason=excluded.reason,banned_by=excluded.banned_by,
  banned_at=now(),unbanned_at=null,unbanned_by=null;
 unb:=public._ban_unbind_partner(uid);
 return jsonb_build_object('ok',true,'email',uemail,'banned',true,
  'unbound',unb->'unbound','coupleCode',unb->'coupleCode'); end $$;
create or replace function public.cs_unban_user(p_email text,p_actor text)
returns jsonb language plpgsql security definer set search_path=public as $$
declare ju jsonb; uid uuid; uemail text; begin
 ju:=public._cs_user_by_email(p_email); uid:=(ju->>'id')::uuid; uemail:=ju->>'email';
 if uid is null then raise exception '没找到这个注册邮箱，请核对用户在 App 注册用的邮箱（管理员邮箱如果没注册 App 也查不到）'; end if;
 update public.account_bans set unbanned_at=now(),unbanned_by=p_actor where user_id=uid and unbanned_at is null;
 update public.ban_appeals set status='approved',reviewed_at=now(),reviewed_by=p_actor where user_id=uid and status='pending';
 return jsonb_build_object('ok',true,'email',uemail,'banned',false); end $$;
create or replace function public.cs_grant_member(p_email text,p_plan text,p_days int,p_note text,p_actor text,p_action text default 'grant')
returns jsonb language plpgsql security definer set search_path=public as $$
declare ju jsonb; uid uuid; uemail text; code text; until timestamptz; before_until timestamptz; begin
 if p_plan not in ('month','quarter','year') then raise exception '套餐不对'; end if;
 if p_days is null or p_days<1 or p_days>99999 then raise exception '天数超出范围'; end if;
 ju:=public._cs_user_by_email(p_email); uid:=(ju->>'id')::uuid; uemail:=ju->>'email';
 if uid is null then raise exception '没找到这个注册邮箱，请核对用户在 App 注册用的邮箱（管理员邮箱如果没注册 App 也查不到）'; end if;
 code:=public._bound_couple_code(uid);
 if code is not null then select member_until into before_until from public.couple_members where couple_code=code; end if;
 insert into public.direct_member_grants(user_id,email,plan,days,note,granted_by)
 values(uid,uemail,p_plan,p_days,left(trim(coalesce(p_note,'')),200),p_actor);
 if code is not null then until:=public._apply_pending_grants(uid,code); end if;
 if p_action='compensate' then
  insert into public.refund_records(email,couple_code,channel,order_no,amount_fen,days_revoked,days_added,action,member_until_before,member_until_after,reason,refunded_by)
  values(uemail,code,'other','',0,0,p_days,'compensate',before_until,until,left(trim(coalesce(p_note,'')),200),p_actor);
 end if;
 return jsonb_build_object('ok',true,'email',uemail,'days',p_days,'applied',code is not null,'coupleCode',code,'memberUntil',until); end $$;
create or replace function public.cs_refund_member(p_email text,p_days int,p_reason text,p_actor text)
returns jsonb language plpgsql security definer set search_path=public as $$
declare ju jsonb; uid uuid; uemail text; code text; before_until timestamptz; after_until timestamptz; begin
 if p_days is null or p_days<0 or p_days>36500 then raise exception '天数超出范围'; end if;
 ju:=public._cs_user_by_email(p_email); uid:=(ju->>'id')::uuid; uemail:=ju->>'email';
 if uid is null then raise exception '没找到这个注册邮箱，请核对用户在 App 注册用的邮箱（管理员邮箱如果没注册 App 也查不到）'; end if;
 code:=public._bound_couple_code(uid);
 if code is not null then
  select member_until into before_until from public.couple_members where couple_code=code for update;
  if before_until is not null and p_days>0 then
   update public.couple_members set member_until=greatest(now(),before_until-make_interval(days=>p_days)),updated_at=now()
    where couple_code=code returning member_until into after_until;
  else after_until:=before_until; end if;
 end if;
 insert into public.refund_records(email,couple_code,channel,order_no,amount_fen,days_revoked,action,member_until_before,member_until_after,reason,refunded_by)
 values(uemail,code,'other','',0,p_days,'refund',before_until,after_until,left(trim(coalesce(p_reason,'')),200),p_actor);
 return jsonb_build_object('ok',true,'email',uemail,'daysRevoked',p_days,'memberUntilBefore',before_until,'memberUntilAfter',after_until); end $$;
-- 客服后台申诉处理 (2026-12-24): 与管理员后台同一张 ban_appeals 表,
-- 首席起在客服控制台查看/通过解封/驳回, 权限与留痕由 Edge Function 先校验。
-- 处理结果邮件由 ban_email.sql 触发器入队, 函数层触发 ban-email 发送。
create or replace function public.cs_list_appeals(p_limit int default 100)
returns jsonb language plpgsql security definer set search_path=public as $$
begin
 return coalesce((select jsonb_agg(row_to_json(t)) from (
  select a.id,a.email,a.contact,a.content,a.status,a.review_note,a.reviewed_by,
         a.created_at,a.reviewed_at,p.nickname,
         public._is_banned(a.user_id) as banned
  from public.ban_appeals a
  left join public.profiles p on p.user_id=a.user_id
  order by (a.status='pending') desc,a.created_at desc
  limit least(coalesce(p_limit,100),500)) t),'[]'::jsonb);
end $$;
create or replace function public.cs_review_appeal(p_id uuid,p_action text,p_note text,p_actor text)
returns jsonb language plpgsql security definer set search_path=public as $$
declare a public.ban_appeals; begin
 if p_action not in ('approve','reject') then raise exception '处理方式不对'; end if;
 select * into a from public.ban_appeals where id=p_id for update;
 if a.id is null then raise exception '没找到这条申诉'; end if;
 if a.status<>'pending' then raise exception '这条申诉已经处理过了'; end if;
 update public.ban_appeals
  set status=case when p_action='approve' then 'approved' else 'rejected' end,
      review_note=left(trim(coalesce(p_note,'')),200),
      reviewed_by=p_actor,reviewed_at=now()
  where id=p_id;
 if p_action='approve' then
  update public.account_bans set unbanned_at=now(),unbanned_by=p_actor
   where user_id=a.user_id and unbanned_at is null;
 end if;
 return jsonb_build_object('ok',true,'email',a.email,
  'status',case when p_action='approve' then 'approved' else 'rejected' end,
  'banned',public._is_banned(a.user_id));
end $$;
revoke all on function public.cs_ban_user(text,text,text),public.cs_unban_user(text,text),
 public.cs_grant_member(text,text,int,text,text,text),public.cs_refund_member(text,int,text,text),
 public.cs_list_appeals(int),public.cs_review_appeal(uuid,text,text,text) from public,anon,authenticated;
grant execute on function public.cs_ban_user(text,text,text),public.cs_unban_user(text,text),
 public.cs_grant_member(text,text,int,text,text,text),public.cs_refund_member(text,int,text,text),
 public.cs_list_appeals(int),public.cs_review_appeal(uuid,text,text,text) to service_role;
-- 评分记最后接待人 + 报错人话 + 邮箱双查(auth/profiles)
alter table public.support_sessions add column if not exists rated_agent_id uuid;
alter table public.support_sessions add column if not exists rated_agent_no text;
update public.support_sessions set rated_agent_id=assigned_agent_id, rated_agent_no=agent_no
 where rated_agent_id is null and assigned_agent_id is not null and human_status='closed';
drop function if exists public._cs_user_by_email(text);
create function public._cs_user_by_email(p_email text)
returns jsonb language plpgsql security definer set search_path=public as $$
declare uid uuid; uemail text; begin
 select id,email into uid,uemail from auth.users where lower(email)=lower(trim(p_email)) limit 1;
 if uid is null then
  select au.id,au.email into uid,uemail from public.profiles pr join auth.users au on au.id=pr.user_id
   where lower(pr.email)=lower(trim(p_email)) limit 1;
 end if;
 if uid is null then return null; end if;
 return jsonb_build_object('id',uid,'email',uemail); end $$;
revoke all on function public._cs_user_by_email(text) from public,anon,authenticated;
grant execute on function public._cs_user_by_email(text) to service_role;

-- ===== 客服个人头像: 自己上传/管理后台更换, 全线路同步(版本号失效缓存) =====
alter table public.support_agents add column if not exists avatar_url text;
alter table public.support_agents add column if not exists avatar_version int not null default 0;
alter table public.support_agents add column if not exists avatar_updated_at timestamptz;
-- 默认头像切干净版 v4
update public.support_role_config set avatar='cs-avatars/cs_avatar_'||role_key||'_v4.png',updated_at=now()
 where role_key in ('agent','specialist','senior_specialist','supervisor','chief','director','founder');
create or replace function public.admin_list_agents()
returns jsonb language plpgsql security definer set search_path = public as $$
begin
  if not public._is_admin() then raise exception 'NOT_ADMIN'; end if;
  return jsonb_build_object(
    'agents', coalesce((select jsonb_agg(row_to_json(t) order by t.agent_no) from (
      select a.id, a.agent_no, a.display_name, a.role, a.presence, a.feishu_open_id, a.status,
             a.accepting, a.max_concurrent, a.note, a.bound_at, a.last_seen_at,
             a.avatar_url, a.avatar_version, a.avatar_updated_at,
             (a.bind_code_hash is not null) as has_bind_code, (a.password_hash is not null) as has_password,
             (select count(*) from public.support_sessions s
               where s.assigned_agent_id=a.id and s.human_status='human') as active_sessions,
             (select count(*) from public.support_sessions s
               where s.assigned_agent_id=a.id) as total_sessions,
             (select round(avg(s.rating)::numeric,2) from public.support_sessions s
               where s.assigned_agent_id=a.id and s.rating is not null) as avg_rating,
             (select count(*) from public.support_sessions s
               where s.assigned_agent_id=a.id and s.rating is not null) as rating_count
      from public.support_agents a) t), '[]'::jsonb),
    'candidates', coalesce((select jsonb_agg(row_to_json(c) order by c.last_seen_at desc) from (
      select feishu_open_id, last_seen_at, left(last_text,40) as last_text
      from public.support_agent_candidates
      where feishu_open_id not in (select feishu_open_id from public.support_agents where feishu_open_id is not null)
      order by last_seen_at desc limit 20) c), '[]'::jsonb));
end $$;
grant execute on function public.admin_list_agents() to authenticated;
-- 管理后台更改某一个客服头像: p_avatar 为空=恢复等级默认头像
create or replace function public.admin_set_agent_avatar(p_id uuid, p_avatar text)
returns jsonb language plpgsql security definer set search_path=public as $$
declare r public.support_agents;
begin
  if not public._is_admin() then raise exception 'NOT_ADMIN'; end if;
  if coalesce(p_avatar,'')<>'' and (p_avatar !~ '^data:image/(png|jpeg|webp);base64,[A-Za-z0-9+/=]+$' or length(p_avatar)>400000)
    then raise exception '头像格式不对或太大了，请换一张图片再试'; end if;
  update public.support_agents set
    avatar_url=nullif(p_avatar,''), avatar_version=avatar_version+1,
    avatar_updated_at=now(), updated_at=now()
   where id=p_id returning * into r;
  if r.id is null then raise exception 'AGENT_NOT_FOUND'; end if;
  return jsonb_build_object('ok',true,'id',r.id,'agent_no',r.agent_no,
    'avatar_url',r.avatar_url,'avatar_version',r.avatar_version);
end $$;
grant execute on function public.admin_set_agent_avatar(uuid,text) to authenticated;
