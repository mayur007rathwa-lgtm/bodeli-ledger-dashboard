-- Division admin can make / stop the staff mobile link of any SDN's DC order (safe to run again; touches only bd_dc_share).
-- Run AFTER supabase/staff-link.sql, sdn-users.sql and dc-history.sql. Supabase -> SQL Editor -> New query -> paste all -> Run.
-- The link still belongs to the SDN login (owner), so staff remarks reach that SDN and the Division admin, as before.

-- 1) Who made the link (for DC History). Links made before this stay empty = made by the owner.
alter table public.bd_dc_share add column if not exists created_by text;
alter table public.bd_dc_share alter column created_by set default public.bd_email();

-- 2) Own links as before; the Division admin also for SDN logins. The Billing Section and other SDNs cannot.
drop policy if exists bd_dc_share_ins on public.bd_dc_share;
drop policy if exists bd_dc_share_upd on public.bd_dc_share;
create policy bd_dc_share_ins on public.bd_dc_share for insert to authenticated
  with check (public.bd_email() <> '' and created_by = public.bd_email() and expires_at <= now() + interval '31 days'
    and (owner = public.bd_email()
      or (public.bd_is_admin() and exists (select 1 from public.bd_users u where lower(trim(u.email)) = owner and u.role = 'sdn'))));
create policy bd_dc_share_upd on public.bd_dc_share for update to authenticated
  using (owner = public.bd_email() or public.bd_is_admin())
  with check ((owner = public.bd_email() or public.bd_is_admin()) and expires_at <= now() + interval '31 days');

notify pgrst, 'reload schema';

-- 3) Check: must show 1 row, admin_link_ready = true.
select count(*) = 2 as admin_link_ready from pg_policies
 where schemaname = 'public' and tablename = 'bd_dc_share' and policyname in ('bd_dc_share_ins', 'bd_dc_share_upd')
   and coalesce(qual, '') || coalesce(with_check, '') like '%bd_is_admin%';
