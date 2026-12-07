// aso-charts: top-chart rank history for the ASO apps.
// Deployed to the Supabase project as the `aso-charts` edge function (verify_jwt off).
//
// Apple only publishes the *current* top charts, so history has to be sampled. Every storefront
// with an App Store (aso_chart_countries, 174 of them) is sampled once an hour: pg_cron calls
// aso_chart_tick() every 15 seconds, which starts `collect` for the next storefront that's due.
// Each pass reads all 78 charts (free, paid, grossing; overall and in 25 categories; Apple returns
// up to 100 apps each) and stores them as one gzip-packed frame in aso_chart_frames, but only when
// something changed (Apple refreshes roughly every 3 hours). See frames.ts for the packing.
// So any app tracked later already has history from the day recording began: `watch` copies it
// into aso_chart_ranks. Watched apps' positions are also written to aso_chart_ranks every hour.
// Frames are kept as they come for 8 days, then one a day, then one a week after 90 days (aso_chart_prune).
//
// Actions (POST JSON):
//   watch   { apps: [{ appId, country, genreId }] }  start tracking (copies history, samples now)
//   history { appId, country, chart, range, genreId? }
//           range: "24h" | "48h" | "72h" | "7d" (hourly points), "30d" | "90d" (daily),
//                  "1y" (weekly); legacy "hour" | "day" | "week" still accepted
//   collect { country } (header x-aso-cron: <token>)  sample one storefront now
import { createClient, SupabaseClient } from "npm:@supabase/supabase-js@2";
import {
  type Chart, CHARTS, decode, encodeDelta, encodeKeyframe, type Frame, fromHex, GENRES, pack, ranksFrom, sameFrame,
  SCOPES, toHex, unpack,
} from "./frames.ts";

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
const HOURLY_WINDOW = 8 * D;
const MIN_RESAMPLE_MS = 45 * 60_000;
const CONCURRENCY = 6;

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
const key = (chart: string, genre: number) => `${chart}:${genre}`;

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

type FrameRow = { id: number; captured_at: string; base_id: number | null; data: string };

/** Decodes frames to dictionary keys; `rows` may hold keyframes and deltas in any order. */
async function decodeRows(db: SupabaseClient, rows: FrameRow[]): Promise<Map<number, Frame>> {
  const out = new Map<number, Frame>();
  const byId = new Map(rows.map((r) => [r.id, r]));
  const missing = [...new Set(rows.map((r) => r.base_id).filter((b): b is number => b !== null && !byId.has(b)))];
  if (missing.length) {
    const { data } = await db.from("aso_chart_frames").select("id, captured_at, base_id, data").in("id", missing);
    for (const r of (data ?? []) as FrameRow[]) byId.set(r.id, r);
  }
  const keysOf = async (r: FrameRow): Promise<Frame | null> => {
    if (out.has(r.id)) return out.get(r.id)!;
    let base: Frame | null = null;
    if (r.base_id !== null) {
      const b = byId.get(r.base_id);
      base = b ? await keysOf(b) : null;
      if (!base) return null;
    }
    const f = decode(await unpack(fromHex(r.data)), base);
    out.set(r.id, f);
    return f;
  };
  for (const r of rows) await keysOf(r);
  return out;
}

/** Stores one storefront's charts if they changed. `charts` is in SCOPES order; null = couldn't read. */
export async function saveFrame(db: SupabaseClient, country: string, at: Date, charts: Array<number[] | null>) {
  if (charts.every((c) => c === null)) return { stored: false, reason: "nothing read" };
  const { data: latestRows } = await db.from("aso_chart_frames").select("id, captured_at, base_id, data")
    .eq("country", country).lte("captured_at", at.toISOString()).order("captured_at", { ascending: false }).limit(1);
  const latest = (latestRows?.[0] ?? null) as FrameRow | null;
  const decoded = latest ? await decodeRows(db, [latest]) : new Map<number, Frame>();
  const prev = latest ? decoded.get(latest.id) ?? null : null;

  const ids = [...new Set(charts.flatMap((c) => c ?? []))];
  const { data: keys, error } = await db.rpc("aso_chart_keys", { p_ids: ids });
  if (error || !Array.isArray(keys) || keys.length !== ids.length) return { stored: false, reason: "dictionary" };
  const keyOf = new Map(ids.map((id, i) => [id, keys[i] as number]));
  // A chart that couldn't be read keeps its last known order.
  const frame: Frame = charts.map((c, s) => (c ? c.map((id) => keyOf.get(id)!) : prev?.[s] ?? []));
  const apps = ids.length;

  await db.from("aso_chart_countries").update({ last_sampled_at: at.toISOString() }).eq("country", country);
  if (prev && sameFrame(frame, prev)) return { stored: false, reason: "unchanged", apps };

  // Later frames on the same UTC day are stored against that day's keyframe.
  const dayStart = Date.UTC(at.getUTCFullYear(), at.getUTCMonth(), at.getUTCDate());
  let baseId: number | null = null, base: Frame | null = null;
  if (latest && Date.parse(latest.captured_at) >= dayStart) {
    baseId = latest.base_id ?? latest.id;
    base = decoded.get(baseId) ?? null;
    if (!base) baseId = null;
  }
  const bytes = await pack(base ? encodeDelta(frame, base) : encodeKeyframe(frame));
  const { error: insertError } = await db.from("aso_chart_frames").upsert(
    { country, captured_at: at.toISOString(), base_id: baseId, apps, data: toHex(bytes) },
    { onConflict: "country,captured_at", ignoreDuplicates: true });
  if (insertError) return { stored: false, reason: "insert", apps };
  return { stored: true, kind: base ? "delta" : "keyframe", bytes: bytes.length, apps };
}

