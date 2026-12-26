-- Seed Pool: tables, access rules and functions. Run once in a new Supabase project.
create table public.profiles (
  id uuid primary key references auth.users(id) on delete cascade,
  display_name text not null check (length(trim(display_name)) between 1 and 60),
  confirmed_13_plus boolean not null default false,
  created_at timestamptz not null default now());

create table public.site_admins (user_id uuid primary key references auth.users(id) on delete cascade);

-- One row of site-wide switches. Entry amounts start off for everyone but site admins.
create table public.site_settings (
  only_row boolean primary key default true check (only_row),
  password_salt text, password_hash text, public_fees boolean not null default false);
insert into public.site_settings default values;
create table public.site_access (user_id uuid primary key references auth.users(id) on delete cascade, granted_at timestamptz not null default now());
create table public.password_failures (at timestamptz not null default now());

create table public.seasons (
  id text primary key, label text not null, is_practice boolean not null default false,
  regions jsonb not null default '[]', field jsonb, locks_at timestamptz not null);

create table public.results (
  season_id text not null references public.seasons(id) on delete cascade,
  game_id text not null check (game_id ~ '^[1-6]-[0-9]{1,2}$'),
  winner text not null check (winner ~ '^[A-D](1[0-6]|[1-9])$'), loser text check (loser ~ '^[A-D](1[0-6]|[1-9])$'),
  winner_score int, loser_score int, source text not null default 'feed', updated_at timestamptz not null default now(),
  primary key (season_id, game_id));

create table public.pools (
  id uuid primary key default gen_random_uuid(), season_id text not null references public.seasons(id),
  name text not null check (length(trim(name)) between 1 and 80), join_code text not null unique,
  owner_id uuid not null references auth.users(id) on delete cascade, locks_at timestamptz not null,
  replay_round int check (replay_round between 0 and 6),
  plan text not null default 'free' check (plan in ('free', 'full')),
  settings jsonb not null default '{}', manager_agreed_at timestamptz not null, created_at timestamptz not null default now());

create table public.pool_members (
  pool_id uuid not null references public.pools(id) on delete cascade, user_id uuid not null references auth.users(id) on delete cascade,
  joined_at timestamptz not null default now(), primary key (pool_id, user_id));

create table public.entries (
  id uuid primary key default gen_random_uuid(), pool_id uuid not null references public.pools(id) on delete cascade,
  user_id uuid references auth.users(id) on delete cascade,      -- empty when the manager entered it for someone
  name text not null check (length(trim(name)) between 1 and 60), player_name text not null check (length(trim(player_name)) between 1 and 60),
  picks jsonb not null default '{}', paid boolean not null default false, changed_after_lock boolean not null default false,
  created_at timestamptz not null default now(), updated_at timestamptz not null default now());
create unique index entries_name_once on public.entries (pool_id, lower(name));
create index on public.entries (user_id); create index on public.pool_members (user_id);

create table public.join_attempts (user_id uuid not null, at timestamptz not null default now());
create index on public.join_attempts (user_id, at);

-- Helpers. SECURITY DEFINER so the rules below can use them without reading each other in circles.
create function public.is_site_admin() returns boolean language sql stable security definer set search_path = '' as
$$ select exists (select 1 from public.site_admins where user_id = (select auth.uid())) $$;
create function public.plan_limit(p text) returns int language sql immutable set search_path = '' as $$ select case when p = 'full' then 1000 else 25 end $$;

-- Site password. While one is set, nobody can create or join a pool without having entered it.
create function public.set_site_password(p_password text) returns void language plpgsql security definer set search_path = '' as $$
declare v_salt text := gen_random_uuid()::text;
begin
  if p_password is null then update public.site_settings set password_salt = null, password_hash = null where only_row;
  else
    if length(p_password) < 10 then raise exception 'Use at least 10 characters'; end if;
    update public.site_settings set password_salt = v_salt, password_hash = encode(sha256(convert_to(v_salt || p_password, 'UTF8')), 'hex') where only_row;
  end if;
  delete from public.site_access where true;
