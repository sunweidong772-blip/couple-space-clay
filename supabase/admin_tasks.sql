-- Aimely 后台官方任务升级 (Supabase SQL Editor 执行一次)
-- 1) 任务 ID 不用手填英文: p_id 为空时按中文标题自动生成, 如 任务-周末一起看片-20261217144500-a1b2c3
-- 2) 新增删除任务 RPC (仅管理员)
-- 3) 领取积分校验放宽到中文 ID, 否则新任务在 App 里领不了

create or replace function public.admin_save_task(p_id text, p_title text, p_descr text, p_points int, p_active boolean, p_ends timestamptz)
returns text language plpgsql security definer set search_path = public as $$
declare tid text := nullif(trim(coalesce(p_id, '')), '');
        slug text;
begin
  if not public._is_admin() then raise exception 'NOT_ADMIN'; end if;
  if coalesce(trim(p_title), '') = '' then raise exception 'TITLE_REQUIRED'; end if;
  if tid is null then
    slug := regexp_replace(trim(p_title), '[[:space:]/\\]+', '-', 'g');
    slug := trim(both '-' from left(slug, 24));
    if slug = '' then slug := '官方任务'; end if;
    loop
      tid := '任务-' || slug || '-'
             || to_char(now() at time zone 'Asia/Shanghai', 'YYYYMMDDHH24MISS')
             || '-' || substr(md5(random()::text || clock_timestamp()::text), 1, 6);
      exit when not exists (select 1 from public.official_tasks where id = tid);
    end loop;
  end if;
  insert into public.official_tasks(id,title,descr,points,active,ends_at)
  values (tid,trim(p_title),coalesce(p_descr,''),coalesce(p_points,0),coalesce(p_active,true),p_ends)
  on conflict (id) do update set title=excluded.title,descr=excluded.descr,
    points=excluded.points,active=excluded.active,ends_at=excluded.ends_at;
  return tid;
end $$;

create or replace function public.admin_delete_task(p_id text)
returns boolean language plpgsql security definer set search_path = public as $$
declare n int;
begin
  if not public._is_admin() then raise exception 'NOT_ADMIN'; end if;
  delete from public.official_tasks where id = p_id;
  get diagnostics n = row_count;
  return n > 0;
end $$;

create or replace function public.claim_task(p_task text, p_reward int)
returns jsonb language plpgsql security definer set search_path = public as $$
declare uid uuid := auth.uid(); bal int;
begin
  if uid is null then raise exception 'NOT_LOGGED_IN'; end if;
  if p_reward not in (5,10,20,30,50) then raise exception 'REWARD_INVALID'; end if;
  if p_task is null or char_length(p_task) < 3 or char_length(p_task) > 100
     or p_task ~ '[[:space:][:cntrl:]]' then raise exception 'TASK_INVALID'; end if;
  bal := public._ledger(uid, p_reward, 'task', 'task-' || p_task);
  return jsonb_build_object('ok', true, 'points', bal);
end $$;

grant execute on function public.admin_save_task(text,text,text,int,boolean,timestamptz) to authenticated;
grant execute on function public.admin_delete_task(text) to authenticated;
grant execute on function public.claim_task(text,int) to authenticated;
