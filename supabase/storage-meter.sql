-- Storage meter for the Division admin panel (safe to run again; only reads sizes).
create or replace function public.bd_storage_use() returns json
language plpgsql stable security definer set search_path = public as $$
begin
  if not public.bd_is_admin() then raise exception 'Only the Division admin can see storage use.'; end if;
  return json_build_object(
    'db', pg_database_size(current_database()),
    'db_dash', (select coalesce(sum(pg_total_relation_size(c.oid)), 0) from pg_class c join pg_namespace n on n.oid = c.relnamespace
                where n.nspname = 'public' and c.relkind = 'r' and c.relname like 'bd\_%'),
    'db_other', (select coalesce(sum(pg_total_relation_size(c.oid)), 0) from pg_class c join pg_namespace n on n.oid = c.relnamespace
                 where n.nspname = 'public' and c.relkind = 'r' and c.relname not like 'bd\_%'),
    'files', (select coalesce(json_object_agg(x.k, x.b), '{}'::json) from (
      select case when bucket_id <> 'ledger' then 'other'
                  when split_part(name, '/', 1) in ('master', 'sdn') then 'master'
                  when split_part(name, '/', 1) = 'payment' and split_part(name, '/', 4) = 'dc' then 'dc'
                  when split_part(name, '/', 1) in ('payment', 'notes') then split_part(name, '/', 1)
                  else 'other' end as k, sum(coalesce((metadata->>'size')::bigint, 0)) as b
      from storage.objects group by 1) x));
end $$;
revoke all on function public.bd_storage_use() from public, anon;
grant execute on function public.bd_storage_use() to authenticated;
notify pgrst, 'reload schema';
