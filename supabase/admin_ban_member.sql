-- Aimely 后台: 封禁账号 + 直送会员 + 申诉 (Supabase SQL Editor 执行一次)
-- 前置: 已执行 server_ledger.sql / admin_dashboard.sql / redeem_codes.sql
-- 说明:
-- 1) 封禁后服务端 RPC 全部拒绝 (ACCOUNT_BANNED), App 显示封禁页+申诉入口;
--    申诉提交不受封禁限制。本地已缓存数据与公开 MQTT 同步无法由服务端切断,
--    新版 App 封禁页会停同步; 旧版 App 界面不拦但积分/会员/绑定等服务端功能已拦。
-- 2) 直送会员: 已绑定直接开通/顺延到情侣码 (双人生效);
--    还没绑定先存待生效, 绑定成功后自动开通, 不用教用户输兑换码。
-- 3) 本文件同时重定义 admin_users/admin_stats (超集) 与各用户 RPC (加封禁校验),
--    含中文任务 ID 版 claim_task, 执行后无需再单独跑 admin_tasks.sql 的 claim_task 部分。

create table if not exists public.couple_members (
  couple_code text primary key,
  plan text not null,
  member_until timestamptz not null,
  updated_at timestamptz not null default now()
);
alter table public.couple_members enable row level security;

create table if not exists public.account_bans (
  user_id uuid primary key references auth.users(id) on delete cascade,
  email text,
  reason text not null default '',
  banned_by text,
  banned_at timestamptz not null default now(),
  unbanned_at timestamptz,
  unbanned_by text
);
create table if not exists public.ban_appeals (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users(id) on delete cascade,
  email text,
  contact text not null default '',
  content text not null,
  status text not null default 'pending' check (status in ('pending','approved','rejected')),
  review_note text not null default '',
  reviewed_by text,
  created_at timestamptz not null default now(),
  reviewed_at timestamptz
);
create index if not exists ban_appeals_status_idx on public.ban_appeals(status, created_at desc);
create index if not exists ban_appeals_user_idx on public.ban_appeals(user_id, created_at desc);
-- 直送会员记录兼待生效队列: applied_at 为空 = 还没绑定, 绑定后自动开通
create table if not exists public.direct_member_grants (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users(id) on delete cascade,
  email text,
  plan text not null check (plan in ('month','quarter','year')),
  days int not null check (days > 0),
  note text not null default '',
  granted_by text,
  granted_at timestamptz not null default now(),
  applied_at timestamptz,
  applied_couple_code text
);
create index if not exists direct_grants_pending_idx
  on public.direct_member_grants(user_id) where applied_at is null;
alter table public.account_bans enable row level security;
alter table public.ban_appeals enable row level security;
alter table public.direct_member_grants enable row level security;
-- 无 policy = 客户端不能直接读写, 只能走下方 security definer RPC

create or replace function public._is_banned(p_user uuid) returns boolean
language sql security definer set search_path = public as $$
  select exists (select 1 from public.account_bans
                 where user_id = p_user and unbanned_at is null)
$$;
create or replace function public._assert_not_banned() returns void
language plpgsql security definer set search_path = public as $$
begin
  if auth.uid() is not null and public._is_banned(auth.uid()) then
    raise exception 'ACCOUNT_BANNED';
  end if;
end $$;
-- 已绑定的情侣码 (自己生成的码被对方绑, 或自己绑了对方的码); 未绑定返回 null
create or replace function public._bound_couple_code(p_user uuid) returns text
language sql security definer set search_path = public as $$
  select code from public.pair_codes
  where bound_user_id is not null and (user_id = p_user or bound_user_id = p_user)
  limit 1
$$;
-- 给情侣码开通/顺延会员天数, 套餐名保留更高档 (年卡不被月卡赠送降档)
create or replace function public._grant_member_days(p_code text, p_plan text, p_days int)
returns timestamptz language plpgsql security definer set search_path = public as $$
declare until timestamptz;
begin
  insert into public.couple_members(couple_code, plan, member_until)
  values (p_code, p_plan, now() + make_interval(days => p_days))
  on conflict (couple_code) do update
    set plan = case
          when public.couple_members.member_until <= now() then excluded.plan
          when (case public.couple_members.plan when 'year' then 3 when 'quarter' then 2 else 1 end)
             >= (case excluded.plan when 'year' then 3 when 'quarter' then 2 else 1 end)
          then public.couple_members.plan else excluded.plan end,
        member_until = greatest(public.couple_members.member_until, now())
                       + make_interval(days => p_days),
        updated_at = now()
  returning member_until into until;
  return until;
