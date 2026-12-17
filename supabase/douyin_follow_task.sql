-- 发抖音任务: 必须 @并关注 Aimely 官方账号才生效 (Supabase aimely SQL Editor 执行一次)
update public.official_tasks
set descr = '发抖音必须@并关注Aimely官方账号，保留24小时，播放量达档送会员，最高永久，点去参与看档位'
where id = 'official-douyin';
