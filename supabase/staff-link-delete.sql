-- Deleted DC order => its staff mobile link stops (safe to run again; touches only bd_dc_* objects).
-- Run AFTER supabase/staff-link.sql. Supabase -> SQL Editor -> New query -> paste all -> Run.

-- 1) Mark a link whose DC order was deleted (the app sets it when Delete is pressed in DC Report).
alter table public.bd_dc_share add column if not exists deleted_at timestamptz;

-- 2) Staff page asks why a link does not open: 'deleted', 'stopped', 'expired', 'live' (null = wrong link).
create or replace function public.bd_share_status(p_token text) returns text
language sql stable security definer set search_path = public as $$
  select case when s.deleted_at is not null then 'deleted'
              when s.revoked then 'stopped'
              when s.expires_at <= now() then 'expired'
              else 'live' end
  from public.bd_dc_share s where s.token = p_token
$$;
revoke all on function public.bd_share_status(text) from public;
grant execute on function public.bd_share_status(text) to anon, authenticated;

-- 3) One-time clean-up: DC orders deleted BEFORE this fix still had live links.
--    A DC order's file is <login folder>/dc/<order id>.json.gz in the 'ledger' bucket; no file = order deleted.
update public.bd_dc_share s
   set revoked = true, deleted_at = coalesce(s.deleted_at, now())
 where s.deleted_at is null
   and not exists (select 1 from storage.objects o
                    where o.bucket_id = 'ledger'
                      and o.name like 'payment/user/%/dc/' || s.order_id || '.json.gz');

-- 4) Check: links per status (deleted ones can no longer be opened or take remarks).
select case when deleted_at is not null then 'deleted' when revoked then 'stopped'
            when expires_at <= now() then 'expired' else 'live' end as status, count(*) as links
  from public.bd_dc_share group by 1 order by 1;
