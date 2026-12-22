-- Permanent DC activity history (safe to run again; touches only bd_dc_* objects and the dc/ files of the ledger bucket).
-- Rows can only be added: no login, the Division admin included, can change or delete them.

create table if not exists public.bd_dc_history (
  id bigserial primary key,
  owner text not null default public.bd_email(),           -- login that did it
  eid text not null,                                       -- made by the app, so a retry is not saved twice
  at timestamptz not null default now(),                   -- time of the activity
  kind text not null,                                      -- remark, order_issue, order_again, order_staff, order_delete, link_stop
  consumer_no text,
  order_id text,
  data jsonb not null default '{}'::jsonb,
  logged_at timestamptz not null default now(),            -- server time, cannot be sent by the app
  unique (owner, eid)
);
create index if not exists bd_dc_history_no on public.bd_dc_history (consumer_no);
create index if not exists bd_dc_history_order on public.bd_dc_history (order_id);
create index if not exists bd_dc_history_at on public.bd_dc_history (at);
create index if not exists bd_dc_staff_rmk_no on public.bd_dc_staff_rmk (consumer_no);
create index if not exists bd_dc_staff_rmk_order on public.bd_dc_staff_rmk (order_id);

alter table public.bd_dc_history enable row level security;
drop policy if exists bd_dc_history_sel on public.bd_dc_history;
drop policy if exists bd_dc_history_ins on public.bd_dc_history;
create policy bd_dc_history_sel on public.bd_dc_history for select to authenticated
  using (owner = public.bd_email() or public.bd_is_admin() or public.bd_is_billing());
create policy bd_dc_history_ins on public.bd_dc_history for insert to authenticated
  with check (owner = public.bd_email() and public.bd_email() <> '' and not public.bd_is_billing());

revoke all on public.bd_dc_history from anon, authenticated;
grant select on public.bd_dc_history to authenticated;
grant insert (eid, at, kind, consumer_no, order_id, data) on public.bd_dc_history to authenticated;
grant usage on sequence public.bd_dc_history_id_seq to authenticated;

-- History, staff remarks and staff links (they hold the consumer list of deleted DC orders) are never erased.
create or replace function public.bd_dc_keep() returns trigger
language plpgsql set search_path = public as $$
begin
  raise exception 'DC history is permanent: % on % is not allowed.', tg_op, tg_table_name;
end $$;

drop trigger if exists bd_dc_history_keep on public.bd_dc_history;
drop trigger if exists bd_dc_history_keep_all on public.bd_dc_history;
drop trigger if exists bd_dc_staff_rmk_keep on public.bd_dc_staff_rmk;
drop trigger if exists bd_dc_staff_rmk_keep_all on public.bd_dc_staff_rmk;
drop trigger if exists bd_dc_share_keep on public.bd_dc_share;
drop trigger if exists bd_dc_share_keep_all on public.bd_dc_share;
create trigger bd_dc_history_keep before update or delete on public.bd_dc_history for each row execute function public.bd_dc_keep();
create trigger bd_dc_history_keep_all before truncate on public.bd_dc_history for each statement execute function public.bd_dc_keep();
create trigger bd_dc_staff_rmk_keep before update or delete on public.bd_dc_staff_rmk for each row execute function public.bd_dc_keep();
create trigger bd_dc_staff_rmk_keep_all before truncate on public.bd_dc_staff_rmk for each statement execute function public.bd_dc_keep();
create trigger bd_dc_share_keep before delete on public.bd_dc_share for each row execute function public.bd_dc_keep();
create trigger bd_dc_share_keep_all before truncate on public.bd_dc_share for each statement execute function public.bd_dc_keep();
drop policy if exists bd_dc_share_del on public.bd_dc_share;
revoke delete on public.bd_dc_share from authenticated;

-- Billing Section (view only) sees staff remarks too, as it already sees the office remarks.
drop policy if exists bd_dc_staff_rmk_sel on public.bd_dc_staff_rmk;
create policy bd_dc_staff_rmk_sel on public.bd_dc_staff_rmk for select to authenticated
  using (owner = public.bd_email() or public.bd_is_admin() or public.bd_is_billing());

-- Newest staff remark of each consumer, of any age (the reader's own row rules apply).
create or replace view public.bd_dc_staff_last with (security_invoker = on) as
  select distinct on (owner, consumer_no) id, owner, consumer_no, order_id, r, staff, at
  from public.bd_dc_staff_rmk order by owner, consumer_no, at desc, id desc;
revoke all on public.bd_dc_staff_last from anon, authenticated;
grant select on public.bd_dc_staff_last to authenticated;

-- Saved DC order files (payment/user/<LOGIN>/dc/...) cannot be deleted by any login. Other files are not affected.
drop policy if exists ledger_dc_keep on storage.objects;
create policy ledger_dc_keep on storage.objects as restrictive for delete to authenticated
  using (not (bucket_id = 'ledger' and coalesce((storage.foldername(name))[1], '') = 'payment' and coalesce((storage.foldername(name))[4], '') = 'dc'));

notify pgrst, 'reload schema';