/** Watched apps (tracked in the last 30 days) in one storefront. */
async function watchedIn(db: SupabaseClient, country: string) {
  const since = new Date(Date.now() - 30 * D).toISOString();
  const { data } = await db.from("aso_chart_watch").select("app_id, genre_id").eq("country", country).gte("last_requested", since);
  return (data ?? []) as Array<{ app_id: number; genre_id: number }>;
}

/**
 * Samples one storefront: all 78 charts when it's recorded in full (otherwise only the ones its
 * watched apps are in), plus sub-categories watched apps are in, and writes watched apps' ranks.
 */
async function collectCountry(db: SupabaseClient, country: string, full: boolean) {
  const watched = await watchedIn(db, country);
  const mine = new Set(watched.map((w) => Number(w.app_id)));
  const genres = new Set(watched.map((w) => w.genre_id));
  const extra = [...genres].filter((g) => !GENRES.includes(g)).flatMap((genre) => CHARTS.map((chart) => ({ chart, genre })));
  const main = full ? SCOPES : watched.length ? SCOPES.filter((s) => s.genre === 0 || genres.has(s.genre)) : [];
  const jobs = [...main, ...extra];
  const results = new Map<string, number[] | null>();
  await pool(jobs, CONCURRENCY, async (job) => {
    results.set(key(job.chart, job.genre), await fetchChart(country, job.chart, job.genre));
  });

  const at = new Date();
  const stamp = at.toISOString();
  const rows: Array<Record<string, unknown>> = [];
  for (const job of jobs) {
    results.get(key(job.chart, job.genre))?.forEach((id, i) => {
      if (mine.has(id)) rows.push({ app_id: id, country, chart: job.chart, genre_id: job.genre, rank: i + 1, captured_at: stamp });
    });
  }
  if (rows.length) await db.from("aso_chart_ranks").insert(rows);
  // Charts outside the frames are logged per run, so history can tell "not in the top 100" from "not sampled".
  const runs = (full ? extra : jobs).filter((j) => results.get(key(j.chart, j.genre)))
    .map((j) => ({ country, chart: j.chart, genre_id: j.genre, entries: results.get(key(j.chart, j.genre))!.length, captured_at: stamp }));
  if (runs.length) await db.from("aso_chart_runs").insert(runs);

  const read = jobs.filter((j) => results.get(key(j.chart, j.genre))).length;
  const frame = full ? await saveFrame(db, country, at, SCOPES.map((s) => results.get(key(s.chart, s.genre)) ?? null)) : null;
  return { country, charts: jobs.length, read, failed: jobs.length - read, recorded: rows.length, frame };
}

