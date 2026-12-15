// aso-keywords: App Store search ranks for keywords, through SerpApi with SearchApi as fallback.
// Deployed to the Supabase project as the `aso-keywords` edge function (verify_jwt off).
//
// The provider keys live only in this function's secrets (SERPAPI_API_KEY, SEARCHAPI_API_KEY),
// never in the apps. Each check reads the top 200 iPhone search results for a term in one
// storefront and stores their app ids (aso_keyword_checks), so any app's position, now or on any
// earlier day, comes from the same stored list. A term checked in the last 12 hours is answered
// from storage. Terms someone asked about in the last 30 days are re-checked once a day by pg_cron
// (aso-keyword-refresh), so every tracked keyword gets a daily history. aso_keyword_usage counts
// provider calls per day, and ASO_KEYWORD_DAILY_LIMIT (default 300) caps them.
//
// Actions (POST JSON):
//   status                                  which providers have a key, and today's call count
//   check   { term, country, appIds?, fresh? }  ranks now: { positions: { appId: n|null }, top[10], total }
//   history { term, country, appId, days? }  [{ at, position }] one point per check, oldest first
//   trends  { term, country, range? }        Google Trends interest [{ t, v }] (range 7d|30d|90d|12m|5y,
//                                            default 12m; stored for 3 days, 1 day for 7d/30d)
//   visibility { appId, country, terms[] }   per keyword: position, interest, weight; overall 0–100 score,
//                                            and a daily score series from the stored checks
//   refresh { limit? } (header x-aso-cron)   re-check due watched terms
//
// Google Trends interest (0–100, relative within the term's own timeline) comes through the same two
// providers (engine google_trends). Visibility weights each keyword's recent interest by how well the
// app ranks for it in App Store search (providers.ts rankWeight), so 100 means #1 for every keyword.
import { createClient, SupabaseClient } from "npm:@supabase/supabase-js@2";
import {
  type Hit, normTerm, parseResults, parseTrends, positionOf, type Provider, providerError, recentInterest, searchURL, TREND_RANGES,
  type TrendPoint, type TrendRange, trendQuery, trendsURL, validCountry, validTerm, visibility,
} from "./providers.ts";

const H = 3600_000;
const FRESH_MS = 12 * H;
const REFRESH_AFTER_MS = 22 * H;
const KEEP_WATCHING_MS = 30 * 24 * H;

const cors = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, apikey, content-type, x-aso-cron, x-client-info",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};
const json = (status: number, body: unknown) =>
  new Response(JSON.stringify(body), { status, headers: { ...cors, "Content-Type": "application/json" } });

const keys = (): Partial<Record<Provider, string>> => ({
  serpapi: Deno.env.get("SERPAPI_API_KEY") || undefined,
  searchapi: Deno.env.get("SEARCHAPI_API_KEY") || undefined,
});
const dailyLimit = () => Number(Deno.env.get("ASO_KEYWORD_DAILY_LIMIT") ?? "300") || 300;

type Check = { term: string; country: string; provider: string; checkedAt: string; ids: number[]; top: Hit[] };

async function usedToday(db: SupabaseClient): Promise<number> {
  const { data } = await db.from("aso_keyword_usage").select("calls").eq("day", new Date().toISOString().slice(0, 10));
  return (data ?? []).reduce((s, r) => s + (r.calls as number), 0);
}

/** Call the providers in turn with the URL each needs; the first good answer wins. */
async function ask<T>(db: SupabaseClient, url: (p: Provider, key: string) => string, parse: (body: unknown) => T): Promise<{ provider: Provider; data: T }> {
  const k = keys();
  const order: Provider[] = (["serpapi", "searchapi"] as Provider[]).filter((p) => k[p]);
  if (!order.length) throw new Error("no_keys");
  if ((await usedToday(db)) >= dailyLimit()) throw new Error("daily_limit");
  const errors: string[] = [];
  for (const p of order) {
    await db.rpc("aso_keyword_count", { p_provider: p });
    try {
      const res = await fetch(url(p, k[p]!), { signal: AbortSignal.timeout(25_000) });
      const body = await res.json().catch(() => null);
      const err = providerError(body);
      if (!res.ok || err) {
        errors.push(`${p}: ${err ?? `HTTP ${res.status}`}`);
        continue;
      }
      return { provider: p, data: parse(body) };
    } catch (e) {
      errors.push(`${p}: ${(e as Error).message}`);
    }
  }
  throw new Error(errors.join("; "));
}

async function latest(db: SupabaseClient, term: string, country: string): Promise<Check | null> {
  const { data } = await db.from("aso_keyword_checks").select("provider, checked_at, ids, top")
    .eq("term", term).eq("country", country).order("checked_at", { ascending: false }).limit(1);
  const r = data?.[0];
  return r ? { term, country, provider: r.provider, checkedAt: r.checked_at, ids: (r.ids as (number | string)[]).map(Number), top: r.top } : null;
}

