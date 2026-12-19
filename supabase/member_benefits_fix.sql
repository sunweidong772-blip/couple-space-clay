-- 会员权益修复: 齐签奖励两个人各一份 (会员双倍 20, 普通 10)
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

grant execute on function public.server_checkin(text) to authenticated;
