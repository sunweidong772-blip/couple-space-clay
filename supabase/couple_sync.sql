-- Aimely 双人同步数据库通道: 消息/状态/定位/电量/WiFi/轨迹全部入库转发
-- 根因: MQTT 公开节点 (broker-cn/broker.emqx.io) 与 Supabase Realtime
-- 在部分手机网络/VPN 下连不上, 双方绑定了却什么都互通不了。
-- 数据库通道走登录同一域名 supabase.co 的 HTTPS, 能登录就能同步;
-- MQTT/Realtime 保留作实时加速, 三通道同 mid 去重。
create table if not exists public.couple_sync_messages (
  id bigint generated always as identity primary key,
  sender uuid not null references auth.users(id) on delete cascade,
  recipient uuid not null references auth.users(id) on delete cascade,
  mid text not null,
  type text not null,
  payload jsonb not null,
  created_at timestamptz not null default now(),
  unique (sender, mid)
);
create index if not exists couple_sync_recipient_id_idx
  on public.couple_sync_messages (recipient, id);
alter table public.couple_sync_messages enable row level security;
-- 无 policy = 客户端不能直接读写, 只能走下方 security definer RPC

create or replace function public._couple_partner(p_uid uuid)
returns uuid language sql security definer set search_path = public as $$
  select case when pc.user_id = p_uid then pc.bound_user_id else pc.user_id end
    from public.pair_codes pc
   where pc.bound_user_id is not null
     and (pc.user_id = p_uid or pc.bound_user_id = p_uid)
   limit 1
$$;

create or replace function public.send_couple_message(
  p_mid text, p_type text, p_payload jsonb)
returns boolean language plpgsql security definer set search_path = public as $$
declare uid uuid := auth.uid(); partner uuid;
begin
  if uid is null then raise exception 'NOT_LOGGED_IN'; end if;
  perform public._assert_not_banned();
  if p_mid is null or length(p_mid) = 0 or length(p_mid) > 128 then
    return false;
  end if;
  if p_type is null or length(p_type) = 0 or length(p_type) > 64 then
    return false;
  end if;
  -- 照片缩略图约几十 KB, 上限 512KB 防刷爆免费库;
  -- 实时截屏 screen_shot 是大 payload, 单独放宽到 2MB
  if pg_column_size(p_payload) >
     (case when p_type = 'screen_shot' then 2097152 else 524288 end) then
    return false;
  end if;
  partner := public._couple_partner(uid);
  if partner is null then return false; end if;
  -- 状态类只保留最新一份, 表不会被心跳/重复同步撑爆
  -- (实测 checkin_state/profile 两分钟刷了上百行, 把聊天挤出
  --  接收端首次拉取的 100 条窗口)
  if p_type in ('status', 'hello', 'checkin_state', 'profile',
                'consent_state', 'todo_state', 'wish_state',
                'album_ids', 'food_vote', 'mood', 'meet', 'jar',
                'avatar', 'member',
                'usage_stats', 'device_state', 'geofence_state',
                'bubble_state', 'typing', 'read_receipt') then
    delete from public.couple_sync_messages
     where sender = uid and type = p_type;
  end if;
  -- 报备同文案只留最新一份, 回退重拉不再把打开/WiFi 刷屏
  if p_type = 'report' then
    delete from public.couple_sync_messages
     where sender = uid and type = 'report'
       and payload->>'text' = p_payload->>'text';
  end if;
  if p_type = 'ack' then
    delete from public.couple_sync_messages
     where sender = uid and type = 'ack'
       and payload->>'ackMid' = p_payload->>'ackMid';
  end if;
  insert into public.couple_sync_messages(sender, recipient, mid, type, payload)
  values (uid, partner, p_mid, p_type, p_payload)
  on conflict (sender, mid) do nothing;
  -- 清理: 7 天前的消息删掉 (状态类已被上面收敛到最新一份)
  delete from public.couple_sync_messages
   where recipient = partner and created_at < now() - interval '7 days';
  return true;
end $$;

create or replace function public.fetch_couple_messages(p_after_id bigint)
returns jsonb language plpgsql security definer set search_path = public as $$
declare uid uuid := auth.uid(); msgs jsonb; max_id bigint;
begin
  if uid is null then raise exception 'NOT_LOGGED_IN'; end if;
  perform public._assert_not_banned();
  select coalesce(jsonb_agg(
           jsonb_build_object('id', m.id, 'payload', m.payload)
           order by m.id), '[]'::jsonb),
         coalesce(max(m.id), coalesce(p_after_id, 0))
    into msgs, max_id
    from (
      select id, payload from public.couple_sync_messages
       where recipient = uid and id > coalesce(p_after_id, 0)
       order by id limit 100
    ) m;
  return jsonb_build_object('messages', msgs, 'maxId', max_id);
end $$;

revoke all on function public.send_couple_message(text, text, jsonb) from public, anon;
revoke all on function public.fetch_couple_messages(bigint) from public, anon;
grant execute on function public.send_couple_message(text, text, jsonb) to authenticated;
grant execute on function public.fetch_couple_messages(bigint) to authenticated;

-- 一次性清理已刷屏的状态类旧行, 每人每类只留最新一份
delete from public.couple_sync_messages m
 where m.type in ('status', 'hello', 'checkin_state', 'profile',
                  'consent_state', 'todo_state', 'wish_state',
                  'album_ids', 'food_vote', 'mood', 'meet', 'jar',
                  'avatar', 'member',
                  'usage_stats', 'device_state', 'geofence_state',
                  'bubble_state', 'typing', 'read_receipt')
   and m.id < (select max(m2.id) from public.couple_sync_messages m2
                where m2.sender = m.sender and m2.type = m.type);
