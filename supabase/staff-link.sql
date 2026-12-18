-- Staff mobile link for DC orders (safe to run again; touches only bd_dc_* objects).
-- An SDN login shares one issued DC order as a secret link (staff.html#<token>).
-- The staff opens it without a login: they see only that order's consumers and can save remarks.
-- Remarks go to bd_dc_staff_rmk; the SDN login (and Division admin) read them back into the app.

create table if not exists public.bd_dc_share (
  token text primary key check (length(token) >= 24),
  owner text not null default public.bd_email(),          -- login email that issued the order
  order_id text not null,
  meta jsonb not null,                                     -- date, staff, n, total, sdns, at, kinds (remark list of the app)
  rows jsonb not null,                                     -- consumers of the order (only the fields staff need)
  expires_at timestamptz not null,
  revoked boolean not null default false,
  created_at timestamptz not null default now()
);
create index if not exists bd_dc_share_owner on public.bd_dc_share (owner);

create table if not exists public.bd_dc_staff_rmk (
  id bigserial primary key,
  token text not null,
  owner text not null,
  order_id text not null,
  consumer_no text not null,
  r jsonb not null,                                        -- {t, d, r, a, c, x} like the app's remarks
  staff text not null default '',
  at timestamptz not null default now()
);
create index if not exists bd_dc_staff_rmk_owner on public.bd_dc_staff_rmk (owner, at);

alter table public.bd_dc_share enable row level security;
alter table public.bd_dc_staff_rmk enable row level security;

-- Owner (or Division admin) manages own links; nobody else reads the tables directly.
drop policy if exists bd_dc_share_sel on public.bd_dc_share;
drop policy if exists bd_dc_share_ins on public.bd_dc_share;
drop policy if exists bd_dc_share_upd on public.bd_dc_share;
drop policy if exists bd_dc_share_del on public.bd_dc_share;
create policy bd_dc_share_sel on public.bd_dc_share for select to authenticated using (owner = public.bd_email() or public.bd_is_admin());
create policy bd_dc_share_ins on public.bd_dc_share for insert to authenticated with check (owner = public.bd_email() and public.bd_email() <> '' and expires_at <= now() + interval '31 days');
create policy bd_dc_share_upd on public.bd_dc_share for update to authenticated using (owner = public.bd_email()) with check (owner = public.bd_email() and expires_at <= now() + interval '31 days');
create policy bd_dc_share_del on public.bd_dc_share for delete to authenticated using (owner = public.bd_email());

drop policy if exists bd_dc_staff_rmk_sel on public.bd_dc_staff_rmk;
create policy bd_dc_staff_rmk_sel on public.bd_dc_staff_rmk for select to authenticated using (owner = public.bd_email() or public.bd_is_admin());

revoke all on public.bd_dc_share, public.bd_dc_staff_rmk from anon;
grant select, insert, update, delete on public.bd_dc_share to authenticated;
grant select on public.bd_dc_staff_rmk to authenticated;

-- Staff: open a link. Returns null when the link is wrong, stopped or expired.
create or replace function public.bd_share_get(p_token text) returns json
language sql stable security definer set search_path = public as $$
  select json_build_object(
    'meta', s.meta, 'rows', s.rows, 'expires_at', s.expires_at,
    'rmk', coalesce((select json_object_agg(x.consumer_no, json_build_object('r', x.r, 'staff', x.staff, 'at', x.at))
                     from (select distinct on (consumer_no) consumer_no, r, staff, at from public.bd_dc_staff_rmk
                           where token = s.token order by consumer_no, at desc) x), '{}'::json))
  from public.bd_dc_share s
  where s.token = p_token and not s.revoked and s.expires_at > now()
$$;

-- Staff: save one remark. Checks the link, the consumer (must be in the order) and the remark kind (must be in the app's list).
create or replace function public.bd_share_remark(p_token text, p_no text, p_r jsonb, p_staff text) returns timestamptz
language plpgsql security definer set search_path = public as $$
declare s public.bd_dc_share; clean jsonb := '{}'::jsonb; k text; t timestamptz;
begin
  select * into s from public.bd_dc_share where token = p_token and not revoked and expires_at > now();
  if not found then raise exception 'This link is stopped or has expired.'; end if;
  if not exists (select 1 from jsonb_array_elements(s.rows) e where e->>'consumer_no' = p_no) then raise exception 'Consumer is not in this DC order.'; end if;
  if jsonb_typeof(p_r) <> 'object' or not (s.meta->'kinds') ? coalesce(p_r->>'t', '') then raise exception 'Pick a remark from the list.'; end if;
  foreach k in array array['t', 'd', 'r', 'a', 'c', 'x'] loop
    if p_r ? k and coalesce(p_r->>k, '') <> '' then clean := clean || jsonb_build_object(k, left(p_r->>k, 200)); end if;
  end loop;
  if (select count(*) from public.bd_dc_staff_rmk where token = p_token) >= 3000 then raise exception 'Too many remarks on this link.'; end if;
  insert into public.bd_dc_staff_rmk (token, owner, order_id, consumer_no, r, staff)
  values (p_token, s.owner, s.order_id, p_no, clean, left(coalesce(trim(p_staff), ''), 60)) returning at into t;
  return t;
end $$;

revoke all on function public.bd_share_get(text), public.bd_share_remark(text, text, jsonb, text) from public;
grant execute on function public.bd_share_get(text), public.bd_share_remark(text, text, jsonb, text) to anon, authenticated;
