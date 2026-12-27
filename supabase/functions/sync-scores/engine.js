// Pure scoring engine. No DOM, no network: the browser, the tests and the score-sync function all use it.
// A "slot" is a line in the 64-team field: region letter A-D plus seed, e.g. "A1".
// Regions are ordered so that A plays B, and C plays D, in the national semifinals.

export const REGION_LETTERS = 'ABCD';
export const SEED_ORDER = [1, 16, 8, 9, 5, 12, 4, 13, 6, 11, 3, 14, 7, 10, 2, 15];
export const SLOTS = [...REGION_LETTERS].flatMap(r => SEED_ORDER.map(s => r + s));
export const SLOT_INDEX = Object.fromEntries(SLOTS.map((s, i) => [s, i]));
export const SEEDS = Array.from({ length: 16 }, (_, i) => i + 1);
export const ROUND_NAMES = ['Before tip-off', 'First round', 'Second round', 'Regional semifinals', 'Regional finals', 'National semifinals', 'Championship'];
export const DEFAULT_RULES = { base: 10, seedMultiplier: 1 };

export const seedOf = slot => +slot.slice(1);
export const gamesInRound = r => 64 >> r;
export const gameId = (r, i) => `${r}-${i}`;
export const gameFor = (slot, r) => gameId(r, SLOT_INDEX[slot] >> r);
export const pointsPerWin = (seed, rules = DEFAULT_RULES) => rules.base + seed * rules.seedMultiplier;

/** The one game in which two slots can meet, or null if they are the same slot (a play-in game). */
export function meetingGame(a, b) {
  if (a === b) return null;
  for (let r = 1; r <= 6; r++) if (SLOT_INDEX[a] >> r === SLOT_INDEX[b] >> r) return gameId(r, SLOT_INDEX[a] >> r);
  return null;
}

/** Who is in a game: [slot|null, slot|null] */
export function participants(results, r, i) {
  if (r === 1) return [SLOTS[2 * i], SLOTS[2 * i + 1]];
  return [results[gameId(r - 1, 2 * i)]?.w ?? null, results[gameId(r - 1, 2 * i + 1)]?.w ?? null];
}

export const roundOf = id => +id.split('-')[0];
export const throughRound = (results, round) => Object.fromEntries(Object.entries(results).filter(([id]) => roundOf(id) <= round));

/** Drop results that contradict earlier ones (used when a what-if pick changes). */
export function prune(results) {
  const ok = {};
  for (let r = 1; r <= 6; r++) for (let i = 0; i < gamesInRound(r); i++) {
    const g = results[gameId(r, i)];
    if (g && participants(ok, r, i).includes(g.w)) ok[gameId(r, i)] = g;
  }
  return ok;
}

export function tally(results) {
  const wins = {}, out = new Set();
  for (const s of SLOTS) wins[s] = 0;
  for (const g of Object.values(results)) { wins[g.w]++; if (g.l) out.add(g.l); }
  return { wins, out };
}

export function scoreEntry(picks, wins, rules = DEFAULT_RULES) {
  let t = 0;
  for (const s of SEEDS) if (picks[s]) t += (wins[picks[s]] || 0) * pointsPerWin(s, rules);
  return t;
}

/** Highest total still reachable, allowing for picks that must knock each other out. */
export function bestPossible(picks, results, rules = DEFAULT_RULES) {
  const mine = new Set(Object.values(picks));
  let level = SLOTS.map(s => new Map([[s, 0]]));
  for (let r = 1; r <= 6; r++) {
    const next = [];
    for (let i = 0; i < level.length / 2; i++) {
      const a = level[2 * i], b = level[2 * i + 1], done = results[gameId(r, i)], m = new Map();
      const maxA = Math.max(...a.values()), maxB = Math.max(...b.values());
      for (const [from, other] of [[a, maxB], [b, maxA]]) for (const [s, v] of from) {
        if (done && done.w !== s) continue;
        m.set(s, v + other + (mine.has(s) ? pointsPerWin(seedOf(s), rules) : 0));
      }
      next.push(m);
    }
    level = next;
  }
  return Math.max(...level[0].values());
}

/** Standard competition ranking (1, 2, 2, 4), the same as RANK() in the old workbook. */
export function rankRows(rows) {
  rows.sort((a, b) => b.total - a.total || a.entry.name.localeCompare(b.entry.name));
  rows.forEach((row, i) => { row.rank = i && rows[i - 1].total === row.total ? rows[i - 1].rank : i + 1; });
  return rows;
}

