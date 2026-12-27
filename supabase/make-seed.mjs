// Writes 002_seasons.sql from the season files.  node supabase/make-seed.mjs
import fs from 'fs'; import { season2026w as aw, season2027w as bw } from '../js/season-2026w.js'; import { madeUpEntries } from '../js/demo.js'; import { season2026 as a, season2027 as b, seasonTest as t } from '../js/season-2026.js';
const q = x => `'${(typeof x === 'string' ? x : JSON.stringify(x)).replace(/'/g, "''")}'`;
fs.writeFileSync(new URL('./migrations/002_seasons.sql', import.meta.url), `-- Seasons: 2027 (field added on selection day) and 2026 for practice pools.
insert into public.seasons (id, label, is_practice, regions, field, locks_at) values
  ('2027', ${q(b.label)}, false, ${q(b.regions)}, null, ${q(b.locksAt)}),
  ('2026', ${q(a.label)}, true, ${q(a.regions)}, ${q(a.field)}, '2026-03-19T15:00:00Z'),
  ('2026-test', ${q(t.label)}, true, ${q(t.regions)}, ${q(t.field)}, '2026-03-19T15:00:00Z');
select public.write_results('2026', ${q(a.results)}, 'manual');
select public.write_results('2026-test', ${q(t.results)}, 'manual');\n`);

fs.writeFileSync(new URL('./migrations/004_womens_tournament.sql', import.meta.url), `-- Adds the women's tournament: 2027 (teams added on selection day) and 2026 for practice pools. Safe to run twice.
insert into public.seasons (id, label, is_practice, regions, field, locks_at) values
  ('2027w', ${q(bw.label)}, false, ${q(bw.regions)}, null, ${q(bw.locksAt)}),
  ('2026w', ${q(aw.label)}, true, ${q(aw.regions)}, ${q(aw.field)}, ${q(aw.locksAt)})
  on conflict (id) do update set label = excluded.label;
update public.seasons set label = ${q(b.label)} where id = '2027';
update public.seasons set label = ${q(a.label)} where id = '2026';
select public.write_results('2026w', ${q(aw.results)}, 'manual');\n`);

// One file that brings a database from update 1 to date, whether or not the women's update was run. Never touches 2027 teams.
fs.writeFileSync(new URL('./migrations/005_team_details.sql', import.meta.url), `${fs.readFileSync(new URL('./migrations/004_womens_tournament.sql', import.meta.url), 'utf8')}
-- Record, conference, NET and quadrants on the 2026 practice teams.
update public.seasons set field = ${q(a.field)} where id in ('2026', '2026-test');
update public.seasons set field = ${q(aw.field)} where id = '2026w';\n`);

const read = f => fs.readFileSync(new URL('./migrations/' + f, import.meta.url), 'utf8');
fs.writeFileSync(new URL('./setup.sql', import.meta.url), `-- Seed Pool: complete database setup. Paste all of this into the Supabase SQL editor and run it once.\n-- Built from the files in migrations/ by make-seed.mjs.\nbegin;\n${read('001_seed_pool.sql')}\n${read('002_seasons.sql')}\n${read('003_contacts_and_alerts.sql')}\n${read('004_womens_tournament.sql')}\n${['006_remove_money.sql', '007_terms_and_enforcement.sql'].map(f => read(f).replace(/^(begin|commit);$/gm, '')).join('\n')}commit;\n`);
fs.writeFileSync(new URL('./test-pool.sql', import.meta.url), `-- Makes a test pool you manage: 2026 teams, 75 made-up entries, made-up results through the second round.
-- Sign in to the site once, make yourself site admin, then run this. Delete the pool from its Manage tab when done.
do $$
declare v_owner uuid := (select user_id from public.site_admins limit 1); v_pool uuid;
begin
  if v_owner is null then raise exception 'Make yourself a site admin first'; end if;
  insert into public.pools (season_id, name, join_code, owner_id, locks_at, replay_round, plan, settings, manager_agreed_at)
  values ('2026-test', 'Test pool: 2026 teams', upper(substr(replace(gen_random_uuid()::text, '-', ''), 1, 8)), v_owner, '2026-03-19T15:00:00Z', 0, 'full',
    ${q({ maxPerPerson: 10, rules: { base: 10, seedMultiplier: 1 }, note: 'For testing. Nothing here is real except the teams.' })}, now()) returning id into v_pool;
  insert into public.pool_members (pool_id, user_id) values (v_pool, v_owner);
  insert into public.entries (pool_id, user_id, name, player_name, picks)
  select v_pool, case when n % 25 = 4 then v_owner end, e->>'name', e->>'player', e->'picks' from jsonb_array_elements(${q(madeUpEntries(75, 11))}::jsonb) with ordinality x(e, n);
  update public.pools set replay_round = 2 where id = v_pool;
  insert into public.entry_private (entry_id, email) select id, lower(regexp_replace(player_name || '.' || name, '[^A-Za-z.]+', '', 'g')) || '@example.com' from public.entries where pool_id = v_pool and user_id is null;
end $$;\n`);
// Everything after update 1 in one file, for a live database at any point since. Safe to run twice.
fs.writeFileSync(new URL('./update-6.sql', import.meta.url), `-- Seed Pool update 6. Includes updates 2 to 5, so run only this one. Safe to run again.\n${read('005_team_details.sql')}\n${read('006_remove_money.sql')}\n${read('007_terms_and_enforcement.sql')}`);
