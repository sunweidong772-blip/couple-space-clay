-- Aimely 后台: 数据看板 / 邀请码 / 官方任务公告 / 照片审核 (Supabase SQL Editor 执行一次)
-- 管理员邮箱在 admins 表维护; 客户端只能走 RPC, 公告/任务可公开读。

create table if not exists public.admins (email text primary key);
insert into public.admins(email) values ('2991792152@qq.com') on conflict do nothing;

create table if not exists public.profiles (
  user_id uuid primary key references auth.users(id) on delete cascade,
  email text, nickname text, gender text, birthday text, city text, signature text,
  invite_code text unique, invited_by uuid references auth.users(id),
  created_at timestamptz not null default now(), updated_at timestamptz not null default now()
);
create table if not exists public.announcements (
  id uuid primary key default gen_random_uuid(), title text not null, body text not null,
  pinned boolean not null default false, active boolean not null default true,
  created_at timestamptz not null default now()
);
create table if not exists public.official_tasks (
  id text primary key, title text not null, descr text not null default '',
  points int not null default 10, active boolean not null default true,
  starts_at timestamptz, ends_at timestamptz, created_at timestamptz not null default now()
);
create table if not exists public.photo_review (
  id text primary key, user_id uuid references auth.users(id) on delete set null,
  thumb_b64 text, caption text default '', status text not null default 'pending',
  created_at timestamptz not null default now(), reviewed_at timestamptz
);
create table if not exists public.download_events (
  id uuid primary key default gen_random_uuid(), version text, created_at timestamptz not null default now()
);
alter table public.admins enable row level security;
alter table public.profiles enable row level security;
alter table public.announcements enable row level security;
alter table public.official_tasks enable row level security;
alter table public.photo_review enable row level security;
alter table public.download_events enable row level security;
drop policy if exists ann_read on public.announcements;
create policy ann_read on public.announcements for select using (active);
drop policy if exists task_read on public.official_tasks;
create policy task_read on public.official_tasks for select using (active);

create or replace function public._is_admin() returns boolean
language sql security definer set search_path = public as $$
  select exists (select 1 from public.admins a join auth.users u on lower(u.email)=lower(a.email) where u.id = auth.uid())
$$;

-- 登录/保存资料时同步 profiles + 生成邀请码(与配对码分开)
create or replace function public.sync_profile(p_nickname text, p_gender text, p_birthday text, p_city text, p_signature text)
returns jsonb language plpgsql security definer set search_path = public as $$
declare uid uuid := auth.uid(); em text; code text; r public.profiles;
begin
  if uid is null then raise exception 'NOT_LOGGED_IN'; end if;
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

-- 对方下载注册后输入邀请码才到账: 邀请人+50, 被邀请人+20, 每人只能填一次, 不能填自己的
create or replace function public.redeem_invite(p_code text)
returns jsonb language plpgsql security definer set search_path = public as $$
declare uid uuid := auth.uid(); inv public.profiles; me public.profiles;
begin
  if uid is null then raise exception 'NOT_LOGGED_IN'; end if;
  select * into me from public.profiles where user_id=uid;
  if me.user_id is null then raise exception 'PROFILE_FIRST'; end if;
  if me.invited_by is not null then raise exception 'ALREADY_INVITED'; end if;
  select * into inv from public.profiles where invite_code = upper(trim(p_code));
  if inv.user_id is null then raise exception 'INVITE_NOT_FOUND'; end if;
  if inv.user_id = uid then raise exception 'INVITE_IS_MINE'; end if;
  update public.profiles set invited_by = inv.user_id where user_id = uid;
  perform public._ledger(inv.user_id, 50, 'invite', 'invite-'||uid::text);
  perform public._ledger(uid, 20, 'invited', 'invited-'||uid::text);
  return jsonb_build_object('ok', true);
end $$;

create or replace function public.submit_photo_review(p_id text, p_thumb text, p_caption text)
returns void language plpgsql security definer set search_path = public as $$
begin
  if auth.uid() is null then raise exception 'NOT_LOGGED_IN'; end if;
  insert into public.photo_review(id,user_id,thumb_b64,caption)
  values (p_id, auth.uid(), left(p_thumb, 200000), coalesce(p_caption,''))
  on conflict (id) do nothing;
end $$;

create or replace function public.record_download(p_version text)
returns void language sql security definer set search_path = public as $$
  insert into public.download_events(version) values (p_version)
$$;

-- 后台 RPC (仅 admins)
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
    'pendingPhotos', (select count(*) from public.photo_review where status='pending'),
    'invitesUsed', (select count(*) from public.profiles where invited_by is not null),
    'todayUsers', (select count(*) from auth.users where created_at::date = current_date)
  );
end $$;
create or replace function public.admin_users(p_limit int default 100) returns jsonb
language plpgsql security definer set search_path = public as $$
begin
  if not public._is_admin() then raise exception 'NOT_ADMIN'; end if;
  return coalesce((select jsonb_agg(row_to_json(t)) from (
    select p.email,p.nickname,p.gender,p.birthday,p.city,p.signature,p.invite_code,
      p.created_at, a.points from public.profiles p
    left join public.user_assets a on a.user_id=p.user_id
    order by p.created_at desc limit p_limit) t), '[]'::jsonb);