end $$;
create function public.check_site_password(p_password text) returns boolean language plpgsql security definer set search_path = '' as $$
declare s public.site_settings;
begin
  if (select count(*) from public.password_failures where at > now() - interval '10 minutes') >= 50 then raise exception 'Too many wrong passwords. Try again in 10 minutes.'; end if;
  select * into s from public.site_settings;
  if s.password_hash is null or s.password_hash = encode(sha256(convert_to(s.password_salt || coalesce(p_password, ''), 'UTF8')), 'hex') then return true; end if;
  insert into public.password_failures default values;
  return false;   -- not an exception, so that the failure above is still counted
end $$;
create function public.enter_site(p_password text) returns boolean language plpgsql security definer set search_path = '' as $$
begin
  if auth.uid() is null or not public.check_site_password(p_password) then return false; end if;
  insert into public.site_access (user_id) values (auth.uid()) on conflict do nothing;
  return true;
end $$;
create function public.has_access() returns boolean language sql stable security definer set search_path = '' as $$
  select (select password_hash is null from public.site_settings) or public.is_site_admin() or exists (select 1 from public.site_access where user_id = (select auth.uid())) $$;
create function public.site_info() returns jsonb language sql stable security definer set search_path = '' as $$
  select jsonb_build_object('password', password_hash is not null, 'fees', public_fees) from public.site_settings $$;
-- Entry amounts: off for everyone but site admins until public_fees is switched on.
create function public.check_settings(p jsonb) returns void language plpgsql stable security definer set search_path = '' as $$
begin
  if coalesce((p->>'fee')::numeric, 0) <> 0 and auth.uid() is not null and not public.is_site_admin() and not (select public_fees from public.site_settings)
    then raise exception 'Entry amounts are not available on this site'; end if;
end $$;

create function public.is_member(p uuid) returns boolean language sql stable security definer set search_path = '' as
$$ select exists (select 1 from public.pool_members where pool_id = p and user_id = (select auth.uid())) $$;
create function public.is_manager(p uuid) returns boolean language sql stable security definer set search_path = '' as
$$ select exists (select 1 from public.pools where id = p and owner_id = (select auth.uid())) $$;
create function public.is_locked(p uuid) returns boolean language sql stable security definer set search_path = '' as
$$ select case when replay_round is not null then replay_round >= 1 else now() >= locks_at end from public.pools where id = p $$;

create function public.picks_ok(p jsonb) returns boolean language plpgsql immutable set search_path = '' as $$
declare k text; v text;
begin
  if jsonb_typeof(p) <> 'object' then return false; end if;
  for k, v in select * from jsonb_each_text(p) loop
    if k !~ '^(1[0-6]|[1-9])$' or v !~ ('^[A-D]' || k || '$') then return false; end if;
  end loop;
  return true;
end $$;
create function public.picks_complete(p jsonb) returns boolean language sql immutable set search_path = '' as
$$ select public.picks_ok(p) and (select count(*) = 16 from jsonb_object_keys(p)) $$;

-- Guards that a direct API call cannot skip.
create function public.guard_entry() returns trigger language plpgsql security definer set search_path = '' as $$
declare v_set jsonb; v_replay int; v_locked boolean := public.is_locked(new.pool_id); v_uid uuid := auth.uid();
begin
  if not public.picks_ok(new.picks) then raise exception 'Picks must be one team from each seed'; end if;
  if tg_op = 'UPDATE' then
    if new.pool_id <> old.pool_id or new.user_id is distinct from old.user_id then raise exception 'An entry cannot be moved'; end if;
    if new.paid is distinct from old.paid and v_uid is not null and not public.is_manager(new.pool_id) then raise exception 'Only the pool manager can mark payments'; end if;
    new.changed_after_lock := old.changed_after_lock or (v_locked and (new.picks <> old.picks));
    new.updated_at := now();
  else
    select settings into v_set from public.pools where id = new.pool_id;
    if new.user_id is not null and (select count(*) from public.entries where pool_id = new.pool_id and user_id = new.user_id) >= coalesce((v_set->>'maxPerPerson')::int, 10)
      then raise exception 'You have reached this pool''s limit on entries'; end if;
    if (select count(*) from public.entries where pool_id = new.pool_id) >= public.plan_limit((select plan from public.pools where id = new.pool_id))
      then raise exception 'This pool has reached the most entries its plan allows'; end if;
    new.paid := false; new.changed_after_lock := v_locked;
  end if;
  return new;
