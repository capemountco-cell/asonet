// aso-charts: top-chart rank history for the ASO apps.
// Deployed to the Supabase project as the `aso-charts` edge function (verify_jwt off).
//
// Apple only publishes the *current* top charts, so history has to be sampled. Every storefront
// with an App Store (aso_chart_countries, 174 of them) is sampled once an hour. The downloading
// happens in the database: pg_cron runs aso_chart_tick() every 20 seconds, which reads a few feeds
// (aso_chart_state.feeds_per_tick) for the storefront whose pass is under way (aso_chart_pass),
// so Apple sees a steady, modest request rate from one address. A pass reads the overall charts for
// iPhone and iPad (free, paid, grossing), watched apps' categories, and once a day
// (aso_chart_state.full_every_hours) every category and the 18 Games sub-categories on both: 264
// charts. Top Free comes from the App Store's chart page, which runs to #200 (frames.ts
// appIdsFromChartPage); paid and grossing come from Apple's RSS feeds, which stop at #100. If Apple turns a request away
// the tick pauses (aso_chart_state.cooldown_until). When a pass is done the tick sends the app ids
// to `ingest`, which stores them as one gzip-packed frame in aso_chart_frames, only when something
// changed (Apple refreshes roughly every 3 hours); `complete` marks frames whose category charts
// were all read in that pass. See frames.ts for the packing.
// So any app tracked later already has history from the day recording began: `watch` copies it
// into aso_chart_ranks. Watched apps' positions are also written to aso_chart_ranks every hour.
// Frames are kept as they come for 8 days, then one a day (the day's first complete keyframe when there
// is one), then one a week after 90 days (aso_chart_prune).
//
// Actions (POST JSON):
//   watch   { apps: [{ appId, country, genreId }] }  start tracking (copies history, samples now)
//   chart   { country, chart, genreId? }  the latest stored list (to #200 for Top Free): { ids, at }
//   history { appId, country, chart, range, genreId? }
//           range: "24h" | "48h" | "72h" | "7d" (hourly points), "30d" | "90d" (daily),
//                  "1y" (weekly); legacy "hour" | "day" | "week" still accepted
//   where   { appIds: [id...], genreIds?: { id: genre } }  where each app charts right now, in every
//           recorded storefront: { apps: { id: { country: { topfree: n, ..., category?: { chart: n } } } }, at }
//   ingest  { country, categories, results: { "topfree:0": [appId...] | null, ... }, apple? }
//           (header x-aso-cron: <token>)  store a pass that aso_chart_tick read
//   collect { country, background? } (header x-aso-cron: <token>)  sample one storefront from here;
//           with background: true it answers at once and saves the outcome in aso_chart_countries.last_result
import { createClient, SupabaseClient } from "npm:@supabase/supabase-js@2";
import {
  ALL_CHARTS, appIdsFromChartPage, appIdsFromFeed, CATEGORY_GENRES, type Chart, chartPageURL, CHARTS, decode, encodeDelta,
  encodeKeyframe, type Frame, fromHex, isDeepChart, pack, ranksFrom, sameFrame, scopeIndex, SCOPES, toHex, unpack,
} from "./frames.ts";

