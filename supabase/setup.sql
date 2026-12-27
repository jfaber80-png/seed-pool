-- Seed Pool: complete database setup. Paste all of this into the Supabase SQL editor and run it once.
-- Built from the files in migrations/ by make-seed.mjs.
begin;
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

-- Seasons: 2027 (field added on selection day) and 2026 for practice pools.
insert into public.seasons (id, label, is_practice, regions, field, locks_at) values
  ('2027', 'Men’s 2027 tournament', false, '["East","South","West","Midwest"]', null, '2027-03-18T15:00:00Z'),
  ('2026', 'Practice: 2026 men’s teams, real results', true, '["East","South","West","Midwest"]', '{"A1":{"n":"Duke","rec":"32-2","conf":"ACC","place":1,"net":1,"q":["17-2","6-0","2-0","7-0"]},"A2":{"n":"UConn","rec":"29-5","conf":"BE","place":2,"net":10,"q":["7-3","11-1","6-1","5-0"]},"A3":{"n":"Michigan St.","rec":"25-7","conf":"BIG","place":2,"net":11,"q":["10-6","4-1","7-0","4-0"]},"A4":{"n":"Kansas","rec":"23-10","conf":"BIG12","place":3,"net":21,"q":["9-9","7-1","4-0","3-0"]},"A5":{"n":"St. John''s","rec":"28-6","conf":"BE","place":1,"net":16,"q":["5-5","11-0","9-1","3-0"]},"A6":{"n":"Louisville","rec":"23-10","conf":"ACC","place":6,"net":17,"q":["8-10","4-0","4-0","7-0"]},"A7":{"n":"UCLA","rec":"23-11","conf":"BIG","place":6,"net":30,"q":["5-8","5-3","6-0","7-0"]},"A8":{"n":"Ohio St.","rec":"21-12","conf":"BIG","place":8,"net":29,"q":["5-11","4-1","6-0","6-0"]},"A9":{"n":"TCU","rec":"22-11","conf":"BIG12","place":6,"net":39,"q":["6-7","7-2","2-1","7-1"]},"A10":{"n":"UCF","rec":"21-11","conf":"BIG12","place":7,"net":51,"q":["5-8","6-3","4-0","6-0"]},"A11":{"n":"South Florida","rec":"25-8","conf":"AAC","place":1,"net":45,"q":["2-3","6-2","7-3","9-0"]},"A12":{"n":"Northern Iowa","rec":"23-12","conf":"MVC","place":6,"net":72,"q":["0-2","4-5","7-5","11-0"]},"A13":{"n":"Cal Baptist","rec":"25-8","conf":"WAC","place":2,"net":98,"q":["0-1","2-4","5-3","18-0"]},"A14":{"n":"North Dakota St.","rec":"27-7","conf":"SUM","place":1,"net":114,"q":["0-0","0-1","5-4","19-2"]},"A15":{"n":"Furman","rec":"22-12","conf":"SOC","place":5,"net":186,"q":["0-1","0-2","5-5","14-4"]},"A16":{"n":"Siena","rec":"23-11","conf":"MAAC","place":3,"net":183,"q":["0-1","0-0","2-6","21-4"]},"B1":{"n":"Florida","rec":"26-7","conf":"SEC","place":1,"net":4,"q":["12-6","6-1","3-0","5-0"]},"B2":{"n":"Houston","rec":"28-6","conf":"BIG12","place":2,"net":5,"q":["10-6","9-0","3-0","6-0"]},"B3":{"n":"Illinois","rec":"24-8","conf":"BIG","place":2,"net":8,"q":["7-8","5-0","7-0","5-0"]},"B4":{"n":"Nebraska","rec":"26-6","conf":"BIG","place":2,"net":14,"q":["9-6","6-0","5-0","6-0"]},"B5":{"n":"Vanderbilt","rec":"26-8","conf":"SEC","place":4,"net":13,"q":["10-7","7-1","3-0","6-0"]},"B6":{"n":"North Carolina","rec":"24-8","conf":"ACC","place":4,"net":24,"q":["6-8","5-0","8-0","5-0"]},"B7":{"n":"Saint Mary''s","rec":"27-5","conf":"WCC","place":1,"net":22,"q":["1-4","8-1","10-0","7-0"]},"B8":{"n":"Clemson","rec":"24-10","conf":"ACC","place":4,"net":34,"q":["6-6","7-4","4-0","7-0"]},"B9":{"n":"Iowa","rec":"21-12","conf":"BIG","place":9,"net":27,"q":["5-9","4-1","6-2","6-0"]},"B10":{"n":"Texas A&M","rec":"21-11","conf":"SEC","place":4,"net":44,"q":["5-8","4-3","4-0","8-0"]},"B11":{"n":"VCU","rec":"27-7","conf":"A10","place":1,"net":43,"q":["2-4","5-3","9-0","11-0"]},"B12":{"n":"McNeese","rec":"28-5","conf":"SLC","place":2,"net":56,"q":["0-2","2-2","8-0","16-1"]},"B13":{"n":"Troy","rec":"22-11","conf":"SBC","place":1,"net":125,"q":["1-0","2-1","4-7","13-3"]},"B14":{"n":"Penn","rec":"18-11","conf":"IVY","place":3,"net":139,"q":["0-2","1-4","6-3","10-2"]},"B15":{"n":"Idaho","rec":"21-14","conf":"BSKY","place":7,"net":145,"q":["0-0","0-3","9-8","9-3"]},"B16":{"n":"Prairie View","rec":"18-17","conf":"SWAC","place":8,"net":300,"q":["0-3","0-2","0-1","14-11"],"was":"PV/Lehigh"},"C1":{"n":"Arizona","rec":"32-2","conf":"BIG12","place":1,"net":3,"q":["16-2","8-0","1-0","7-0"]},"C2":{"n":"Purdue","rec":"27-8","conf":"BIG","place":6,"net":9,"q":["11-8","6-0","7-0","3-0"]},"C3":{"n":"Gonzaga","rec":"30-3","conf":"WCC","place":1,"net":7,"q":["7-2","4-0","11-1","8-0"]},"C4":{"n":"Arkansas","rec":"26-8","conf":"SEC","place":2,"net":15,"q":["8-8","8-0","4-0","6-0"]},"C5":{"n":"Wisconsin","rec":"24-10","conf":"BIG","place":5,"net":25,"q":["9-8","4-1","5-1","6-0"]},"C6":{"n":"BYU","rec":"23-11","conf":"BIG12","place":7,"net":23,"q":["7-10","8-1","3-0","5-0"]},"C7":{"n":"Miami (FL)","rec":"25-8","conf":"ACC","place":3,"net":32,"q":["6-6","6-2","3-0","10-0"]},"C8":{"n":"Villanova","rec":"24-8","conf":"BE","place":3,"net":35,"q":["2-6","8-1","9-1","5-0"]},"C9":{"n":"Utah St.","rec":"28-6","conf":"MWC","place":1,"net":26,"q":["4-4","9-1","9-1","5-0"]},"C10":{"n":"Missouri","rec":"20-12","conf":"SEC","place":7,"net":58,"q":["5-7","4-5","3-0","8-0"]},"C11":{"n":"Texas","rec":"18-14","conf":"SEC","place":10,"net":42,"q":["6-9","1-4","3-1","7-0"],"was":"Texas/NC State"},"C12":{"n":"High Point","rec":"30-4","conf":"BSO","place":1,"net":75,"q":["0-0","0-2","5-2","22-0"]},"C13":{"n":"Hawaii","rec":"24-8","conf":"BW","place":2,"net":101,"q":["0-0","0-4","8-2","14-2"]},"C14":{"n":"Kennesaw St.","rec":"21-13","conf":"CUSA","place":6,"net":155,"q":["0-1","0-3","6-5","12-4"]},"C15":{"n":"Queens (N.C.)","rec":"21-13","conf":"ASUN","place":3,"net":189,"q":["0-5","0-1","2-3","18-4"]},"C16":{"n":"Long Island","rec":"24-10","conf":"NEC","place":1,"net":198,"q":["0-2","0-2","1-3","23-3"]},"D1":{"n":"Michigan","rec":"31-3","conf":"BIG","place":1,"net":2,"q":["17-3","5-0","6-0","3-0"]},"D2":{"n":"Iowa St.","rec":"27-7","conf":"BIG12","place":3,"net":6,"q":["8-7","10-0","2-0","7-0"]},"D3":{"n":"Virginia","rec":"29-5","conf":"ACC","place":2,"net":12,"q":["8-4","9-1","5-0","7-0"]},"D4":{"n":"Alabama","rec":"23-9","conf":"SEC","place":2,"net":18,"q":["7-7","9-2","5-0","2-0"]},"D5":{"n":"Texas Tech","rec":"22-10","conf":"BIG12","place":3,"net":19,"q":["7-9","5-1","7-0","3-0"]},"D6":{"n":"Tennessee","rec":"22-11","conf":"SEC","place":4,"net":20,"q":["6-10","6-1","3-0","7-0"]},"D7":{"n":"Kentucky","rec":"21-13","conf":"SEC","place":7,"net":28,"q":["5-11","7-2","3-0","6-0"]},"D8":{"n":"Georgia","rec":"22-10","conf":"SEC","place":7,"net":33,"q":["6-7","6-2","1-1","9-0"]},"D9":{"n":"Saint Louis","rec":"28-5","conf":"A10","place":1,"net":31,"q":["2-1","6-3","6-1","13-0"]},"D10":{"n":"Santa Clara","rec":"26-8","conf":"WCC","place":3,"net":40,"q":["2-6","6-1","10-0","7-1"]},"D11":{"n":"Miami (OH)","rec":"31-1","conf":"MAC","place":1,"net":64,"q":["0-0","3-0","10-0","15-1"],"was":"Miami (OH)/SMU"},"D12":{"n":"Akron","rec":"29-5","conf":"MAC","place":2,"net":54,"q":["0-2","0-2","11-1","16-0"]},"D13":{"n":"Hofstra","rec":"24-10","conf":"CAA","place":3,"net":88,"q":["0-1","2-2","10-4","10-3"]},"D14":{"n":"Wright St.","rec":"23-11","conf":"HOR","place":1,"net":127,"q":["0-1","0-2","5-6","16-2"]},"D15":{"n":"Tennessee St.","rec":"23-9","conf":"OVC","place":1,"net":172,"q":["0-2","1-0","3-1","16-6"]},"D16":{"n":"Howard","rec":"23-10","conf":"MEAC","place":1,"net":203,"q":["0-2","1-2","1-0","17-6"],"was":"UMBC/Howard"}}', '2026-03-19T15:00:00Z'),
  ('2026-test', 'Test: 2026 teams, made-up results through round 2', true, '["East","South","West","Midwest"]', '{"A1":{"n":"Duke","rec":"32-2","conf":"ACC","place":1,"net":1,"q":["17-2","6-0","2-0","7-0"]},"A2":{"n":"UConn","rec":"29-5","conf":"BE","place":2,"net":10,"q":["7-3","11-1","6-1","5-0"]},"A3":{"n":"Michigan St.","rec":"25-7","conf":"BIG","place":2,"net":11,"q":["10-6","4-1","7-0","4-0"]},"A4":{"n":"Kansas","rec":"23-10","conf":"BIG12","place":3,"net":21,"q":["9-9","7-1","4-0","3-0"]},"A5":{"n":"St. John''s","rec":"28-6","conf":"BE","place":1,"net":16,"q":["5-5","11-0","9-1","3-0"]},"A6":{"n":"Louisville","rec":"23-10","conf":"ACC","place":6,"net":17,"q":["8-10","4-0","4-0","7-0"]},"A7":{"n":"UCLA","rec":"23-11","conf":"BIG","place":6,"net":30,"q":["5-8","5-3","6-0","7-0"]},"A8":{"n":"Ohio St.","rec":"21-12","conf":"BIG","place":8,"net":29,"q":["5-11","4-1","6-0","6-0"]},"A9":{"n":"TCU","rec":"22-11","conf":"BIG12","place":6,"net":39,"q":["6-7","7-2","2-1","7-1"]},"A10":{"n":"UCF","rec":"21-11","conf":"BIG12","place":7,"net":51,"q":["5-8","6-3","4-0","6-0"]},"A11":{"n":"South Florida","rec":"25-8","conf":"AAC","place":1,"net":45,"q":["2-3","6-2","7-3","9-0"]},"A12":{"n":"Northern Iowa","rec":"23-12","conf":"MVC","place":6,"net":72,"q":["0-2","4-5","7-5","11-0"]},"A13":{"n":"Cal Baptist","rec":"25-8","conf":"WAC","place":2,"net":98,"q":["0-1","2-4","5-3","18-0"]},"A14":{"n":"North Dakota St.","rec":"27-7","conf":"SUM","place":1,"net":114,"q":["0-0","0-1","5-4","19-2"]},"A15":{"n":"Furman","rec":"22-12","conf":"SOC","place":5,"net":186,"q":["0-1","0-2","5-5","14-4"]},"A16":{"n":"Siena","rec":"23-11","conf":"MAAC","place":3,"net":183,"q":["0-1","0-0","2-6","21-4"]},"B1":{"n":"Florida","rec":"26-7","conf":"SEC","place":1,"net":4,"q":["12-6","6-1","3-0","5-0"]},"B2":{"n":"Houston","rec":"28-6","conf":"BIG12","place":2,"net":5,"q":["10-6","9-0","3-0","6-0"]},"B3":{"n":"Illinois","rec":"24-8","conf":"BIG","place":2,"net":8,"q":["7-8","5-0","7-0","5-0"]},"B4":{"n":"Nebraska","rec":"26-6","conf":"BIG","place":2,"net":14,"q":["9-6","6-0","5-0","6-0"]},"B5":{"n":"Vanderbilt","rec":"26-8","conf":"SEC","place":4,"net":13,"q":["10-7","7-1","3-0","6-0"]},"B6":{"n":"North Carolina","rec":"24-8","conf":"ACC","place":4,"net":24,"q":["6-8","5-0","8-0","5-0"]},"B7":{"n":"Saint Mary''s","rec":"27-5","conf":"WCC","place":1,"net":22,"q":["1-4","8-1","10-0","7-0"]},"B8":{"n":"Clemson","rec":"24-10","conf":"ACC","place":4,"net":34,"q":["6-6","7-4","4-0","7-0"]},"B9":{"n":"Iowa","rec":"21-12","conf":"BIG","place":9,"net":27,"q":["5-9","4-1","6-2","6-0"]},"B10":{"n":"Texas A&M","rec":"21-11","conf":"SEC","place":4,"net":44,"q":["5-8","4-3","4-0","8-0"]},"B11":{"n":"VCU","rec":"27-7","conf":"A10","place":1,"net":43,"q":["2-4","5-3","9-0","11-0"]},"B12":{"n":"McNeese","rec":"28-5","conf":"SLC","place":2,"net":56,"q":["0-2","2-2","8-0","16-1"]},"B13":{"n":"Troy","rec":"22-11","conf":"SBC","place":1,"net":125,"q":["1-0","2-1","4-7","13-3"]},"B14":{"n":"Penn","rec":"18-11","conf":"IVY","place":3,"net":139,"q":["0-2","1-4","6-3","10-2"]},"B15":{"n":"Idaho","rec":"21-14","conf":"BSKY","place":7,"net":145,"q":["0-0","0-3","9-8","9-3"]},"B16":{"n":"Prairie View","rec":"18-17","conf":"SWAC","place":8,"net":300,"q":["0-3","0-2","0-1","14-11"],"was":"PV/Lehigh"},"C1":{"n":"Arizona","rec":"32-2","conf":"BIG12","place":1,"net":3,"q":["16-2","8-0","1-0","7-0"]},"C2":{"n":"Purdue","rec":"27-8","conf":"BIG","place":6,"net":9,"q":["11-8","6-0","7-0","3-0"]},"C3":{"n":"Gonzaga","rec":"30-3","conf":"WCC","place":1,"net":7,"q":["7-2","4-0","11-1","8-0"]},"C4":{"n":"Arkansas","rec":"26-8","conf":"SEC","place":2,"net":15,"q":["8-8","8-0","4-0","6-0"]},"C5":{"n":"Wisconsin","rec":"24-10","conf":"BIG","place":5,"net":25,"q":["9-8","4-1","5-1","6-0"]},"C6":{"n":"BYU","rec":"23-11","conf":"BIG12","place":7,"net":23,"q":["7-10","8-1","3-0","5-0"]},"C7":{"n":"Miami (FL)","rec":"25-8","conf":"ACC","place":3,"net":32,"q":["6-6","6-2","3-0","10-0"]},"C8":{"n":"Villanova","rec":"24-8","conf":"BE","place":3,"net":35,"q":["2-6","8-1","9-1","5-0"]},"C9":{"n":"Utah St.","rec":"28-6","conf":"MWC","place":1,"net":26,"q":["4-4","9-1","9-1","5-0"]},"C10":{"n":"Missouri","rec":"20-12","conf":"SEC","place":7,"net":58,"q":["5-7","4-5","3-0","8-0"]},"C11":{"n":"Texas","rec":"18-14","conf":"SEC","place":10,"net":42,"q":["6-9","1-4","3-1","7-0"],"was":"Texas/NC State"},"C12":{"n":"High Point","rec":"30-4","conf":"BSO","place":1,"net":75,"q":["0-0","0-2","5-2","22-0"]},"C13":{"n":"Hawaii","rec":"24-8","conf":"BW","place":2,"net":101,"q":["0-0","0-4","8-2","14-2"]},"C14":{"n":"Kennesaw St.","rec":"21-13","conf":"CUSA","place":6,"net":155,"q":["0-1","0-3","6-5","12-4"]},"C15":{"n":"Queens (N.C.)","rec":"21-13","conf":"ASUN","place":3,"net":189,"q":["0-5","0-1","2-3","18-4"]},"C16":{"n":"Long Island","rec":"24-10","conf":"NEC","place":1,"net":198,"q":["0-2","0-2","1-3","23-3"]},"D1":{"n":"Michigan","rec":"31-3","conf":"BIG","place":1,"net":2,"q":["17-3","5-0","6-0","3-0"]},"D2":{"n":"Iowa St.","rec":"27-7","conf":"BIG12","place":3,"net":6,"q":["8-7","10-0","2-0","7-0"]},"D3":{"n":"Virginia","rec":"29-5","conf":"ACC","place":2,"net":12,"q":["8-4","9-1","5-0","7-0"]},"D4":{"n":"Alabama","rec":"23-9","conf":"SEC","place":2,"net":18,"q":["7-7","9-2","5-0","2-0"]},"D5":{"n":"Texas Tech","rec":"22-10","conf":"BIG12","place":3,"net":19,"q":["7-9","5-1","7-0","3-0"]},"D6":{"n":"Tennessee","rec":"22-11","conf":"SEC","place":4,"net":20,"q":["6-10","6-1","3-0","7-0"]},"D7":{"n":"Kentucky","rec":"21-13","conf":"SEC","place":7,"net":28,"q":["5-11","7-2","3-0","6-0"]},"D8":{"n":"Georgia","rec":"22-10","conf":"SEC","place":7,"net":33,"q":["6-7","6-2","1-1","9-0"]},"D9":{"n":"Saint Louis","rec":"28-5","conf":"A10","place":1,"net":31,"q":["2-1","6-3","6-1","13-0"]},"D10":{"n":"Santa Clara","rec":"26-8","conf":"WCC","place":3,"net":40,"q":["2-6","6-1","10-0","7-1"]},"D11":{"n":"Miami (OH)","rec":"31-1","conf":"MAC","place":1,"net":64,"q":["0-0","3-0","10-0","15-1"],"was":"Miami (OH)/SMU"},"D12":{"n":"Akron","rec":"29-5","conf":"MAC","place":2,"net":54,"q":["0-2","0-2","11-1","16-0"]},"D13":{"n":"Hofstra","rec":"24-10","conf":"CAA","place":3,"net":88,"q":["0-1","2-2","10-4","10-3"]},"D14":{"n":"Wright St.","rec":"23-11","conf":"HOR","place":1,"net":127,"q":["0-1","0-2","5-6","16-2"]},"D15":{"n":"Tennessee St.","rec":"23-9","conf":"OVC","place":1,"net":172,"q":["0-2","1-0","3-1","16-6"]},"D16":{"n":"Howard","rec":"23-10","conf":"MEAC","place":1,"net":203,"q":["0-2","1-2","1-0","17-6"],"was":"UMBC/Howard"}}', '2026-03-19T15:00:00Z');
