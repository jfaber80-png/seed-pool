-- Adds: player emails for the pool's manager, how each entry settled, and the opt-in for news of new games.
alter table public.profiles add column if not exists wants_alerts boolean not null default false, add column if not exists alerts_changed_at timestamptz;

-- Kept apart from entries, which every member of a pool can read.
create table if not exists public.entry_private (
  entry_id uuid primary key references public.entries(id) on delete cascade,
  email text, settled_by text check (settled_by in ('Cash', 'Check', 'Venmo', 'PayPal', 'Zelle', 'Cash App', 'Other')));
alter table public.entry_private enable row level security;
revoke all on public.entry_private from public, anon, authenticated;
grant all on public.entry_private to service_role;

-- Only the pool's manager gets rows. The email is the account's own, or the one kept for an entry without an account.
create or replace function public.pool_private(p_pool uuid) returns table (entry_id uuid, email text, settled_by text)
language sql stable security definer set search_path = '' as $$
  select e.id, coalesce(u.email::text, x.email), x.settled_by from public.entries e
  left join auth.users u on u.id = e.user_id left join public.entry_private x on x.entry_id = e.id
  where e.pool_id = p_pool and public.is_manager(p_pool) $$;

create or replace function public.set_settled_by(p_entry uuid, p_source text) returns void language plpgsql security definer set search_path = '' as $$
begin
  if not exists (select 1 from public.entries e where e.id = p_entry and public.is_manager(e.pool_id)) then raise exception 'Only the pool manager can do that'; end if;
  insert into public.entry_private (entry_id, settled_by) values (p_entry, nullif(p_source, '')) on conflict (entry_id) do update set settled_by = excluded.settled_by;
end $$;

create or replace function public.set_alerts(p_on boolean) returns void language sql security definer set search_path = '' as $$
  update public.profiles set wants_alerts = p_on, alerts_changed_at = now() where id = (select auth.uid()) and wants_alerts is distinct from p_on $$;

create or replace function public.alert_list() returns table (email text, name text, since timestamptz) language plpgsql stable security definer set search_path = '' as $$
begin
  if not public.is_site_admin() then raise exception 'Site admins only'; end if;
  return query select u.email::text, p.display_name, p.alerts_changed_at from public.profiles p join auth.users u on u.id = p.id where p.wants_alerts order by u.email;
end $$;

revoke execute on function public.pool_private(uuid), public.set_settled_by(uuid, text), public.set_alerts(boolean), public.alert_list() from public, anon;
grant execute on function public.pool_private(uuid), public.set_settled_by(uuid, text), public.set_alerts(boolean), public.alert_list() to authenticated;

-- Made-up addresses for the test pool's made-up players. example.com never delivers mail.
insert into public.entry_private (entry_id, email)
  select e.id, lower(regexp_replace(e.player_name || '.' || e.name, '[^A-Za-z.]+', '', 'g')) || '@example.com' from public.entries e join public.pools p on p.id = e.pool_id
  where p.season_id = '2026-test' and e.user_id is null on conflict (entry_id) do nothing;
