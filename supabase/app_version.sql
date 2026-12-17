-- Aimely 在线更新国内免 VPN: 版本信息存 Supabase(App 本就连它), RPC 供 App 检查更新
-- 执行时机: v1.5.10 Release 建好、直链实测可下之后再执行(种子即 1.5.10)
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
values (1, 20, '1.5.10',
  'https://github.com/sunweidong772-blip/couple-space-clay/releases/download/v1.5.10/Aimely-v1.5.10.apk',
  '· 双人同步换国内上海节点：聊天、绑定、打卡、定位、一起看片同步不开 VPN 也稳\n· 安装说明：还没上架应用商店，提示未验证/有风险/报毒是正常现象，点继续安装即可\n· 会员快到期提醒续费：还剩 7 天内或已过期时首页和会员页都会提醒\n· 双方都要更新到这一版才能继续同步（同步节点换了）')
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