end $$;
-- 把某用户待生效的直送会员全部开通到情侣码, 返回最新到期时间 (无待生效返回现有到期)
create or replace function public._apply_pending_grants(p_user uuid, p_code text)
returns timestamptz language plpgsql security definer set search_path = public as $$
declare g record; until timestamptz;
begin
  if p_code is null then return null; end if;
  for g in select * from public.direct_member_grants
           where user_id = p_user and applied_at is null order by granted_at loop
    until := public._grant_member_days(p_code, g.plan, g.days);
    update public.direct_member_grants
      set applied_at = now(), applied_couple_code = p_code where id = g.id;
  end loop;
  if until is null then
    select member_until into until from public.couple_members where couple_code = p_code;
  end if;
  return until;
end $$;
revoke all on function public._is_banned(uuid) from public, anon, authenticated;
revoke all on function public._assert_not_banned() from public, anon, authenticated;
revoke all on function public._bound_couple_code(uuid) from public, anon, authenticated;
revoke all on function public._grant_member_days(text,text,int) from public, anon, authenticated;
revoke all on function public._apply_pending_grants(uuid,text) from public, anon, authenticated;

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

-- ===== App 端: 查自己账号状态 / 提交申诉 (封禁中也能调) =====
create or replace function public.get_my_account_status()
returns jsonb language plpgsql security definer set search_path = public as $$
declare uid uuid := auth.uid(); b public.account_bans; a public.ban_appeals;
begin
  if uid is null then raise exception 'NOT_LOGGED_IN'; end if;
  select * into b from public.account_bans where user_id = uid and unbanned_at is null;
  -- 存量封禁自愈: 修复前封的号还没解绑, 本人查状态时顺手解除
  if b.user_id is not null then perform public._ban_unbind_partner(uid); end if;
  select * into a from public.ban_appeals where user_id = uid order by created_at desc limit 1;
  return jsonb_build_object(
    'banned', b.user_id is not null,
    'reason', coalesce(b.reason, ''),
    'bannedAt', b.banned_at,
    'appeal', case when a.id is null then null else jsonb_build_object(
      'status', a.status, 'content', a.content, 'contact', a.contact,
      'reviewNote', a.review_note, 'createdAt', a.created_at,
      'reviewedAt', a.reviewed_at) end,
    'pendingGrantDays', coalesce((select sum(days) from public.direct_member_grants
                                   where user_id = uid and applied_at is null), 0));
end $$;

create or replace function public.submit_ban_appeal(p_content text, p_contact text default '')
returns jsonb language plpgsql security definer set search_path = public as $$
declare uid uuid := auth.uid(); em text; new_id uuid;
begin
  if uid is null then raise exception 'NOT_LOGGED_IN'; end if;
  if not public._is_banned(uid) then raise exception 'NOT_BANNED'; end if;
  if char_length(trim(coalesce(p_content,''))) < 5
     or char_length(trim(coalesce(p_content,''))) > 500 then
    raise exception 'APPEAL_CONTENT_LENGTH';
  end if;
  if char_length(coalesce(p_contact,'')) > 100 then raise exception 'APPEAL_CONTACT_LENGTH'; end if;
  if exists (select 1 from public.ban_appeals where user_id = uid and status = 'pending') then
    raise exception 'APPEAL_PENDING';
  end if;
  -- 防刷限频 (2026-12-24): 驳回后 1 小时内不能立刻重提 (补充说明再来),
  -- 7 天内最多提交 5 次, 防申诉轰炸后台
  if exists (select 1 from public.ban_appeals
             where user_id = uid and status = 'rejected'
               and reviewed_at > now() - interval '1 hour') then
    raise exception 'APPEAL_TOO_SOON';
  end if;
  if (select count(*) from public.ban_appeals
      where user_id = uid and created_at > now() - interval '7 days') >= 5 then
    raise exception 'APPEAL_LIMIT';
  end if;
  select email into em from auth.users where id = uid;
  insert into public.ban_appeals(user_id, email, contact, content)
  values (uid, em, trim(coalesce(p_contact,'')), trim(p_content))
  returning id into new_id;
  return jsonb_build_object('ok', true, 'id', new_id, 'status', 'pending');
