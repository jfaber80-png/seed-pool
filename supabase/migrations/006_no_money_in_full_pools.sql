-- Full pools do not record entry amounts, prizes or who has settled. Anything already saved is kept, only hidden and frozen.
-- To allow it again:  update public.site_settings set full_pool_fees = true;
-- Safe to run twice.
alter table public.site_settings add column if not exists full_pool_fees boolean not null default false;

create or replace function public.site_info() returns jsonb language sql stable security definer set search_path = '' as $$
  select jsonb_build_object('password', password_hash is not null, 'fees', public_fees, 'fullFees', full_pool_fees) from public.site_settings $$;

create or replace function public.money_blocked(p_pool uuid) returns boolean language sql stable security definer set search_path = '' as $$
  select auth.uid() is not null and not (select full_pool_fees from public.site_settings)
    and exists (select 1 from public.pools where id = p_pool and plan = 'full') $$;
revoke execute on function public.money_blocked(uuid) from public, anon, authenticated;

create or replace function public.guard_pool_money() returns trigger language plpgsql security definer set search_path = '' as $$
declare v_new numeric := coalesce((new.settings->>'fee')::numeric, 0); v_old numeric := 0;
begin
  if tg_op = 'UPDATE' then v_old := coalesce((old.settings->>'fee')::numeric, 0); end if;
  if new.plan = 'full' and v_new <> 0 and v_new <> v_old and auth.uid() is not null and not (select full_pool_fees from public.site_settings)
    then raise exception 'Full pools do not record entry amounts or prizes'; end if;
  return new;
end $$;
drop trigger if exists guard_pool_money on public.pools;
create trigger guard_pool_money before insert or update on public.pools for each row execute function public.guard_pool_money();

create or replace function public.guard_entry_money() returns trigger language plpgsql security definer set search_path = '' as $$
begin
  if new.paid is distinct from old.paid and public.money_blocked(new.pool_id) then raise exception 'Full pools do not record who has settled'; end if;
  return new;
end $$;
drop trigger if exists guard_entry_money on public.entries;
create trigger guard_entry_money before update on public.entries for each row execute function public.guard_entry_money();

create or replace function public.guard_settled_by() returns trigger language plpgsql security definer set search_path = '' as $$
begin
  if new.settled_by is not null and (tg_op = 'INSERT' or new.settled_by is distinct from old.settled_by)
    and public.money_blocked((select pool_id from public.entries where id = new.entry_id)) then raise exception 'Full pools do not record who has settled'; end if;
  return new;
end $$;
drop trigger if exists guard_settled_by on public.entry_private;
create trigger guard_settled_by before insert or update on public.entry_private for each row execute function public.guard_settled_by();
