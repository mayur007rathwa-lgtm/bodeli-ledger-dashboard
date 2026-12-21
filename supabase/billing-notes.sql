-- Bodeli dashboard - Billing Section login + Guideline & Notes files (safe to run again).
-- Run AFTER sdn-users.sql and settings.sql, once, in Supabase > SQL Editor (Mayur Sir's ask, 21-Dec-2026).
--
-- * Billing Section login (billing@kj-bodeli.in, role 'billing' in bd_users): reads every SDN master file and the
--   DC orders / remarks of every login (view only in the dashboard). It has no Division admin panel and cannot upload
--   master files. Like every login it keeps its own 117PRT / G22 / 134 files in payment/user/BILLING_KJ_BODELI_IN/.
-- * Guideline & Notes: files at notes/... in the ledger bucket. Every signed-in login reads them; only the Division
--   admin uploads / deletes (the existing ledger_admin_* rules from setup.sql).
-- Storage rules of other apps in this Supabase project are not touched.

-- 1) Role 'billing' in bd_users
alter table public.bd_users drop constraint if exists bd_users_role_check;
alter table public.bd_users add constraint bd_users_role_check check (role in ('admin', 'sdn', 'billing'));

create or replace function public.bd_is_billing() returns boolean
language sql stable security definer set search_path = public as $$
  select exists (select 1 from public.bd_users u where lower(trim(u.email)) = public.bd_email() and u.role = 'billing')
$$;
grant execute on function public.bd_is_billing() to anon, authenticated;

-- bd_me now also says billing true / false.
create or replace function public.bd_me() returns json
language sql stable security definer set search_path = public as $$
  select json_build_object(
    'email', public.bd_email(),
    'admin', public.bd_is_admin(),
    'billing', public.bd_is_billing(),
    'sdns', coalesce((select u.sdns from public.bd_users u where lower(trim(u.email)) = public.bd_email() and u.role = 'sdn'), '{}'::text[]))
$$;
grant execute on function public.bd_me() to anon, authenticated;

-- 2) Ledger bucket read rule: as before, plus Billing Section reads everything, and every login reads notes/*.
drop policy if exists "ledger_read" on storage.objects;
create policy "ledger_read" on storage.objects for select to authenticated using (
  bucket_id = 'ledger' and (
    public.bd_is_admin()
    or public.bd_is_billing()
    or public.bd_own_pay_folder(name)
    or (storage.foldername(name))[1] = 'notes'
    or (cardinality(public.bd_my_sdn_keys()) > 0 and (
          name in ('master/index.json', 'master/history.json')
          or ((storage.foldername(name))[1] = 'sdn' and (storage.foldername(name))[2] = any (public.bd_my_sdn_keys()))))));

-- 3) The Billing Section login itself. It is made with a random password: after running this file, set its
--    password from the dashboard: Division admin > ☰ > Settings > "Bodeli Division Billing Section" > Set password.
create extension if not exists pgcrypto with schema extensions;
do $$
declare uid uuid;
begin
  select id into uid from auth.users where lower(email) = 'billing@kj-bodeli.in';
  if uid is null then
    uid := gen_random_uuid();
    insert into auth.users (instance_id, id, aud, role, email, encrypted_password, email_confirmed_at,
                            raw_app_meta_data, raw_user_meta_data, created_at, updated_at,
                            confirmation_token, email_change, email_change_token_new, recovery_token)
    values ('00000000-0000-0000-0000-000000000000', uid, 'authenticated', 'authenticated', 'billing@kj-bodeli.in',
            extensions.crypt(gen_random_uuid()::text, extensions.gen_salt('bf')), now(),
            '{"provider":"email","providers":["email"]}', '{}', now(), now(), '', '', '', '');
    insert into auth.identities (id, user_id, provider_id, identity_data, provider, last_sign_in_at, created_at, updated_at)
    values (gen_random_uuid(), uid, uid::text,
            json_build_object('sub', uid::text, 'email', 'billing@kj-bodeli.in', 'email_verified', true)::jsonb,
            'email', now(), now(), now());
  end if;
end $$;

insert into public.bd_users (email, role, sdns) values ('billing@kj-bodeli.in', 'billing', '{}')
on conflict (email) do update set role = 'billing', sdns = '{}', updated_at = now();

-- Check
select email, role, sdns from public.bd_users order by role, email;
select policyname, cmd from pg_policies where schemaname = 'storage' and tablename = 'objects' and policyname like 'ledger%' order by 1;