end $$;

-- ===== 后台: 封禁 / 解封 / 直送会员 / 申诉处理 (仅 admins) =====
create or replace function public._admin_target_user(p_email text)
returns auth.users language plpgsql security definer set search_path = public as $$
declare u auth.users;
begin
  select * into u from auth.users where lower(email) = lower(trim(coalesce(p_email,''))) limit 1;
  if u.id is null then raise exception 'USER_NOT_FOUND'; end if;
  return u;
end $$;
revoke all on function public._admin_target_user(text) from public, anon, authenticated;

create or replace function public.admin_ban_user(p_email text, p_reason text default '')
returns jsonb language plpgsql security definer set search_path = public as $$
declare u auth.users; admin_em text; unb jsonb;
begin
  if not public._is_admin() then raise exception 'NOT_ADMIN'; end if;
  u := public._admin_target_user(p_email);
  if exists (select 1 from public.admins where lower(email) = lower(u.email)) then
    raise exception 'CANNOT_BAN_ADMIN';
  end if;
  select email into admin_em from auth.users where id = auth.uid();
  insert into public.account_bans(user_id, email, reason, banned_by, banned_at, unbanned_at, unbanned_by)
  values (u.id, u.email, left(trim(coalesce(p_reason,'')), 200), admin_em, now(), null, null)
  on conflict (user_id) do update
    set email = excluded.email, reason = excluded.reason,
        banned_by = excluded.banned_by, banned_at = now(),
        unbanned_at = null, unbanned_by = null;
  -- 封禁即解绑: 另一方同步变未绑定, 解封不自动恢复关系
  unb := public._ban_unbind_partner(u.id);
  return jsonb_build_object('ok', true, 'email', u.email, 'banned', true,
                            'unbound', unb->'unbound', 'coupleCode', unb->'coupleCode',
                            'reason', left(trim(coalesce(p_reason,'')), 200));
end $$;

create or replace function public.admin_unban_user(p_email text)
returns jsonb language plpgsql security definer set search_path = public as $$
declare u auth.users; admin_em text; n int;
begin
  if not public._is_admin() then raise exception 'NOT_ADMIN'; end if;
  u := public._admin_target_user(p_email);
  select email into admin_em from auth.users where id = auth.uid();
  update public.account_bans set unbanned_at = now(), unbanned_by = admin_em
    where user_id = u.id and unbanned_at is null;
  get diagnostics n = row_count;
  -- 直接解封时把待处理申诉一并结掉, 后台不用再点一遍
  update public.ban_appeals
    set status = 'approved', reviewed_at = now(), reviewed_by = admin_em,
        review_note = case when review_note = '' then '管理员已解封' else review_note end
    where user_id = u.id and status = 'pending';
  return jsonb_build_object('ok', true, 'email', u.email, 'banned', false, 'wasBanned', n > 0);
end $$;

-- 直送会员: 已绑定立即开通/顺延 (双人生效); 未绑定存待生效, 绑定后自动开通
create or replace function public.admin_grant_member(
  p_email text, p_plan text, p_days int, p_note text default '')
returns jsonb language plpgsql security definer set search_path = public as $$
declare u auth.users; admin_em text; code text; until timestamptz; nick text;
begin
  if not public._is_admin() then raise exception 'NOT_ADMIN'; end if;
  if p_plan not in ('month','quarter','year') then raise exception 'PLAN_INVALID'; end if;
  if p_days is null or p_days < 1 or p_days > 99999 then raise exception 'DAYS_RANGE'; end if;
  u := public._admin_target_user(p_email);
  select email into admin_em from auth.users where id = auth.uid();
  select nickname into nick from public.profiles where user_id = u.id;
  insert into public.direct_member_grants(user_id, email, plan, days, note, granted_by)
  values (u.id, u.email, p_plan, p_days, left(trim(coalesce(p_note,'')), 200), admin_em);
  code := public._bound_couple_code(u.id);
  if code is not null then
    until := public._apply_pending_grants(u.id, code);
  end if;
  return jsonb_build_object(
    'ok', true, 'email', u.email, 'nickname', coalesce(nick,''),
    'plan', p_plan, 'days', p_days,
    'applied', code is not null, 'coupleCode', code, 'memberUntil', until,
    'banned', public._is_banned(u.id),
    'pendingDays', coalesce((select sum(days) from public.direct_member_grants
                              where user_id = u.id and applied_at is null), 0));
