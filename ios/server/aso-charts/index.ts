// aso-charts: hourly top-chart rank history for the ASO apps.
// Deployed to the Supabase project as the `aso-charts` edge function (verify_jwt off).
//
// Apple only publishes the *current* top charts, so history has to be sampled.
// A pg_cron job calls `collect` every hour. For each storefront in
// aso_chart_countries it saves the FULL chart (Apple returns up to 100) for every chart (free, paid,
// grossing) overall and in every category, as compact snapshots; that way any app
// added later already has history from the day recording began (copied in by
// aso_chart_backfill). Watched apps' positions are also written to
// aso_chart_ranks, including storefronts that aren't fully recorded.
// Snapshots are kept hourly for 8 days, then one per day (aso_chart_prune).
//
// Actions (POST JSON):
//   watch   { apps: [{ appId, country, genreId }] }  start sampling (and sample now)
//   history { appId, country, chart, range, genreId? }
//           range: "24h" | "48h" | "72h" | "7d" (hourly points), "30d" | "90d" (daily),
//                  "1y" (weekly); legacy "hour" | "day" | "week" still accepted
//   collect (header x-aso-cron: <token>)              run one sampling pass
//     optional "country": "gb" (one recorded storefront) or "rest" (watched apps elsewhere)
import { createClient, SupabaseClient } from "npm:@supabase/supabase-js@2";

const CHARTS = ["topfree", "toppaid", "topgrossing"] as const;
type Chart = (typeof CHARTS)[number];
const FEED: Record<Chart, string> = {
  topfree: "topfreeapplications",
  toppaid: "toppaidapplications",
  topgrossing: "topgrossingapplications",
};
const H = 3600_000, D = 86_400_000;
const RANGES: Record<string, { bucket: string; ms: number }> = {
  "24h": { bucket: "hour", ms: 24 * H },
  "48h": { bucket: "hour", ms: 48 * H },
  "72h": { bucket: "hour", ms: 72 * H },
  "7d": { bucket: "hour", ms: 7 * D },
  "30d": { bucket: "day", ms: 30 * D },
  "90d": { bucket: "day", ms: 90 * D },
  "1y": { bucket: "week", ms: 365 * D },
  hour: { bucket: "hour", ms: 48 * H },
  day: { bucket: "day", ms: 30 * D },
  week: { bucket: "week", ms: 26 * 7 * D },
};
const MIN_RESAMPLE_MS = 45 * 60_000;
// Apple's top-level App Store categories (Games, Business, Education, ...).
const GENRES = [6000, 6001, 6002, 6003, 6004, 6005, 6006, 6007, 6008, 6009, 6010, 6011, 6012, 6013,
  6014, 6015, 6016, 6017, 6018, 6020, 6021, 6023, 6024, 6026, 6027];
const CONCURRENCY = 8;

const cors = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, apikey, content-type, x-aso-cron",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};
const json = (status: number, body: unknown) =>
  new Response(JSON.stringify(body), { status, headers: { ...cors, "Content-Type": "application/json" } });

const validCountry = (c: unknown): c is string => typeof c === "string" && /^[a-z]{2}$/.test(c);
const validGenre = (g: unknown): g is number => Number.isInteger(g) && (g as number) >= 6000 && (g as number) <= 7999;
const validApp = (a: unknown): a is number => Number.isInteger(a) && (a as number) > 0 && (a as number) < 1e11;

/** App ids in chart order, or null when Apple's feed couldn't be read. */
async function fetchChart(country: string, chart: Chart, genre: number): Promise<number[] | null> {
  const g = genre ? `/genre=${genre}` : "";
  const url = `https://itunes.apple.com/${country}/rss/${FEED[chart]}/limit=200${g}/json`;
  for (let attempt = 0; attempt < 3; attempt++) {
    try {
      const res = await fetch(url, { headers: { "User-Agent": "ASO chart sampler" } });
      if (res.ok) {
        const body = await res.json();
        let entries = body?.feed?.entry ?? [];
        if (!Array.isArray(entries)) entries = [entries];
        return entries
          .map((e: { id?: { attributes?: Record<string, string> } }) => Number(e?.id?.attributes?.["im:id"]))
          .filter((n: number) => Number.isFinite(n) && n > 0);
      }
      if (res.status !== 403 && res.status !== 429 && res.status < 500) return null;
    } catch (_) { /* retry */ }
    await new Promise((r) => setTimeout(r, 1500 * (attempt + 1)));
  }
  return null;
}

