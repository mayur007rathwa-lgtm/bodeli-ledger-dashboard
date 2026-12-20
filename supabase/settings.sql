-- Bodeli dashboard - Settings: Division admin sets the password of an office login (safe to run again).
-- Run AFTER sdn-users.sql (it uses bd_is_admin). Run once in Supabase > SQL Editor.
--
-- * Every login changes its OWN password from Settings in the dashboard (Supabase Auth, no SQL needed).
-- * The Division admin can also set a new password for any office login (*@kj-bodeli.in) from Settings.
--   Only @kj-bodeli.in logins can be changed here, so logins of other apps in this Supabase project are never touched.

create extension if not exists pgcrypto with schema extensions;

create or replace function public.bd_admin_set_password(p_email text, p_password text) returns void
language plpgsql security definer set search_path = public, extensions as $$
declare n int;
begin
  if not public.bd_is_admin() then
    raise exception 'Only the Division admin can set passwords.';
  end if;
  if length(coalesce(p_password, '')) < 6 then
    raise exception 'Password must have at least 6 characters.';
  end if;
  if lower(trim(coalesce(p_email, ''))) not like '%@kj-bodeli.in' then
    raise exception 'Only office logins (@kj-bodeli.in) can be changed here.';
  end if;
  update auth.users
     set encrypted_password = extensions.crypt(p_password, extensions.gen_salt('bf')),
         updated_at = now()
   where lower(email) = lower(trim(p_email));
  get diagnostics n = row_count;
  if n = 0 then
    raise exception 'Login % was not found in Supabase Authentication.', p_email;
  end if;
end $$;

revoke all on function public.bd_admin_set_password(text, text) from public, anon;
grant execute on function public.bd_admin_set_password(text, text) to authenticated;
