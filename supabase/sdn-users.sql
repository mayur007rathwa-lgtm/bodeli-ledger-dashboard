-- Bodeli dashboard - SDN wise logins and Division admins (safe to run again).
-- Run AFTER setup.sql. It adds the bd_users table and changes ONLY the ledger bucket's read rule
-- (SECURE, Mayur Sir's choice 18-Dec-2026). Rules of other apps in the same Supabase project are not touched.
--
-- Who sees what:
--   * Division admin (mayur007rathwa@gmail.com, or role 'admin' in bd_users): every SDN, upload, delete, Users panel.
--   * SDN login (role 'sdn' in bd_users): the server gives it only the SDN files in its sdns column (sdn/<SDN>/...).
--   * Not signed in, or a login not listed in bd_users: no master file.
-- The logins themselves are made in Supabase > Authentication > Users. The dashboard's Users panel
-- (Division admin only) fills bd_users.

create table if not exists public.bd_users (
  email text primary key,
  role text not null default 'sdn' check (role in ('admin', 'sdn')),
  sdns text[] not null default '{}',
  updated_at timestamptz not null default now()
);
alter table public.bd_users enable row level security;

-- The signed-in email (small letters, no spaces).
create or replace function public.bd_email() returns text
language sql stable as $$ select lower(trim(coalesce(auth.jwt() ->> 'email', ''))) $$;

-- Folder name of an SDN in Storage: capital letters, every other sign becomes _ (PAVI JETPUR -> PAVI_JETPUR).
create or replace function public.bd_sdn_key(s text) returns text
language sql immutable as $$ select trim(both '_' from regexp_replace(upper(coalesce(s, '')), '[^A-Z0-9]+', '_', 'g')) $$;

-- Division admin: the main admin email, or role 'admin' in bd_users. security definer, so it can read bd_users.
create or replace function public.bd_is_admin() returns boolean
language sql stable security definer set search_path = public as $$
  select public.bd_email() = 'mayur007rathwa@gmail.com'
      or exists (select 1 from public.bd_users u where lower(trim(u.email)) = public.bd_email() and u.role = 'admin')
$$;

-- Storage folder names of the SDNs this login may read.
create or replace function public.bd_my_sdn_keys() returns text[]
language sql stable security definer set search_path = public as $$
  select coalesce(array_agg(distinct public.bd_sdn_key(s)), '{}')
  from public.bd_users u, unnest(u.sdns) s
  where lower(trim(u.email)) = public.bd_email() and u.role = 'sdn'
$$;

-- True when a Storage path is in the signed-in login's own payment folder payment/user/<LOGIN>/.
create or replace function public.bd_own_pay_folder(name text) returns boolean
language sql stable as $$
  select public.bd_email() <> ''
     and (storage.foldername(name))[1] = 'payment'
     and (storage.foldername(name))[2] = 'user'
     and (storage.foldername(name))[3] = public.bd_sdn_key(public.bd_email())
$$;
grant execute on function public.bd_own_pay_folder(text) to authenticated;

-- What the dashboard needs after sign in.
create or replace function public.bd_me() returns json
language sql stable security definer set search_path = public as $$
  select json_build_object(
    'email', public.bd_email(),
    'admin', public.bd_is_admin(),
    'sdns', coalesce((select u.sdns from public.bd_users u where lower(trim(u.email)) = public.bd_email() and u.role = 'sdn'), '{}'::text[]))
$$;

-- Logins that exist in Authentication > Users (Division admin only), to pick from in the Users panel.
create or replace function public.bd_auth_emails() returns setof text
language sql stable security definer set search_path = public, auth as $$
  select lower(email::text) from auth.users where public.bd_is_admin() and email is not null order by 1
$$;

revoke all on function public.bd_auth_emails() from public, anon;
grant execute on function public.bd_email(), public.bd_sdn_key(text), public.bd_is_admin(), public.bd_my_sdn_keys(), public.bd_me() to anon, authenticated;
grant execute on function public.bd_auth_emails() to authenticated;

-- bd_users: each login reads its own row; only the Division admin reads all and makes changes.
drop policy if exists "bd_users_read" on public.bd_users;
drop policy if exists "bd_users_admin_write" on public.bd_users;
create policy "bd_users_read" on public.bd_users for select to authenticated
  using (public.bd_is_admin() or lower(trim(email)) = public.bd_email());
create policy "bd_users_admin_write" on public.bd_users for all to authenticated
  using (public.bd_is_admin()) with check (public.bd_is_admin());
grant select, insert, update, delete on public.bd_users to authenticated;

-- Ledger bucket read rule: sign in needed. Division admin reads everything. An SDN login reads the file lists
-- (master/*.json) and its own SDN folders sdn/<SDN>/... Every login reads only its own payment folder.
drop policy if exists "ledger_read_all" on storage.objects;
drop policy if exists "ledger_read" on storage.objects;
create policy "ledger_read" on storage.objects for select to authenticated using (
  bucket_id = 'ledger' and (
    public.bd_is_admin()
    or public.bd_own_pay_folder(name)
    or (cardinality(public.bd_my_sdn_keys()) > 0 and (
          name in ('master/index.json', 'master/history.json')
          or ((storage.foldername(name))[1] = 'sdn' and (storage.foldername(name))[2] = any (public.bd_my_sdn_keys()))))));

-- 117PRT / G22 uploads of each login: payment/user/<LOGIN>/... (LOGIN = email in capitals, signs as _).
-- Each login saves, replaces and deletes only its own files, and no other login sees them.
drop policy if exists "ledger_own_pay_insert" on storage.objects;
drop policy if exists "ledger_own_pay_update" on storage.objects;
drop policy if exists "ledger_own_pay_delete" on storage.objects;
create policy "ledger_own_pay_insert" on storage.objects for insert to authenticated
  with check (bucket_id = 'ledger' and public.bd_own_pay_folder(name));
create policy "ledger_own_pay_update" on storage.objects for update to authenticated
  using (bucket_id = 'ledger' and public.bd_own_pay_folder(name)) with check (bucket_id = 'ledger' and public.bd_own_pay_folder(name));
create policy "ledger_own_pay_delete" on storage.objects for delete to authenticated
  using (bucket_id = 'ledger' and public.bd_own_pay_folder(name));

-- First logins (change any time from the dashboard's Users panel).
-- chhotaudepur2@ and kawant2@ must also be made in Supabase > Authentication > Users (with a password).
insert into public.bd_users (email, role, sdns) values
  ('div@kj-bodeli.in', 'admin', '{}'),
  ('bodeli@kj-bodeli.in', 'sdn', '{BODELI}'),
  ('chhotaudepur@kj-bodeli.in', 'sdn', '{CHHOTAUDAIPUR}'),
  ('chhotaudepur2@kj-bodeli.in', 'sdn', '{CHHOTAUDEPUR-2}'),
  ('kawant@kj-bodeli.in', 'sdn', '{KWANT}'),
  ('kawant2@kj-bodeli.in', 'sdn', '{KAWANT-2}'),
  ('naswadi@kj-bodeli.in', 'sdn', '{NASWADI}'),
  ('pavijetpur@kj-bodeli.in', 'sdn', '{PAVI JETPUR}'),
  ('tejgadh@kj-bodeli.in', 'sdn', '{TEJGADH}')
on conflict (email) do nothing;

-- Check
select policyname, cmd from pg_policies where schemaname = 'storage' and tablename = 'objects' and policyname like 'ledger%' order by 1;