/** Copies an app's recorded history out of the frames into aso_chart_ranks. */
async function backfill(db: SupabaseClient, app: number, country: string, genre: number, lastSampled: string | null) {
  const { data } = await db.from("aso_chart_frames").select("id, captured_at, base_id, data")
    .eq("country", country).order("captured_at", { ascending: true }).limit(1000);
  const rows = (data ?? []) as FrameRow[];
  if (!rows.length) return 0;
  const { data: keys } = await db.rpc("aso_chart_keys", { p_ids: [app] });
  const appKey = Array.isArray(keys) ? keys[0] : null;
  if (!appKey) return 0;
  const decoded = await decodeRows(db, rows);
  const frames = rows.filter((r) => decoded.has(r.id)).map((r) => ({ at: Date.parse(r.captured_at), ids: decoded.get(r.id)! }));
  const now = Date.now();
  // The last frame holds until the storefront's latest sample (frames are only stored on change).
  const until = Math.min(now, (lastSampled ? Date.parse(lastSampled) : frames[frames.length - 1].at) + H);
  const found = ranksFrom(frames, appKey, [0, genre], now - HOURLY_WINDOW, until);
  if (!found.length) return 0;
  const { data: have } = await db.from("aso_chart_ranks").select("chart, genre_id, captured_at")
    .eq("app_id", app).eq("country", country).gte("captured_at", found[0].captured_at).limit(20000);
  const hour = (chart: string, g: number, t: string) => `${chart}:${g}:${Math.floor(Date.parse(t) / H)}`;
  const taken = new Set((have ?? []).map((h) => hour(h.chart, h.genre_id, h.captured_at)));
  const insert = found.filter((r) => !taken.has(hour(r.chart, r.genre_id, r.captured_at))).map((r) => ({ ...r, app_id: app, country }));
  for (let i = 0; i < insert.length; i += 1000) await db.from("aso_chart_ranks").insert(insert.slice(i, i + 1000));
  return insert.length;
}

async function enabledCountries(db: SupabaseClient): Promise<Map<string, string | null>> {
  const { data } = await db.from("aso_chart_countries").select("country, last_sampled_at").eq("enabled", true);
  return new Map((data ?? []).map((r) => [r.country as string, r.last_sampled_at as string | null]));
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
    if (!validCountry(body.country)) return json(400, { ok: false, error: "Give a two-letter country." });
    const full = (await enabledCountries(db)).has(body.country);
    return json(200, { ok: true, ...(await collectCountry(db, body.country, full)) });
  }

  if (body.action === "watch") {
    const apps = Array.isArray(body.apps) ? body.apps.slice(0, 50) : [];
    const rows = apps
      .filter((a: Record<string, unknown>) => validApp(a?.appId) && validCountry(a?.country) && validGenre(a?.genreId))
      .map((a: Record<string, unknown>) => ({
        app_id: a.appId as number, country: a.country as string, genre_id: a.genreId as number, last_requested: new Date().toISOString(),
      }));
    if (!rows.length) return json(400, { ok: false, error: "No valid apps." });
    const { error } = await db.from("aso_chart_watch").upsert(rows, { onConflict: "app_id,country" });
    if (error) return json(500, { ok: false, error: "Could not save." });
    const enabled = await enabledCountries(db);
    let backfilled = 0;
    const sampleNow = new Set<string>();
    for (const r of rows) {
      const last = enabled.get(r.country) ?? null;
      backfilled += await backfill(db, r.app_id, r.country, r.genre_id, last);
      // A recorded storefront sampled in the last 45 minutes is already current.
      const fresh = last !== null && Date.now() - Date.parse(last) < MIN_RESAMPLE_MS;
      if (!fresh || !GENRES.includes(r.genre_id)) sampleNow.add(r.country);
    }
    const sampled = [];
    for (const c of sampleNow) sampled.push(await collectCountry(db, c, false));
    return json(200, { ok: true, watching: rows.length, backfilled, sampled });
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
    const { data: first } = await db.from("aso_chart_frames").select("captured_at")
      .eq("country", country).order("captured_at", { ascending: true }).limit(1);
    const { data: storefront } = await db.from("aso_chart_countries").select("last_sampled_at").eq("country", country).maybeSingle();
    // Sub-categories (and storefronts not recorded in full) are logged per run.
    const { data: runs } = await db.from("aso_chart_runs").select("captured_at")
      .eq("country", country).eq("chart", chart).in("genre_id", genre ? [0, genre] : [0]).gte("captured_at", since)
      .order("captured_at", { ascending: false }).limit(1);
    const sampled = [storefront?.last_sampled_at, runs?.[0]?.captured_at].filter(Boolean).sort().reverse()[0] ?? null;
    return json(200, {
      ok: true,
      range,
      bucket: r.bucket,
      genreId: genre,
      // History reaches back to whichever came first: watching this app, or recording its storefront.
      watchingSince: [watch?.created_at, first?.[0]?.captured_at].filter(Boolean).sort()[0] ?? null,
      lastSampledAt: sampled && Date.parse(sampled) >= Date.parse(since) ? sampled : null,
      points: (data ?? []).map((p: Record<string, unknown>) => ({
        t: p.bucket, genreId: p.genre_id, best: p.best, average: Number(p.average), latest: p.latest, samples: p.samples,
      })),
    });
  }

  return json(400, { ok: false, error: "Unknown action." });
});
