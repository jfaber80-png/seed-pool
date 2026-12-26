// Reads the public scoreboard and stores finished games. Called on a schedule (see 003_schedule_score_sync.sql).
// Deploy: supabase functions deploy sync-scores --no-verify-jwt     (it checks its own secret below)
import { createClient } from "npm:@supabase/supabase-js@2.45.4";
import { readScoreboard } from "./engine.js"; // copied from js/engine.js by: npm run copy-engine

// A season id ending in "w" is a women's tournament.
const feed = (season: string) => `https://site.api.espn.com/apis/site/v2/sports/basketball/${season.endsWith("w") ? "womens" : "mens"}-college-basketball/scoreboard`;
const SEASONS = (Deno.env.get("SEASON_IDS") ?? "2027,2027w").split(",");
const day = (offset: number) => new Intl.DateTimeFormat("en-CA", { timeZone: "America/New_York" }).format(new Date(Date.now() + offset * 864e5)).replaceAll("-", "");

Deno.serve(async (req) => {
  const secret = Deno.env.get("SYNC_SECRET");
  if (!secret || req.headers.get("x-sync-secret") !== secret) return new Response("Not allowed", { status: 401 });
  // New projects get a dictionary of secret keys; older ones the service role key.
  const key = JSON.parse(Deno.env.get("SUPABASE_SECRET_KEYS") ?? "{}").default ?? Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!;
  const db = createClient(Deno.env.get("SUPABASE_URL")!, key);
  // One tournament failing must not stop the other.
  const report: Record<string, unknown> = {}; let failed = false;
  for (const id of SEASONS) try { report[id] = await sync(db, id); } catch (e) { failed = true; report[id] = { error: String((e as Error).message ?? e) }; }
  return Response.json(report, { status: failed ? 502 : 200 });
});

// deno-lint-ignore no-explicit-any
async function sync(db: any, id: string) {
  const must = ({ data, error }: { data: any; error: { message: string } | null }) => { if (error) throw new Error(error.message); return data; };
  const field = must(await db.from("seasons").select("field").eq("id", id).single()).field;
  if (!field) return { note: "No teams loaded yet" };
  const report = { finished: 0, playIns: 0, unknown: [] as string[] };
  // Yesterday too, for games that end after midnight.
  for (const d of [day(-1), day(0)]) {
    const res = await fetch(`${feed(id)}?dates=${d}&groups=100&limit=100`);
    if (!res.ok) throw new Error(`Score feed answered ${res.status}`);
    const { results, playIns, unknown } = readScoreboard(field, await res.json());
    report.unknown.push(...unknown);
    let changed = false;
    for (const [slot, name] of Object.entries(playIns)) if (field[slot].n.includes("/")) { field[slot] = { ...field[slot], was: field[slot].n, n: name }; changed = true; report.playIns++; }
    if (changed) must(await db.from("seasons").update({ field }).eq("id", id));
    const n = Object.keys(results).length;
    if (n) { must(await db.rpc("write_results", { p_season: id, p_results: results, p_source: "feed" })); report.finished += n; }
  }
  return report;
}
