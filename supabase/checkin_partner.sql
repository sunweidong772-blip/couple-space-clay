-- 对方打卡服务端查询: 对方签了但 MQTT 没送到时, App 每分钟拉一次兜底
create or replace function public.get_partner_checkins()
returns jsonb language plpgsql security definer set search_path = public as $$
declare uid uuid := auth.uid(); partner uuid;
begin
  if uid is null then raise exception 'NOT_LOGGED_IN'; end if;
  perform public._assert_not_banned();
  select case when pc.user_id = uid then pc.bound_user_id else pc.user_id end
    into partner
    from public.pair_codes pc
   where pc.bound_user_id is not null
     and (pc.user_id = uid or pc.bound_user_id = uid)
   limit 1;
  if partner is null then return '[]'::jsonb; end if;
  return coalesce(
    (select jsonb_agg(to_char(day, 'YYYY-MM-DD') order by day)
       from public.server_checkins where user_id = partner),
    '[]'::jsonb);
end $$;
revoke all on function public.get_partner_checkins() from public, anon;
grant execute on function public.get_partner_checkins() to authenticated;
