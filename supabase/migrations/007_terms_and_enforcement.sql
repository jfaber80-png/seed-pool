-- Adds: a record of who accepted which version of the terms, suspension of pools and accounts, and a log of every suspension.
-- Safe to run twice.
begin;
alter table public.site_settings add column if not exists terms_version text not null default '2026-12-27';
update public.site_settings set terms_version = '2026-12-27' where terms_version < '2026-12-27';

create table if not exists public.terms_acceptances (
  id bigint generated always as identity primary key, user_id uuid not null references auth.users(id) on delete cascade,
  version text not null, kind text not null check (kind in ('account', 'pool')), pool_id uuid references public.pools(id) on delete set null, at timestamptz not null default now());
create table if not exists public.pool_suspensions (pool_id uuid primary key references public.pools(id) on delete cascade, reason text not null, at timestamptz not null default now());
create table if not exists public.user_suspensions (user_id uuid primary key references auth.users(id) on delete cascade, reason text not null, at timestamptz not null default now());
create table if not exists public.enforcement_log (
  id bigint generated always as identity primary key, at timestamptz not null default now(), by_email text, action text not null, target text not null, reason text not null);
do $$ declare t text; begin foreach t in array array['terms_acceptances', 'pool_suspensions', 'user_suspensions', 'enforcement_log'] loop
  execute format('alter table public.%I enable row level security', t); execute format('revoke all on public.%I from public, anon, authenticated', t); execute format('grant all on public.%I to service_role', t); end loop; end $$;

create or replace function public.site_info() returns jsonb language sql stable security definer set search_path = '' as $$
  select jsonb_build_object('password', password_hash is not null, 'terms', terms_version) from public.site_settings $$;
create or replace function public.terms_ok() returns boolean language sql stable security definer set search_path = '' as $$
  select exists (select 1 from public.terms_acceptances where user_id = (select auth.uid()) and kind = 'account' and version = (select terms_version from public.site_settings)) $$;
create or replace function public.accept_terms(p_version text) returns void language plpgsql security definer set search_path = '' as $$
begin
  if auth.uid() is null then raise exception 'Sign in first'; end if;
  if p_version is distinct from (select terms_version from public.site_settings) then raise exception 'The terms have changed. Refresh the page and read the new version.'; end if;
  if not public.terms_ok() then insert into public.terms_acceptances (user_id, version, kind) values (auth.uid(), p_version, 'account'); end if;
end $$;

-- A suspended pool, or a suspended person, loses access everywhere, because every rule goes through these.
create or replace function public.account_ok() returns boolean language sql stable security definer set search_path = '' as $$
  select not exists (select 1 from public.user_suspensions where user_id = (select auth.uid())) $$;
create or replace function public.pool_ok(p uuid) returns boolean language sql stable security definer set search_path = '' as $$
  select public.account_ok() and not exists (select 1 from public.pool_suspensions where pool_id = p) $$;
create or replace function public.is_member(p uuid) returns boolean language sql stable security definer set search_path = '' as $$
  select public.pool_ok(p) and exists (select 1 from public.pool_members where pool_id = p and user_id = (select auth.uid())) $$;
create or replace function public.is_manager(p uuid) returns boolean language sql stable security definer set search_path = '' as $$
  select public.pool_ok(p) and exists (select 1 from public.pools where id = p and owner_id = (select auth.uid())) $$;
create or replace function public.has_access() returns boolean language sql stable security definer set search_path = '' as $$
  select public.account_ok() and ((select password_hash is null from public.site_settings) or public.is_site_admin() or exists (select 1 from public.site_access where user_id = (select auth.uid()))) $$;
create or replace function public.my_pools() returns table (id uuid, season_id text, name text, join_code text, owner_id uuid, locks_at timestamptz, replay_round int, plan text, settings jsonb, entry_count bigint, my_entries bigint)
language sql stable security definer set search_path = '' as $$
  select p.id, p.season_id, p.name, p.join_code, p.owner_id, p.locks_at, p.replay_round, p.plan, p.settings,
    (select count(*) from public.entries e where e.pool_id = p.id), (select count(*) from public.entries e where e.pool_id = p.id and e.user_id = (select auth.uid()))
  from public.pools p join public.pool_members m on m.pool_id = p.id and m.user_id = (select auth.uid()) where public.pool_ok(p.id) order by p.created_at desc $$;
