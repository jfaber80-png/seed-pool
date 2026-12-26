// Runs the real migration in an in-memory Postgres and tries to break the access rules.
import test from 'node:test'; import assert from 'node:assert/strict'; import fs from 'node:fs'; import { PGlite } from '@electric-sql/pglite';
const db = new PGlite(), U = n => `00000000-0000-0000-0000-00000000000${n}`, sql = f => fs.readFileSync(new URL('../supabase/migrations/' + f, import.meta.url), 'utf8');
await db.exec(`create role anon; create role authenticated; create role service_role bypassrls; create schema auth; grant usage on schema auth, public to anon, authenticated, service_role;
create table auth.users (id uuid primary key); create function auth.uid() returns uuid language sql stable as $$ select nullif(current_setting('app.uid', true), '')::uuid $$; insert into auth.users values ('${U(1)}'),('${U(2)}'),('${U(3)}');
alter default privileges in schema public grant all on tables to anon, authenticated, service_role; alter default privileges in schema public grant execute on functions to anon, authenticated, service_role;`);
await db.exec(sql('../setup.sql'));
const as = async (n, q, p) => { await db.exec(`reset role; select set_config('app.uid', '${n ? U(n) : ''}', false); set role ${n === 's' ? 'service_role' : n ? 'authenticated' : 'anon'}`); try { return (await db.query(q, p)).rows; } finally { await db.exec('reset role'); } };
const no = (n, q, p) => assert.rejects(as(n, q, p)), picks = JSON.stringify(Object.fromEntries(Array.from({ length: 16 }, (_, i) => [i + 1, 'A' + (i + 1)])));
const mk = async (season, lock) => (await as(1, `select create_pool($1,'Fam',$2,'{"maxPerPerson":2}',null,true) id`, [season, lock]))[0].id;
const soon = '2099-01-01', P = await mk('2027', soon), code = (await as(1, 'select join_code from pools where id=$1', [P]))[0].join_code;
test('outsiders and signed-out visitors see nothing', async () => { assert.equal((await as(2, 'select * from pools')).length, 0); assert.equal((await as(2, 'select * from pool_entries($1)', [P])).length, 0); await no(0, 'select * from pools'); await no(0, 'select * from pool_entries($1)', [P]); await no(2, `insert into entries(pool_id,user_id,name,player_name) values ($1,'${U(2)}','x','x')`, [P]); });
test('joining needs the code', async () => { assert.match(code, /^[A-Z0-9]{8}$/); assert.equal((await as(2, `select join_pool('WRONG') j`))[0].j, null); assert.equal((await as(2, 'select join_pool($1) j', [code]))[0].j, P); });
test('picks stay hidden until the lock, even from the manager', async () => {
  await as(2, `insert into entries(pool_id,user_id,name,player_name,picks) values ($1,'${U(2)}','Two','Two',$2)`, [P, picks]);
  assert.equal((await as(1, 'select * from entries')).length, 0); const r = (await as(1, 'select * from pool_entries($1)', [P]))[0]; assert.deepEqual([r.hidden, r.complete, r.picks], [true, true, {}]);
  assert.equal((await as(2, 'select * from pool_entries($1)', [P]))[0].picks['16'], 'A16'); });
test('bad picks, forged owners, self-marked payment and extra entries are refused', async () => {
  await no(2, `insert into entries(pool_id,user_id,name,player_name,picks) values ($1,'${U(2)}','B','B','{"1":"A2"}')`, [P]); await no(2, `insert into entries(pool_id,user_id,name,player_name) values ($1,'${U(1)}','B','B')`, [P]); await no(2, `insert into entries(pool_id,name,player_name) values ($1,'B','B')`, [P]);
  await no(2, 'update entries set paid=true'); await no(2, `select set_paid((select id from entries limit 1), true)`);
  await as(2, `insert into entries(pool_id,user_id,name,player_name,paid) values ($1,'${U(2)}','Two B','Two',true)`, [P]); assert.equal((await as(2, `select paid from entries where name='Two B'`))[0].paid, false);
  await no(2, `insert into entries(pool_id,user_id,name,player_name) values ($1,'${U(2)}','Two C','Two')`, [P]); });
test('the manager can mark payments but cannot edit someone else’s picks', async () => { const id = (await as(2, `select id from entries where name='Two'`))[0].id; await as(1, 'select set_paid($1,true)', [id]); assert.equal((await as(2, 'select paid from entries where id=$1', [id]))[0].paid, true); await as(1, `update entries set picks='{}' where id=$1`, [id]); assert.equal((await as(2, 'select picks from entries where id=$1', [id]))[0].picks['1'], 'A1'); });
test('after the lock picks are visible and frozen, and the terms are fixed', async () => {
  await db.query(`update pools set locks_at = now() - interval '1 minute' where id=$1`, [P]);
  assert.equal((await as(1, 'select * from entries')).length, 2); await as(2, `update entries set picks='{}'`); assert.equal((await as(1, `select picks from entries where name='Two'`))[0].picks['1'], 'A1'); await as(2, 'delete from entries'); assert.equal((await as(1, 'select * from entries')).length, 2);
  await no(1, `update pools set locks_at='2099-01-01' where id=$1`, [P]); await no(1, `update pools set settings='{"maxPerPerson":9}' where id=$1`, [P]); await as(1, `update pools set settings = settings || '{"note":"hi"}' where id=$1`, [P]);
  await as(1, `insert into entries(pool_id,name,player_name,picks) values ($1,'Late','Aunt',$2)`, [P, picks]); assert.equal((await as(2, `select changed_after_lock c from entries where name='Late'`))[0].c, true); });
