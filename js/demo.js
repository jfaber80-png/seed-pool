// Made-up entries for the two sample pools. Same output every time.
import { SEEDS, REGION_LETTERS, rng } from './engine.js';
const A = ['Glass', 'Backdoor', 'Corner', 'Midnight', 'Full Court', 'Buzzer', 'Bubble', 'Zone', 'Triple', 'Sixth', 'Iron', 'Pump', 'Rim', 'Loose Ball', 'Hardwood'], B = ['Cleaners', 'Cutters', 'Threes', 'Prophets', 'Pressers', 'Beaters', 'Bursters', 'Busters', 'Threats', 'Rockers'];
const P = ['Avery', 'Blake', 'Casey', 'Devon', 'Emery', 'Finley', 'Gray', 'Harper', 'Indy', 'Jules', 'Kai', 'Lane', 'Morgan', 'Noel', 'Oakley', 'Parker', 'Quinn', 'Reese', 'Sage', 'Tatum', 'Uma', 'Val', 'Wren', 'Xan', 'Yael', 'Zion'];
/** [{ name, player, picks }]. Each seed has a popular team and a less popular one, as in a real group. */
export function madeUpEntries(n, seed) {
  const r = rng(seed), used = new Set(), out = [], taste = SEEDS.map(() => { const w = [.4, .28, .2, .12], o = [...REGION_LETTERS]; for (let i = 3; i; i--) { const j = Math.floor(r() * (i + 1)); [o[i], o[j]] = [o[j], o[i]]; } return o.map((l, i) => [l, w[i]]); });
  while (out.length < n) {
    const name = `${A[Math.floor(r() * A.length)]} ${B[Math.floor(r() * B.length)]}`; if (used.has(name)) continue; used.add(name);
    const picks = {}; SEEDS.forEach((s, i) => { let x = r(), k = 0; while (k < 3 && (x -= taste[i][k][1]) > 0) k++; picks[s] = taste[i][k][0] + s; });
    out.push({ name, player: P[Math.floor(r() * P.length)], picks });
  }
  return out;
}