end $$;
create trigger guard_entry before insert or update on public.entries for each row execute function public.guard_entry();

create function public.guard_pool() returns trigger language plpgsql security definer set search_path = '' as $$
begin
  if new.owner_id <> old.owner_id or new.season_id <> old.season_id or new.join_code <> old.join_code then raise exception 'That cannot be changed'; end if;
  if (new.replay_round is null) <> (old.replay_round is null) then raise exception 'A practice pool cannot become a live pool'; end if;
  if new.plan <> old.plan and auth.uid() is not null and not public.is_site_admin() then raise exception 'The plan cannot be changed here'; end if;
  if new.settings is distinct from old.settings then perform public.check_settings(new.settings); end if;
  -- Once picks are visible the lock cannot be reopened, nor scoring or prizes changed.
  if old.replay_round is null and now() >= old.locks_at and (new.locks_at <> old.locks_at
     or (new.settings - 'note') <> (old.settings - 'note')) then raise exception 'The pool has started, so its lock time, scoring and prizes are fixed'; end if;
  return new;
end $$;
create trigger guard_pool before update on public.pools for each row execute function public.guard_pool();

-- Row level security
alter table public.profiles enable row level security; alter table public.site_admins enable row level security;
alter table public.seasons enable row level security; alter table public.results enable row level security;
alter table public.pools enable row level security; alter table public.pool_members enable row level security;
alter table public.entries enable row level security; alter table public.join_attempts enable row level security;
alter table public.site_settings enable row level security; alter table public.site_access enable row level security; alter table public.password_failures enable row level security;

create policy own_profile on public.profiles for all to authenticated using (id = (select auth.uid())) with check (id = (select auth.uid()));
create policy read_seasons on public.seasons for select to authenticated using (true);
create policy admin_seasons on public.seasons for update to authenticated using (public.is_site_admin()) with check (public.is_site_admin());
create policy read_results on public.results for select to authenticated using (true);
create policy read_pool on public.pools for select to authenticated using (public.is_member(id));
create policy edit_pool on public.pools for update to authenticated using (owner_id = (select auth.uid())) with check (owner_id = (select auth.uid()));
create policy drop_pool on public.pools for delete to authenticated using (owner_id = (select auth.uid()));
create policy see_membership on public.pool_members for select to authenticated using (user_id = (select auth.uid()) or public.is_manager(pool_id));
create policy leave_pool on public.pool_members for delete to authenticated using ((user_id = (select auth.uid()) and not public.is_manager(pool_id)) or (public.is_manager(pool_id) and user_id <> (select auth.uid())));

-- Nobody, the manager included, can read another person's picks before the lock.
create policy read_entries on public.entries for select to authenticated using (public.is_member(pool_id) and
  (user_id = (select auth.uid()) or public.is_locked(pool_id) or (user_id is null and public.is_manager(pool_id))));