export function standings(entries, results, settings = {}) {
  const rules = settings.rules || DEFAULT_RULES, { wins, out } = tally(results);
  const rows = rankRows(entries.map(entry => {
    const picks = Object.values(entry.picks || {});
    return { entry, total: scoreEntry(entry.picks || {}, wins, rules), alive: picks.filter(s => !out.has(s)).length, best: bestPossible(entry.picks || {}, results, rules) };
  }));
  const prizes = payouts(rows, settings);
  rows.forEach(r => { r.prize = prizes.get(r.entry.id) || 0; });
  return rows;
}

/**
 * Prizes in cents. Same maths as the workbook: last place gets a fixed amount back, and the
 * places share (pot - last place prize) by percentage. Tied entries split the prizes they cover.
 */
export function payouts(rows, { fee = 0, shares = [], lastPrize = 0 } = {}) {
  const prizes = new Map(), n = rows.length, pot = Math.round(fee * 100) * n;
  if (!pot || !n) return prizes;
  const minTotal = rows[n - 1].total, lastTied = rows.filter(r => r.total === minTotal);
  const hasLast = lastPrize > 0 && lastTied[0].rank > shares.length; // skipped in small pools where last is already a prize place
  const last = hasLast ? Math.min(Math.round(lastPrize * 100), pot) : 0, rest = pot - last;
  const place = shares.map(p => Math.floor(rest * p / 100 + 1e-6));
  const whole = Math.abs(shares.reduce((a, b) => a + b, 0) - 100) < 1e-6;
  if (whole && place.length) place[0] += rest - place.reduce((a, b) => a + b, 0);
  const split = (group, cents) => { const each = Math.floor(cents / group.length); let extra = cents - each * group.length;
    for (const r of group) prizes.set(r.entry.id, (prizes.get(r.entry.id) || 0) + each + (extra-- > 0 ? 1 : 0)); };
  for (let i = 0; i < n;) {
    const group = rows.filter(r => r.rank === rows[i].rank);
    const cents = place.slice(i, i + group.length).reduce((a, b) => a + b, 0);
    if (cents) split(group, cents);
    i += group.length;
  }
  // A pool smaller than its number of prizes: unclaimed places go to first, so the whole pot is paid out.
  if (whole && place.length > n) split(rows.filter(r => r.rank === 1), place.slice(n).reduce((a, b) => a + b, 0));
  if (last) split(lastTied, last);
  return prizes;
}

// ---------- forecasting ----------
// Approximate strength by seed, set so first-round win rates look like long-run history
// (a 1 beats a 16 about 98% of the time, 8 against 9 is a coin flip). An estimate for fun, not a prediction.
export const SEED_STRENGTH = [0, 2.3, 1.75, 1.4, 1.15, .8, .7, .6, .45, .45, .15, .23, .2, -.18, -.35, -.85, -1.9];
export const strength = (slot, hunches = {}) => SEED_STRENGTH[seedOf(slot)] + (hunches[slot] || 0);
export const winChance = (a, b, hunches) => 1 / (1 + Math.exp(strength(b, hunches) - strength(a, hunches)));

/** Expected number of further + past wins for each slot, exactly. */
export function expectedWins(results = {}, hunches = {}) {
  const exp = Object.fromEntries(SLOTS.map(s => [s, 0]));
  let level = SLOTS.map(s => new Map([[s, 1]]));
  for (let r = 1; r <= 6; r++) {
    const next = [];
    for (let i = 0; i < level.length / 2; i++) {
      const a = level[2 * i], b = level[2 * i + 1], done = results[gameId(r, i)], m = new Map();
      if (done) m.set(done.w, 1);
      else for (const [x, y] of [[a, b], [b, a]]) for (const [s, p] of x) {
        let q = 0; for (const [t, pt] of y) q += pt * winChance(s, t, hunches);
        m.set(s, p * q);
      }
      for (const [s, p] of m) exp[s] += p;
      next.push(m);
    }
    level = next;
  }
  return exp;
}

export function rng(seed = 1) { return () => { seed |= 0; seed = seed + 0x6D2B79F5 | 0; let t = Math.imul(seed ^ seed >>> 15, 1 | seed); t = t + Math.imul(t ^ t >>> 7, 61 | t) ^ t; return ((t ^ t >>> 14) >>> 0) / 4294967296; }; }

