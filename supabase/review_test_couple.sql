-- 微信小程序审核测试情侣码: 520520
-- 背景: 1.1.1 审核被驳回(虚拟商品须接官方小程序虚拟支付, 含 iOS 端)。
-- 审核员没有 Aimely App 绑定账号, 填任意情侣码都会被 check_couple_code 拦下,
-- 走不到虚拟支付页。这里建一对真实绑定的测试账号 + 情侣码 520520,
-- 审核备注里写明填 520520 即可选套餐进支付页拉起虚拟支付(iOS 为 Apple 支付)。
-- 测试账号无密码不可登录(example.com 邮箱), 会员若真开通只落在测试码上,
-- 不影响任何真实用户。可重复执行; 若 520520 已被真实用户占用则报错停下换码。
do $$
declare
  a_id uuid;
  b_id uuid;
  existing public.pair_codes;
begin
  select id into a_id from auth.users where email = 'aimely-review-a@example.com';
  if a_id is null then
    a_id := gen_random_uuid();
    insert into auth.users (id, instance_id, aud, role, email,
      encrypted_password, email_confirmed_at, created_at, updated_at,
      raw_app_meta_data, raw_user_meta_data)
    values (a_id, '00000000-0000-0000-0000-000000000000', 'authenticated',
      'authenticated', 'aimely-review-a@example.com', '',
      now(), now(), now(),
      '{"provider":"email","providers":["email"]}'::jsonb,
      '{"nickname":"审核测试A"}'::jsonb);
  end if;
  select id into b_id from auth.users where email = 'aimely-review-b@example.com';
  if b_id is null then
    b_id := gen_random_uuid();
    insert into auth.users (id, instance_id, aud, role, email,
      encrypted_password, email_confirmed_at, created_at, updated_at,
      raw_app_meta_data, raw_user_meta_data)
    values (b_id, '00000000-0000-0000-0000-000000000000', 'authenticated',
      'authenticated', 'aimely-review-b@example.com', '',
      now(), now(), now(),
      '{"provider":"email","providers":["email"]}'::jsonb,
      '{"nickname":"审核测试B"}'::jsonb);
  end if;

  select * into existing from public.pair_codes where code = '520520';
  if existing.code is not null
     and (existing.user_id <> a_id or existing.bound_user_id is distinct from b_id) then
    raise exception 'REVIEW_CODE_520520_TAKEN_BY_REAL_USER';
  end if;
  -- 测试账号若已挂在别的码上先清掉, 保证一账号一码
  delete from public.pair_codes
   where code <> '520520' and (user_id in (a_id, b_id) or bound_user_id in (a_id, b_id));
  insert into public.pair_codes (code, user_id, bound_user_id)
  values ('520520', a_id, b_id)
  on conflict (code) do update
    set user_id = excluded.user_id, bound_user_id = excluded.bound_user_id,
        updated_at = now();

  if exists (select 1 from information_schema.tables
             where table_schema = 'public' and table_name = 'profiles') then
    insert into public.profiles (user_id, email, nickname)
    values (a_id, 'aimely-review-a@example.com', '审核测试A'),
           (b_id, 'aimely-review-b@example.com', '审核测试B')
    on conflict (user_id) do update
      set nickname = excluded.nickname, updated_at = now();
  end if;
end $$;
