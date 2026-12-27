// Preview store: one browser, no accounts. Same methods as store-supabase.js.
import { config } from '../config.js';
import { season2026, season2027, seasonTest } from './season-2026.js';
import { season2026w, season2027w } from './season-2026w.js';
import { madeUpEntries } from './demo.js';
const KEY = 'seedpool.v1';
let state, mem;
const uid = () => (crypto.randomUUID?.() || Math.random().toString(16).slice(2) + Date.now().toString(16)).replace(/-/g, '');
const code = () => Array.from(crypto.getRandomValues(new Uint8Array(8)), b => 'ABCDEFGHJKMNPQRSTVWXYZ23456789'[b % 30]).join('');
const copy = x => structuredClone(x);
const settings = note => ({ fee: 10, shares: [45, 20, 15, 10, 6, 4], lastPrize: 10, maxPerPerson: 10, rules: { base: 10, seedMultiplier: 1 }, note });
const samplePools = [
  { id: 'test', seasonId: '2026-test', name: 'Test pool: 2026 teams', code: 'TESTPOOL', ownerId: 'me', role: 'manager', plan: 'full', locksAt: '2026-03-19T15:00:00Z', replay: 2, sample: 'Real 2026 teams. Entries and results are made up, played through the second round.', settings: settings('For testing. Nothing here is real except the teams.') },
  { id: 'sample', seasonId: '2026', name: 'Sample pool: 2026 replay', code: 'SAMPLE26', ownerId: 'me', role: 'manager', plan: 'full', locksAt: '2026-03-19T15:00:00Z', replay: 3, sample: 'Real 2026 teams and results. Entries are made up.', settings: settings('Replay last season round by round to see how the app works.') }];
const sampleEntries = (id, n, seed) => madeUpEntries(n, seed).map((e, i) => ({ id: `${id}-${i}`, poolId: id, userId: i % 25 === 3 ? 'me' : null, name: e.name, player: i % 25 === 3 ? 'You' : e.player, email: i % 25 === 3 ? 'you@example.com' : `${e.player}.${e.name}`.toLowerCase().replace(/[^a-z.]+/g, '') + '@example.com', paid: i % 7 !== 0, settledBy: '', picks: e.picks }));
const VERSION = 7;
const fresh = () => ({ version: VERSION, me: { id: 'me', name: 'You' }, seasons: { 2027: copy(season2027), '2027w': copy(season2027w) }, pools: copy(samplePools), entries: [...sampleEntries('test', 75, 11), ...sampleEntries('sample', 100, 12)] });
function upgrade(s) { // an earlier preview: keep the person's own pools, refresh the samples
  const f = fresh(), ids = ['test', ...(s.pools.some(p => p.id === 'sample') ? ['sample'] : [])];
  s.pools = [...f.pools.filter(p => ids.includes(p.id)), ...s.pools.filter(p => !['test', 'sample'].includes(p.id))]; s.entries = [...f.entries.filter(e => ids.includes(e.poolId)), ...s.entries.filter(e => !['test', 'sample'].includes(e.poolId))]; s.seasons = { ...f.seasons, ...s.seasons }; s.version = VERSION; return s;
}
function load() { if (state) return state; try { state = JSON.parse(localStorage.getItem(KEY)); } catch { state = null; } if (!state?.pools) state = mem || fresh(); if (state.version !== VERSION) { upgrade(state); save(); } return state; }
function save() { mem = state; try { localStorage.setItem(KEY, JSON.stringify(state)); } catch { /* private mode: keep in memory */ } }
const seasonOf = id => id === '2026' ? season2026 : id === '2026w' ? season2026w : id === '2026-test' ? seasonTest : load().seasons[id];
const need = (ok, msg) => { if (!ok) throw new Error(msg); };
export const isLocked = p => p.replay != null ? p.replay >= 1 : Date.now() >= Date.parse(p.locksAt);

export const store = {
  mode: 'preview',
  async site() { return { password: false, fees: true, fullFees: false }; },
  async me() { return { ...load().me, siteAdmin: true }; },
  async setName(name) { load().me.name = name; state.entries.forEach(e => { if (e.userId === 'me' && e.player === 'You') e.player = name; }); save(); },
  async seasons() { return ['2027', '2027w', '2026', '2026w', '2026-test'].map(seasonOf).map(s => ({ ...s, hasField: !!s.field })); },
  async pools() { const s = load(); return s.pools.map(p => ({ ...copy(p), entryCount: s.entries.filter(e => e.poolId === p.id).length, mine: s.entries.filter(e => e.poolId === p.id && e.userId === 'me').length })); },
  async pool(id) { const s = load(), p = s.pools.find(p => p.id === id); need(p, 'That pool is not in this browser'); return { pool: copy(p), season: seasonOf(p.seasonId), entries: copy(s.entries.filter(e => e.poolId === id)) }; },
  async createPool(d) { load(); const p = { id: uid(), code: code(), ownerId: 'me', role: 'manager', plan: d.replay != null ? 'full' : 'free', ...d }; state.pools.push(p); save(); return p.id; },
  async updatePool(id, d) { Object.assign(load().pools.find(p => p.id === id), d); save(); },
  async setPlan(id, plan) { load().pools.find(p => p.id === id).plan = plan; save(); },
  async deletePool(id) { load(); state.pools = state.pools.filter(p => p.id !== id); state.entries = state.entries.filter(e => e.poolId !== id); save(); },
  async join(c) { const p = load().pools.find(p => p.code === c.trim().toUpperCase()); need(p, 'No pool has that code. In this preview, only pools made in this browser can be joined.'); return p.id; },
  async saveEntry(poolId, e) { const p = load().pools.find(p => p.id === poolId); need(!isLocked(p), 'Picks are locked');
    const others = state.entries.filter(x => x.poolId === poolId && x.id !== e.id); need(!others.some(x => x.name.toLowerCase() === e.name.toLowerCase()), 'Another entry already has that name');
    need(e.id || others.filter(x => x.userId === 'me').length < (p.settings.maxPerPerson || 10), 'You have reached this pool’s limit on entries');
    need(e.id || p.plan !== 'free' || state.entries.filter(x => x.poolId === poolId).length < config.freePoolEntries, `Free pools hold ${config.freePoolEntries} entries`);
    const old = e.id && state.entries.find(x => x.id === e.id), row = { id: uid(), poolId, paid: false, ...old, name: e.name, player: e.player, picks: e.picks }; if (!old) { row.userId = 'me'; row.email = 'you@example.com'; } if (isLocked(p)) row.late = true;
    if (old) Object.assign(old, row); else state.entries.push(row); save(); return row.id; },
  async deleteEntry(poolId, id) { load(); state.entries = state.entries.filter(e => e.id !== id); save(); },
  async setPaid(poolId, id, paid) { load().entries.find(e => e.id === id).paid = paid; save(); },
  async setSource(poolId, id, source) { load().entries.find(e => e.id === id).settledBy = source; save(); },
  async setAlerts(on) { load().me.alerts = on; save(); },
  async alertList() { return load().me.alerts ? [{ email: 'you@example.com', name: state.me.name }] : []; },
  async season(id) { return copy(seasonOf(id)); },
  async saveField(seasonId, regions, field) { const s = load().seasons[seasonId]; s.regions = regions; s.field = field; s.results = {}; save(); },
  async setResults(seasonId, results) { load().seasons[seasonId].results = results; save(); },
  async reset() { state = fresh(); save(); }
};