create policy add_own on public.entries for insert to authenticated with check (user_id = (select auth.uid()) and public.is_member(pool_id) and not public.is_locked(pool_id));
create policy add_for_others on public.entries for insert to authenticated with check (user_id is null and public.is_manager(pool_id));
create policy edit_own on public.entries for update to authenticated using (user_id = (select auth.uid()) and not public.is_locked(pool_id)) with check (user_id = (select auth.uid()) and not public.is_locked(pool_id));
create policy edit_for_others on public.entries for update to authenticated using (user_id is null and public.is_manager(pool_id)) with check (user_id is null and public.is_manager(pool_id));
create policy drop_entry on public.entries for delete to authenticated using ((user_id = (select auth.uid()) and not public.is_locked(pool_id)) or public.is_manager(pool_id));

-- Functions the app calls
create function public.create_pool(p_season text, p_name text, p_locks_at timestamptz, p_settings jsonb, p_replay int, p_agreed boolean) returns uuid
language plpgsql security definer set search_path = '' as $$
declare v_id uuid; v_practice boolean; v_uid uuid := auth.uid(); v_code text := '';
begin
  if v_uid is null then raise exception 'Sign in first'; end if;
  if not coalesce(p_agreed, false) then raise exception 'The pool manager must accept the pool rules'; end if;
  if not public.has_access() then raise exception 'Enter the site password first'; end if;
  perform public.check_settings(p_settings);
  if (select count(*) from public.pools where owner_id = v_uid) >= 20 then raise exception 'You already manage 20 pools'; end if;
  select is_practice into v_practice from public.seasons where id = p_season;
  if v_practice is null then raise exception 'Unknown season'; end if;
  while length(v_code) < 8 loop v_code := v_code || translate(substr(upper(replace(gen_random_uuid()::text, '-', '')), 1, 8 - length(v_code)), '01', 'XY'); end loop;
  insert into public.pools (season_id, name, join_code, owner_id, locks_at, settings, replay_round, plan, manager_agreed_at)
    values (p_season, trim(p_name), v_code, v_uid, p_locks_at, coalesce(p_settings, '{}'), case when v_practice then coalesce(p_replay, 0) end,
      case when v_practice or public.is_site_admin() then 'full' else 'free' end, now()) returning id into v_id;
  insert into public.pool_members (pool_id, user_id) values (v_id, v_uid);
  return v_id;
end $$;

create function public.join_pool(p_code text) returns uuid language plpgsql security definer set search_path = '' as $$
declare v_id uuid; v_uid uuid := auth.uid();
begin
  if v_uid is null then raise exception 'Sign in first'; end if;
  if not public.has_access() then raise exception 'Enter the site password first'; end if;
  if (select count(*) from public.join_attempts where user_id = v_uid and at > now() - interval '1 hour') >= 30 then raise exception 'Too many tries. Wait an hour and try again.'; end if;
  insert into public.join_attempts (user_id) values (v_uid);
  select id into v_id from public.pools where join_code = p_code;
  if v_id is null then return null; end if;   -- not an exception, so that the attempt above is still counted
  insert into public.pool_members (pool_id, user_id) values (v_id, v_uid) on conflict do nothing;
  return v_id;
end $$;

create function public.my_pools() returns table (id uuid, season_id text, name text, join_code text, owner_id uuid, locks_at timestamptz, replay_round int, plan text, settings jsonb, entry_count bigint, my_entries bigint)
language sql stable security definer set search_path = '' as $$
  select p.id, p.season_id, p.name, p.join_code, p.owner_id, p.locks_at, p.replay_round, p.plan, p.settings,
    (select count(*) from public.entries e where e.pool_id = p.id), (select count(*) from public.entries e where e.pool_id = p.id and e.user_id = (select auth.uid()))
  from public.pools p join public.pool_members m on m.pool_id = p.id and m.user_id = (select auth.uid()) order by p.created_at desc $$;

