-- Aimely 新功能后台: 功能事件 / 电子围栏 / 远程命令 (可重复执行)
-- 前置: server_ledger.sql (pair_codes) / admin_ban_member.sql (_assert_not_banned)
--       consent.sql (couple_consents) / couple_sync.sql (_couple_partner)
--       admin_dashboard.sql (admins / _is_admin, 本文件有同名兜底定义)
-- 三张表 RLS 开、无 policy, 客户端只能走下方 security definer RPC;
-- 每个 RPC 都校验: 已登录 -> 未封禁 -> 已绑定 (partner 非空)。
-- 敏感命令 (lock/screenshot/speak) 额外校验双方 consent 对应开关都开,
-- 否则 raise CONSENT_REQUIRED; emoji_bomb 非敏感, 绑定即可发。

create table if not exists public.couple_feature_events (
  id bigint generated always as identity primary key,
  sender uuid not null references auth.users(id) on delete cascade,
  recipient uuid not null references auth.users(id) on delete cascade,
  kind text not null check (kind ~ '^[a-z0-9_]{1,64}$'),
  payload jsonb not null default '{}'::jsonb,
  created_at timestamptz not null default now()
);
create table if not exists public.couple_geofences (
  id bigint generated always as identity primary key,
  owner uuid not null references auth.users(id) on delete cascade,
  name text not null check (length(name) between 1 and 64),
  lat double precision not null check (lat between -90 and 90),
  lng double precision not null check (lng between -180 and 180),
  radius double precision not null check (radius between 10 and 100000),
  enabled boolean not null default true,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  unique (owner, name)
);
create table if not exists public.couple_commands (
  id bigint generated always as identity primary key,
  sender uuid not null references auth.users(id) on delete cascade,
  recipient uuid not null references auth.users(id) on delete cascade,
  command text not null check (command in ('lock','screenshot','speak','emoji_bomb','voice')),
  status text not null default 'pending'
    check (status in ('pending','acked','failed')),
  payload jsonb not null default '{}'::jsonb,
  created_at timestamptz not null default now(),
  ack_at timestamptz
);
-- 录音播报命令 voice 入白名单 (存量表约束迁移)
alter table public.couple_commands drop constraint if exists couple_commands_command_check;
alter table public.couple_commands add constraint couple_commands_command_check
  check (command in ('lock','screenshot','speak','emoji_bomb','voice'));
create index if not exists couple_feature_events_recipient_id_idx
  on public.couple_feature_events (recipient, id desc);
create index if not exists couple_feature_events_sender_id_idx
  on public.couple_feature_events (sender, id desc);
create index if not exists couple_feature_events_kind_created_idx
  on public.couple_feature_events (kind, created_at desc);
create index if not exists couple_geofences_owner_idx
  on public.couple_geofences (owner, id);
create index if not exists couple_commands_recipient_id_idx
  on public.couple_commands (recipient, id desc);
create index if not exists couple_commands_sender_id_idx
  on public.couple_commands (sender, id desc);
alter table public.couple_feature_events enable row level security;
alter table public.couple_geofences enable row level security;
alter table public.couple_commands enable row level security;
-- 无 policy = 客户端不能直接读写; 再收回表级权限兜底
revoke all on public.couple_feature_events from public, anon, authenticated;
revoke all on public.couple_geofences from public, anon, authenticated;
revoke all on public.couple_commands from public, anon, authenticated;

-- 管理员判定兜底 (与 admin_dashboard.sql 同定义, 已存在时等价覆盖)
create table if not exists public.admins (email text primary key);
alter table public.admins enable row level security;
create or replace function public._is_admin() returns boolean
language sql security definer set search_path = public as $$
  select exists (select 1 from public.admins a join auth.users u on lower(u.email)=lower(a.email) where u.id = auth.uid())
$$;
revoke all on function public._is_admin() from public, anon, authenticated;

-- 统一前置校验: 返回 partner, 未登录/封禁/未绑定直接 raise
create or replace function public._feature_partner(p_uid uuid)
returns uuid language plpgsql security definer set search_path = public as $$
declare partner uuid;
begin
  if p_uid is null then raise exception 'NOT_LOGGED_IN'; end if;
  perform public._assert_not_banned();
  partner := public._couple_partner(p_uid);
  if partner is null then raise exception 'NOT_BOUND'; end if;
  return partner;
end $$;
revoke all on function public._feature_partner(uuid) from public, anon, authenticated;