/** Play the rest of the tournament n times. Returns chance of finishing first / in the prizes, and what to root for. */
export function simulate(entries, results, { rules = DEFAULT_RULES, n = 2000, hunches = {}, prizePlaces = 6, focus = null, random = rng(20270318) } = {}) {
  const E = entries.length, pts = SLOTS.map(s => pointsPerWin(seedOf(s), rules));
  const pickIdx = entries.map(e => Object.values(e.picks || {}).map(s => SLOT_INDEX[s]));
  const str = SLOTS.map(s => strength(s, hunches));
  const fixed = []; for (let r = 1; r <= 6; r++) for (let i = 0; i < gamesInRound(r); i++) { const g = results[gameId(r, i)]; fixed.push(g ? SLOT_INDEX[g.w] : -1); }
  const first = new Float64Array(E), prize = new Float64Array(E), rankSum = new Float64Array(E), totals = new Float64Array(E), wins = new Float64Array(64);
  const fi = focus ? entries.findIndex(e => e.id === focus) : -1, open = [];
  let k0 = 0; for (let r = 1; r <= 6; r++) for (let i = 0; i < gamesInRound(r); i++, k0++) { const p = participants(results, r, i); if (fixed[k0] < 0 && p[0] && p[1]) open.push({ k: k0, id: gameId(r, i), a: SLOT_INDEX[p[0]], b: SLOT_INDEX[p[1]], n: [0, 0], w: [0, 0], pts: [0, 0] }); }
  const winners = new Int16Array(63);
  for (let t = 0; t < n; t++) {
    wins.fill(0);
    let prev = null, k = 0;
    for (let r = 1; r <= 6; r++) { const cur = new Int16Array(64 >> r);
      for (let i = 0; i < cur.length; i++, k++) { let w = fixed[k];
        if (w < 0) { const a = prev ? prev[2 * i] : 2 * i, b = prev ? prev[2 * i + 1] : 2 * i + 1; w = random() < 1 / (1 + Math.exp(str[b] - str[a])) ? a : b; }
        cur[i] = winners[k] = w; wins[w] += pts[w]; }
      prev = cur; }
    let top = -1;
    for (let e = 0; e < E; e++) { let s = 0; for (const x of pickIdx[e]) s += wins[x]; totals[e] = s; if (s > top) top = s; }
    const sorted = Float64Array.from(totals).sort(); let tied = 0; for (let e = 0; e < E; e++) if (totals[e] === top) tied++;
    const cut = sorted[Math.max(0, E - prizePlaces)];
    for (let e = 0; e < E; e++) { if (totals[e] === top) first[e] += 1 / tied; if (totals[e] >= cut) prize[e]++;
      let lo = 0, hi = E; while (lo < hi) { const m = lo + hi >> 1; if (sorted[m] > totals[e]) hi = m; else lo = m + 1; } rankSum[e] += E - lo + 1; }
    if (fi >= 0) for (const g of open) { const side = winners[g.k] === g.a ? 0 : 1; g.n[side]++; if (totals[fi] === top) g.w[side] += 1 / tied; }
  }
  return {
    byEntry: Object.fromEntries(entries.map((e, i) => [e.id, { first: first[i] / n, prize: prize[i] / n, avgRank: rankSum[i] / n }])),
    rooting: open.map(g => ({ id: g.id, slots: [SLOTS[g.a], SLOTS[g.b]], chance: g.w.map((w, s) => g.n[s] ? w / g.n[s] : 0) }))
      .sort((x, y) => Math.abs(y.chance[0] - y.chance[1]) - Math.abs(x.chance[0] - x.chance[1]))
  };
}

// ---------- making picks ----------
export function quickPick(mode, { hunches = {}, random = Math.random, keep = {} } = {}) {
  const exp = expectedWins({}, hunches), picks = { ...keep }, used = { A: 0, B: 0, C: 0, D: 0 };
  Object.values(picks).forEach(s => used[s[0]]++);
  for (const seed of SEEDS) {
    if (picks[seed]) continue;
    let opts = [...REGION_LETTERS].map(r => r + seed);
    if (mode === 'model') { const top = Math.max(...opts.map(s => exp[s])); opts = opts.filter(s => exp[s] > top - 1e-6); }
    if (mode === 'spread') { // Each group of four teams that meets by the second round gets one pick, so none knock each other out early.
      const free = opts.filter(o => !Object.values(picks).some(x => { const g = meetingGame(o, x); return g && roundOf(g) <= 2; })); if (free.length) opts = free; }
    if (mode === 'spread' || mode === 'model') { const low = Math.min(...opts.map(s => used[s[0]])); opts = opts.filter(s => used[s[0]] === low); }
    picks[seed] = opts[Math.floor(random() * opts.length)]; used[picks[seed][0]]++;
  }
  return picks;
}

/** Pairs of picks that would meet early (first two rounds), so one must knock the other out. */
export function earlyClashes(picks) {
  const p = Object.values(picks), res = [];
  for (let i = 0; i < p.length; i++) for (let j = i + 1; j < p.length; j++) { const g = meetingGame(p[i], p[j]); if (g && roundOf(g) <= 2) res.push({ a: p[i], b: p[j], round: roundOf(g) }); }
  return res;
}

