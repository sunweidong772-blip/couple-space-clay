-- 注销冷静期 7 天 (2027-01-01 东东批准):
-- 申请注销 -> 立即解绑/停同步/会员积分冻结, 7 天内登录可取消,
-- 期满每日定时任务执行真删 (原 delete_my_account 逻辑)。
-- 退款工单未结清 (open/processing) 拦截申请。
create table if not exists public.account_deletion_requests (
  user_id uuid primary key references auth.users(id) on delete cascade,
  requested_at timestamptz not null default now(),
  delete_after timestamptz not null default now() + interval '7 days'
);
alter table public.account_deletion_requests enable row level security;
revoke all on public.account_deletion_requests from anon, authenticated;
grant all on public.account_deletion_requests to service_role;

-- 按 uid 真删 (供期满清理调用; 逻辑同原 delete_my_account)
create or replace function public._purge_account(p_uid uuid)
returns void language plpgsql security definer set search_path = public as $$
declare uemail text; codes text[];
begin
  select email into uemail from auth.users where id = p_uid;
  if uemail is null and not exists (select 1 from auth.users where id = p_uid) then
    return;
  end if;
  select array_agg(code) into codes from public.pair_codes
   where user_id = p_uid or bound_user_id = p_uid;
  delete from public.couple_sync_messages where sender = p_uid or recipient = p_uid;
  delete from public.couple_feature_events where sender = p_uid or recipient = p_uid;
  delete from public.couple_commands where sender = p_uid or recipient = p_uid;
  delete from public.couple_geofences where owner = p_uid;
  delete from public.couple_consents where user_id = p_uid;
  delete from public.server_checkins where user_id = p_uid;
  update public.profiles set invited_by = null where invited_by = p_uid;
  if to_regclass('public.redeem_codes') is not null then
    execute 'update public.redeem_codes set used_by = null where used_by = $1'
      using p_uid;
  end if;
  if codes is not null then
    delete from public.couple_members where couple_code = any(codes);
    if to_regclass('public.member_email_outbox') is not null then
      execute 'delete from public.member_email_outbox where couple_code = any($1)'
        using codes;
    end if;
    if to_regclass('public.pay_orders') is not null then
      execute 'update public.pay_orders set couple_code = '''' where couple_code = any($1)'
        using codes;
    end if;
    if to_regclass('public.refund_records') is not null then
      execute 'update public.refund_records set couple_code = null where couple_code = any($1)'
        using codes;
    end if;
  end if;
  if uemail is not null and uemail <> '' then
    if to_regclass('public.refund_records') is not null then
      execute 'update public.refund_records set email = null where email = $1'
        using uemail;
    end if;
    if to_regclass('public.support_tickets') is not null then
      execute 'update public.support_tickets set contact = '''', nickname = '''' where contact = $1'
        using uemail;
    end if;
    if to_regclass('public.support_sessions') is not null then
      execute 'update public.support_sessions set contact = '''', nickname = ''访客'' where contact = $1'
        using uemail;
    end if;
  end if;
  delete from auth.users where id = p_uid;
end $$;
revoke all on function public._purge_account(uuid) from public, anon, authenticated;

create or replace function public.request_account_deletion()
returns jsonb language plpgsql security definer set search_path = public as $$
declare uid uuid := auth.uid(); uemail text; partner uuid; del_after timestamptz;
begin
  if uid is null then raise exception 'NOT_LOGGED_IN'; end if;
  select email into uemail from auth.users where id = uid;
  -- 退款未结清拦截: 有未处理完的退款工单先处理完再注销
  if uemail is not null and to_regclass('public.support_tickets') is not null then
    if exists (select 1 from public.support_tickets
                where type = 'refund' and status in ('open','processing')
                  and contact = uemail) then
      raise exception 'REFUND_PENDING';
    end if;
  end if;
  insert into public.account_deletion_requests(user_id)
  values (uid)
  on conflict (user_id) do nothing;
  select delete_after into del_after
    from public.account_deletion_requests where user_id = uid;
  -- 立即解绑 + 停同步: 解配对、删同步消息与同意记录
  partner := public._couple_partner(uid);
  update public.pair_codes set bound_user_id = null, updated_at = now()
    where user_id = uid or bound_user_id = uid;
  delete from public.couple_sync_messages where sender = uid or recipient = uid;
  delete from public.couple_consents where user_id = uid;
  if partner is not null then
    delete from public.couple_consents where user_id = partner;
  end if;
  -- 会员/积分冻结: 待注销期间客户端停资产同步, 服务端以本表为准,
  -- 期满真删时随账号级联作废; 冷静期内取消注销则恢复使用。
  return jsonb_build_object('ok', true, 'pending', true,
    'deleteAfter', del_after);
end $$;

create or replace function public.cancel_account_deletion()
returns jsonb language plpgsql security definer set search_path = public as $$
declare uid uuid := auth.uid();
begin
  if uid is null then raise exception 'NOT_LOGGED_IN'; end if;
  delete from public.account_deletion_requests where user_id = uid;
  return jsonb_build_object('ok', true, 'pending', false);
end $$;

create or replace function public.my_deletion_status()
returns jsonb language plpgsql security definer set search_path = public as $$
declare uid uuid := auth.uid(); r public.account_deletion_requests;
begin
  if uid is null then raise exception 'NOT_LOGGED_IN'; end if;
  select * into r from public.account_deletion_requests where user_id = uid;
  if not found then
    return jsonb_build_object('pending', false);
  end if;
  return jsonb_build_object('pending', true,
    'requestedAt', r.requested_at, 'deleteAfter', r.delete_after);
end $$;

-- 期满清理: 每日定时任务调用, 真删到期账号
create or replace function public.process_due_account_deletions()
returns jsonb language plpgsql security definer set search_path = public as $$
declare r record; n int := 0;
begin
  for r in select user_id from public.account_deletion_requests
            where delete_after <= now() loop
    perform public._purge_account(r.user_id);
    n := n + 1;
  end loop;
  return jsonb_build_object('ok', true, 'purged', n);
end $$;
revoke all on function public.process_due_account_deletions()
  from public, anon, authenticated;
grant execute on function public.process_due_account_deletions() to service_role;

-- 旧客户端兼容: delete_my_account 改为申请注销进入冷静期, 不再立即真删
create or replace function public.delete_my_account()
returns jsonb language plpgsql security definer set search_path = public as $$
begin
  return public.request_account_deletion();
end $$;

revoke all on function public.request_account_deletion() from public, anon;
revoke all on function public.cancel_account_deletion() from public, anon;
revoke all on function public.my_deletion_status() from public, anon;
revoke all on function public.delete_my_account() from public, anon;
grant execute on function public.request_account_deletion() to authenticated;
grant execute on function public.cancel_account_deletion() to authenticated;
grant execute on function public.my_deletion_status() to authenticated;
grant execute on function public.delete_my_account() to authenticated;

-- 每日清理定时任务 (pg_cron 可用时注册; 不可用则由 GitHub Actions 每日调用)
do $$
begin
  create extension if not exists pg_cron;
  perform cron.schedule('aimely-account-deletion-daily', '17 3 * * *',
    'select public.process_due_account_deletions()');
exception when others then
  raise notice 'pg_cron unavailable: %', sqlerrm;
end $$;
