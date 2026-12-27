-- Entertainment only: removes every money field. Deletes saved entry amounts, prize splits, paid marks and how entries settled.
-- Pools, players, entries, picks and results are untouched. Works whether or not update 4 was run. Safe to run twice.
begin;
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
commit;
