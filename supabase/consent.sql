-- Aimely 权限同意服务端存: 双方同意状态存服务器, 打开 App 即同步
-- 旧版只靠 MQTT 消息传同意申请/状态, 消息丢了两边都卡在「等对方同意」
create table if not exists public.couple_consents (
  user_id uuid primary key references auth.users(id) on delete cascade,
  consent jsonb not null default '{}'::jsonb,
  updated_at timestamptz not null default now()
);
alter table public.couple_consents enable row level security;
-- 无 policy = 客户端不能直接读写, 只能走下方 security definer RPC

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
    'mine', coalesce(mine, '{}'::jsonb),
    'partner', coalesce(theirs, '{}'::jsonb));
end $$;

create or replace function public.set_my_consent(p_consent jsonb)
returns jsonb language plpgsql security definer set search_path = public as $$
declare uid uuid := auth.uid(); clean jsonb;
begin
  if uid is null then raise exception 'NOT_LOGGED_IN'; end if;
  perform public._assert_not_banned();
  -- 只收两个已知开关的布尔值, 其余丢弃
  clean := jsonb_build_object(
    '定位共享', coalesce((p_consent->>'定位共享')::boolean, false),
    '自动报备', coalesce((p_consent->>'自动报备')::boolean, false));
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
