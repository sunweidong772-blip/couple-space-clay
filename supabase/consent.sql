-- Aimely 权限同意服务端存: 双方同意状态存服务器, 打开 App 即同步
-- 旧版只靠 MQTT 消息传同意申请/状态, 消息丢了两边都卡在「等对方同意」
-- 白名单开关 (jsonb 布尔): 定位共享 / 自动报备 / 手机状态 / App使用统计 /
--   通话记录 / 远程锁屏 / 实时截屏 / 录音播报(旧名语音播报兼容)
-- 旧数据兼容: 老行只有前两个键, 读取时缺失键一律补 false;
--   老客户端只传前两个键时, 其余开关保留服务器现值不被清掉 (合并写入)。
create table if not exists public.couple_consents (
  user_id uuid primary key references auth.users(id) on delete cascade,
  consent jsonb not null default '{}'::jsonb,
  updated_at timestamptz not null default now()
);
alter table public.couple_consents enable row level security;
-- 无 policy = 客户端不能直接读写, 只能走下方 security definer RPC

-- 把任意 consent jsonb 归一化成白名单八键布尔 (缺失/非布尔 = false, 多余键丢弃)
create or replace function public._normalize_consent(p_consent jsonb)
returns jsonb language sql immutable set search_path = public as $$
  select jsonb_build_object(
    '定位共享',   coalesce(p_consent->'定位共享'   = 'true'::jsonb, false),
    '自动报备',   coalesce(p_consent->'自动报备'   = 'true'::jsonb, false),
    '手机状态',   coalesce(p_consent->'手机状态'   = 'true'::jsonb, false),
    'App使用统计', coalesce(p_consent->'App使用统计' = 'true'::jsonb, false),
    '通话记录',   coalesce(p_consent->'通话记录'   = 'true'::jsonb, false),
    '远程锁屏',   coalesce(p_consent->'远程锁屏'   = 'true'::jsonb, false),
    '实时截屏',   coalesce(p_consent->'实时截屏'   = 'true'::jsonb, false),
    -- 录音播报是现名, 语音播报是旧名: 任一为 true 都认, 两键同值输出
    -- (旧版服务端只认语音播报, 新客户端传录音播报被白名单丢弃,
    --  双方明明同意了远程守护还提示先同意, 就是这个根因)
    '录音播报',   coalesce(p_consent->'录音播报'   = 'true'::jsonb, false)
                  or coalesce(p_consent->'语音播报' = 'true'::jsonb, false),
    '语音播报',   coalesce(p_consent->'录音播报'   = 'true'::jsonb, false)
                  or coalesce(p_consent->'语音播报' = 'true'::jsonb, false))
$$;
revoke all on function public._normalize_consent(jsonb) from public, anon, authenticated;

create or replace function public._couple_consent_state(p_uid uuid)
returns jsonb language plpgsql security definer set search_path = public as $$
declare partner uuid; mine jsonb; theirs jsonb;
begin
  select case when pc.user_id = p_uid then pc.bound_user_id else pc.user_id end
    into partner
    from public.pair_codes pc
   where pc.bound_user_id is not null
     and (pc.user_id = p_uid or pc.bound_user_id = p_uid)
   limit 1;
  select consent into mine from public.couple_consents where user_id = p_uid;
  if partner is not null then
    select consent into theirs from public.couple_consents where user_id = partner;
  end if;
  return jsonb_build_object(
    'bound', partner is not null,
    'mine', public._normalize_consent(coalesce(mine, '{}'::jsonb)),
    'partner', public._normalize_consent(coalesce(theirs, '{}'::jsonb)));
end $$;
revoke all on function public._couple_consent_state(uuid) from public, anon, authenticated;

create or replace function public.set_my_consent(p_consent jsonb)
returns jsonb language plpgsql security definer set search_path = public as $$
declare uid uuid := auth.uid(); clean jsonb; k text;
begin
  if uid is null then raise exception 'NOT_LOGGED_IN'; end if;
  perform public._assert_not_banned();
  if p_consent is null or jsonb_typeof(p_consent) <> 'object' then
    raise exception 'CONSENT_FORMAT';
  end if;
  -- 合并写入: 以服务器现值为底, 只覆盖本次传了且为布尔值的白名单键;
  -- 老客户端只传定位共享/自动报备时, 新开关不被误清; 非布尔值忽略。
  select public._normalize_consent(consent) into clean
    from public.couple_consents where user_id = uid;
  clean := coalesce(clean, public._normalize_consent('{}'::jsonb));
  foreach k in array array['定位共享','自动报备','手机状态','App使用统计',
                           '通话记录','远程锁屏','实时截屏','录音播报','语音播报'] loop
    if jsonb_typeof(p_consent->k) = 'boolean' then
      clean := jsonb_set(clean, array[k], p_consent->k);
    end if;
  end loop;
  -- 新旧名互镜像: 传哪个名存的都是同一状态, 关掉也两键一起关
  if jsonb_typeof(p_consent->'录音播报') = 'boolean' then
    clean := jsonb_set(clean, array['语音播报'], p_consent->'录音播报');
  elsif jsonb_typeof(p_consent->'语音播报') = 'boolean' then
    clean := jsonb_set(clean, array['录音播报'], p_consent->'语音播报');
  end if;
  insert into public.couple_consents(user_id, consent, updated_at)
  values (uid, clean, now())
  on conflict (user_id) do update
    set consent = excluded.consent, updated_at = now();
  return public._couple_consent_state(uid);
end $$;

create or replace function public.get_couple_consent()
returns jsonb language plpgsql security definer set search_path = public as $$
declare uid uuid := auth.uid();
begin
  if uid is null then raise exception 'NOT_LOGGED_IN'; end if;
  perform public._assert_not_banned();
  return public._couple_consent_state(uid);
end $$;

revoke all on function public.set_my_consent(jsonb) from public, anon;
revoke all on function public.get_couple_consent() from public, anon;
grant execute on function public.set_my_consent(jsonb) to authenticated;
grant execute on function public.get_couple_consent() to authenticated;
