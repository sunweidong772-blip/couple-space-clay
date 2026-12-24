-- Aimely 绑定状态服务端查询: App 每分钟/登录/进绑定页时查, 对方绑了这边自动同步
-- 旧版只等 MQTT 消息确认, 对方绑完关 App 或消息丢失就永远卡在「等待对方确认」
-- 2026-12-24 封禁解绑修复: 对方被封禁时服务端自动解绑并返回
-- reason='partner_banned', 客户端据此同步本地未绑定状态;
-- 封禁时已解绑的, 靠 ban_unbind_notices 通知一次原因。
create or replace function public.get_my_binding()
returns jsonb language plpgsql security definer set search_path = public as $$
declare uid uuid := auth.uid(); pc public.pair_codes; partner uuid; notice_code text;
begin
  if uid is null then raise exception 'NOT_LOGGED_IN'; end if;
  perform public._assert_not_banned();
  select * into pc from public.pair_codes
   where bound_user_id is not null
     and (user_id = uid or bound_user_id = uid)
   limit 1;
  if pc.code is not null then
    partner := case when pc.user_id = uid then pc.bound_user_id else pc.user_id end;
    if public._is_banned(partner) then
      -- 存量封禁自愈: 修复前封的号关系还在, 另一方查状态时解除
      perform public._ban_unbind_partner(partner);
      update public.ban_unbind_notices set notified_at = now()
       where partner_user_id = uid and notified_at is null;
      return jsonb_build_object('bound', false, 'code', '',
                                'reason', 'partner_banned');
    end if;
    return jsonb_build_object('bound', true, 'code', pc.code, 'reason', '');
  end if;
  -- 未绑定: 有未读的封禁解绑通知就带原因返回一次, 客户端提示后不再重复
  update public.ban_unbind_notices set notified_at = now()
   where partner_user_id = uid and notified_at is null
   returning couple_code into notice_code;
  if notice_code is not null then
    return jsonb_build_object('bound', false, 'code', '',
                              'reason', 'partner_banned');
  end if;
  return jsonb_build_object('bound', false, 'code', '', 'reason', '');
end $$;
revoke all on function public.get_my_binding() from public, anon;
grant execute on function public.get_my_binding() to authenticated;