end $$;

create or replace function public.admin_list_appeals(p_limit int default 100)
returns jsonb language plpgsql security definer set search_path = public as $$
begin
  if not public._is_admin() then raise exception 'NOT_ADMIN'; end if;
  return coalesce((select jsonb_agg(row_to_json(t)) from (
    select a.id, a.email, a.contact, a.content, a.status, a.review_note,
           a.created_at, a.reviewed_at, p.nickname,
           public._is_banned(a.user_id) as banned
    from public.ban_appeals a
    left join public.profiles p on p.user_id = a.user_id
    order by (a.status = 'pending') desc, a.created_at desc
    limit least(coalesce(p_limit,100), 500)) t), '[]'::jsonb);
end $$;

-- p_action: approve=通过申诉并解封 / reject=驳回 (保持封禁, 可填理由给用户看)
create or replace function public.admin_review_appeal(p_id uuid, p_action text, p_note text default '')
returns jsonb language plpgsql security definer set search_path = public as $$
declare a public.ban_appeals; admin_em text;
begin
  if not public._is_admin() then raise exception 'NOT_ADMIN'; end if;
  if p_action not in ('approve','reject') then raise exception 'ACTION_INVALID'; end if;
  select * into a from public.ban_appeals where id = p_id for update;
  if a.id is null then raise exception 'APPEAL_NOT_FOUND'; end if;
  if a.status <> 'pending' then raise exception 'APPEAL_REVIEWED'; end if;
  select email into admin_em from auth.users where id = auth.uid();
  update public.ban_appeals
    set status = case when p_action = 'approve' then 'approved' else 'rejected' end,
        review_note = left(trim(coalesce(p_note,'')), 200),
        reviewed_by = admin_em, reviewed_at = now()
    where id = p_id;
  if p_action = 'approve' then
    update public.account_bans set unbanned_at = now(), unbanned_by = admin_em
      where user_id = a.user_id and unbanned_at is null;
  end if;
  return jsonb_build_object('ok', true, 'email', a.email,
    'status', case when p_action = 'approve' then 'approved' else 'rejected' end,
    'banned', public._is_banned(a.user_id));
end $$;

-- 后台用户列表超集: 含只注册没填资料的账号 + 封禁/会员/待生效状态, 后台可直接操作
create or replace function public.admin_users(p_limit int default 100) returns jsonb
language plpgsql security definer set search_path = public as $$
begin
  if not public._is_admin() then raise exception 'NOT_ADMIN'; end if;
  return coalesce((select jsonb_agg(row_to_json(t)) from (
    select u.id as user_id, u.email, p.nickname, p.gender, p.birthday, p.city,
      p.signature, p.invite_code, u.created_at, a.points,
      (b.user_id is not null) as banned, coalesce(b.reason,'') as ban_reason, b.banned_at,
      pc.code as couple_code, (pc.bound_user_id is not null) as bound,
      m.plan as member_plan, m.member_until,
      coalesce((select sum(days) from public.direct_member_grants g
                where g.user_id = u.id and g.applied_at is null), 0) as pending_grant_days
    from auth.users u
    left join public.profiles p on p.user_id = u.id
    left join public.user_assets a on a.user_id = u.id
    left join public.account_bans b on b.user_id = u.id and b.unbanned_at is null
    left join lateral (
      select code, bound_user_id from public.pair_codes
      where user_id = u.id or bound_user_id = u.id
      order by (bound_user_id is not null) desc limit 1) pc on true
    left join public.couple_members m on m.couple_code = pc.code
    order by u.created_at desc limit least(coalesce(p_limit,100), 500)) t), '[]'::jsonb);
end $$;

