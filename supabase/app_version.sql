-- Aimely 在线更新国内免 VPN: 版本信息存 Supabase(App 本就连它), RPC 供 App 检查更新
-- 执行时机: v1.5.56 Release 建好、直链实测可下之后再执行(种子即 1.5.56)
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
values (1, 66, '1.5.56',
  'https://jduouhfpbcocthcgrvhd.supabase.co/storage/v1/object/public/downloads/Aimely-v1.5.56.apk',
  '· 消息里加提醒：对方没签到、纪念日/见面/生日临近、会员到期、打卡里程碑
· 一起看片连接更稳，失败自动重试
· 客服9-18点时段与分配规则完善
· 两台都要更新到 v1.5.56')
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
      'https://sunweidong772-blip.github.io/couple-space-clay/download/Aimely-v1.5.56.apk',
      'https://fastgit.cc/https://github.com/sunweidong772-blip/couple-space-clay/releases/download/v1.5.56/Aimely-v1.5.56.apk',
      'https://github.ednovas.xyz/https://github.com/sunweidong772-blip/couple-space-clay/releases/download/v1.5.56/Aimely-v1.5.56.apk',
      'https://gh-proxy.org/https://github.com/sunweidong772-blip/couple-space-clay/releases/download/v1.5.56/Aimely-v1.5.56.apk',
      'https://github.com/sunweidong772-blip/couple-space-clay/releases/download/v1.5.56/Aimely-v1.5.56.apk'),
    'changelog', changelog)
  from public.app_version where id = 1;
$$;
grant execute on function public.get_app_version() to anon, authenticated;
