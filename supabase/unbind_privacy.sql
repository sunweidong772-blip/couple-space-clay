-- 解绑隐私清理 (2027-01-01): 解绑时删双方同步消息、同意记录、双人签到与情侣任务标记(情侣成就失效),
-- 拉取只认当前绑定对象, 防旧对象消息在再绑定后被重新拉回/泄漏。
create or replace function public.unbind_pair_code()
returns jsonb language plpgsql security definer set search_path = public as $$
declare uid uuid := auth.uid(); partner uuid;
begin
  if uid is null then raise exception 'NOT_LOGGED_IN'; end if;
  perform public._assert_not_banned();
  partner := public._couple_partner(uid);
  update public.pair_codes set bound_user_id = null, updated_at = now()
    where user_id = uid or bound_user_id = uid;
  if partner is not null then
    delete from public.couple_sync_messages
     where (sender = uid and recipient = partner)
        or (sender = partner and recipient = uid);
    delete from public.couple_consents where user_id in (uid, partner);
    -- 情侣成就失效: 成就按真实数据实时算, 删双方双人签到与已领情侣任务标记,
    -- 防 get_my_assets 把旧进度同步回来、再绑定新情侣带旧成就。
    -- 抽奖徽章(user_assets.lottery_inventory)与会员是个人资产, 解绑保留; 注销随账号级联全删。
    delete from public.server_checkins where user_id in (uid, partner);
    delete from public.points_ledger
     where user_id in (uid, partner) and reason = 'task';
  end if;
  -- 主动解绑积分清零落服务端 (此前只清客户端, 同步会把积分恢复回来)
  update public.user_assets set points = 0 where user_id = uid;
  return jsonb_build_object('ok', true);
end $$;

create or replace function public.fetch_couple_messages(p_after_id bigint)
returns jsonb language plpgsql security definer set search_path = public as $$
declare uid uuid := auth.uid(); partner uuid; msgs jsonb; max_id bigint;
begin
  if uid is null then raise exception 'NOT_LOGGED_IN'; end if;
  perform public._assert_not_banned();
  partner := public._couple_partner(uid);
  if partner is null then
    return jsonb_build_object('messages', '[]'::jsonb,
      'maxId', coalesce(p_after_id, 0));
  end if;
  select coalesce(jsonb_agg(
           jsonb_build_object('id', m.id, 'payload', m.payload)
           order by m.id), '[]'::jsonb),
         coalesce(max(m.id), coalesce(p_after_id, 0))
    into msgs, max_id
    from (
      select id, payload from public.couple_sync_messages
       where recipient = uid and sender = partner
         and id > coalesce(p_after_id, 0)
       order by id limit 100
    ) m;
  return jsonb_build_object('messages', msgs, 'maxId', max_id);
end $$;

revoke all on function public.unbind_pair_code() from public, anon;
revoke all on function public.fetch_couple_messages(bigint) from public, anon;
grant execute on function public.unbind_pair_code() to authenticated;
grant execute on function public.fetch_couple_messages(bigint) to authenticated;