-- 某用户某个 consent 开关是否开 (无行/缺键/非布尔 = 关)
create or replace function public._consent_enabled(p_uid uuid, p_key text)
returns boolean language sql security definer set search_path = public as $$
  select coalesce(
    (select consent->p_key = 'true'::jsonb
       from public.couple_consents where user_id = p_uid), false)
$$;
revoke all on function public._consent_enabled(uuid, text) from public, anon, authenticated;

-- ===== 功能事件 =====
create or replace function public.log_feature_event(
  p_kind text, p_payload jsonb default '{}'::jsonb)
returns jsonb language plpgsql security definer set search_path = public as $$
declare uid uuid := auth.uid(); partner uuid; new_id bigint;
begin
  partner := public._feature_partner(uid);
  if p_kind is null or p_kind !~ '^[a-z0-9_]{1,64}$' then
    raise exception 'INVALID_KIND';
  end if;
  if p_payload is not null and jsonb_typeof(p_payload) <> 'object' then
    raise exception 'PAYLOAD_FORMAT';
  end if;
  if pg_column_size(coalesce(p_payload, '{}'::jsonb)) > 524288 then
    raise exception 'PAYLOAD_TOO_LARGE';
  end if;
  insert into public.couple_feature_events(sender, recipient, kind, payload)
  values (uid, partner, p_kind, coalesce(p_payload, '{}'::jsonb))
  returning id into new_id;
  -- 顺手清掉自己 30 天前的旧事件, 表不无限涨
  delete from public.couple_feature_events
   where sender = uid and created_at < now() - interval '30 days';
  return jsonb_build_object('ok', true, 'id', new_id);
end $$;

create or replace function public.list_feature_events(p_limit int default 50)
returns jsonb language plpgsql security definer set search_path = public as $$
declare uid uuid := auth.uid(); partner uuid;
begin
  partner := public._feature_partner(uid);
  return coalesce((
    select jsonb_agg(row_to_json(t) order by t.id desc) from (
      select e.id, e.sender, e.recipient, e.kind, e.payload, e.created_at,
             (e.sender = uid) as mine
        from public.couple_feature_events e
       where (e.sender = uid and e.recipient = partner)
          or (e.sender = partner and e.recipient = uid)
       order by e.id desc
       limit least(greatest(coalesce(p_limit, 50), 1), 200)
    ) t), '[]'::jsonb);
end $$;

-- ===== 电子围栏 =====
-- p_id 为空按 (owner,name) upsert; 传 p_id 只改自己的那行
create or replace function public.upsert_geofence(
  p_id bigint default null, p_name text default null,
  p_lat double precision default null, p_lng double precision default null,
  p_radius double precision default null, p_enabled boolean default true)
returns jsonb language plpgsql security definer set search_path = public as $$
declare uid uuid := auth.uid(); partner uuid; r public.couple_geofences;
begin
  partner := public._feature_partner(uid);
  if p_name is null or length(trim(p_name)) = 0 or length(trim(p_name)) > 64 then
    raise exception 'INVALID_NAME';
  end if;
  if p_lat is null or p_lat not between -90 and 90
     or p_lng is null or p_lng not between -180 and 180
     or p_radius is null or p_radius not between 10 and 100000 then
    raise exception 'INVALID_GEOFENCE';
  end if;
  if p_id is not null then
    if exists (select 1 from public.couple_geofences
                where owner = uid and name = trim(p_name) and id <> p_id) then
      raise exception 'GEOFENCE_NAME_TAKEN';
    end if;
    update public.couple_geofences
       set name = trim(p_name), lat = p_lat, lng = p_lng,
           radius = p_radius, enabled = coalesce(p_enabled, true),
           updated_at = now()
     where id = p_id and owner = uid
     returning * into r;
    if r.id is null then raise exception 'GEOFENCE_NOT_FOUND'; end if;
  else
    if not exists (select 1 from public.couple_geofences
                    where owner = uid and name = trim(p_name))
       and (select count(*) from public.couple_geofences where owner = uid) >= 50 then
      raise exception 'GEOFENCE_LIMIT';
    end if;
    insert into public.couple_geofences(owner, name, lat, lng, radius, enabled)
    values (uid, trim(p_name), p_lat, p_lng, p_radius, coalesce(p_enabled, true))
    on conflict (owner, name) do update
      set lat = excluded.lat, lng = excluded.lng, radius = excluded.radius,
          enabled = excluded.enabled, updated_at = now()
    returning * into r;
  end if;
  return jsonb_build_object('ok', true, 'id', r.id, 'owner', r.owner,
    'name', r.name, 'lat', r.lat, 'lng', r.lng, 'radius', r.radius,
    'enabled', r.enabled, 'mine', true,
    'created_at', r.created_at, 'updated_at', r.updated_at);
