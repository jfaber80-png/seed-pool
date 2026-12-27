// Keeps gambling words out of everything a visitor can read. The terms of use are the one place that must name what is banned.
import test from 'node:test'; import assert from 'node:assert/strict'; import fs from 'node:fs';
const read = f => fs.readFileSync(new URL('../' + f, import.meta.url), 'utf8');
const BANNED = /\b(office pools?|stakes?|buy-?ins?|pots?|payouts?|bets?|betting|wager\w*|cash|prizes?|bookies?|gambl\w*|odds|jackpots?|entry fees?|quick pick)\b/gi;
test('no gambling words outside the terms', async () => {
  for (const f of ['index.html', 'js/app.js', 'config.js', 'docs/sign-in-email.html', 'js/store-local.js', 'js/store-supabase.js', 'js/season-2026.js', 'js/season-2026w.js']) assert.deepEqual(read(f).match(BANNED) || [], [], f);
  const { legal } = await import('../js/legal.js'); assert.deepEqual((legal.about.join(' ') + legal.rules.join(' ') + legal.privacy.join(' ')).match(BANNED) || [], []);
  assert.deepEqual(legal.terms[1].split('<h2>Who can use it</h2>')[1].match(BANNED) || [], []);
});
test('the terms still say plainly what is banned', async () => { const t = (await import('../js/legal.js')).legal.terms[1].split('<h2>Who can use it</h2>')[0]; for (const w of ['gambling', 'betting', 'wagering', 'entry fee', 'buy-in', 'pot', 'real money']) assert.ok(t.includes(w), w); });
test('the boxes people tick rule out gambling by name', async () => { const { clickwrap } = await import('../js/legal.js'); for (const t of Object.values(clickwrap)) { assert.match(t, /will not use this (site|software) for gambling/); assert.match(t, /terms of use/); } });
