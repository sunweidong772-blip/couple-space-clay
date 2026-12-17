-- Aimely 在线更新国内免 VPN: 版本信息存 Supabase(App 本就连它), RPC 供 App 检查更新
-- 执行时机: v1.5.19 Release 建好、直链实测可下之后再执行(种子即 1.5.19)
-- 以后每版发版: 更新本表一行(build/version/download_url/changelog), 并同步 version.json
create table if not exists public.app_version (
  id int primary key default 1 check (id = 1),
  build int not null,
  version text not null,
  download_url text not null,
  changelog text not null default ''
);
alter table public.app_version enable row level security;

insert into public.app_version (id, build, version, download_url, changelog)
values (1, 29, '1.5.19',
  'https://github.com/sunweidong772-blip/couple-space-clay/releases/download/v1.5.19/Aimely-v1.5.19.apk',
  '· 微信/支付宝双支付恢复: 会员页双按钮, 支付成功自动同步双人生效, 进群买兑换码保留兜底\n· 发抖音任务必须@并关注Aimely官方账号才生效, 没@没关注不发奖励
· 365天打卡循环: 满365天得520积分后自动开启新一轮, 里程碑每轮重新发放, 累计天数不清零
· 专属主题从4个扩到12个: 新增蜜桃橙/柠檬黄/樱花粉/玫瑰红/薰衣草/海盐蓝/抹茶绿/可可棕\n· 会员到账邮箱通知: 自己开通/兑换码/积分兑换/抽奖/管理员直送, 到账后双方注册邮箱都收到通知')
on conflict (id) do update
  set build = excluded.build, version = excluded.version,
      download_url = excluded.download_url, changelog = excluded.changelog;

create or replace function public.get_app_version()
returns jsonb
language sql
security definer
set search_path = public
as $$
  select jsonb_build_object(
    'build', build, 'version', version,
    'downloadUrl', download_url, 'changelog', changelog)
  from public.app_version where id = 1;
$$;
grant execute on function public.get_app_version() to anon, authenticated;