create or replace function public.my_status() returns jsonb language sql stable security definer set search_path = '' as $$
  select jsonb_build_object('terms', public.terms_ok(), 'account', (select reason from public.user_suspensions where user_id = (select auth.uid())),
    'pools', coalesce((select jsonb_agg(jsonb_build_object('name', p.name, 'reason', s.reason)) from public.pool_suspensions s join public.pools p on p.id = s.pool_id
      join public.pool_members m on m.pool_id = p.id and m.user_id = (select auth.uid())), '[]'::jsonb)) $$;

-- Nobody starts a pool, joins one or adds an entry without having accepted the current terms.
create or replace function public.guard_terms() returns trigger language plpgsql security definer set search_path = '' as $$
begin
  if auth.uid() is null then return new; end if;
  if not public.account_ok() then raise exception 'This account is suspended'; end if;
  if not public.terms_ok() then raise exception 'Accept the current terms first. Refresh the page to see them.'; end if;
  if tg_table_name = 'pool_members' then
    if exists (select 1 from public.pool_suspensions where pool_id = new.pool_id) then raise exception 'That pool is suspended'; end if;
  end if;
  return new;
end $$;
drop trigger if exists guard_terms on public.pools; create trigger guard_terms before insert on public.pools for each row execute function public.guard_terms();
drop trigger if exists guard_terms on public.pool_members; create trigger guard_terms before insert on public.pool_members for each row execute function public.guard_terms();
drop trigger if exists guard_terms on public.entries; create trigger guard_terms before insert on public.entries for each row execute function public.guard_terms();
create or replace function public.record_pool_terms() returns trigger language plpgsql security definer set search_path = '' as $$
begin
  if auth.uid() is not null then insert into public.terms_acceptances (user_id, version, kind, pool_id) select auth.uid(), terms_version, 'pool', new.id from public.site_settings; end if;
  return new;
end $$;
drop trigger if exists record_pool_terms on public.pools; create trigger record_pool_terms after insert on public.pools for each row execute function public.record_pool_terms();

create or replace function public.admin_suspend(p_kind text, p_target text, p_on boolean, p_reason text) returns text language plpgsql security definer set search_path = '' as $$
declare v_id uuid; v_name text;
begin
  if not public.is_site_admin() then raise exception 'Site admins only'; end if;
  if length(trim(coalesce(p_reason, ''))) < 5 then raise exception 'Write a short reason'; end if;
  if p_kind = 'pool' then
    select id, name into v_id, v_name from public.pools where join_code = upper(trim(p_target)); if v_id is null then raise exception 'No pool has that code'; end if;
    if p_on then insert into public.pool_suspensions (pool_id, reason) values (v_id, trim(p_reason)) on conflict (pool_id) do update set reason = excluded.reason; else delete from public.pool_suspensions where pool_id = v_id; end if;
    v_name := v_name || ' (' || upper(trim(p_target)) || ')';
  elsif p_kind = 'account' then
    select id, email into v_id, v_name from auth.users where lower(email::text) = lower(trim(p_target)); if v_id is null then raise exception 'No account has that email'; end if;
    if p_on and exists (select 1 from public.site_admins where user_id = v_id) then raise exception 'A site admin cannot be suspended'; end if;
    if p_on then insert into public.user_suspensions (user_id, reason) values (v_id, trim(p_reason)) on conflict (user_id) do update set reason = excluded.reason; else delete from public.user_suspensions where user_id = v_id; end if;
  else raise exception 'Choose a pool or an account'; end if;
  insert into public.enforcement_log (by_email, action, target, reason) select email, case when p_on then 'Suspended ' else 'Restored ' end || p_kind, v_name, trim(p_reason) from auth.users where id = auth.uid();
  return v_name;
end $$;
create or replace function public.admin_enforcement_log() returns table (at timestamptz, by_email text, action text, target text, reason text) language plpgsql stable security definer set search_path = '' as $$
begin
  if not public.is_site_admin() then raise exception 'Site admins only'; end if;
  return query select l.at, l.by_email, l.action, l.target, l.reason from public.enforcement_log l order by l.id desc limit 200;
end $$;
revoke execute on function public.terms_ok(), public.accept_terms(text), public.account_ok(), public.pool_ok(uuid), public.my_status(), public.admin_suspend(text, text, boolean, text), public.admin_enforcement_log() from public, anon;
grant execute on function public.terms_ok(), public.accept_terms(text), public.account_ok(), public.pool_ok(uuid), public.my_status(), public.admin_suspend(text, text, boolean, text), public.admin_enforcement_log() to authenticated;
commit;