create or replace function public.admin_stats() returns jsonb
language plpgsql security definer set search_path = public as $$
begin
  if not public._is_admin() then raise exception 'NOT_ADMIN'; end if;
  return jsonb_build_object(
    'users', (select count(*) from auth.users),
    'profiles', (select count(*) from public.profiles),
    'boundPairs', (select count(*) from public.pair_codes where bound_user_id is not null),
    'downloads', (select count(*) from public.download_events),
    'members', (select count(*) from public.couple_members where member_until > now()),
    'expiring7', (select count(*) from public.couple_members
                   where member_until > now() and member_until <= now() + interval '7 days'),
    'codesUnused', (select count(*) from public.redeem_codes
                     where used_at is null and (expires_at is null or expires_at > now())),
    'codesUsed', (select count(*) from public.redeem_codes where used_at is not null),
    'pendingPhotos', (select count(*) from public.photo_review where status='pending'),
    'invitesUsed', (select count(*) from public.profiles where invited_by is not null),
    'banned', (select count(*) from public.account_bans where unbanned_at is null),
    'pendingAppeals', (select count(*) from public.ban_appeals where status='pending'),
    'todayUsers', (select count(*) from auth.users where created_at::date = current_date)
  );
end $$;

grant execute on function public.get_my_account_status() to authenticated;
grant execute on function public.submit_ban_appeal(text,text) to authenticated;
grant execute on function public.admin_ban_user(text,text) to authenticated;
grant execute on function public.admin_unban_user(text) to authenticated;
grant execute on function public.admin_grant_member(text,text,int,text) to authenticated;
grant execute on function public.admin_list_appeals(int) to authenticated;
grant execute on function public.admin_review_appeal(uuid,text,text) to authenticated;
grant execute on function public.admin_users(int) to authenticated;
grant execute on function public.admin_stats() to authenticated;

-- ===== 用户 RPC 加封禁校验 (以下为原函数体 + _assert_not_banned) =====
create or replace function public.register_pair_code(p_code text)
returns jsonb language plpgsql security definer set search_path = public as $$
declare uid uuid := auth.uid(); cur public.pair_codes;
begin
  if uid is null then raise exception 'NOT_LOGGED_IN'; end if;
  perform public._assert_not_banned();
  if p_code !~ '^[0-9]{6}$' then raise exception 'CODE_FORMAT'; end if;
  select * into cur from public.pair_codes where user_id = uid;
  if cur.code is not null and cur.bound_user_id is not null then
    raise exception 'ALREADY_BOUND';
  end if;
  if exists (select 1 from public.pair_codes where code = p_code and user_id <> uid) then
    raise exception 'CODE_TAKEN';
  end if;
  if cur.code is not null and cur.code <> p_code then
    delete from public.pair_codes where user_id = uid;
  end if;
  insert into public.pair_codes(code, user_id) values (p_code, uid)
    on conflict (code) do update
      set updated_at = now(), created_at = now();
  perform public._assets(uid);
  return jsonb_build_object('ok', true, 'code', p_code);
end $$;

create or replace function public.bind_pair_code(p_code text)
returns jsonb language plpgsql security definer set search_path = public as $$
declare uid uuid := auth.uid(); target public.pair_codes;
begin
  if uid is null then raise exception 'NOT_LOGGED_IN'; end if;
  perform public._assert_not_banned();
  select * into target from public.pair_codes where code = p_code for update;
  if target.code is null then raise exception 'CODE_NOT_FOUND'; end if;
  if target.bound_user_id is null
     and target.created_at < now() - interval '24 hours' then
    delete from public.pair_codes where code = p_code;
    raise exception 'CODE_EXPIRED';
  end if;
  if target.user_id = uid then raise exception 'CODE_IS_MINE'; end if;
  if public._is_banned(target.user_id) then raise exception 'ACCOUNT_BANNED'; end if;
  if target.bound_user_id is not null and target.bound_user_id <> uid then
    raise exception 'ALREADY_BOUND';
  end if;
  if exists (select 1 from public.pair_codes
             where (user_id = uid and bound_user_id is not null)
                or bound_user_id = uid) then
    raise exception 'ALREADY_BOUND';
  end if;
  update public.pair_codes set bound_user_id = uid, updated_at = now()
    where code = p_code;
  -- 绑定成功: 双方待生效的直送会员自动开通到情侣码
  perform public._apply_pending_grants(uid, p_code);
  perform public._apply_pending_grants(target.user_id, p_code);
  return jsonb_build_object('ok', true, 'code', p_code);
end $$;