async function runCheck(db: SupabaseClient, term: string, country: string): Promise<Check> {
  const { provider, data: hits } = await ask(db, (p, k) => searchURL(p, term, country, k), parseResults);
  const row = { term, country, provider, ids: hits.map((h) => h.id), top: hits.slice(0, 10) };
  const { data, error } = await db.from("aso_keyword_checks").insert(row).select("checked_at").single();
  if (error) throw new Error(error.message);
  await db.from("aso_keyword_watch").upsert({ term, country, last_checked_at: data.checked_at }, { onConflict: "term,country" });
  return { term, country, provider, checkedAt: data.checked_at, ids: row.ids, top: row.top };
}

async function check(db: SupabaseClient, body: Record<string, unknown>) {
  if (!validTerm(body.term) || !validCountry(body.country)) return json(400, { error: "term and country are required" });
  const term = normTerm(body.term), country = body.country;
  const appIds = Array.isArray(body.appIds) ? body.appIds.map(Number).filter((n) => Number.isInteger(n) && n > 0).slice(0, 50) : [];
  await db.from("aso_keyword_watch").upsert({ term, country, last_requested_at: new Date().toISOString() }, { onConflict: "term,country" });
  let c = await latest(db, term, country);
  let cached = true;
  if (!c || Date.now() - Date.parse(c.checkedAt) > FRESH_MS || (body.fresh === true && Date.now() - Date.parse(c.checkedAt) > H)) {
    try {
      c = await runCheck(db, term, country);
      cached = false;
    } catch (e) {
      const msg = (e as Error).message;
      if (!c) return json(msg === "no_keys" ? 503 : 502, { error: msg });
    }
  }
  return json(200, {
    term, country, provider: c!.provider, checkedAt: c!.checkedAt, cached, total: c!.ids.length,
    positions: Object.fromEntries(appIds.map((id) => [id, positionOf(c!.ids, id)])),
    top: c!.top,
  });
}

async function history(db: SupabaseClient, body: Record<string, unknown>) {
  if (!validTerm(body.term) || !validCountry(body.country)) return json(400, { error: "term and country are required" });
  const appId = Number(body.appId);
  if (!Number.isInteger(appId) || appId <= 0) return json(400, { error: "appId is required" });
  const days = Math.min(Math.max(Number(body.days) || 90, 1), 365);
  const { data, error } = await db.from("aso_keyword_checks").select("checked_at, ids")
    .eq("term", normTerm(body.term)).eq("country", body.country)
    .gte("checked_at", new Date(Date.now() - days * 24 * H).toISOString()).order("checked_at");
  if (error) return json(500, { error: error.message });
  return json(200, {
    points: (data ?? []).map((r) => ({ at: r.checked_at, position: positionOf((r.ids as (number | string)[]).map(Number), appId) })),
  });
}

async function trendsFor(db: SupabaseClient, keyword: string, country: string, range: TrendRange, allowFetch = true) {
  // Cached and fetched under the app-intent query ("shop app"), so rows stored for the bare term
  // before this change are never mixed in.
  const term = trendQuery(keyword);
  const { data: row } = await db.from("aso_keyword_trends").select("provider, fetched_at, points")
    .eq("term", term).eq("country", country).eq("range", range).maybeSingle();
  const maxAge = range === "7d" || range === "30d" ? 24 * H : 72 * H;
  if (row && (Date.now() - Date.parse(row.fetched_at) < maxAge || !allowFetch)) {
    return { provider: row.provider, fetchedAt: row.fetched_at, points: row.points as TrendPoint[], cached: true };
  }
  if (!allowFetch) return null;
  try {
    const { provider, data: points } = await ask(db, (p, k) => trendsURL(p, term, country, range, k), parseTrends);
    const fetchedAt = new Date().toISOString();
    await db.from("aso_keyword_trends").upsert({ term, country, range, provider, fetched_at: fetchedAt, points }, { onConflict: "term,country,range" });
    return { provider, fetchedAt, points, cached: false };
  } catch (e) {
    if (row) return { provider: row.provider, fetchedAt: row.fetched_at, points: row.points as TrendPoint[], cached: true };
    throw e;
  }
}

