-- 官方通知/限时任务开通修复: 在 Supabase SQL Editor 执行一次
grant select on public.announcements, public.official_tasks to anon, authenticated;
create or replace function public.get_official() returns jsonb
language sql security definer set search_path = public as $$
  select jsonb_build_object(
    'announcements', coalesce((select jsonb_agg(row_to_json(a) order by a.pinned desc, a.created_at desc) from (select * from public.announcements where active order by pinned desc, created_at desc limit 5) a),'[]'::jsonb),
    'tasks', coalesce((select jsonb_agg(row_to_json(t) order by t.created_at desc) from (select * from public.official_tasks where active and (ends_at is null or ends_at > now()) order by created_at desc limit 10) t),'[]'::jsonb))
$$;
grant execute on function public.get_official() to anon, authenticated;
insert into public.announcements(title,body,pinned) values
('欢迎来到 Aimely','基础功能免费，365天双人打卡攒520积分，积分能兑换 Aimely Plus。有问题加官方QQ群 1109731425。',true)
on conflict do nothing;
insert into public.official_tasks(id,title,descr,points) values
('official-welcome','完善个人资料','在账号与登录填昵称、生日、城市后领取',20),
('official-douyin','发抖音晒 Aimely','发抖音保留24小时，播放量达档送会员，最高永久，点去参与看档位',0)
on conflict (id) do nothing;

-- 官方通知去重: 同标题+正文只留最早一条, 并加唯一索引防再重复
delete from public.announcements a using public.announcements b
where a.title = b.title and a.body = b.body
  and (a.created_at, a.id) > (b.created_at, b.id);
create unique index if not exists announcements_title_body_uidx
  on public.announcements (title, body);
update public.official_tasks
set descr = '发抖音保留24小时，播放量达档送会员，最高永久，点去参与看档位'
where id = 'official-douyin';
