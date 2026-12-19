-- Aimely 版本上报 + 后台未更新统计 + 更新提醒邮件台账
-- 口径: 以账号(auth.users)为单位, 取 profiles 最近一次上报的 app_build;
-- 低于 app_version 最新 build = 未更新; 从未上报 = 版本未知(不混进未更新)。

alter table public.profiles add column if not exists app_version text;
alter table public.profiles add column if not exists app_build int;
alter table public.profiles add column if not exists version_reported_at timestamptz;

create table if not exists public.update_reminder_log (
  id uuid primary key default gen_random_uuid(),
  batch_id uuid,
  user_id uuid references auth.users(id) on delete cascade,
  email text not null,
  version text not null,
  build int not null,
  status text not null check (status in ('sent','failed')),
  error text,
  created_at timestamptz not null default now()
);
-- 同一用户同一版本成功提醒只记一次(防重复轰炸); 失败可重试再记
create unique index if not exists update_reminder_sent_once
  on public.update_reminder_log(user_id, build) where status = 'sent';
alter table public.update_reminder_log enable row level security;

-- App 登录/启动/心跳上报当前版本(已登录账号)
create or replace function public.report_app_version(p_version text, p_build int)
returns void language plpgsql security definer set search_path = public as $$
declare uid uuid := auth.uid(); em text;
begin
  if uid is null then raise exception 'NOT_LOGGED_IN'; end if;
  if p_build is null or p_build < 1 or p_build > 100000 then raise exception 'BAD_BUILD'; end if;
  select email into em from auth.users where id = uid;
  insert into public.profiles(user_id,email,app_version,app_build,version_reported_at)
  values (uid, em, left(coalesce(p_version,''),32), p_build, now())
  on conflict (user_id) do update
    set email = excluded.email,
        app_version = excluded.app_version,
        app_build = excluded.app_build,
        version_reported_at = now();
end $$;

-- 后台统计(仅管理员): 最新版/已更新/未更新/版本未知 + 未更新名单 + 上次提醒
create or replace function public.admin_version_stats() returns jsonb
language plpgsql security definer set search_path = public as $$
declare latest public.app_version;
begin
  if not public._is_admin() then raise exception 'NOT_ADMIN'; end if;
  select * into latest from public.app_version where id = 1;
  return jsonb_build_object(
    'latestVersion', latest.version,
    'latestBuild', latest.build,
    'downloadUrl', latest.download_url,
    'changelog', latest.changelog,
    'total', (select count(*) from auth.users),
    'updated', (select count(*) from auth.users u join public.profiles p on p.user_id=u.id
                 where p.app_build >= latest.build),
    'outdated', (select count(*) from auth.users u join public.profiles p on p.user_id=u.id
                 where p.app_build is not null and p.app_build < latest.build),
    'unknown', (select count(*) from auth.users u left join public.profiles p on p.user_id=u.id
                 where p.app_build is null),
    'remindable', (select count(*) from auth.users u join public.profiles p on p.user_id=u.id
                 where p.app_build is not null and p.app_build < latest.build
                   and u.email is not null
                   and not exists (select 1 from public.update_reminder_log l
                                   where l.user_id=u.id and l.build=latest.build and l.status='sent')),
    'outdatedList', coalesce((select jsonb_agg(row_to_json(t)) from (
        select u.email, p.nickname, p.app_version, p.app_build,
          greatest(p.version_reported_at, u.last_sign_in_at) as last_active_at,
          exists (select 1 from public.update_reminder_log l
                  where l.user_id=u.id and l.build=latest.build and l.status='sent') as reminded
        from auth.users u join public.profiles p on p.user_id=u.id
        where p.app_build is not null and p.app_build < latest.build
        order by greatest(p.version_reported_at, u.last_sign_in_at) desc nulls last
        limit 500) t), '[]'::jsonb),
    'lastReminder', (select row_to_json(t) from (
        select max(created_at) as at, version, build,
          count(*) filter (where status='sent') as sent,
          count(*) filter (where status='failed') as failed
        from public.update_reminder_log
        where batch_id = (select batch_id from public.update_reminder_log
                          order by created_at desc limit 1)
        group by version, build) t)
  );
end $$;

-- 邮件发送目标(仅服务端 service_role 调用): 未更新且本版本未成功提醒过
create or replace function public.admin_update_reminder_targets(p_limit int default 10, p_exclude uuid[] default '{}')
returns jsonb language plpgsql security definer set search_path = public as $$
declare latest public.app_version;
begin
  select * into latest from public.app_version where id = 1;
  return jsonb_build_object(
    'latestVersion', latest.version, 'latestBuild', latest.build,
    'downloadUrl', latest.download_url, 'changelog', latest.changelog,
    'remaining', (select count(*) from auth.users u join public.profiles p on p.user_id=u.id
        where p.app_build is not null and p.app_build < latest.build and u.email is not null
          and not (u.id = any(coalesce(p_exclude,'{}'::uuid[])))
          and not exists (select 1 from public.update_reminder_log l
                          where l.user_id=u.id and l.build=latest.build and l.status='sent')),
    'targets', coalesce((select jsonb_agg(row_to_json(t)) from (
        select u.id as user_id, u.email, p.nickname, p.app_version, p.app_build
        from auth.users u join public.profiles p on p.user_id=u.id
        where p.app_build is not null and p.app_build < latest.build and u.email is not null
          and not (u.id = any(coalesce(p_exclude,'{}'::uuid[])))
          and not exists (select 1 from public.update_reminder_log l
                          where l.user_id=u.id and l.build=latest.build and l.status='sent')
        order by p.version_reported_at desc nulls last
        limit greatest(1, least(coalesce(p_limit,10), 50))) t), '[]'::jsonb));
end $$;

create or replace function public.admin_log_update_reminder(
  p_batch uuid, p_user_id uuid, p_email text, p_version text, p_build int,
  p_status text, p_error text default null)
returns boolean language plpgsql security definer set search_path = public as $$
declare n int;
begin
  insert into public.update_reminder_log(batch_id,user_id,email,version,build,status,error)
  values (p_batch,p_user_id,p_email,p_version,p_build,p_status,left(p_error,300))
  on conflict (user_id, build) where status='sent' do nothing;
  get diagnostics n = row_count;
  return n > 0;
end $$;

grant execute on function public.report_app_version(text,int) to authenticated;
grant execute on function public.admin_version_stats() to authenticated;
revoke all on function public.admin_update_reminder_targets(int,uuid[]) from public, anon, authenticated;
revoke all on function public.admin_log_update_reminder(uuid,uuid,text,text,int,text,text) from public, anon, authenticated;
grant execute on function public.admin_update_reminder_targets(int,uuid[]) to service_role;
grant execute on function public.admin_log_update_reminder(uuid,uuid,text,text,int,text,text) to service_role;