create or replace function public.unbind_pair_code()
returns jsonb language plpgsql security definer set search_path = public as $$
declare uid uuid := auth.uid();
begin
  if uid is null then raise exception 'NOT_LOGGED_IN'; end if;
  perform public._assert_not_banned();
  update public.pair_codes set bound_user_id = null, updated_at = now()
    where user_id = uid or bound_user_id = uid;
  return jsonb_build_object('ok', true);
end $$;

create or replace function public.get_my_assets()
returns jsonb language plpgsql security definer set search_path = public as $$
declare uid uuid := auth.uid(); a public.user_assets; m record; bound_code text;
begin
  if uid is null then raise exception 'NOT_LOGGED_IN'; end if;
  perform public._assert_not_banned();
  a := public._assets(uid);
  -- 已绑定但有待生效直送会员 (如赠送时还没绑、之后绑的): 顺手开通
  -- 变量不能叫 code: 与 pair_codes.code 列名冲突会报 ambiguous, 资产同步全挂
  bound_code := public._bound_couple_code(uid);
  if bound_code is not null then
    perform public._apply_pending_grants(uid, bound_code);
  end if;
  select plan, member_until into m from public.couple_members
    where couple_code in (select pc.code from public.pair_codes pc
                          where pc.user_id = uid or pc.bound_user_id = uid)
    order by member_until desc limit 1;
  return jsonb_build_object('points', a.points, 'makeupCards', a.makeup_cards,
    'lotteryTickets', a.lottery_tickets,
    'memberPlan', coalesce(m.plan, ''), 'memberUntil', m.member_until);
end $$;

create or replace function public.server_checkin(p_couple_code text)
returns jsonb language plpgsql security definer set search_path = public as $$
declare uid uuid := auth.uid(); d date := (now() at time zone 'Asia/Shanghai')::date;
  inserted int; bal int; is_member boolean;
begin
  if uid is null then raise exception 'NOT_LOGGED_IN'; end if;
  perform public._assert_not_banned();
  insert into public.server_checkins(user_id, day, couple_code)
    values (uid, d, p_couple_code) on conflict do nothing;
  get diagnostics inserted = row_count;
  if inserted = 0 then
    return jsonb_build_object('ok', true, 'already', true,
      'points', (public._assets(uid)).points);
  end if;
  select exists (select 1 from public.couple_members
                 where couple_code = p_couple_code and member_until > now())
    into is_member;
  bal := public._ledger(uid, case when is_member then 10 else 5 end,
                        'checkin', 'checkin-' || d::text);
  if (select count(distinct user_id) from public.server_checkins
      where couple_code = p_couple_code and day = d) >= 2 then
    -- 齐签奖励两个人各一份 (旧版只给后签的人, 先签的人永远拿不到)
    bal := public._ledger(uid, case when is_member then 20 else 10 end,
                          'checkin-both', 'checkin-both-' || d::text);
    perform public._ledger(sc.user_id,
                           case when is_member then 20 else 10 end,
                           'checkin-both', 'checkin-both-' || d::text)
      from public.server_checkins sc
     where sc.couple_code = p_couple_code and sc.day = d
       and sc.user_id <> uid;
  end if;
  return jsonb_build_object('ok', true, 'already', false, 'points', bal);
end $$;

create or replace function public.claim_task(p_task text, p_reward int)
returns jsonb language plpgsql security definer set search_path = public as $$
declare uid uuid := auth.uid(); bal int;
begin
  if uid is null then raise exception 'NOT_LOGGED_IN'; end if;
  perform public._assert_not_banned();
  if p_reward not in (5,10,20,30,50) then raise exception 'REWARD_INVALID'; end if;
  if p_task is null or char_length(p_task) < 3 or char_length(p_task) > 100
     or p_task ~ '[[:space:][:cntrl:]]' then raise exception 'TASK_INVALID'; end if;
  bal := public._ledger(uid, p_reward, 'task', 'task-' || p_task);
  return jsonb_build_object('ok', true, 'points', bal);
end $$;