end $$;

-- 双方的围栏都返回 (mine 标自己建的), 对方建的只能看不能删
create or replace function public.list_geofences()
returns jsonb language plpgsql security definer set search_path = public as $$
declare uid uuid := auth.uid(); partner uuid;
begin
  partner := public._feature_partner(uid);
  return coalesce((
    select jsonb_agg(row_to_json(t) order by t.mine desc, t.id) from (
      select g.id, g.owner, g.name, g.lat, g.lng, g.radius, g.enabled,
             g.created_at, g.updated_at, (g.owner = uid) as mine
        from public.couple_geofences g
       where g.owner in (uid, partner)
    ) t), '[]'::jsonb);
end $$;

create or replace function public.delete_geofence(p_id bigint)
returns jsonb language plpgsql security definer set search_path = public as $$
declare uid uuid := auth.uid(); partner uuid; n int;
begin
  partner := public._feature_partner(uid);
  delete from public.couple_geofences where id = p_id and owner = uid;
  get diagnostics n = row_count;
  return jsonb_build_object('ok', n > 0, 'deleted', n > 0);
end $$;

-- ===== 远程命令 =====
create or replace function public.send_command(
  p_command text, p_payload jsonb default '{}'::jsonb)
returns jsonb language plpgsql security definer set search_path = public as $$
declare uid uuid := auth.uid(); partner uuid; new_id bigint; consent_key text;
begin
  partner := public._feature_partner(uid);
  if p_command is null
     or p_command not in ('lock','screenshot','speak','emoji_bomb','voice') then
    raise exception 'INVALID_COMMAND';
  end if;
  if p_payload is not null and jsonb_typeof(p_payload) <> 'object' then
    raise exception 'PAYLOAD_FORMAT';
  end if;
  if pg_column_size(coalesce(p_payload, '{}'::jsonb)) > 524288 then
    raise exception 'PAYLOAD_TOO_LARGE';
  end if;
  if p_command = 'speak'
     and length(coalesce(p_payload->>'text', '')) > 500 then
    raise exception 'PAYLOAD_TOO_LARGE';
  end if;
  -- 敏感命令: 双方 consent 对应开关都开才放行
  consent_key := case p_command
                   when 'lock' then '远程锁屏'
                   when 'screenshot' then '实时截屏'
                   when 'voice' then '录音播报'
                   else null end;
  if consent_key is not null
     and not ((public._consent_enabled(uid, consent_key)
               or (p_command = 'voice' and public._consent_enabled(uid, '语音播报')))
              and (public._consent_enabled(partner, consent_key)
               or (p_command = 'voice' and public._consent_enabled(partner, '语音播报')))) then
    raise exception 'CONSENT_REQUIRED';
  end if;
  if (select count(*) from public.couple_commands
       where sender = uid and created_at > now() - interval '1 minute') >= 30 then
    raise exception 'RATE_LIMITED';
  end if;
  insert into public.couple_commands(sender, recipient, command, payload)
  values (uid, partner, p_command, coalesce(p_payload, '{}'::jsonb))
  returning id into new_id;
  return jsonb_build_object('ok', true, 'id', new_id, 'status', 'pending');
end $$;

-- 只有收件人能 ack; 已 ack/failed 的重复 ack 幂等返回当前状态
create or replace function public.ack_command(
  p_id bigint, p_status text default 'acked',
  p_payload jsonb default '{}'::jsonb)
returns jsonb language plpgsql security definer set search_path = public as $$
declare uid uuid := auth.uid(); partner uuid; r public.couple_commands;
begin
  partner := public._feature_partner(uid);
  if coalesce(p_status, 'acked') not in ('acked','failed') then
    raise exception 'INVALID_STATUS';
  end if;
  if p_payload is not null and jsonb_typeof(p_payload) <> 'object' then
    raise exception 'PAYLOAD_FORMAT';
  end if;
  if pg_column_size(coalesce(p_payload, '{}'::jsonb)) > 524288 then
    raise exception 'PAYLOAD_TOO_LARGE';
  end if;
  update public.couple_commands
     set status = coalesce(p_status, 'acked'), ack_at = now(),
         payload = payload || jsonb_build_object('_ack', coalesce(p_payload, '{}'::jsonb))
   where id = p_id and recipient = uid and sender = partner
     and status = 'pending'
   returning * into r;
  if r.id is null then
    select * into r from public.couple_commands
     where id = p_id and recipient = uid and sender = partner;
    if r.id is null then raise exception 'COMMAND_NOT_FOUND'; end if;
  end if;
  return jsonb_build_object('ok', true, 'id', r.id, 'command', r.command,
    'status', r.status, 'ack_at', r.ack_at);
