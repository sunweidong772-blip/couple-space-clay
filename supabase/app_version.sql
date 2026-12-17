-- Aimely 在线更新国内免 VPN: 版本信息存 Supabase(App 本就连它), RPC 供 App 检查更新
-- 执行时机: v1.5.13 Release 建好、直链实测可下之后再执行(种子即 1.5.12)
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
values (1, 23, '1.5.13',
  'https://github.com/sunweidong772-blip/couple-space-clay/releases/download/v1.5.13/Aimely-v1.5.13.apk',
  '· 后台保活: 授权中心新增关闭电池优化+锁定后台引导+后台守护前台服务, 关掉App也能实时收Ta的消息通知')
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
