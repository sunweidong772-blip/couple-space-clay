-- Aimely 在线更新国内免 VPN: 版本信息存 Supabase(App 本就连它), RPC 供 App 检查更新
-- 执行时机: v1.5.11 Release 建好、直链实测可下之后再执行(种子即 1.5.11)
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
values (1, 21, '1.5.11',
  'https://github.com/sunweidong772-blip/couple-space-clay/releases/download/v1.5.11/Aimely-v1.5.11.apk',
  '· 心情打卡图标随心情变：开心/甜甜的/平静/有点累/想Ta/小委屈各一张脸，卡片颜色跟着变
· 全App图标去重：每个功能各有专属贴纸图标，不再到处是爱心星星
· 官方通知去重，活动中心不再重复显示
· 发抖音任务详情页：播放量500送月卡、1000送2个月、2000送季卡、5000送年卡、8000送两年、10000送三年、30000送永久，凭兑换码发放，附联系方式与防刷审核说明')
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