const FEED: Record<Chart, string> = {
  topfree: "topfreeapplications",
  toppaid: "toppaidapplications",
  topgrossing: "topgrossingapplications",
  topfreeipad: "topfreeipadapplications",
  toppaidipad: "toppaidipadapplications",
  topgrossingipad: "topgrossingipadapplications",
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
const CONCURRENCY = 3;
// Refusals from Apple (403/429) that end a pass and pause the scheduler.
const REFUSALS_TO_STOP = 4;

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

type Pass = { seen: Record<string, number>; refused: number; stopped: boolean };

/** App ids in chart order, or null when Apple's feed couldn't be read. */
async function fetchChart(country: string, chart: Chart, genre: number, pass: Pass): Promise<number[] | null> {
  if (isDeepChart(chart) && !pass.stopped) {
    try {
      const res = await fetch(chartPageURL(country, chart, genre), { signal: AbortSignal.timeout(10_000) });
      pass.seen[`page ${res.status}`] = (pass.seen[`page ${res.status}`] ?? 0) + 1;
      if (res.ok) {
        const ids = appIdsFromChartPage(await res.text());
        if (ids.length) return ids;
      } else await res.body?.cancel();
    } catch {
      pass.seen["page error"] = (pass.seen["page error"] ?? 0) + 1;
    }
  }
  // Apple's iPad Top Free feed is a different list from the App Store's iPad chart: don't mix them.
  if (chart === "topfreeipad") return null;
  const g = genre ? `/genre=${genre}` : "";
  const url = `https://itunes.apple.com/${country}/rss/${FEED[chart]}/limit=200${g}/json`;
  for (let attempt = 0; attempt < 2 && !pass.stopped; attempt++) {
    let status = "error";
    try {
      const res = await fetch(url, { headers: { "User-Agent": "ASO chart sampler" }, signal: AbortSignal.timeout(8_000) });
      status = String(res.status);
      if (res.ok) return appIdsFromFeed(await res.text());
      await res.body?.cancel();
    } catch (e) {
      status = e instanceof DOMException && e.name === "TimeoutError" ? "timeout" : "error";
    }
    pass.seen[status] = (pass.seen[status] ?? 0) + 1;
    if (status === "403" || status === "429") {
      if (++pass.refused >= REFUSALS_TO_STOP) pass.stopped = true;
    } else if (!["timeout", "error"].includes(status) && !status.startsWith("5")) {
      return null;
    }
    if (attempt === 0 && !pass.stopped) await new Promise((r) => setTimeout(r, 3000));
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

type FrameRow = { id: number; captured_at: string; base_id: number | null; data: string; complete?: boolean };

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
export async function saveFrame(db: SupabaseClient, country: string, at: Date, charts: Array<number[] | null>, complete: boolean) {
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

  await db.from("aso_chart_countries")
    .update(complete ? { last_sampled_at: at.toISOString(), last_full_at: at.toISOString() } : { last_sampled_at: at.toISOString() })
    .eq("country", country);

  // Later frames on the same UTC day are stored against that day's keyframe, except the day's first
  // complete one: it's a keyframe too (even if nothing changed), so it can be kept on its own once
  // deltas are pruned.
  const dayStart = Date.UTC(at.getUTCFullYear(), at.getUTCMonth(), at.getUTCDate());
  let firstCompleteToday = false;
  if (complete) {
    const { count } = await db.from("aso_chart_frames").select("id", { count: "exact", head: true })
      .eq("country", country).eq("complete", true).is("base_id", null).gte("captured_at", new Date(dayStart).toISOString());
    firstCompleteToday = (count ?? 0) === 0;
  }
  if (prev && !firstCompleteToday && sameFrame(frame, prev)) return { stored: false, reason: "unchanged", apps };
  let baseId: number | null = null, base: Frame | null = null;
  if (latest && !firstCompleteToday && Date.parse(latest.captured_at) >= dayStart) {
    baseId = latest.base_id ?? latest.id;
    base = decoded.get(baseId) ?? null;
    if (!base) baseId = null;
  }
  const bytes = await pack(base ? encodeDelta(frame, base) : encodeKeyframe(frame));
  const { error: insertError } = await db.from("aso_chart_frames").upsert(
    { country, captured_at: at.toISOString(), base_id: baseId, apps, complete, data: toHex(bytes) },
    { onConflict: "country,captured_at", ignoreDuplicates: true });
  if (insertError) return { stored: false, reason: "insert", apps };
  return { stored: true, kind: base ? "delta" : "keyframe", complete, bytes: bytes.length, apps };
}

/** Watched apps (tracked in the last 30 days) in one storefront. */
async function watchedIn(db: SupabaseClient, country: string) {
  const since = new Date(Date.now() - 30 * D).toISOString();
  const { data } = await db.from("aso_chart_watch").select("app_id, genre_id").eq("country", country).gte("last_requested", since);
  return (data ?? []) as Array<{ app_id: number; genre_id: number }>;
}

type Job = { chart: Chart; genre: number };

/**
 * Samples one storefront from here (used by `watch` and manual `collect`). Recorded storefronts get
 * the three overall charts, or all 78 when `categories` is set; watched apps' categories
 * (sub-categories included) are read every pass. The hourly sampling of every storefront happens in
 * the database instead (aso_chart_tick, which sends what it read to `ingest`).
 */
async function collectCountry(db: SupabaseClient, country: string, full: boolean, categories: boolean) {
  const watched = await watchedIn(db, country);
  const genres = new Set(watched.map((w) => w.genre_id));
  const extra = [...genres].filter((g) => !CATEGORY_GENRES.includes(g)).flatMap((genre) => CHARTS.map((chart) => ({ chart, genre })));
  const main = SCOPES.filter((s) => (full && categories) || s.genre === 0 || genres.has(s.genre));
  const jobs: Job[] = full || watched.length ? [...main, ...extra] : [];
  const results = new Map<string, number[] | null>();
  const pass: Pass = { seen: {}, refused: 0, stopped: false };
  await pool(jobs, CONCURRENCY, async (job) => {
    results.set(key(job.chart, job.genre), pass.stopped ? null : await fetchChart(country, job.chart, job.genre, pass));
  });
  return { ...(await record(db, country, full, categories, jobs, results, watched)), stopped: pass.stopped, apple: pass.seen };
}

/**
 * Stores one pass over a storefront: watched apps' ranks into aso_chart_ranks, charts outside the
 * frames into aso_chart_runs, and (for recorded storefronts) the frame.
 */
async function record(
  db: SupabaseClient, country: string, full: boolean, categories: boolean, jobs: Job[], results: Map<string, number[] | null>,
  watched?: Array<{ app_id: number; genre_id: number }>,
) {
  const mine = new Set((watched ?? await watchedIn(db, country)).map((w) => Number(w.app_id)));
  const extra = jobs.filter((j) => !CATEGORY_GENRES.includes(j.genre) && j.genre !== 0);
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
  let frame = null;
  if (full) {
    const charts = SCOPES.map((s) => results.get(key(s.chart, s.genre)) ?? null);
    // Complete when every iPhone category chart was read in this pass. iPad Top Free is only read from the
    // App Store's (rate-limited) chart page, so an unread iPad chart keeps its last order without
    // holding back the frame.
    const complete = categories && SCOPES.every((s, i) => s.genre === 0 || s.chart.endsWith("ipad") || charts[i] !== null);
    frame = await saveFrame(db, country, at, charts, complete);
  }
  return { country, categories, charts: jobs.length, read, failed: jobs.length - read, recorded: rows.length, frame };
}

/** `ingest` results: { "topfree:0": [ids...] | null, ... } as aso_chart_tick sends them. */
function parseResults(raw: unknown): { jobs: Job[]; results: Map<string, number[] | null> } | null {
  if (!raw || typeof raw !== "object" || Array.isArray(raw)) return null;
  const jobs: Job[] = [];
  const results = new Map<string, number[] | null>();
  for (const [k, v] of Object.entries(raw as Record<string, unknown>)) {
    const m = /^((?:topfree|toppaid|topgrossing)(?:ipad)?):(\d+)$/.exec(k);
    if (!m) return null;
    const genre = Number(m[2]);
    if (genre !== 0 && !validGenre(genre)) return null;
    if (v !== null && !(Array.isArray(v) && v.length <= 200 && v.every(validApp))) return null;
    jobs.push({ chart: m[1] as Chart, genre });
    results.set(k, v as number[] | null);
  }
  return jobs.length ? { jobs, results } : null;
}

/** Copies an app's recorded history out of the frames into aso_chart_ranks. */
async function backfill(db: SupabaseClient, app: number, country: string, genre: number, store: Storefront | undefined) {
  const { data } = await db.from("aso_chart_frames").select("id, captured_at, base_id, data, complete")
    .eq("country", country).order("captured_at", { ascending: true }).limit(1000);
  const rows = (data ?? []) as FrameRow[];
  if (!rows.length) return 0;
  const { data: keys } = await db.rpc("aso_chart_keys", { p_ids: [app] });
  const appKey = Array.isArray(keys) ? keys[0] : null;
  if (!appKey) return 0;
  const decoded = await decodeRows(db, rows);
  const frames = rows.filter((r) => decoded.has(r.id)).map((r) => ({ at: Date.parse(r.captured_at), ids: decoded.get(r.id)!, complete: r.complete !== false }));
  if (!frames.length) return 0;
  const now = Date.now();
  // The last frame holds until the storefront's latest sample (frames are only stored on change);
  // category charts only come from complete frames and hold until the latest complete pass.
  const holds = (t: string | null | undefined, fallback: number) => Math.min(now, (t ? Date.parse(t) : fallback) + H);
  const complete = frames.filter((f) => f.complete);
  const found = [
    ...ranksFrom(frames, appKey, [0], now - HOURLY_WINDOW, holds(store?.last_sampled_at, frames[frames.length - 1].at)),
    ...(complete.length ? ranksFrom(complete, appKey, [genre], now - HOURLY_WINDOW, holds(store?.last_full_at, complete[complete.length - 1].at)) : []),
  ].sort((a, b) => a.captured_at.localeCompare(b.captured_at));
  if (!found.length) return 0;
  const { data: have } = await db.from("aso_chart_ranks").select("chart, genre_id, captured_at")
    .eq("app_id", app).eq("country", country).gte("captured_at", found[0].captured_at).limit(20000);
  const hour = (chart: string, g: number, t: string) => `${chart}:${g}:${Math.floor(Date.parse(t) / H)}`;
  const taken = new Set((have ?? []).map((h) => hour(h.chart, h.genre_id, h.captured_at)));
  const insert = found.filter((r) => !taken.has(hour(r.chart, r.genre_id, r.captured_at))).map((r) => ({ ...r, app_id: app, country }));
  for (let i = 0; i < insert.length; i += 1000) await db.from("aso_chart_ranks").insert(insert.slice(i, i + 1000));
  return insert.length;
}

type Storefront = { country: string; last_sampled_at: string | null; last_full_at: string | null };

async function enabledCountries(db: SupabaseClient): Promise<Map<string, Storefront>> {
  const { data } = await db.from("aso_chart_countries").select("country, last_sampled_at, last_full_at").eq("enabled", true);
  return new Map(((data ?? []) as Storefront[]).map((r) => [r.country, r]));
}

/** Hours between category passes, from aso_chart_state (default 6). */
async function fullEveryHours(db: SupabaseClient): Promise<number> {
  const { data } = await db.from("aso_chart_state").select("full_every_hours").eq("id", 1).maybeSingle();
  return Number(data?.full_every_hours ?? 6);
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
    const country = body.country;
    const store = (await enabledCountries(db)).get(country);
    const every = await fullEveryHours(db);
    const categories = body.categories === true ||
      (store !== undefined && (!store.last_full_at || Date.now() - Date.parse(store.last_full_at) > every * H - 5 * 60_000));
    const run = async () => {
      const result = await collectCountry(db, country, store !== undefined, categories).catch((e) => ({ country, error: String(e) }));
      await db.from("aso_chart_countries").update({ last_result: { ...result, at: new Date().toISOString() } }).eq("country", country);
      return result;
    };
    // The scheduler sends "background": answer at once so pg_net (shared with other jobs) isn't held up.
    if (body.background === true) {
      // @ts-ignore EdgeRuntime is provided by Supabase's runtime.
      EdgeRuntime.waitUntil(run());
      return json(202, { ok: true, country, started: true });
    }
    return json(200, { ok: true, ...(await run()) });
  }

  if (body.action === "ingest") {
    const { data: cfg } = await db.from("aso_cron_config").select("token").eq("id", 1).single();
    if (!cfg || req.headers.get("x-aso-cron") !== cfg.token) return json(403, { ok: false, error: "Forbidden." });
    if (!validCountry(body.country)) return json(400, { ok: false, error: "Give a two-letter country." });
    const parsed = parseResults(body.results);
    if (!parsed) return json(400, { ok: false, error: "Invalid results." });
    const country = body.country;
    const store = (await enabledCountries(db)).get(country);
    const result = await record(db, country, store !== undefined, body.categories === true, parsed.jobs, parsed.results)
      .catch((e) => ({ country, error: String(e) }));
    const apple = body.apple && typeof body.apple === "object" ? body.apple : undefined;
    await db.from("aso_chart_countries").update({ last_result: { ...result, apple, at: new Date().toISOString() } }).eq("country", country);
    return json(200, { ok: true, ...result });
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
      const store = enabled.get(r.country);
      const last = store?.last_sampled_at ?? null;
      backfilled += await backfill(db, r.app_id, r.country, r.genre_id, store);
      // A recorded storefront sampled in the last 45 minutes is already current.
      const fresh = last !== null && Date.now() - Date.parse(last) < MIN_RESAMPLE_MS;
      if (!fresh || !CATEGORY_GENRES.includes(r.genre_id)) sampleNow.add(r.country);
    }
    const sampled = [];
    for (const c of sampleNow) sampled.push(await collectCountry(db, c, false, false));
    return json(200, { ok: true, watching: rows.length, backfilled, sampled });
  }

  if (body.action === "where") {
    const ids = (Array.isArray(body.appIds) ? body.appIds : []).filter(validApp).slice(0, 12) as number[];
    if (!ids.length) return json(400, { ok: false, error: "No valid apps." });
    const genreOf = (body.genreIds && typeof body.genreIds === "object" ? body.genreIds : {}) as Record<string, unknown>;
    const { data: keys } = await db.rpc("aso_chart_keys", { p_ids: ids });
    const keyOf = new Map<number, number>();
    ids.forEach((id, i) => Array.isArray(keys) && keys[i] && keyOf.set(id, keys[i]));
    const { data: rows, error } = await db.rpc("aso_chart_latest_frames");
    if (error) return json(500, { ok: false, error: "Could not read charts." });
    const decoded = await decodeRows(db, (rows ?? []) as FrameRow[]);
    const apps: Record<number, Record<string, Record<string, unknown>>> = {};
    let at: string | null = null;
    for (const id of ids) {
      apps[id] = {};
      const k = keyOf.get(id);
      if (!k) continue;
      const g = validGenre(genreOf[String(id)]) ? genreOf[String(id)] as number : null;
      for (const r of (rows ?? []) as (FrameRow & { country: string })[]) {
        const f = decoded.get(r.id);
        if (!f) continue;
        if (!at || r.captured_at > at) at = r.captured_at;
        const entry: Record<string, unknown> = {};
        const category: Record<string, number> = {};
        for (const chart of ALL_CHARTS) {
          const i = f[scopeIndex(chart, 0)]?.indexOf(k) ?? -1;
          if (i >= 0) entry[chart] = i + 1;
          if (g) {
            const si = scopeIndex(chart, g);
            const j = si >= 0 ? f[si]?.indexOf(k) ?? -1 : -1;
            if (j >= 0) category[chart] = j + 1;
          }
        }
        if (Object.keys(category).length) entry.category = category;
        if (Object.keys(entry).length) apps[id][r.country] = entry;
      }
    }
    return json(200, { ok: true, at, apps });
  }

  if (body.action === "chart") {
    const { country, chart } = body;
    const genre = body.genreId === undefined || body.genreId === null || body.genreId === 0 ? 0 : body.genreId;
    if (!validCountry(country) || !(ALL_CHARTS as readonly string[]).includes(chart as string) || (genre !== 0 && !validGenre(genre))) {
      return json(400, { ok: false, error: "Invalid request." });
    }
    const s = scopeIndex(chart as string, genre as number);
    if (s < 0) return json(200, { ok: true, ids: [], at: null, recorded: false });
    const { data: latest } = await db.from("aso_chart_frames").select("id, captured_at, base_id, data")
      .eq("country", country).order("captured_at", { ascending: false }).limit(1);
    const row = (latest?.[0] ?? null) as FrameRow | null;
    if (!row) return json(200, { ok: true, ids: [], at: null, recorded: true });
    const f = (await decodeRows(db, [row])).get(row.id);
    const keys = f?.[s] ?? [];
    const { data: ids } = keys.length ? await db.rpc("aso_chart_app_ids", { p_keys: keys }) : { data: [] };
    const store = (await enabledCountries(db)).get(country as string);
    // Category charts are read once a day; overall charts every hour.
    const at = genre === 0 ? store?.last_sampled_at ?? row.captured_at : store?.last_full_at ?? row.captured_at;
    return json(200, { ok: true, ids: (ids ?? []).map(Number), at, recorded: true });
  }

  if (body.action === "history") {
    const { appId, country, chart, range } = body;
    if (!validApp(appId) || !validCountry(country) || !(ALL_CHARTS as readonly string[]).includes(chart as string) || typeof range !== "string" || !RANGES[range]) {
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