-- Every entry in a pool, with picks blanked out where the reader may not see them yet.
create function public.pool_entries(p_pool uuid) returns table (id uuid, pool_id uuid, user_id uuid, name text, player_name text, picks jsonb, paid boolean, changed_after_lock boolean, hidden boolean, complete boolean)
language sql stable security definer set search_path = '' as $$
  select e.id, e.pool_id, e.user_id, e.name, e.player_name, case when v.see then e.picks else '{}'::jsonb end, e.paid, e.changed_after_lock, not v.see, public.picks_complete(e.picks)
  from public.entries e cross join lateral (select (e.user_id is not null and e.user_id = (select auth.uid())) or public.is_locked(e.pool_id) or (e.user_id is null and public.is_manager(e.pool_id)) as see) v
  where e.pool_id = p_pool and public.is_member(p_pool) $$;

create function public.set_paid(p_entry uuid, p_paid boolean) returns void language plpgsql security definer set search_path = '' as $$
begin
  if not exists (select 1 from public.entries e where e.id = p_entry and public.is_manager(e.pool_id)) then raise exception 'Only the pool manager can mark payments'; end if;
  update public.entries set paid = p_paid where id = p_entry;
end $$;

create function public.admin_set_plan(p_pool uuid, p_plan text) returns void language plpgsql security definer set search_path = '' as $$
begin
  if not public.is_site_admin() then raise exception 'Site admins only'; end if;
  update public.pools set plan = p_plan where id = p_pool;
end $$;

create function public.write_results(p_season text, p_results jsonb, p_source text) returns void language sql security definer set search_path = '' as $$
  insert into public.results (season_id, game_id, winner, loser, winner_score, loser_score, source)
  select p_season, key, value->>'w', value->>'l', (value->>'ws')::int, (value->>'ls')::int, p_source from jsonb_each(p_results)
  on conflict (season_id, game_id) do update set winner = excluded.winner, loser = excluded.loser, winner_score = excluded.winner_score, loser_score = excluded.loser_score, source = excluded.source, updated_at = now()
  where public.results.source <> 'manual' or excluded.source = 'manual' $$;

-- Site admin sets the whole results list. Games an admin changes are marked manual and the feed will not overwrite them.
create function public.admin_set_results(p_season text, p_results jsonb) returns void language plpgsql security definer set search_path = '' as $$
begin
  if not public.is_site_admin() then raise exception 'Site admins only'; end if;
  delete from public.results where season_id = p_season and not (p_results ? game_id);
  perform public.write_results(p_season, (select coalesce(jsonb_object_agg(n.key, n.value), '{}') from jsonb_each(p_results) n
    left join public.results r on r.season_id = p_season and r.game_id = n.key where r.winner is distinct from n.value->>'w'), 'manual');
end $$;

create function public.delete_my_account() returns void language sql security definer set search_path = '' as
$$ delete from auth.users where id = (select auth.uid()) $$;

-- Supabase grants new functions to everyone by default, so take that back and grant only what the app uses.
revoke execute on all functions in schema public from public, anon, authenticated;
grant execute on function public.site_info(), public.check_site_password(text) to anon, authenticated;
grant execute on function public.enter_site(text), public.has_access(), public.admin_set_plan(uuid, text), public.is_site_admin(), public.is_member(uuid), public.is_manager(uuid), public.is_locked(uuid), public.picks_ok(jsonb), public.picks_complete(jsonb),
  public.create_pool(text, text, timestamptz, jsonb, int, boolean), public.join_pool(text), public.my_pools(), public.pool_entries(uuid), public.set_paid(uuid, boolean),
  public.admin_set_results(text, jsonb), public.delete_my_account() to authenticated;
grant execute on function public.write_results(text, jsonb, text) to service_role;
revoke all on all tables in schema public from anon;
revoke all on public.join_attempts, public.site_admins, public.site_settings, public.site_access, public.password_failures from authenticated;
grant select, insert, update on public.profiles to authenticated;
grant select on public.seasons, public.results, public.pool_members, public.pools, public.entries to authenticated;
grant update on public.seasons to authenticated;
grant update, delete on public.pools to authenticated;
grant insert, update, delete on public.entries to authenticated;
grant delete on public.pool_members to authenticated;
grant all on all tables in schema public to service_role;