select public.write_results('2026', '{"1-0":{"w":"A1","l":"A16","ws":71,"ls":65},"1-1":{"w":"A9","l":"A8","ws":66,"ls":64},"1-2":{"w":"A5","l":"A12","ws":77,"ls":53},"1-3":{"w":"A4","l":"A13","ws":68,"ls":60},"1-4":{"w":"A6","l":"A11","ws":83,"ls":79},"1-5":{"w":"A3","l":"A14","ws":92,"ls":67},"1-6":{"w":"A7","l":"A10","ws":75,"ls":71},"1-7":{"w":"A2","l":"A15","ws":82,"ls":71},"1-8":{"w":"B1","l":"B16","ws":114,"ls":55},"1-9":{"w":"B9","l":"B8","ws":67,"ls":61},"1-10":{"w":"B5","l":"B12","ws":78,"ls":68},"1-11":{"w":"B4","l":"B13","ws":76,"ls":47},"1-12":{"w":"B11","l":"B6","ws":82,"ls":78},"1-13":{"w":"B3","l":"B14","ws":105,"ls":70},"1-14":{"w":"B10","l":"B7","ws":63,"ls":50},"1-15":{"w":"B2","l":"B15","ws":78,"ls":47},"1-16":{"w":"C1","l":"C16","ws":92,"ls":58},"1-17":{"w":"C9","l":"C8","ws":86,"ls":76},"1-18":{"w":"C12","l":"C5","ws":83,"ls":82},"1-19":{"w":"C4","l":"C13","ws":97,"ls":78},"1-20":{"w":"C11","l":"C6","ws":79,"ls":71},"1-21":{"w":"C3","l":"C14","ws":73,"ls":64},"1-22":{"w":"C7","l":"C10","ws":80,"ls":66},"1-23":{"w":"C2","l":"C15","ws":104,"ls":69},"1-24":{"w":"D1","l":"D16","ws":101,"ls":80},"1-25":{"w":"D9","l":"D8","ws":102,"ls":77},"1-26":{"w":"D5","l":"D12","ws":91,"ls":71},"1-27":{"w":"D4","l":"D13","ws":87,"ls":69},"1-29":{"w":"D3","l":"D14","ws":82,"ls":73},"1-28":{"w":"D6","l":"D11","ws":78,"ls":56},"1-30":{"w":"D7","l":"D10","ws":89,"ls":84},"1-31":{"w":"D2","l":"D15","ws":108,"ls":74},"2-0":{"w":"A1","l":"A9","ws":81,"ls":58},"2-1":{"w":"A5","l":"A4","ws":67,"ls":65},"2-2":{"w":"A3","l":"A6","ws":77,"ls":69},"2-3":{"w":"A2","l":"A7","ws":73,"ls":57},"2-4":{"w":"B9","l":"B1","ws":73,"ls":72},"2-5":{"w":"B4","l":"B5","ws":74,"ls":72},"2-6":{"w":"B3","l":"B11","ws":76,"ls":55},"2-7":{"w":"B2","l":"B10","ws":88,"ls":57},"2-8":{"w":"C1","l":"C9","ws":78,"ls":66},"2-9":{"w":"C4","l":"C12","ws":94,"ls":88},"2-10":{"w":"C11","l":"C3","ws":74,"ls":68},"2-11":{"w":"C2","l":"C7","ws":79,"ls":69},"2-12":{"w":"D1","l":"D9","ws":95,"ls":72},"2-15":{"w":"D2","l":"D7","ws":82,"ls":63},"2-14":{"w":"D6","l":"D3","ws":79,"ls":72},"2-13":{"w":"D4","l":"D5","ws":90,"ls":65},"3-0":{"w":"A1","l":"A5","ws":80,"ls":75},"3-1":{"w":"A2","l":"A3","ws":67,"ls":63},"3-2":{"w":"B9","l":"B4","ws":77,"ls":71},"3-3":{"w":"B3","l":"B2","ws":65,"ls":55},"3-4":{"w":"C1","l":"C4","ws":109,"ls":88},"3-5":{"w":"C2","l":"C11","ws":79,"ls":77},"3-6":{"w":"D1","l":"D4","ws":90,"ls":77},"3-7":{"w":"D6","l":"D2","ws":76,"ls":62},"4-0":{"w":"A2","l":"A1","ws":73,"ls":72},"4-1":{"w":"B3","l":"B9","ws":71,"ls":59},"4-2":{"w":"C1","l":"C2","ws":79,"ls":64},"4-3":{"w":"D1","l":"D6","ws":95,"ls":62},"5-0":{"w":"A2","l":"B3","ws":71,"ls":62},"5-1":{"w":"D1","l":"C1","ws":91,"ls":73},"6-0":{"w":"D1","l":"A2","ws":69,"ls":63}}', 'manual');
select public.write_results('2026-test', '{"1-0":{"w":"A1","l":"A16","ws":76,"ls":64},"1-1":{"w":"A8","l":"A9","ws":92,"ls":74},"1-2":{"w":"A12","l":"A5","ws":81,"ls":65},"1-3":{"w":"A4","l":"A13","ws":84,"ls":68},"1-4":{"w":"A6","l":"A11","ws":68,"ls":67},"1-5":{"w":"A3","l":"A14","ws":70,"ls":59},"1-6":{"w":"A10","l":"A7","ws":82,"ls":65},"1-7":{"w":"A2","l":"A15","ws":79,"ls":70},"1-8":{"w":"B1","l":"B16","ws":76,"ls":61},"1-9":{"w":"B9","l":"B8","ws":74,"ls":72},"1-10":{"w":"B5","l":"B12","ws":60,"ls":57},"1-11":{"w":"B4","l":"B13","ws":79,"ls":61},"1-12":{"w":"B6","l":"B11","ws":59,"ls":58},"1-13":{"w":"B3","l":"B14","ws":65,"ls":61},"1-14":{"w":"B10","l":"B7","ws":66,"ls":58},"1-15":{"w":"B2","l":"B15","ws":66,"ls":63},"1-16":{"w":"C1","l":"C16","ws":66,"ls":63},"1-17":{"w":"C8","l":"C9","ws":67,"ls":65},"1-18":{"w":"C5","l":"C12","ws":89,"ls":73},"1-19":{"w":"C13","l":"C4","ws":63,"ls":57},"1-20":{"w":"C6","l":"C11","ws":75,"ls":72},"1-21":{"w":"C3","l":"C14","ws":64,"ls":56},"1-22":{"w":"C7","l":"C10","ws":68,"ls":55},"1-23":{"w":"C2","l":"C15","ws":76,"ls":58},"1-24":{"w":"D1","l":"D16","ws":68,"ls":67},"1-25":{"w":"D8","l":"D9","ws":78,"ls":63},"1-26":{"w":"D12","l":"D5","ws":84,"ls":68},"1-27":{"w":"D4","l":"D13","ws":76,"ls":63},"1-28":{"w":"D6","l":"D11","ws":91,"ls":73},"1-29":{"w":"D3","l":"D14","ws":65,"ls":64},"1-30":{"w":"D7","l":"D10","ws":76,"ls":70},"1-31":{"w":"D2","l":"D15","ws":75,"ls":65},"2-0":{"w":"A1","l":"A8","ws":80,"ls":67},"2-1":{"w":"A4","l":"A12","ws":72,"ls":61},"2-2":{"w":"A6","l":"A3","ws":82,"ls":72},"2-3":{"w":"A2","l":"A10","ws":88,"ls":70},"2-4":{"w":"B1","l":"B9","ws":76,"ls":75},"2-5":{"w":"B5","l":"B4","ws":75,"ls":60},"2-6":{"w":"B3","l":"B6","ws":68,"ls":62},"2-7":{"w":"B2","l":"B10","ws":89,"ls":71},"2-8":{"w":"C1","l":"C8","ws":85,"ls":73},"2-9":{"w":"C5","l":"C13","ws":79,"ls":74},"2-10":{"w":"C3","l":"C6","ws":84,"ls":70},"2-11":{"w":"C2","l":"C7","ws":80,"ls":63},"2-12":{"w":"D1","l":"D8","ws":71,"ls":55},"2-13":{"w":"D4","l":"D12","ws":90,"ls":75},"2-14":{"w":"D3","l":"D6","ws":88,"ls":73},"2-15":{"w":"D7","l":"D2","ws":81,"ls":64}}', 'manual');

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