create or replace function public.exchange_item(p_kind text, p_idem text, p_couple_code text)
returns jsonb language plpgsql security definer set search_path = public as $$
declare uid uuid := auth.uid(); a public.user_assets; price int; bal int;
begin
  if uid is null then raise exception 'NOT_LOGGED_IN'; end if;
  perform public._assert_not_banned();
  price := case p_kind when 'lottery' then 30 when 'makeup' then 50
                       when 'month' then 520 else null end; -- 兑换顺序: 抽奖次数30/补签卡50/会员520, 直接抽50
  if price is null then raise exception 'KIND_INVALID'; end if;
  if exists (select 1 from public.points_ledger
             where user_id = uid and idem_key = p_idem) then
    a := public._assets(uid);
    return jsonb_build_object('ok', true, 'already', true, 'points', a.points,
      'makeupCards', a.makeup_cards, 'lotteryTickets', a.lottery_tickets);
  end if;
  bal := public._ledger(uid, -price, 'exchange-' || p_kind, p_idem);
  if p_kind = 'lottery' then
    update public.user_assets set lottery_tickets = lottery_tickets + 1 where user_id = uid;
  elsif p_kind = 'makeup' then
    update public.user_assets set makeup_cards = makeup_cards + 1 where user_id = uid;
  elsif p_kind = 'month' then
    insert into public.couple_members(couple_code, plan, member_until)
      values (p_couple_code, 'month', now() + interval '30 days')
      on conflict (couple_code) do update
        set plan = 'month',
            member_until = greatest(public.couple_members.member_until, now())
                           + interval '30 days';
  end if;
  a := public._assets(uid);
  return jsonb_build_object('ok', true, 'points', bal,
    'makeupCards', a.makeup_cards, 'lotteryTickets', a.lottery_tickets);
end $$;

create or replace function public.lottery_draw(p_idem text, p_couple_code text)
returns jsonb language plpgsql security definer set search_path = public as $$
declare uid uuid := auth.uid(); a public.user_assets; roll int; prize int;
  prev jsonb;
begin
  if uid is null then raise exception 'NOT_LOGGED_IN'; end if;
  perform public._assert_not_banned();
  select balance_after into roll from public.points_ledger
    where user_id = uid and idem_key = p_idem;
  if roll is not null then raise exception 'ALREADY_DRAWN'; end if;
  a := public._assets(uid);
  if a.lottery_tickets > 0 then
    update public.user_assets set lottery_tickets = lottery_tickets - 1
      where user_id = uid;
    perform public._ledger(uid, 0, 'lottery-ticket', p_idem);
  else
    perform public._ledger(uid, -50, 'lottery', p_idem);
  end if;
  roll := floor(random() * 100)::int;
  prize := case when roll < 5 then 0 when roll < 20 then 1 when roll < 45 then 2
                when roll < 65 then 3 when roll < 80 then 4 when roll < 83 then 5
                when roll < 90 then 6 else 7 end;
  if prize = 1 then
    update public.user_assets set makeup_cards = makeup_cards + 1 where user_id = uid;
  elsif prize = 6 then
    update public.user_assets set makeup_cards = makeup_cards + 2 where user_id = uid;
  elsif prize in (2,4,7) then
    perform public._ledger(uid, case prize when 2 then 20 when 4 then 50 else 100 end,
                          'lottery-prize', p_idem || '-prize');
  elsif prize in (0,5) then
    insert into public.couple_members(couple_code, plan, member_until)
      values (p_couple_code, 'month',
              now() + (case prize when 0 then interval '1 day' else interval '3 days' end))
      on conflict (couple_code) do update
        set member_until = greatest(public.couple_members.member_until, now())
          + (case prize when 0 then interval '1 day' else interval '3 days' end);
  end if;
  a := public._assets(uid);
  return jsonb_build_object('ok', true, 'prize', prize, 'points', a.points,
    'makeupCards', a.makeup_cards, 'lotteryTickets', a.lottery_tickets);
end $$;

create or replace function public.server_makeup(p_couple_code text)
returns jsonb language plpgsql security definer set search_path = public as $$
declare uid uuid := auth.uid(); d date := (now() at time zone 'Asia/Shanghai')::date - 1;
  a public.user_assets; is_member boolean;