end $$;
create or replace function public.admin_save_announcement(p_id uuid, p_title text, p_body text, p_pinned boolean, p_active boolean)
returns uuid language plpgsql security definer set search_path = public as $$
declare r uuid;
begin
  if not public._is_admin() then raise exception 'NOT_ADMIN'; end if;
  if p_id is null then
    insert into public.announcements(title,body,pinned,active) values (p_title,p_body,p_pinned,p_active) returning id into r;
  else
    update public.announcements set title=p_title,body=p_body,pinned=p_pinned,active=p_active where id=p_id returning id into r;
  end if; return r;
end $$;
create or replace function public.admin_save_task(p_id text, p_title text, p_descr text, p_points int, p_active boolean, p_ends timestamptz)
returns text language plpgsql security definer set search_path = public as $$
declare tid text := nullif(trim(coalesce(p_id, '')), '');
        slug text;
begin
  if not public._is_admin() then raise exception 'NOT_ADMIN'; end if;
  if coalesce(trim(p_title), '') = '' then raise exception 'TITLE_REQUIRED'; end if;
  if tid is null then
    slug := regexp_replace(trim(p_title), '[[:space:]/\\]+', '-', 'g');
    slug := trim(both '-' from left(slug, 24));
    if slug = '' then slug := '官方任务'; end if;
    loop
      tid := '任务-' || slug || '-'
             || to_char(now() at time zone 'Asia/Shanghai', 'YYYYMMDDHH24MISS')
             || '-' || substr(md5(random()::text || clock_timestamp()::text), 1, 6);
      exit when not exists (select 1 from public.official_tasks where id = tid);
    end loop;
  end if;
  insert into public.official_tasks(id,title,descr,points,active,ends_at)
  values (tid,trim(p_title),coalesce(p_descr,''),coalesce(p_points,0),coalesce(p_active,true),p_ends)
  on conflict (id) do update set title=excluded.title,descr=excluded.descr,
    points=excluded.points,active=excluded.active,ends_at=excluded.ends_at;
  return tid;
end $$;

create or replace function public.admin_delete_task(p_id text)
returns boolean language plpgsql security definer set search_path = public as $$
declare n int;
begin
  if not public._is_admin() then raise exception 'NOT_ADMIN'; end if;
  delete from public.official_tasks where id = p_id;
  get diagnostics n = row_count;
  return n > 0;
end $$;
create or replace function public.admin_photo_queue() returns jsonb
language plpgsql security definer set search_path = public as $$
begin
  if not public._is_admin() then raise exception 'NOT_ADMIN'; end if;
  return coalesce((select jsonb_agg(row_to_json(t)) from (
    select id,thumb_b64,caption,status,created_at from public.photo_review
    where status='pending' order by created_at limit 50) t), '[]'::jsonb);
end $$;
create or replace function public.admin_review_photo(p_id text, p_status text) returns void
language plpgsql security definer set search_path = public as $$
begin
  if not public._is_admin() then raise exception 'NOT_ADMIN'; end if;
  update public.photo_review set status=p_status, reviewed_at=now() where id=p_id;
end $$;
create or replace function public.admin_list_content() returns jsonb
language plpgsql security definer set search_path = public as $$
begin
  if not public._is_admin() then raise exception 'NOT_ADMIN'; end if;
  return jsonb_build_object(
    'announcements', coalesce((select jsonb_agg(row_to_json(a) order by a.created_at desc) from public.announcements a),'[]'::jsonb),
    'tasks', coalesce((select jsonb_agg(row_to_json(t) order by t.created_at desc) from public.official_tasks t),'[]'::jsonb));
end $$;

revoke all on function public._is_admin() from public, anon, authenticated;
create or replace function public.get_official() returns jsonb
language sql security definer set search_path = public as $$
  select jsonb_build_object(
    'announcements', coalesce((select jsonb_agg(row_to_json(a) order by a.pinned desc, a.created_at desc) from (select * from public.announcements where active order by pinned desc, created_at desc limit 5) a),'[]'::jsonb),
    'tasks', coalesce((select jsonb_agg(row_to_json(t) order by t.created_at desc) from (select * from public.official_tasks where active and (ends_at is null or ends_at > now()) order by created_at desc limit 10) t),'[]'::jsonb))
$$;
grant select on public.announcements, public.official_tasks to anon, authenticated;
grant execute on function public.get_official() to anon, authenticated;
grant execute on function public.sync_profile(text,text,text,text,text) to authenticated;
grant execute on function public.redeem_invite(text) to authenticated;
grant execute on function public.submit_photo_review(text,text,text) to authenticated;
grant execute on function public.record_download(text) to anon, authenticated;
grant execute on function public.admin_stats() to authenticated;
grant execute on function public.admin_users(int) to authenticated;
grant execute on function public.admin_save_announcement(uuid,text,text,boolean,boolean) to authenticated;
grant execute on function public.admin_save_task(text,text,text,int,boolean,timestamptz) to authenticated;
grant execute on function public.admin_delete_task(text) to authenticated;
grant execute on function public.admin_photo_queue() to authenticated;
grant execute on function public.admin_review_photo(text,text) to authenticated;
grant execute on function public.admin_list_content() to authenticated;

insert into public.announcements(title,body,pinned) values
('欢迎来到 Aimely','基础功能免费，365天双人打卡攒520积分，积分能兑换 Aimely Plus。有问题加官方QQ群 1109731425。',true)
on conflict do nothing;
insert into public.official_tasks(id,title,descr,points) values
('official-welcome','完善个人资料','在账号与登录填昵称、生日、城市后领取',20)
on conflict (id) do nothing;

insert into public.official_tasks(id,title,descr,points) values
('official-douyin','发抖音晒 Aimely','截图软件发抖音保留24小时不删除，联系客服审核后赠送一个月会员',0)
on conflict (id) do nothing;