-- Adds the women's tournament: 2027 (teams added on selection day) and 2026 for practice pools. Safe to run twice.
insert into public.seasons (id, label, is_practice, regions, field, locks_at) values
  ('2027w', 'Women’s 2027 tournament', false, '["Region 1","Region 2","Region 3","Region 4"]', null, '2027-03-19T15:00:00Z'),
  ('2026w', 'Practice: 2026 women’s teams, real results', true, '["Fort Worth 1","Sacramento 4","Sacramento 2","Fort Worth 3"]', '{"A1":{"n":"UConn","rec":"34-0","conf":"BE","place":1,"net":1,"q":["9-0","5-0","7-0","13-0"]},"A2":{"n":"Vanderbilt","rec":"27-4","conf":"SEC","place":2,"net":7,"q":["8-4","6-0","5-0","8-0"]},"A3":{"n":"Ohio St.","rec":"26-7","conf":"BIG","place":4,"net":15,"q":["9-7","4-0","1-0","12-0"]},"A4":{"n":"North Carolina","rec":"26-7","conf":"ACC","place":3,"net":19,"q":["4-6","9-1","3-0","10-0"]},"A5":{"n":"Maryland","rec":"23-8","conf":"BIG","place":6,"net":14,"q":["6-8","2-0","3-0","12-0"]},"A6":{"n":"Notre Dame","rec":"22-10","conf":"ACC","place":5,"net":21,"q":["6-7","4-3","3-0","9-0"]},"A7":{"n":"Illinois","rec":"21-11","conf":"BIG","place":9,"net":30,"q":["3-10","2-0","6-1","10-0"]},"A8":{"n":"Iowa St.","rec":"22-9","conf":"BIG12","place":7,"net":33,"q":["2-3","6-5","1-1","13-0"]},"A9":{"n":"Syracuse","rec":"23-8","conf":"ACC","place":5,"net":39,"q":["1-7","6-1","3-0","13-0"]},"A10":{"n":"Colorado","rec":"22-11","conf":"BIG12","place":6,"net":46,"q":["2-5","6-3","3-2","11-1"]},"A11":{"n":"Fairfield","rec":"28-4","conf":"MAAC","place":1,"net":53,"q":["2-2","0-0","3-1","23-1"]},"A12":{"n":"Murray St.","rec":"31-3","conf":"MVC","place":1,"net":88,"q":["0-2","1-0","2-1","27-0"]},"A13":{"n":"Western Illinois","rec":"26-5","conf":"OVC","place":1,"net":90,"q":["0-1","0-0","3-0","20-4"]},"A14":{"n":"Howard","rec":"26-7","conf":"MEAC","place":1,"net":154,"q":["0-2","1-1","1-1","24-3"]},"A15":{"n":"High Point","rec":"27-5","conf":"BSO","place":1,"net":142,"q":["0-0","0-1","2-0","23-4"]},"A16":{"n":"UTSA","rec":"18-15","conf":"AAC","place":6,"net":114,"q":["0-2","2-2","1-4","14-7"]},"B1":{"n":"South Carolina","rec":"31-3","conf":"SEC","place":1,"net":3,"q":["12-3","7-0","3-0","9-0"]},"B2":{"n":"Iowa","rec":"26-6","conf":"BIG","place":2,"net":10,"q":["10-6","6-0","3-0","7-0"]},"B3":{"n":"TCU","rec":"29-5","conf":"BIG12","place":1,"net":12,"q":["4-3","10-2","1-0","14-0"]},"B4":{"n":"Oklahoma","rec":"24-7","conf":"SEC","place":5,"net":13,"q":["5-7","5-0","3-0","11-0"]},"B5":{"n":"Michigan St.","rec":"22-8","conf":"BIG","place":6,"net":17,"q":["5-7","5-0","1-1","11-0"]},"B6":{"n":"Washington","rec":"21-10","conf":"BIG","place":8,"net":25,"q":["6-7","2-3","2-0","11-0"]},"B7":{"n":"Georgia","rec":"22-9","conf":"SEC","place":6,"net":34,"q":["3-8","2-1","6-0","11-0"]},"B8":{"n":"Clemson","rec":"21-11","conf":"ACC","place":8,"net":41,"q":["2-10","4-1","1-0","14-0"]},"B9":{"n":"USC","rec":"17-13","conf":"BIG","place":9,"net":22,"q":["5-12","2-0","2-1","8-0"]},"B10":{"n":"Virginia","rec":"19-11","conf":"ACC","place":8,"net":36,"q":["3-5","2-5","3-0","11-1"],"was":"Virginia/Arizona St."},"B11":{"n":"South Dakota St.","rec":"27-6","conf":"SUM","place":2,"net":42,"q":["0-3","4-2","5-1","18-0"]},"B12":{"n":"Colorado St.","rec":"27-7","conf":"MWC","place":2,"net":70,"q":["0-0","1-2","3-4","22-1"]},"B13":{"n":"Idaho","rec":"29-5","conf":"BSKY","place":1,"net":99,"q":["0-0","0-2","2-0","25-3"]},"B14":{"n":"UC San Diego","rec":"24-8","conf":"BW","place":1,"net":112,"q":["0-1","1-0","2-1","20-6"]},"B15":{"n":"Fairleigh Dickinson","rec":"30-4","conf":"NEC","place":1,"net":130,"q":["0-1","0-1","0-0","28-2"]},"B16":{"n":"Southern","rec":"19-13","conf":"SWAC","place":3,"net":215,"q":["0-6","0-0","1-0","16-7"],"was":"Southern/Samford"},"C1":{"n":"UCLA","rec":"31-1","conf":"BIG","place":1,"net":2,"q":["19-1","1-0","5-0","6-0"]},"C2":{"n":"LSU","rec":"27-5","conf":"SEC","place":4,"net":5,"q":["8-5","4-0","3-0","12-0"]},"C3":{"n":"Duke","rec":"24-8","conf":"ACC","place":1,"net":8,"q":["8-7","6-1","2-0","8-0"]},"C4":{"n":"Minnesota","rec":"22-8","conf":"BIG","place":4,"net":9,"q":["5-7","2-1","6-0","9-0"]},"C5":{"n":"Ole Miss","rec":"23-11","conf":"SEC","place":6,"net":20,"q":["5-8","3-2","4-1","11-0"]},"C6":{"n":"Baylor","rec":"24-8","conf":"BIG12","place":3,"net":32,"q":["3-6","6-2","4-0","11-0"]},"C7":{"n":"Texas Tech","rec":"25-7","conf":"BIG12","place":4,"net":31,"q":["3-1","5-6","3-0","14-0"]},"C8":{"n":"Oklahoma St.","rec":"23-9","conf":"BIG12","place":4,"net":29,"q":["1-3","6-5","5-1","10-0"]},"C9":{"n":"Princeton","rec":"26-3","conf":"IVY","place":1,"net":38,"q":["1-1","5-1","6-1","14-0"]},"C10":{"n":"Villanova","rec":"25-7","conf":"BE","place":2,"net":35,"q":["2-3","2-3","5-1","16-0"]},"C11":{"n":"Nebraska","rec":"18-12","conf":"BIG","place":12,"net":28,"q":["1-10","4-1","2-1","11-0"],"was":"Nebraska/Richmond"},"C12":{"n":"Gonzaga","rec":"24-9","conf":"WCC","place":2,"net":61,"q":["0-0","1-5","5-3","18-1"]},"C13":{"n":"Green Bay","rec":"25-8","conf":"HOR","place":1,"net":97,"q":["0-2","1-2","0-1","23-3"]},"C14":{"n":"Charleston","rec":"27-5","conf":"CAA","place":1,"net":101,"q":["0-0","0-1","2-0","23-4"]},"C15":{"n":"Jacksonville","rec":"24-8","conf":"ASUN","place":2,"net":137,"q":["0-2","1-1","1-1","20-4"]},"C16":{"n":"Cal Baptist","rec":"23-10","conf":"WAC","place":1,"net":118,"q":["0-1","0-1","2-2","21-6"]},"D1":{"n":"Texas","rec":"31-3","conf":"SEC","place":2,"net":4,"q":["14-3","5-0","4-0","8-0"]},"D2":{"n":"Michigan","rec":"25-6","conf":"BIG","place":2,"net":6,"q":["9-6","4-0","4-0","8-0"]},"D3":{"n":"Louisville","rec":"27-7","conf":"ACC","place":2,"net":11,"q":["8-6","6-1","1-0","12-0"]},"D4":{"n":"West Virginia","rec":"27-6","conf":"BIG12","place":2,"net":18,"q":["3-3","10-3","3-0","11-0"]},"D5":{"n":"Kentucky","rec":"23-10","conf":"SEC","place":6,"net":16,"q":["5-9","2-1","8-0","8-0"]},"D6":{"n":"Alabama","rec":"23-10","conf":"SEC","place":10,"net":27,"q":["5-8","4-1","4-1","10-0"]},"D7":{"n":"NC State","rec":"20-10","conf":"ACC","place":4,"net":26,"q":["3-9","5-1","4-0","8-0"]},"D8":{"n":"Oregon","rec":"22-12","conf":"BIG","place":11,"net":24,"q":["3-9","3-2","4-1","12-0"]},"D9":{"n":"Virginia Tech","rec":"23-9","conf":"ACC","place":5,"net":40,"q":["3-6","4-2","5-1","11-0"]},"D10":{"n":"Tennessee","rec":"16-13","conf":"SEC","place":6,"net":23,"q":["5-11","1-1","2-1","8-0"]},"D11":{"n":"Rhode Island","rec":"28-4","conf":"A10","place":1,"net":49,"q":["1-1","3-1","4-0","19-2"]},"D12":{"n":"James Madison","rec":"26-8","conf":"SBC","place":3,"net":45,"q":["0-2","1-2","6-3","19-1"]},"D13":{"n":"Miami (OH)","rec":"28-6","conf":"MAC","place":1,"net":75,"q":["0-0","1-2","3-1","22-3"]},"D14":{"n":"Vermont","rec":"27-7","conf":"AE","place":1,"net":81,"q":["0-1","0-0","2-1","23-5"]},"D15":{"n":"Holy Cross","rec":"23-9","conf":"PAT","place":2,"net":148,"q":["0-1","0-2","2-1","21-5"]},"D16":{"n":"Missouri St.","rec":"22-12","conf":"CUSA","place":3,"net":115,"q":["0-0","0-2","2-2","20-8"],"was":"Missouri St./Stephen F. Austin"}}', '2026-03-20T15:00:00Z')
  on conflict (id) do update set label = excluded.label;