/** Runs async jobs with a fixed number in flight. */
async function pool<T>(items: T[], limit: number, fn: (item: T) => Promise<void>) {
  let next = 0;
  const workers = Array.from({ length: Math.min(limit, items.length) }, async () => {
    while (next < items.length) await fn(items[next++]);
  });
  await Promise.all(workers);
}

/** Storefronts recorded in full every hour. */
async function fullCountries(db: SupabaseClient): Promise<string[]> {
  const { data } = await db.from("aso_chart_countries").select("country").eq("enabled", true);
  return (data ?? []).map((r) => r.country as string);
}

/**
 * Samples charts. `pairs` are watched (storefront, category) pairs; `full` lists
 * storefronts whose every category is recorded as a snapshot.
 */
async function collect(db: SupabaseClient, pairs: Array<{ country: string; genre: number }>, full: string[], force = false) {
  const since = new Date(Date.now() - 30 * 86_400_000).toISOString();
  const { data: watched } = await db.from("aso_chart_watch").select("app_id, country").gte("last_requested", since);
  const appsByCountry = new Map<string, Set<number>>();
  for (const w of watched ?? []) {
    if (!appsByCountry.has(w.country)) appsByCountry.set(w.country, new Set());
    appsByCountry.get(w.country)!.add(Number(w.app_id));
  }

  const fullSet = new Set(full);
  const scopes = new Map<string, { country: string; genre: number }>();
  for (const country of full) {
    scopes.set(`${country}:0`, { country, genre: 0 });
    for (const genre of GENRES) scopes.set(`${country}:${genre}`, { country, genre });
  }
  for (const p of pairs) {
    scopes.set(`${p.country}:0`, { country: p.country, genre: 0 });
    scopes.set(`${p.country}:${p.genre}`, p);
  }

  const now = new Date();
  const stamp = now.toISOString();
  const recent = new Date(now.getTime() - MIN_RESAMPLE_MS).toISOString();
  let fetched = 0, recorded = 0, failed = 0, snapshots = 0;
  const jobs = [...scopes.values()].flatMap((scope) => CHARTS.map((chart) => ({ ...scope, chart })));
  await pool(jobs, CONCURRENCY, async (job) => {
    if (!force) {
      const { count } = await db.from("aso_chart_runs").select("id", { count: "exact", head: true })
        .eq("country", job.country).eq("genre_id", job.genre).eq("chart", job.chart).gte("captured_at", recent);
      if ((count ?? 0) > 0) return;
    }
    const ids = await fetchChart(job.country, job.chart, job.genre);
    if (!ids) { failed++; return; }
    fetched++;
    if (fullSet.has(job.country) && ids.length) {
      const { error } = await db.from("aso_chart_snapshots").upsert(
        { country: job.country, chart: job.chart, genre_id: job.genre, captured_at: stamp, app_ids: ids },
        { onConflict: "country,chart,genre_id,captured_at", ignoreDuplicates: true });
      if (!error) snapshots++;
    }
    const mine = appsByCountry.get(job.country) ?? new Set<number>();
    const rows = ids.flatMap((id, i) => mine.has(id)
      ? [{ app_id: id, country: job.country, chart: job.chart, genre_id: job.genre, rank: i + 1, captured_at: stamp }]
      : []);
    if (rows.length) {
      const { error } = await db.from("aso_chart_ranks").insert(rows);
      if (!error) recorded += rows.length;
    }
    await db.from("aso_chart_runs").insert({ country: job.country, chart: job.chart, genre_id: job.genre, entries: ids.length, captured_at: stamp });
  });
  return { scopes: scopes.size, fetched, snapshots, recorded, failed };
}

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: cors });
  if (req.method !== "POST") return json(405, { ok: false, error: "Use POST." });
  let body: Record<string, unknown>;
  try {
    body = await req.json();
  } catch {
    return json(400, { ok: false, error: "Invalid JSON." });
  }
  const db = createClient(Deno.env.get("SUPABASE_URL")!, Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!, {
    auth: { persistSession: false },
  });

  if (body.action === "collect") {
    const { data: cfg } = await db.from("aso_cron_config").select("token").eq("id", 1).single();
    if (!cfg || req.headers.get("x-aso-cron") !== cfg.token) return json(403, { ok: false, error: "Forbidden." });
    const since = new Date(Date.now() - 30 * 86_400_000).toISOString();
    const { data: watched } = await db.from("aso_chart_watch").select("country, genre_id").gte("last_requested", since);
    let pairs = [...new Map((watched ?? []).map((w) => [`${w.country}:${w.genre_id}`, { country: w.country, genre: w.genre_id }])).values()];
    let full = await fullCountries(db);
    // Each recorded storefront gets its own hourly call ("country": "gb"), so one pass stays
    // short; "country": "rest" samples watched apps in storefronts that aren't recorded in full.
    if (body.country === "rest") {
      const recorded = new Set(full);
      pairs = pairs.filter((p) => !recorded.has(p.country));
      full = [];
    } else if (validCountry(body.country)) {
      const c = body.country;
      pairs = pairs.filter((p) => p.country === c);
      full = full.filter((f) => f === c);
    }
    return json(200, { ok: true, ...(await collect(db, pairs, full, true)) });
  }

  if (body.action === "watch") {
    const apps = Array.isArray(body.apps) ? body.apps.slice(0, 50) : [];
    const rows = apps
      .filter((a: Record<string, unknown>) => validApp(a?.appId) && validCountry(a?.country) && validGenre(a?.genreId))
      .map((a: Record<string, unknown>) => ({ app_id: a.appId, country: a.country, genre_id: a.genreId, last_requested: new Date().toISOString() }));
    if (!rows.length) return json(400, { ok: false, error: "No valid apps." });
    const { error } = await db.from("aso_chart_watch").upsert(rows, { onConflict: "app_id,country" });
    if (error) return json(500, { ok: false, error: "Could not save." });
    // Copy in history recorded before this app was watched.
    let backfilled = 0;
    for (const r of rows) {
      const { data: n } = await db.rpc("aso_chart_backfill", { p_app: r.app_id, p_country: r.country, p_genre: r.genre_id });
      backfilled += Number(n ?? 0);
    }
    const pairs = rows.map((r) => ({ country: r.country as string, genre: r.genre_id as number }));
    const result = await collect(db, pairs, []);
    return json(200, { ok: true, watching: rows.length, backfilled, ...result });
  }

  if (body.action === "history") {
    const { appId, country, chart, range } = body;
    if (!validApp(appId) || !validCountry(country) || !CHARTS.includes(chart as Chart) || typeof range !== "string" || !RANGES[range]) {
      return json(400, { ok: false, error: "Invalid request." });
    }
    const r = RANGES[range];
    const since = new Date(Date.now() - r.ms).toISOString();
    const { data, error } = await db.rpc("aso_chart_history", {
      p_app: appId, p_country: country, p_chart: chart, p_bucket: r.bucket, p_since: since,
    });
    if (error) return json(500, { ok: false, error: "Could not read history." });
    const { data: watch } = await db.from("aso_chart_watch").select("genre_id, created_at").eq("app_id", appId).eq("country", country).maybeSingle();
    const genre = watch?.genre_id ?? (typeof body.genreId === "number" ? body.genreId : null);
    const { data: recordedSince } = await db.from("aso_chart_snapshots").select("captured_at")
      .eq("country", country).order("captured_at", { ascending: true }).limit(1);
    // Sampling times for this storefront, so clients can show "not in the top 100" honestly.
    const { data: runs } = await db.from("aso_chart_runs").select("captured_at, genre_id")
      .eq("country", country).eq("chart", chart).in("genre_id", genre ? [0, genre] : [0]).gte("captured_at", since)
      .order("captured_at", { ascending: false }).limit(1);
    return json(200, {
      ok: true,
      range,
      bucket: r.bucket,
      genreId: genre,
      // History reaches back to whichever came first: watching this app, or recording its storefront in full.
      watchingSince: [watch?.created_at, recordedSince?.[0]?.captured_at].filter(Boolean).sort()[0] ?? null,
      lastSampledAt: runs?.[0]?.captured_at ?? null,
      points: (data ?? []).map((p: Record<string, unknown>) => ({
        t: p.bucket, genreId: p.genre_id, best: p.best, average: Number(p.average), latest: p.latest, samples: p.samples,
      })),
    });
  }

  return json(400, { ok: false, error: "Unknown action." });
});
