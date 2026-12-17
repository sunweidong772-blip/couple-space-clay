-- Aimely 在线更新国内免 VPN: 版本信息存 Supabase(App 本就连它), RPC 供 App 检查更新
-- 执行时机: v1.5.22 Release 建好、直链实测可下之后再执行(种子即 1.5.22)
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
values (1, 32, '1.5.22',
  'https://github.com/sunweidong772-blip/couple-space-clay/releases/download/v1.5.22/Aimely-v1.5.22.apk',
  '· 双人同步大修: 双方在线却显示不在线、消息收不到已修, 两台手机都要更新
· 双通道+备用通道: 一条被挡另一条还能通, 断线自动重连
· 绑定页可看同步通道状态')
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