update public.seasons set label = 'Men’s 2027 tournament' where id = '2027';
update public.seasons set label = 'Practice: 2026 men’s teams, real results' where id = '2026';
select public.write_results('2026w', '{"1-0":{"w":"A1","l":"A16","ws":90,"ls":52},"1-1":{"w":"A9","l":"A8","ws":72,"ls":63},"1-2":{"w":"A5","l":"A12","ws":99,"ls":67},"1-3":{"w":"A4","l":"A13","ws":82,"ls":51},"1-4":{"w":"A6","l":"A11","ws":79,"ls":60},"1-5":{"w":"A3","l":"A14","ws":75,"ls":54},"1-6":{"w":"A7","l":"A10","ws":66,"ls":57},"1-7":{"w":"A2","l":"A15","ws":102,"ls":61},"2-0":{"w":"A1","l":"A9","ws":98,"ls":45},"2-1":{"w":"A4","l":"A5","ws":74,"ls":66},"2-2":{"w":"A6","l":"A3","ws":83,"ls":73},"2-3":{"w":"A2","l":"A7","ws":75,"ls":57},"3-0":{"w":"A1","l":"A4","ws":63,"ls":42},"3-1":{"w":"A6","l":"A2","ws":67,"ls":64},"4-0":{"w":"A1","l":"A6","ws":70,"ls":52},"1-16":{"w":"C1","l":"C16","ws":96,"ls":43},"1-17":{"w":"C8","l":"C9","ws":82,"ls":68},"1-18":{"w":"C5","l":"C12","ws":81,"ls":66},"1-19":{"w":"C4","l":"C13","ws":75,"ls":58},"1-20":{"w":"C6","l":"C11","ws":67,"ls":62},"1-21":{"w":"C3","l":"C14","ws":81,"ls":64},"1-22":{"w":"C7","l":"C10","ws":57,"ls":52},"1-23":{"w":"C2","l":"C15","ws":116,"ls":58},"2-8":{"w":"C1","l":"C8","ws":87,"ls":68},"2-9":{"w":"C4","l":"C5","ws":65,"ls":63},"2-10":{"w":"C3","l":"C6","ws":69,"ls":46},"2-11":{"w":"C2","l":"C7","ws":101,"ls":47},"3-4":{"w":"C1","l":"C4","ws":80,"ls":56},"3-5":{"w":"C3","l":"C2","ws":87,"ls":85},"4-2":{"w":"C1","l":"C3","ws":70,"ls":58},"1-24":{"w":"D1","l":"D16","ws":87,"ls":45},"1-25":{"w":"D8","l":"D9","ws":70,"ls":60},"1-26":{"w":"D5","l":"D12","ws":71,"ls":56},"1-27":{"w":"D4","l":"D13","ws":82,"ls":54},"1-28":{"w":"D6","l":"D11","ws":68,"ls":55},"1-29":{"w":"D3","l":"D14","ws":72,"ls":52},"1-30":{"w":"D7","l":"D10","ws":76,"ls":61},"1-31":{"w":"D2","l":"D15","ws":83,"ls":48},"2-12":{"w":"D1","l":"D8","ws":100,"ls":58},"2-13":{"w":"D5","l":"D4","ws":74,"ls":73},"2-14":{"w":"D3","l":"D6","ws":69,"ls":68},"2-15":{"w":"D2","l":"D7","ws":92,"ls":63},"3-7":{"w":"D2","l":"D3","ws":71,"ls":52},"3-6":{"w":"D1","l":"D5","ws":76,"ls":54},"4-3":{"w":"D1","l":"D2","ws":77,"ls":41},"1-8":{"w":"B1","l":"B16","ws":103,"ls":34},"1-9":{"w":"B9","l":"B8","ws":71,"ls":67},"1-10":{"w":"B5","l":"B12","ws":65,"ls":62},"1-11":{"w":"B4","l":"B13","ws":89,"ls":59},"1-12":{"w":"B6","l":"B11","ws":72,"ls":54},"1-13":{"w":"B3","l":"B14","ws":86,"ls":40},"1-14":{"w":"B10","l":"B7","ws":82,"ls":73},"1-15":{"w":"B2","l":"B15","ws":58,"ls":48},"2-4":{"w":"B1","l":"B9","ws":101,"ls":59},"2-5":{"w":"B4","l":"B5","ws":77,"ls":71},"2-6":{"w":"B3","l":"B6","ws":62,"ls":59},"2-7":{"w":"B10","l":"B2","ws":83,"ls":75},"3-2":{"w":"B1","l":"B4","ws":94,"ls":68},"3-3":{"w":"B3","l":"B10","ws":79,"ls":69},"4-1":{"w":"B1","l":"B3","ws":78,"ls":52},"5-0":{"w":"B1","l":"A1","ws":62,"ls":48},"5-1":{"w":"C1","l":"D1","ws":51,"ls":44},"6-0":{"w":"C1","l":"B1","ws":79,"ls":51}}', 'manual');

