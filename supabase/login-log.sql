-- Login Activity: which login, from which device, how many times and when (safe to run again; touches only bd_login_log).
-- Run AFTER supabase/sdn-users.sql. Supabase -> SQL Editor -> New query -> paste all -> Run.
-- Login name and time come from the server, not from the app. Only the Division admin can read the record;
-- no login can change or delete it. Only the device type is saved: no password, location, IP address or phone number.

create table if not exists public.bd_login_log (
  id bigserial primary key,
  eid text not null unique,                -- made by the app for each login, so a retry is not counted twice
  email text not null,
  at timestamptz not null default now(),
  device_code text not null default '',    -- made once in each browser, tells two similar devices apart
  device text not null default '',         -- for example: Samsung SM-A155F, iPhone, Windows PC
  os text not null default '',
  browser text not null default ''
);
create index if not exists bd_login_log_at on public.bd_login_log (at);

alter table public.bd_login_log enable row level security;
drop policy if exists bd_login_log_sel on public.bd_login_log;
create policy bd_login_log_sel on public.bd_login_log for select to authenticated using (public.bd_is_admin());
revoke all on public.bd_login_log from anon, authenticated;
grant select on public.bd_login_log to authenticated;

-- The app calls this once after each login with a password. Logins of other apps in this project are not saved.
create or replace function public.bd_log_login(p_eid text, p_code text, p_device text, p_os text, p_browser text) returns void
language plpgsql security definer set search_path = public as $$
begin
  if coalesce(p_eid, '') = '' then raise exception 'eid is needed'; end if;
  if not (public.bd_is_admin() or exists (select 1 from public.bd_users u where lower(trim(u.email)) = public.bd_email())) then return; end if;
  insert into public.bd_login_log (eid, email, device_code, device, os, browser)
  values (left(p_eid, 60), public.bd_email(), left(coalesce(p_code, ''), 12), left(coalesce(p_device, ''), 80), left(coalesce(p_os, ''), 40), left(coalesce(p_browser, ''), 40))
  on conflict (eid) do nothing;
end $$;
revoke all on function public.bd_log_login(text, text, text, text, text) from public, anon;
grant execute on function public.bd_log_login(text, text, text, text, text) to authenticated;

notify pgrst, 'reload schema';

-- Check: must show 1 row, login_record_ready = true.
select to_regclass('public.bd_login_log') is not null and to_regprocedure('public.bd_log_login(text,text,text,text,text)') is not null as login_record_ready;
