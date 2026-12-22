-- Aimely Plus 退订邮件队列: refund_records 落账即入队, member-email 函数发送
-- 文案东东定版(2026-12-22): 主题 Aimely Plus 退订成功，权益已回收
create table if not exists public.refund_email_outbox (
  id uuid primary key default gen_random_uuid(),
  refund_record_id uuid unique,
  couple_code text not null,
  order_no text not null default '',
  plan text not null default '',
  amount_fen int not null,
  days_revoked int not null default 0,
  created_at timestamptz not null default now(),
  sent_at timestamptz,
  attempts int not null default 0,
  last_error text
);
alter table public.refund_email_outbox enable row level security;
grant select, insert, update on public.refund_email_outbox to service_role;

create or replace function public._queue_refund_email()
returns trigger language plpgsql security definer set search_path = public as $$
declare v_plan text;
begin
  if new.couple_code is null or coalesce(new.amount_fen,0) <= 0 then return new; end if;
  if new.action not in ('auto_refund','refund') then return new; end if;
  select plan into v_plan from public.pay_orders where order_no = new.order_no;
  insert into public.refund_email_outbox(refund_record_id, couple_code, order_no, plan, amount_fen, days_revoked)
  values (new.id, new.couple_code, coalesce(new.order_no,''), coalesce(v_plan,''), new.amount_fen, new.days_revoked)
  on conflict (refund_record_id) do nothing;
  return new;
end $$;
drop trigger if exists refund_records_email_notify on public.refund_records;
create trigger refund_records_email_notify
  after insert on public.refund_records
  for each row execute function public._queue_refund_email();

-- 回填: 体验档一分钱退款(2026-12-22)回收时邮件队列还没建, 补入队发定版退订邮件
insert into public.refund_email_outbox(refund_record_id, couple_code, order_no, plan, amount_fen, days_revoked)
select r.id, r.couple_code, r.order_no, coalesce(o.plan,''), r.amount_fen, r.days_revoked
from public.refund_records r
left join public.pay_orders o on o.order_no = r.order_no
where r.order_no = 'XV17979487743054445' and r.couple_code is not null and coalesce(r.amount_fen,0) > 0
on conflict (refund_record_id) do nothing;
notify pgrst, 'reload schema';