-- Entertainment only: removes every money field. Deletes saved entry amounts, prize splits, paid marks and how entries settled.
-- Pools, players, entries, picks and results are untouched. Works whether or not update 4 was run. Safe to run twice.

drop trigger if exists guard_pool_money on public.pools;
drop trigger if exists guard_entry_money on public.entries;
drop trigger if exists guard_settled_by on public.entry_private;
drop function if exists public.guard_pool_money(), public.guard_entry_money(), public.guard_settled_by(), public.money_blocked(uuid), public.set_paid(uuid, boolean), public.set_settled_by(uuid, text);

create or replace function public.site_info() returns jsonb language sql stable security definer set search_path = '' as $$
  select jsonb_build_object('password', password_hash is not null) from public.site_settings $$;
alter table public.site_settings drop column if exists public_fees, drop column if exists full_pool_fees;

create or replace function public.check_settings(p jsonb) returns void language plpgsql stable security definer set search_path = '' as $$
begin
  if p ?| array['fee', 'shares', 'lastPrize'] then raise exception 'Pools here are free to play, for entertainment only'; end if;
end $$;

create or replace function public.guard_entry() returns trigger language plpgsql security definer set search_path = '' as $$
declare v_set jsonb; v_locked boolean := public.is_locked(new.pool_id);
begin
  if not public.picks_ok(new.picks) then raise exception 'Picks must be one team from each seed'; end if;
  if tg_op = 'UPDATE' then
    if new.pool_id <> old.pool_id or new.user_id is distinct from old.user_id then raise exception 'An entry cannot be moved'; end if;
    new.changed_after_lock := old.changed_after_lock or (v_locked and (new.picks <> old.picks));
    new.updated_at := now();
  else
    select settings into v_set from public.pools where id = new.pool_id;
    if new.user_id is not null and (select count(*) from public.entries where pool_id = new.pool_id and user_id = new.user_id) >= coalesce((v_set->>'maxPerPerson')::int, 10)
      then raise exception 'You have reached this pool''s limit on entries'; end if;
    if (select count(*) from public.entries where pool_id = new.pool_id) >= public.plan_limit((select plan from public.pools where id = new.pool_id))
      then raise exception 'This pool has reached the most entries its plan allows'; end if;
    new.changed_after_lock := v_locked;
  end if;
  return new;
