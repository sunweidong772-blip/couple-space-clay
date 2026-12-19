-- Aimely 在线更新国内免 VPN: 版本信息存 Supabase(App 本就连它), RPC 供 App 检查更新
-- 执行时机: v1.5.59 Release 建好、直链实测可下之后再执行(种子即 1.5.59)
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
values (1, 69, '1.5.59',
  'https://jduouhfpbcocthcgrvhd.supabase.co/storage/v1/object/public/downloads/Aimely-v1.5.59.apk',
  '· 新增功能补齐手绘图标，定位提醒添加更快、删除图标换新
· 移除表情轰炸、换气泡和心动日常留言
· 相册按账号与情侣隔离，不再串照片
· 会员权益真执行，齐签奖励两个人都有
· 签到通知与历史消息修复
· 一起看改走自有同步通道
· 两台都要更新到 v1.5.59')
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
    'downloadUrl', download_url,
    'downloadUrls', jsonb_build_array(
      download_url,
      'https://sunweidong772-blip.github.io/couple-space-clay/download/Aimely-v1.5.59.apk',
      'https://fastgit.cc/https://github.com/sunweidong772-blip/couple-space-clay/releases/download/v1.5.59/Aimely-v1.5.59.apk',
      'https://github.ednovas.xyz/https://github.com/sunweidong772-blip/couple-space-clay/releases/download/v1.5.59/Aimely-v1.5.59.apk',
      'https://gh-proxy.org/https://github.com/sunweidong772-blip/couple-space-clay/releases/download/v1.5.59/Aimely-v1.5.59.apk',
      'https://github.com/sunweidong772-blip/couple-space-clay/releases/download/v1.5.59/Aimely-v1.5.59.apk'),
    'changelog', changelog)
  from public.app_version where id = 1;
$$;
grant execute on function public.get_app_version() to anon, authenticated;
