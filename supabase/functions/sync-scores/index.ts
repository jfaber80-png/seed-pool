// Reads the public scoreboard and stores finished games. Called on a schedule (see 003_schedule_score_sync.sql).
// Deploy: supabase functions deploy sync-scores --no-verify-jwt     (it checks its own secret below)
import { createClient } from "npm:@supabase/supabase-js@2.45.4";
import { readScoreboard } from "./engine.js"; // copied from js/engine.js by: npm run copy-engine

const FEED = "https://site.api.espn.com/apis/site/v2/sports/basketball/mens-college-basketball/scoreboard";
const SEASON = Deno.env.get("SEASON_ID") ?? "2027";
const day = (offset: number) => new Intl.DateTimeFormat("en-CA", { timeZone: "America/New_York" }).format(new Date(Date.now() + offset * 864e5)).replaceAll("-", "");

Deno.serve(async (req) => {
  const secret = Deno.env.get("SYNC_SECRET");
  if (!secret || req.headers.get("x-sync-secret") !== secret) return new Response("Not allowed", { status: 401 });
  // New projects get a dictionary of secret keys; older ones the service role key.
  const key = JSON.parse(Deno.env.get("SUPABASE_SECRET_KEYS") ?? "{}").default ?? Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!;
  const db = createClient(Deno.env.get("SUPABASE_URL")!, key);
  const { data: season, error } = await db.from("seasons").select("field").eq("id", SEASON).single();
  if (error) return Response.json({ error: error.message }, { status: 500 });
  if (!season.field) return Response.json({ note: "No field loaded yet" });

  const field = season.field, report = { finished: 0, playIns: 0, unknown: [] as string[] };
  // Yesterday too, for games that end after midnight.
  for (const d of [day(-1), day(0)]) {
    const res = await fetch(`${FEED}?dates=${d}&groups=100&limit=100`);
    if (!res.ok) return Response.json({ error: `Score feed answered ${res.status}` }, { status: 502 });
    const { results, playIns, unknown } = readScoreboard(field, await res.json());
    report.unknown.push(...unknown);
    let changed = false;
    for (const [slot, name] of Object.entries(playIns)) if (field[slot].n.includes("/")) { field[slot] = { ...field[slot], was: field[slot].n, n: name }; changed = true; report.playIns++; }
    if (changed) { const { error } = await db.from("seasons").update({ field }).eq("id", SEASON); if (error) return Response.json({ error: error.message }, { status: 500 }); }
    if (Object.keys(results).length) { const { error } = await db.rpc("write_results", { p_season: SEASON, p_results: results, p_source: "feed" }); if (error) return Response.json({ error: error.message }, { status: 500 }); report.finished += Object.keys(results).length; }
  }
  return Response.json(report);
});