end $$;

create or replace function public.guard_pool() returns trigger language plpgsql security definer set search_path = '' as $$
begin
  if new.owner_id <> old.owner_id or new.season_id <> old.season_id or new.join_code <> old.join_code then raise exception 'That cannot be changed'; end if;
  if (new.replay_round is null) <> (old.replay_round is null) then raise exception 'A practice pool cannot become a live pool'; end if;
  if new.plan <> old.plan and auth.uid() is not null and not public.is_site_admin() then raise exception 'The plan cannot be changed here'; end if;
  if new.settings is distinct from old.settings then perform public.check_settings(new.settings); end if;
  -- Once picks are visible the lock cannot be reopened, nor scoring changed.
  if old.replay_round is null and now() >= old.locks_at and (new.locks_at <> old.locks_at
     or (new.settings - 'note') <> (old.settings - 'note')) then raise exception 'The pool has started, so its lock time and scoring are fixed'; end if;
  return new;
end $$;

drop function if exists public.pool_entries(uuid);
create function public.pool_entries(p_pool uuid) returns table (id uuid, pool_id uuid, user_id uuid, name text, player_name text, picks jsonb, changed_after_lock boolean, hidden boolean, complete boolean)
language sql stable security definer set search_path = '' as $$
  select e.id, e.pool_id, e.user_id, e.name, e.player_name, case when v.see then e.picks else '{}'::jsonb end, e.changed_after_lock, not v.see, public.picks_complete(e.picks)
  from public.entries e cross join lateral (select (e.user_id is not null and e.user_id = (select auth.uid())) or public.is_locked(e.pool_id) or (e.user_id is null and public.is_manager(e.pool_id)) as see) v
  where e.pool_id = p_pool and public.is_member(p_pool) $$;
drop function if exists public.pool_private(uuid);
create function public.pool_private(p_pool uuid) returns table (entry_id uuid, email text)
language sql stable security definer set search_path = '' as $$
  select e.id, coalesce(u.email::text, x.email) from public.entries e
  left join auth.users u on u.id = e.user_id left join public.entry_private x on x.entry_id = e.id
  where e.pool_id = p_pool and public.is_manager(p_pool) $$;
revoke execute on function public.pool_entries(uuid), public.pool_private(uuid) from public, anon;
grant execute on function public.pool_entries(uuid), public.pool_private(uuid) to authenticated;

alter table public.entries drop column if exists paid;
alter table public.entry_private drop column if exists settled_by;

alter table public.pools disable trigger guard_pool;
update public.pools set settings = settings - 'fee' - 'shares' - 'lastPrize' where settings ?| array['fee', 'shares', 'lastPrize'];
alter table public.pools enable trigger guard_pool;


-- Adds: a record of who accepted which version of the terms, suspension of pools and accounts, and a log of every suspension.
-- Safe to run twice.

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
