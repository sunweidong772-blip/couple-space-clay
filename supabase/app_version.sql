-- Aimely 在线更新国内免 VPN: 版本信息存 Supabase(App 本就连它), RPC 供 App 检查更新
-- 执行时机: v1.5.34 Release 建好、直链实测可下之后再执行(种子即 1.5.34)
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
values (1, 44, '1.5.34',
  'https://jduouhfpbcocthcgrvhd.supabase.co/storage/v1/object/public/downloads/Aimely-v1.5.34.apk',
  '· 会员到账真修复：会员页强制拉服务端，复购/兑换/直送叠加延长，到账邮件真发送
· 客服转人工对接飞书：同一页切真人模式，飞书回复回 App，重复去重
· 相册写话不再清空、不再闪烁，照片直接双人可见
· 移动数据显示「移动网络在线」，不再残留旧 WiFi 名
· 封禁全入口拦截，解封自动恢复同步
· 主题真换色，退款说明上线，去掉假文案
· 两台都要更新到 v1.5.34')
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
      'https://sunweidong772-blip.github.io/couple-space-clay/download/Aimely-v1.5.34.apk',
      'https://fastgit.cc/https://github.com/sunweidong772-blip/couple-space-clay/releases/download/v1.5.34/Aimely-v1.5.34.apk',
      'https://github.ednovas.xyz/https://github.com/sunweidong772-blip/couple-space-clay/releases/download/v1.5.34/Aimely-v1.5.34.apk',
      'https://gh-proxy.org/https://github.com/sunweidong772-blip/couple-space-clay/releases/download/v1.5.34/Aimely-v1.5.34.apk',
      'https://github.com/sunweidong772-blip/couple-space-clay/releases/download/v1.5.34/Aimely-v1.5.34.apk'),
    'changelog', changelog)
  from public.app_version where id = 1;
$$;
grant execute on function public.get_app_version() to anon, authenticated;
