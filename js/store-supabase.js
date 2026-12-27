// Live store: Supabase accounts and database. Access rules are enforced by the database (supabase/migrations), not here.
import { config } from '../config.js';
import { TERMS_VERSION } from './legal.js';
let sb;
async function client() {
  if (!sb) { const { createClient } = await import('https://cdn.jsdelivr.net/npm/@supabase/supabase-js@2.45.4/+esm'); sb = createClient(config.supabaseUrl, config.supabaseAnonKey, { auth: { flowType: 'pkce', detectSessionInUrl: true } }); }
  return sb;
}
const ok = ({ data, error }) => { if (error) throw new Error(error.message); return data; };
const toPool = (p, uid) => ({ id: p.id, seasonId: p.season_id, name: p.name, code: p.join_code, ownerId: p.owner_id, role: p.owner_id === uid ? 'manager' : 'player', locksAt: p.locks_at, plan: p.plan, replay: p.replay_round, settings: p.settings });
const toEntry = e => ({ id: e.id, poolId: e.pool_id, userId: e.user_id, name: e.name, player: e.player_name, late: e.changed_after_lock, picks: e.picks || {}, hidden: e.hidden, complete: e.complete });
const toSeason = (s, res = []) => ({ id: s.id, label: s.label, practice: s.is_practice, regions: s.regions || [], field: s.field, hasField: !!s.field, locksAt: s.locks_at, results: Object.fromEntries(res.map(r => [r.game_id, { w: r.winner, l: r.loser, ws: r.winner_score, ls: r.loser_score }])) });
let user = null;

export const store = {
  mode: 'live',
  async site() { return ok(await (await client()).rpc('site_info')); },
  async checkPassword(p) { return ok(await (await client()).rpc('check_site_password', { p_password: p })); },
  async enterSite(p) { return ok(await (await client()).rpc('enter_site', { p_password: p })); },
  async setPlan(id, plan) { ok(await (await client()).rpc('admin_set_plan', { p_pool: id, p_plan: plan })); },
  async me() { const c = await client(); user = (await c.auth.getSession()).data.session?.user || null; if (!user) return null;
    const st = await c.rpc('my_status'); if (st.error && st.error.code !== 'PGRST202') throw new Error(st.error.message); const status = st.data || { terms: true, account: null, pools: [] };   // before update 6 there is nothing to check
    const p = ok(await c.from('profiles').select('*').eq('id', user.id).maybeSingle()); const [admin, access] = (await Promise.all([c.rpc('is_site_admin'), c.rpc('has_access')])).map(ok);
    return { id: user.id, email: user.email, name: p?.display_name || '', adult: p?.confirmed_13_plus || false, siteAdmin: admin, access, termsOk: status.terms, suspended: status.account, suspendedPools: status.pools, alerts: p?.wants_alerts || false }; },
  async signIn(email) { const c = await client(); ok(await c.auth.signInWithOtp({ email, options: { emailRedirectTo: location.origin + location.pathname } })); },
  async verifyCode(email, token) { const { error } = await (await client()).auth.verifyOtp({ email, token, type: 'email' }); if (error) throw new Error('That code did not work. It may be mistyped, or replaced by a newer email.'); },
  async signOut() { await (await client()).auth.signOut(); },
  async setName(name) { ok(await (await client()).from('profiles').upsert({ id: user.id, display_name: name, confirmed_13_plus: true })); },
  async acceptTerms() { ok(await (await client()).rpc('accept_terms', { p_version: TERMS_VERSION })); },
  async suspend(kind, target, on, reason) { return ok(await (await client()).rpc('admin_suspend', { p_kind: kind, p_target: target, p_on: on, p_reason: reason })); },
  async enforcementLog() { return ok(await (await client()).rpc('admin_enforcement_log')); },
  async deleteAccount() { ok(await (await client()).rpc('delete_my_account')); await this.signOut(); },
  async seasons() { return ok(await (await client()).from('seasons').select('*').order('id', { ascending: false })).map(s => toSeason(s)); },
  async pools() { return ok(await (await client()).rpc('my_pools')).map(p => ({ ...toPool(p, user.id), entryCount: p.entry_count, mine: p.my_entries })); },
  async pool(id) { const c = await client(), p = ok(await c.from('pools').select('*').eq('id', id).single());
    const [s, r, e] = await Promise.all([c.from('seasons').select('*').eq('id', p.season_id).single(), c.from('results').select('*').eq('season_id', p.season_id), c.rpc('pool_entries', { p_pool: id })]);
    const entries = ok(e).map(toEntry), out = { pool: toPool(p, user.id), season: toSeason(ok(s), ok(r)), entries };
    if (p.owner_id === user.id) { const { data, error } = await c.rpc('pool_private', { p_pool: id }); out.needsUpdate = error?.code === 'PGRST202'; const by = Object.fromEntries((data || []).map(x => [x.entry_id, x])); entries.forEach(x => { x.email = by[x.id]?.email || ''; }); }
    return out; },
  async createPool(d) { return ok(await (await client()).rpc('create_pool', { p_season: d.seasonId, p_name: d.name, p_locks_at: d.locksAt, p_settings: d.settings, p_replay: d.replay ?? null, p_agreed: true })); },
  async updatePool(id, d) { const row = {}; if ('name' in d) row.name = d.name; if ('locksAt' in d) row.locks_at = d.locksAt; if ('settings' in d) row.settings = d.settings; if ('replay' in d) row.replay_round = d.replay; ok(await (await client()).from('pools').update(row).eq('id', id)); },
  async deletePool(id) { ok(await (await client()).from('pools').delete().eq('id', id)); },
  async join(code) { const id = ok(await (await client()).rpc('join_pool', { p_code: code.trim().toUpperCase() })); if (!id) throw new Error('No pool has that code. Check it with whoever invited you.'); return id; },
  async saveEntry(poolId, e) { const c = await client(), row = { pool_id: poolId, name: e.name, player_name: e.player, picks: e.picks };
    if (e.id) { ok(await c.from('entries').update({ name: e.name, player_name: e.player, picks: e.picks }).eq('id', e.id)); return e.id; }
    row.user_id = user.id; const id = crypto.randomUUID(); ok(await c.from('entries').insert({ id, ...row })); return id; },
  async deleteEntry(poolId, id) { ok(await (await client()).from('entries').delete().eq('id', id)); },
  async setAlerts(on) { ok(await (await client()).rpc('set_alerts', { p_on: on })); },
  async alertList() { return ok(await (await client()).rpc('alert_list')); },
  async season(id) { const c = await client(), [s, r] = await Promise.all([c.from('seasons').select('*').eq('id', id).maybeSingle(), c.from('results').select('*').eq('season_id', id)]); if (!ok(s)) throw new Error('That tournament needs the latest database update'); return toSeason(s.data, ok(r)); },
  async saveField(seasonId, regions, field) { ok(await (await client()).from('seasons').update({ regions, field }).eq('id', seasonId)); },
  async setResults(seasonId, results) { ok(await (await client()).rpc('admin_set_results', { p_season: seasonId, p_results: results })); }
};