end $$;

create or replace function public.list_commands(p_limit int default 50)
returns jsonb language plpgsql security definer set search_path = public as $$
declare uid uuid := auth.uid(); partner uuid;
begin
  partner := public._feature_partner(uid);
  return coalesce((
    select jsonb_agg(row_to_json(t) order by t.id desc) from (
      select c.id, c.sender, c.recipient, c.command, c.status, c.payload,
             c.created_at, c.ack_at, (c.sender = uid) as mine
        from public.couple_commands c
       where (c.sender = uid and c.recipient = partner)
          or (c.sender = partner and c.recipient = uid)
       order by c.id desc
       limit least(greatest(coalesce(p_limit, 50), 1), 200)
    ) t), '[]'::jsonb);
end $$;

-- ===== 后台只读审计 (admin.html 用, 仅 admins 表邮箱) =====
create or replace function public.admin_feature_overview()
returns jsonb language plpgsql security definer set search_path = public as $$
begin
  if auth.uid() is null then raise exception 'NOT_LOGGED_IN'; end if;
  if not public._is_admin() then raise exception 'NOT_ADMIN'; end if;
  return jsonb_build_object(
    'days', 7,
    'eventsTotal', (select count(*) from public.couple_feature_events
                     where created_at >= now() - interval '7 days'),
    'eventsByKind', coalesce((
      select jsonb_agg(row_to_json(t) order by t.n desc) from (
        select kind, count(*) as n from public.couple_feature_events
         where created_at >= now() - interval '7 days'
         group by kind order by n desc limit 20) t), '[]'::jsonb),
    'commandsTotal', (select count(*) from public.couple_commands
                       where created_at >= now() - interval '7 days'),
    'commandsByCommand', coalesce((
      select jsonb_agg(row_to_json(t) order by t.n desc) from (
        select command, count(*) as n from public.couple_commands
         where created_at >= now() - interval '7 days'
         group by command order by n desc) t), '[]'::jsonb),
    'commandsByStatus', coalesce((
      select jsonb_agg(row_to_json(t) order by t.n desc) from (
        select status, count(*) as n from public.couple_commands
         where created_at >= now() - interval '7 days'
         group by status order by n desc) t), '[]'::jsonb),
    'geofencesTotal', (select count(*) from public.couple_geofences),
    'geofencesEnabled', (select count(*) from public.couple_geofences
                          where enabled),
    'activeUsers', (select count(distinct sender) from (
                      select sender from public.couple_feature_events
                       where created_at >= now() - interval '7 days'
                      union
                      select sender from public.couple_commands
                       where created_at >= now() - interval '7 days') s));
end $$;

revoke all on function public.log_feature_event(text, jsonb) from public, anon;
revoke all on function public.list_feature_events(int) from public, anon;
revoke all on function public.upsert_geofence(bigint, text, double precision, double precision, double precision, boolean) from public, anon;
revoke all on function public.list_geofences() from public, anon;
revoke all on function public.delete_geofence(bigint) from public, anon;
revoke all on function public.send_command(text, jsonb) from public, anon;
revoke all on function public.ack_command(bigint, text, jsonb) from public, anon;
revoke all on function public.list_commands(int) from public, anon;
revoke all on function public.admin_feature_overview() from public, anon;
grant execute on function public.log_feature_event(text, jsonb) to authenticated;
grant execute on function public.list_feature_events(int) to authenticated;
grant execute on function public.upsert_geofence(bigint, text, double precision, double precision, double precision, boolean) to authenticated;
grant execute on function public.list_geofences() to authenticated;
grant execute on function public.delete_geofence(bigint) to authenticated;
grant execute on function public.send_command(text, jsonb) to authenticated;
grant execute on function public.ack_command(bigint, text, jsonb) to authenticated;
grant execute on function public.list_commands(int) to authenticated;
grant execute on function public.admin_feature_overview() to authenticated;
