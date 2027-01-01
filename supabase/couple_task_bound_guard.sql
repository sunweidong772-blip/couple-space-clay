-- 情侣任务领取服务端绑定校验 (2027-01-01)
-- 背景: 未绑定状态下靠本地残留在一起日期领到了纪念日活动积分。
-- claim_task 此前只校验登录/封禁/定额, 不校验绑定关系与任务达成,
-- 改包或残留数据都能刷情侣任务分。本文件以 lottery_member_privacy.sql
-- 的 claim_task(定额+已领防重+claimedTasks 回包)为基础重定义,
-- 增加: 情侣任务前缀必须有当前绑定对象 (_couple_partner 非空) 才发分。
-- 周五抽奖日 (lottery-day-) 与官方限时任务是个人任务, 不受限制。
-- 部署: 需东东批准后经 Supabase Management API / SQL Editor 执行;
-- 执行后覆盖旧 claim_task, 无需改表。客户端同步拦截仅为体验, 本文件为准。

create or replace function public.claim_task(p_task text, p_reward int)
returns jsonb language plpgsql security definer set search_path = public as $$
declare uid uuid := auth.uid(); bal int; reward int;
begin
  if uid is null then raise exception 'NOT_LOGGED_IN'; end if;
  perform public._assert_not_banned();
  if p_task is null or char_length(p_task) < 3 or char_length(p_task) > 100
     or p_task ~ '[[:space:][:cntrl:]]' then raise exception 'TASK_INVALID'; end if;
  -- 情侣任务必须当前已绑定: 解绑后残留/改包直调一律拒绝, 不发分不记账
  if (p_task like 'daily-checkin-%' or p_task like 'daily-vote-%'
      or p_task like 'weekly-album-%' or p_task like 'weekly-todo-%'
      or p_task like 'weekly-streak-%' or p_task like 'weekend-watch-%'
      or p_task like 'anniversary-%')
     and public._couple_partner(uid) is null then
    raise exception 'NOT_BOUND';
  end if;
  -- 内置每日/每周任务定额 (与 App 活动中心一致, 客户端 p_reward 不作数)
  reward := case
    when p_task like 'daily-checkin-%' then 10
    when p_task like 'daily-vote-%' then 5
    when p_task like 'weekly-album-%' then 20
    when p_task like 'weekly-todo-%' then 20
    when p_task like 'weekly-streak-%' then 30
    when p_task like 'weekend-watch-%' then 30
    when p_task like 'anniversary-%' then 20
    when p_task like 'lottery-day-%' then 50
    else null end;
  if reward is null then
    -- 官方限时任务: 查表定额, 不存在/已结束/无积分一律拒绝
    select points into reward from public.official_tasks
     where id = p_task and active and (ends_at is null or ends_at > now());
    if reward is null or reward <= 0 then raise exception 'TASK_INVALID'; end if;
  end if;
  if exists (select 1 from public.points_ledger
             where user_id = uid and idem_key = 'task-' || p_task) then
    bal := (public._assets(uid)).points;
    return jsonb_build_object('ok', true, 'already', true, 'points', bal,
      'claimedTasks', coalesce((select jsonb_agg(substring(idem_key from 6))
        from public.points_ledger where user_id = uid and reason = 'task'
          and idem_key like 'task-%'), '[]'::jsonb));
  end if;
  bal := public._ledger(uid, reward, 'task', 'task-' || p_task);
  return jsonb_build_object('ok', true, 'already', false, 'points', bal,
    'reward', reward,
    'claimedTasks', coalesce((select jsonb_agg(substring(idem_key from 6))
      from public.points_ledger where user_id = uid and reason = 'task'
        and idem_key like 'task-%'), '[]'::jsonb));
end $$;
revoke all on function public.claim_task(text,int) from public, anon;
grant execute on function public.claim_task(text,int) to authenticated;