test('only admins and the feed can touch results, and manual fixes win', async () => {
  const r = w => JSON.stringify({ '1-0': { w, l: w === 'A1' ? 'A16' : 'A1', ws: 2, ls: 1 } }); await no(2, `select admin_set_results('2027',$1)`, [r('A1')]); await no(2, `select write_results('2027',$1,'feed')`, [r('A1')]); await no(2, `insert into results(season_id,game_id,winner) values ('2027','1-0','A1')`); await no(1, `insert into site_admins values ('${U(1)}')`);
  await db.query(`insert into site_admins values ('${U(1)}')`); await db.query(`select write_results('2027',$1,'feed')`, [r('A1')]); await as(1, `select admin_set_results('2027',$1)`, [r('A16')]); await db.query(`select write_results('2027',$1,'feed')`, [r('A1')]); assert.equal((await as(3, `select winner from results where season_id='2027'`))[0].winner, 'A16');
  await as(2, `update seasons set label='hacked'`); assert.notEqual((await as(2, `select label from seasons where id='2027'`))[0].label, 'hacked'); });
test('practice pools unlock at round 0; accounts can be deleted; code guessing is limited', async () => {
  const Q = await mk('2026', soon); await as(1, 'update pools set replay_round=2 where id=$1', [Q]); await as(1, 'update pools set replay_round=0 where id=$1', [Q]); await no(1, 'update pools set replay_round=null where id=$1', [Q]);
  await as(2, 'select delete_my_account()'); assert.equal((await db.query(`select * from entries where user_id='${U(2)}'`)).rows.length, 0);
  for (let i = 0; i < 30; i++) await as(3, `select join_pool('BAD')`); await no(3, `select join_pool('BAD')`); });
test('site password: needed to create or join, never readable, guesses limited', async () => {
  const pw = 'long enough 1'; await no(1, `select set_site_password('${pw}')`); await no(3, 'select * from site_settings'); await no(0, 'select * from site_settings');
  await db.query(`select set_site_password('${pw}')`); assert.equal((await as(0, 'select site_info() i'))[0].i.password, true);
  await no(3, `select create_pool('2027','X','2099-01-01','{}',null,true)`); await no(3, `select join_pool('ABC')`);
  assert.equal((await as(3, `select enter_site('nope') e`))[0].e, false); assert.equal((await as(3, 'select has_access() a'))[0].a, false);
  assert.equal((await as(0, `select check_site_password('${pw}') c`))[0].c, true); assert.equal((await as(3, `select enter_site('${pw}') e`))[0].e, true); await as(3, `select create_pool('2027','X','2099-01-01','{}',null,true)`);
  for (let i = 0; i < 49; i++) await as(0, `select check_site_password('bad')`); await no(0, `select check_site_password('${pw}')`); await db.query('delete from password_failures'); });
test('plans: free is capped, nobody upgrades themselves, entry amounts are admin only', async () => {
  const [{ id }] = await as(3, `select create_pool('2027','Free','2099-01-01','{}',null,true) id`); assert.equal((await as(3, 'select plan from pools where id=$1', [id]))[0].plan, 'free');
  await no(3, `update pools set plan='full' where id=$1`, [id]); await no(3, `select admin_set_plan($1,'full')`, [id]); await no(3, `update pools set settings='{"fee":10}' where id=$1`, [id]); await no(3, `select create_pool('2027','Fee','2099-01-01','{"fee":5}',null,true)`);
  const add = n => as(3, `insert into entries(pool_id,name,player_name) values ($1,$2,'x')`, [id, 'E' + n]); for (let n = 0; n < 25; n++) await add(n); await assert.rejects(add(25)); await as(1, `select admin_set_plan($1,'full')`, [id]); await add(25);
  await as(1, `select create_pool('2027','Mine','2099-01-01','{"fee":10}',null,true)`); await db.query('update site_settings set public_fees = true'); await as(3, `update pools set settings='{"fee":10}' where id=$1`, [id]); });
test('the test pool script loads 75 entries and 48 results', async () => { await db.exec(`select set_config('app.uid', '', false)`); await db.exec(sql('../test-pool.sql')); const p = (await as(1, `select * from my_pools() where season_id='2026-test'`))[0]; assert.deepEqual([+p.entry_count, +p.my_entries, p.replay_round], [75, 3, 2]); assert.equal((await as(1, `select count(*)::int c from results where season_id='2026-test'`))[0].c, 48); const e = await as(1, 'select * from pool_entries($1)', [p.id]); assert.ok(e.every(x => x.complete && !x.changed_after_lock)); });