begin
  if uid is null then raise exception 'NOT_LOGGED_IN'; end if;
  perform public._assert_not_banned();
  if exists (select 1 from public.server_checkins where user_id = uid and day = d) then
    return jsonb_build_object('ok', true, 'already', true);
  end if;
  select exists (select 1 from public.couple_members
                 where couple_code = p_couple_code and member_until > now())
    into is_member;
  a := public._assets(uid);
  if not is_member then
    if a.makeup_cards > 0 then
      update public.user_assets set makeup_cards = makeup_cards - 1 where user_id = uid;
    else
      perform public._ledger(uid, -50, 'makeup', 'makeup-' || d::text);
    end if;
  end if;
  insert into public.server_checkins(user_id, day, couple_code)
    values (uid, d, p_couple_code) on conflict do nothing;
  a := public._assets(uid);
  return jsonb_build_object('ok', true, 'points', a.points,
    'makeupCards', a.makeup_cards, 'lotteryTickets', a.lottery_tickets);
end $$;

create or replace function public.sync_profile(p_nickname text, p_gender text, p_birthday text, p_city text, p_signature text)
returns jsonb language plpgsql security definer set search_path = public as $$
declare uid uuid := auth.uid(); em text; code text; r public.profiles;
begin
  if uid is null then raise exception 'NOT_LOGGED_IN'; end if;
  perform public._assert_not_banned();
  select email into em from auth.users where id = uid;
  insert into public.profiles(user_id,email,nickname,gender,birthday,city,signature)
  values (uid,em,p_nickname,p_gender,p_birthday,p_city,p_signature)
  on conflict (user_id) do update set email=excluded.email,nickname=excluded.nickname,
    gender=excluded.gender,birthday=excluded.birthday,city=excluded.city,
    signature=excluded.signature,updated_at=now();
  select * into r from public.profiles where user_id=uid;
  if r.invite_code is null then
    loop
      code := 'AIMELY-' || upper(substr(md5(random()::text||uid::text),1,6));
      begin
        update public.profiles set invite_code=code where user_id=uid; exit;
      exception when unique_violation then end;
    end loop;
    select * into r from public.profiles where user_id=uid;
  end if;
  return jsonb_build_object('inviteCode', r.invite_code, 'invitedBy', r.invited_by);
end $$;

create or replace function public.redeem_invite(p_code text)
returns jsonb language plpgsql security definer set search_path = public as $$
declare uid uuid := auth.uid(); inv public.profiles; me public.profiles;
begin
  if uid is null then raise exception 'NOT_LOGGED_IN'; end if;
  perform public._assert_not_banned();
  select * into me from public.profiles where user_id=uid;
  if me.user_id is null then raise exception 'PROFILE_FIRST'; end if;
  if me.invited_by is not null then raise exception 'ALREADY_INVITED'; end if;
  select * into inv from public.profiles where invite_code = upper(trim(p_code));
  if inv.user_id is null then raise exception 'INVITE_NOT_FOUND'; end if;
  if inv.user_id = uid then raise exception 'INVITE_IS_MINE'; end if;
  if public._is_banned(inv.user_id) then raise exception 'ACCOUNT_BANNED'; end if;
  update public.profiles set invited_by = inv.user_id where user_id = uid;
  perform public._ledger(inv.user_id, 50, 'invite', 'invite-'||uid::text);
  perform public._ledger(uid, 20, 'invited', 'invited-'||uid::text);
  return jsonb_build_object('ok', true);
end $$;

create or replace function public.submit_photo_review(p_id text, p_thumb text, p_caption text)
returns void language plpgsql security definer set search_path = public as $$
begin
  if auth.uid() is null then raise exception 'NOT_LOGGED_IN'; end if;
  perform public._assert_not_banned();
  insert into public.photo_review(id,user_id,thumb_b64,caption)
  values (p_id, auth.uid(), left(p_thumb, 200000), coalesce(p_caption,''))
  on conflict (id) do nothing;
end $$;

grant execute on function public.register_pair_code(text) to authenticated;
grant execute on function public.bind_pair_code(text) to authenticated;
grant execute on function public.unbind_pair_code() to authenticated;
grant execute on function public.get_my_assets() to authenticated;
grant execute on function public.server_checkin(text) to authenticated;
grant execute on function public.claim_task(text,int) to authenticated;
grant execute on function public.exchange_item(text,text,text) to authenticated;
grant execute on function public.lottery_draw(text,text) to authenticated;
grant execute on function public.server_makeup(text) to authenticated;
grant execute on function public.sync_profile(text,text,text,text,text) to authenticated;
grant execute on function public.redeem_invite(text) to authenticated;
grant execute on function public.submit_photo_review(text,text,text) to authenticated;
