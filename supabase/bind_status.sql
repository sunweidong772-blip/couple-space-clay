-- Aimely 绑定状态服务端查询: App 每分钟/登录/进绑定页时查, 对方绑了这边自动同步
-- 旧版只等 MQTT 消息确认, 对方绑完关 App 或消息丢失就永远卡在「等待对方确认」
create or replace function public.get_my_binding()
returns jsonb language plpgsql security definer set search_path = public as $$
declare uid uuid := auth.uid(); code text;
begin
  if uid is null then raise exception 'NOT_LOGGED_IN'; end if;
  perform public._assert_not_banned();
  select pc.code into code from public.pair_codes pc
   where pc.bound_user_id is not null
     and (pc.user_id = uid or pc.bound_user_id = uid)
   limit 1;
  return jsonb_build_object('bound', code is not null, 'code', coalesce(code, ''));
end $$;
revoke all on function public.get_my_binding() from public, anon;
grant execute on function public.get_my_binding() to authenticated;
