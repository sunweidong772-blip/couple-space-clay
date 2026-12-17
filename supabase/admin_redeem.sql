-- Aimely 后台: 兑换码批量生成/使用情况 + 会员到期列表 (Supabase SQL Editor 执行一次, 需先执行 admin_dashboard.sql)

-- 批量生成兑换码: 返回新生成的码数组。p_expires_days 为 null 表示码本身不过期。
create or replace function public.admin_gen_codes(
  p_count int, p_days int, p_plan text, p_expires_days int default null)
returns jsonb language plpgsql security definer set search_path = public as $$
declare
  chars text := 'ABCDEFGHJKMNPQRSTUVWXYZ23456789'; -- 去掉易混 0/O/1/I/L
  codes text[] := '{}'; c text; i int; j int; tries int;
begin
  if not public._is_admin() then raise exception 'NOT_ADMIN'; end if;
  if p_count is null or p_count < 1 or p_count > 500 then raise exception 'COUNT_RANGE_1_500'; end if;
  if p_days is null or p_days <= 0 or p_days > 3650 then raise exception 'DAYS_RANGE'; end if;
  if p_plan not in ('month','quarter','year') then raise exception 'PLAN_INVALID'; end if;
  for i in 1..p_count loop
    tries := 0;
    loop
      tries := tries + 1;
      if tries > 50 then raise exception 'GEN_COLLISION'; end if;
      c := 'AIMELY-';
      for j in 1..4 loop c := c || substr(chars, 1 + floor(random()*length(chars))::int, 1); end loop;
      c := c || '-';
      for j in 1..4 loop c := c || substr(chars, 1 + floor(random()*length(chars))::int, 1); end loop;
      begin
        insert into public.redeem_codes(code, days, plan, expires_at)
        values (c, p_days, p_plan,
                case when p_expires_days is null then null
                     else now() + make_interval(days => p_expires_days) end);
        codes := codes || c;
        exit;
      exception when unique_violation then null; -- 撞码重试
      end;
    end loop;
  end loop;
  return to_jsonb(codes);
end $$;

-- 兑换码使用情况: 汇总 + 列表(p_status: all/unused/used/expired)
create or replace function public.admin_list_codes(p_limit int default 200, p_status text default 'all')
returns jsonb language plpgsql security definer set search_path = public as $$
begin
  if not public._is_admin() then raise exception 'NOT_ADMIN'; end if;
  return jsonb_build_object(
    'summary', jsonb_build_object(
      'total',   (select count(*) from public.redeem_codes),
      'used',    (select count(*) from public.redeem_codes where used_at is not null),
      'unused',  (select count(*) from public.redeem_codes
                   where used_at is null and (expires_at is null or expires_at > now())),
      'expired', (select count(*) from public.redeem_codes
                   where used_at is null and expires_at is not null and expires_at <= now())),
    'codes', coalesce((select jsonb_agg(row_to_json(t)) from (
      select r.code, r.days, r.plan, r.created_at, r.expires_at, r.used_at,
             r.used_couple_code, u.email as used_by_email,
             case when r.used_at is not null then 'used'
                  when r.expires_at is not null and r.expires_at <= now() then 'expired'
                  else 'unused' end as status
      from public.redeem_codes r
      left join auth.users u on u.id = r.used_by
      where p_status = 'all'
         or (p_status = 'used'    and r.used_at is not null)
         or (p_status = 'unused'  and r.used_at is null and (r.expires_at is null or r.expires_at > now()))
         or (p_status = 'expired' and r.used_at is null and r.expires_at is not null and r.expires_at <= now())
      order by r.created_at desc limit least(coalesce(p_limit,200), 1000)) t), '[]'::jsonb));
end $$;

-- 会员到期列表: 按到期日升序(快到期的在前), 带双方昵称/邮箱与剩余天数
create or replace function public.admin_members(p_limit int default 200)
returns jsonb language plpgsql security definer set search_path = public as $$
begin
  if not public._is_admin() then raise exception 'NOT_ADMIN'; end if;
  return coalesce((select jsonb_agg(row_to_json(t)) from (
    select m.couple_code, m.plan, m.member_until, m.updated_at,
           ceil(extract(epoch from (m.member_until - now())) / 86400)::int as days_left,
           po.nickname as owner_nickname, po.email as owner_email,
           pb.nickname as partner_nickname, pb.email as partner_email
    from public.couple_members m
    left join public.pair_codes pc on pc.code = m.couple_code
    left join public.profiles po on po.user_id = pc.user_id
    left join public.profiles pb on pb.user_id = pc.bound_user_id
    order by m.member_until asc limit least(coalesce(p_limit,200), 1000)) t), '[]'::jsonb);
end $$;

-- 数据概览补: 未用兑换码数 / 7天内到期会员对数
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
    'todayUsers', (select count(*) from auth.users where created_at::date = current_date)
  );
end $$;

grant execute on function public.admin_gen_codes(int,int,text,int) to authenticated;
grant execute on function public.admin_list_codes(int,text) to authenticated;
grant execute on function public.admin_members(int) to authenticated;