export const isComplete = picks => SEEDS.every(s => picks?.[s] && SLOT_INDEX[picks[s]] !== undefined && seedOf(picks[s]) === s);

// ---------- names, field lists and score feeds ----------
const ALIASES = { connecticut: 'uconn', 'miami fl': 'miami', 'miami florida': 'miami', 'miami ohio': 'miami oh', 'mcneese st': 'mcneese', 'long island university': 'long island', liu: 'long island', 'queens nc': 'queens', 'queens university': 'queens', 'california baptist': 'cal baptist', mississippi: 'ole miss', 'southern california': 'usc', 'brigham young': 'byu', 'virginia commonwealth': 'vcu', 'prairie view a m': 'prairie view', pv: 'prairie view', 'st marys ca': 'st marys', 'nc st': 'north carolina st', unc: 'north carolina', 'texas christian': 'tcu', 'central florida': 'ucf', 'southern methodist': 'smu', 'usf': 'south florida', 'nebraska omaha': 'omaha', 'american university': 'american', 'siu edwardsville': 'siue' };
export function normalName(s) {
  const n = String(s ?? '').normalize('NFD').replace(/[\u0300-\u036f]/g, '').toLowerCase().replace(/['’.]/g, '').replace(/[^a-z0-9]+/g, ' ').trim().replace(/\bstate\b/g, 'st').replace(/\bsaint\b/g, 'st');
  return ALIASES[n] || n;
}
const slotNames = f => [f.n, ...(f.alt || []), ...f.n.split('/'), ...(f.was ? [f.was, ...f.was.split('/')] : [])];
export function nameIndex(field) {
  const idx = new Map();
  for (const [slot, f] of Object.entries(field)) for (const n of slotNames(f)) { const k = normalName(n); if (k && !idx.has(k)) idx.set(k, slot); }
  return idx;
}
export const findSlot = (idx, name) => idx.get(normalName(name)) || null;

/** rows: [winnerName, winnerScore, loserName, loserScore] */
export function resultsFromScores(field, rows) {
  const idx = nameIndex(field), results = {}, unknown = [];
  for (const [w, ws, l, ls] of rows) { const a = findSlot(idx, w), b = findSlot(idx, l), g = a && b && meetingGame(a, b); if (g) results[g] = { w: a, l: b, ws, ls }; else unknown.push([w, l]); }
  return { results, unknown };
}

/** Turn a public scoreboard response into results. Also settles play-in slots ("Texas/NC State" becomes "Texas"). */
export function readScoreboard(field, json) {
  const idx = nameIndex(field), results = {}, playIns = {}, live = [], unknown = [];
  for (const ev of json.events || []) {
    const c = ev.competitions?.[0], t = c?.competitors || []; if (t.length !== 2) continue;
    const find = x => [x.team?.location, x.team?.shortDisplayName, x.team?.displayName, x.team?.abbreviation].map(n => n && findSlot(idx, n)).find(Boolean) || null;
    const slots = t.map(find), type = (ev.status || c.status)?.type || {};
    if (!slots[0] || !slots[1]) { unknown.push(ev.shortName || ev.name || ev.id); continue; }
    const g = meetingGame(...slots), wi = t.findIndex(x => x.winner === true);
    if (type.completed && wi >= 0) {
      if (!g) playIns[slots[0]] = t[wi].team.location;
      else results[g] = { w: slots[wi], l: slots[1 - wi], ws: +t[wi].score, ls: +t[1 - wi].score };
    } else if (type.state === 'in' && g) live.push({ g, slots, score: t.map(x => +x.score), clock: type.shortDetail || '' });
  }
  return { results, playIns, live, unknown };
}

export function parseCSV(text) {
  const rows = []; let row = [], cell = '', q = false; const d = text.split('\n')[0].includes('\t') ? '\t' : ',';
  for (let i = 0; i < text.length; i++) { const c = text[i];
    if (q) { if (c === '"') { if (text[i + 1] === '"') { cell += '"'; i++; } else q = false; } else cell += c; }
    else if (c === '"' && !cell) q = true; else if (c === d) { row.push(cell); cell = ''; }
    else if (c === '\n') { row.push(cell.replace(/\r$/, '')); rows.push(row); row = []; cell = ''; } else cell += c; }
  if (cell || row.length) { row.push(cell.replace(/\r$/, '')); rows.push(row); }
  return rows.map(r => r.map(c => c.trim())).filter(r => r.some(Boolean));
}

export const CONFERENCES = { ACC: 'Atlantic Coast', B10: 'Big Ten', B12: 'Big 12', SEC: 'Southeastern', BE: 'Big East', AAC: 'American', A10: 'Atlantic 10', MWC: 'Mountain West', WCC: 'West Coast', MVC: 'Missouri Valley', PAC: 'Pac-12', AE: 'America East', ASUN: 'Atlantic Sun', BSKY: 'Big Sky', BSO: 'Big South', BW: 'Big West', CAA: 'Coastal Athletic', CUSA: 'Conference USA', HOR: 'Horizon League', IVY: 'Ivy League', MAAC: 'Metro Atlantic', MAC: 'Mid-American', MEAC: 'Mid-Eastern', NEC: 'Northeast', OVC: 'Ohio Valley', PAT: 'Patriot League', SOC: 'Southern', SLC: 'Southland', SWAC: 'Southwestern', SUM: 'Summit League', SBC: 'Sun Belt', UAC: 'United Athletic', WAC: 'Western Athletic' };
const COLUMNS = ['record', 'conference', 'NET', 'Q1', 'Q2', 'Q3', 'Q4', 'KenPom'];
function details(cells, who, errors) {
  const d = {}, wl = (v, what) => { if (!/^\d{1,2}[-–]\d{1,2}$/.test(v)) errors.push(`${who}: ${what} "${v}" should look like 28-5`); return v.replace('–', '-'); }, [rec, conf, net, q1, q2, q3, q4, kp] = cells;
  if (rec) d.rec = wl(rec, COLUMNS[0]);
  if (conf) { const c = conf.toUpperCase(); d.conf = CONFERENCES[c] ? c : Object.keys(CONFERENCES).find(k => CONFERENCES[k].toUpperCase() === c) || conf; if (d.conf.length > 5) errors.push(`${who}: use a short name for the conference "${conf}"`); }
  if (net) { if (/^\d{1,3}$/.test(net)) d.net = +net; else errors.push(`${who}: NET "${net}" should be a rank`); }
  const q = [q1, q2, q3, q4]; if (q.some(Boolean)) { if (q.every(Boolean)) d.q = q.map((v, i) => wl(v, COLUMNS[i + 3])); else errors.push(`${who}: fill in all four quadrants or none`); }
  if (kp) { if (/^[+-]?\d{1,3}(\.\d+)?$/.test(kp)) d.kp = kp; else errors.push(`${who}: KenPom "${kp}" should be a number`); }
  return d;
}

/** Record, conference, NET, quadrants and KenPom to show for a place. An undecided opening round game shows both records. */
export function teamDetails(f) {
  if (!f?.pair) return f || {};
  if (!f.n.includes('/')) return f.pair.find(p => normalName(p.n) === normalName(f.n)) || {};
  const both = k => [...new Set(f.pair.map(p => p[k]).filter(Boolean))].join('/'), rec = f.pair.every(p => p.rec) ? f.pair.map(p => p.rec).join('/') : ''; return { rec, conf: both('conf') };
}

/** Field list: region, seed, team, then optional COLUMNS. Play-ins as "Texas/NC State". The first two regions listed meet in a semifinal. */
export function parseField(text) {
  const rows = parseCSV(text).filter(r => /^\d+$/.test(r[1] || '')), regions = [], field = {}, errors = [], teams = {};
  for (const [reg, seed, name, ...cells] of rows) {
    if (!regions.includes(reg)) regions.push(reg);
    const i = regions.indexOf(reg);
    if (i > 3) { errors.push(`More than four regions: ${reg}`); continue; }
    if (+seed < 1 || +seed > 16) { errors.push(`Seed ${seed} is not 1 to 16`); continue; }
    if (!name) { errors.push(`${reg} ${seed} has no team`); continue; }
    const slot = REGION_LETTERS[i] + +seed, names = name.split('/').map(n => n.trim());
    names.forEach((n, k) => (teams[slot] ||= []).push({ n, ...details(cells.map(c => names.length > 1 ? (c.split('/')[k] || '').trim() : c), n, errors) }));
  }
  for (const [slot, t] of Object.entries(teams)) field[slot] = t.length === 1 ? t[0] : { n: t.map(x => x.n).join('/'), ...(t.some(x => Object.keys(x).length > 1) ? { pair: t } : {}) };
  const missing = SLOTS.filter(s => !field[s]);
  if (missing.length) errors.push(`${missing.length} of 64 places are empty${regions.length ? ', such as ' + (regions[REGION_LETTERS.indexOf(missing[0][0])] || 'a missing region') + ' ' + seedOf(missing[0]) : ''}`);
  return { regions, field, errors };
}