async function trends(db: SupabaseClient, body: Record<string, unknown>) {
  if (!validTerm(body.term) || !validCountry(body.country)) return json(400, { error: "term and country are required" });
  const range = (typeof body.range === "string" && body.range in TREND_RANGES ? body.range : "12m") as TrendRange;
  try {
    const t = await trendsFor(db, normTerm(body.term), body.country, range);
    return json(200, { term: normTerm(body.term), query: trendQuery(body.term), country: body.country, range, ...t, interest: recentInterest(t!.points) });
  } catch (e) {
    const msg = (e as Error).message;
    return json(msg === "no_keys" ? 503 : 502, { error: msg });
  }
}

async function visibilityOf(db: SupabaseClient, body: Record<string, unknown>) {
  const appId = Number(body.appId);
  if (!Number.isInteger(appId) || appId <= 0 || !validCountry(body.country)) return json(400, { error: "appId and country are required" });
  const country = body.country;
  const terms = [...new Set((Array.isArray(body.terms) ? body.terms : []).filter(validTerm).map(normTerm))].slice(0, 50);
  const days = Math.min(Math.max(Number(body.days) || 30, 1), 365);
  const since = new Date(Date.now() - days * 24 * H).toISOString();
  const keywords: { term: string; position: number | null; checked: boolean; interest: number | null }[] = [];
  // day -> term -> position, from every stored check in the window
  const byDay = new Map<string, Map<string, number | null>>();
  for (const term of terms) {
    const { data: checks } = await db.from("aso_keyword_checks").select("checked_at, ids")
      .eq("term", term).eq("country", country).gte("checked_at", since).order("checked_at");
    for (const c of checks ?? []) {
      const day = (c.checked_at as string).slice(0, 10);
      if (!byDay.has(day)) byDay.set(day, new Map());
      byDay.get(day)!.set(term, positionOf((c.ids as (number | string)[]).map(Number), appId));
    }
    const last = checks?.at(-1) ?? (await latest(db, term, country));
    const position = last ? positionOf((last.ids as (number | string)[]).map(Number), appId) : null;
    // Interest is read from storage only here, so a big keyword list never fans out into paid calls.
    const t = await trendsFor(db, term, country, "90d", false).catch(() => null);
    keywords.push({ term, position, checked: !!last, interest: t ? recentInterest(t.points) : null });
  }
  // Carry each keyword's last known position forward so a day with fewer checks isn't penalised.
  const current = new Map<string, number | null>();
  const series = [...byDay.keys()].sort().map((day) => {
    for (const [t, p] of byDay.get(day)!) current.set(t, p);
    const rows = keywords.filter((k) => current.has(k.term)).map((k) => ({ position: current.get(k.term)!, interest: k.interest }));
    return { day, score: visibility(rows) };
  });
  return json(200, { appId, country, score: visibility(keywords), keywords, series });
}

async function refresh(db: SupabaseClient, body: Record<string, unknown>) {
  const limit = Math.min(Math.max(Number(body.limit) || 40, 1), 100);
  const now = Date.now();
  const { data } = await db.from("aso_keyword_watch").select("term, country, last_checked_at")
    .gte("last_requested_at", new Date(now - KEEP_WATCHING_MS).toISOString())
    .or(`last_checked_at.is.null,last_checked_at.lt.${new Date(now - REFRESH_AFTER_MS).toISOString()}`)
    .order("last_checked_at", { ascending: true, nullsFirst: true }).limit(limit);
  let done = 0;
  const failed: string[] = [];
  for (const w of data ?? []) {
    try {
      await runCheck(db, w.term, w.country);
      await trendsFor(db, w.term, w.country, "90d").catch(() => null);
      done++;
    } catch (e) {
      failed.push(`${w.country}/${w.term}: ${(e as Error).message}`);
      if (/no_keys|daily_limit/.test((e as Error).message)) break;
    }
  }
  return json(200, { due: data?.length ?? 0, done, failed });
}

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response(null, { headers: cors });
  if (req.method !== "POST") return json(405, { error: "POST only" });
  const db = createClient(Deno.env.get("SUPABASE_URL")!, Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!, { auth: { persistSession: false } });
  const body = await req.json().catch(() => ({})) as Record<string, unknown>;
  try {
    switch (body.action) {
      case "status": {
        const k = keys();
        return json(200, { serpapi: !!k.serpapi, searchapi: !!k.searchapi, usedToday: await usedToday(db), dailyLimit: dailyLimit() });
      }
      case "check": return await check(db, body);
      case "history": return await history(db, body);
      case "trends": return await trends(db, body);
      case "visibility": return await visibilityOf(db, body);
      case "refresh": {
        const { data } = await db.from("aso_cron_config").select("token").eq("id", 1).single();
        if (!data || req.headers.get("x-aso-cron") !== data.token) return json(401, { error: "unauthorized" });
        return await refresh(db, body);
      }
      default: return json(400, { error: "unknown action" });
    }
  } catch (e) {
    return json(500, { error: (e as Error).message });
  }
});
