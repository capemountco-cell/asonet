// aso-seo: App Store keyword data from DataForSEO for the ASO apps.
// Deployed to the Supabase project as the `aso-seo` edge function (verify_jwt off).
//
// The DataForSEO login stays in Supabase Vault and is read here through the service-role-only RPC
// public.ahref_get_dataforseo_credentials; the apps never see it. DataForSEO's App Store data covers
// the US storefront (English) and is refreshed weekly, so answers are cached for 7 days in
// public.aso_seo_cache, and new (uncached) lookups are capped per day so the key can't be drained.
//
// Actions (POST JSON):
//   app { appId }  ->  { country: "us", at, metrics, keywords: [{ keyword, volume, rank }],
//                        competitors: [{ appId, sharedKeywords, avgPosition, keywords, searchVolume }] }
import { competitorsFrom, items, keywordsFrom, metricsFrom, validAppId } from "./seo.ts";

const SUPABASE_URL = Deno.env.get("SUPABASE_URL") ?? "";
const SERVICE_KEY = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY") ?? "";
const svc = { apikey: SERVICE_KEY, Authorization: `Bearer ${SERVICE_KEY}`, "Content-Type": "application/json" };
const CACHE_MS = 7 * 86_400_000;
const NEW_LOOKUPS_PER_DAY = 300;
const US = { location_code: 2840, language_code: "en" };

const cors = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, apikey, content-type, x-client-info",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};
const json = (status: number, body: unknown) =>
  new Response(JSON.stringify(body), { status, headers: { ...cors, "Content-Type": "application/json" } });

let token: string | null = null;
async function auth(): Promise<string> {
  if (token) return token;
  const res = await fetch(`${SUPABASE_URL}/rest/v1/rpc/ahref_get_dataforseo_credentials`, { method: "POST", headers: svc, body: "{}" });
  if (!res.ok) throw new Error("SEO data isn't set up on the server.");
  const rows = await res.json() as { login: string | null; password: string | null }[];
  const login = rows[0]?.login?.trim(), password = rows[0]?.password?.trim();
  if (!login || !password) throw new Error("SEO data isn't set up on the server.");
  token = btoa(`${login}:${password}`);
  return token;
}

// deno-lint-ignore no-explicit-any
async function dfs(path: string, task: Record<string, unknown>): Promise<any> {
  const res = await fetch(`https://api.dataforseo.com/v3/${path}`, {
    method: "POST",
    headers: { Authorization: `Basic ${await auth()}`, "Content-Type": "application/json" },
    body: JSON.stringify([{ ...US, ...task }]),
    signal: AbortSignal.timeout(40_000),
  });
  if (res.status === 401) token = null;
  return res.json().catch(() => null);
}

async function cached(key: string): Promise<{ response: unknown; created_at: string } | null> {
  const since = new Date(Date.now() - CACHE_MS).toISOString();
  const res = await fetch(`${SUPABASE_URL}/rest/v1/aso_seo_cache?cache_key=eq.${encodeURIComponent(key)}&created_at=gte.${since}&select=response,created_at`, { headers: svc });
  if (!res.ok) return null;
  return (await res.json())[0] ?? null;
}

async function newLookupsToday(): Promise<number> {
  const day = new Date(new Date().toISOString().slice(0, 10)).toISOString();
  const res = await fetch(`${SUPABASE_URL}/rest/v1/aso_seo_cache?created_at=gte.${day}&select=cache_key`, {
    headers: { ...svc, Prefer: "count=exact", Range: "0-0" },
  });
  return Number(res.headers.get("content-range")?.split("/")[1] ?? 0);
}

async function store(key: string, action: string, response: unknown) {
  await fetch(`${SUPABASE_URL}/rest/v1/aso_seo_cache?on_conflict=cache_key`, {
    method: "POST",
    headers: { ...svc, Prefer: "resolution=merge-duplicates,return=minimal" },
    body: JSON.stringify({ cache_key: key, action, response, created_at: new Date().toISOString() }),
  }).catch(() => {});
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

  if (body.action === "app") {
    const appId = body.appId;
    if (!validAppId(appId)) return json(400, { ok: false, error: "Give an App Store app id." });
    const key = `app:${appId}`;
    const hit = await cached(key);
    if (hit) return json(200, { ok: true, cached: true, at: hit.created_at, ...(hit.response as object) });
    if (await newLookupsToday() >= NEW_LOOKUPS_PER_DAY) {
      return json(429, { ok: false, error: "Today's SEO lookups are used up. Try again tomorrow." });
    }
    try {
      const id = String(appId);
      const [kw, comp, bulk] = await Promise.all([
        dfs("dataforseo_labs/apple/keywords_for_app/live", { app_id: id, limit: 100, order_by: ["keyword_data.keyword_info.search_volume,desc"] }),
        dfs("dataforseo_labs/apple/app_competitors/live", { app_id: id, limit: 11 }),
        dfs("dataforseo_labs/apple/bulk_app_metrics/live", { app_ids: [id] }),
      ]);
      const kwItems = items(kw), compItems = items(comp), bulkItems = items(bulk);
      if (!kwItems && !compItems && !bulkItems) {
        if (kw?.tasks?.[0]?.status_code === 40200 || kw?.status_code === 40200) {
          return json(402, { ok: false, code: "no_credit", error: "SEO data is paused: the DataForSEO account needs a top-up." });
        }
        const msg = kw?.tasks?.[0]?.status_message ?? kw?.status_message;
        return json(502, { ok: false, error: msg ? `SEO data unavailable: ${msg}` : "SEO data is unavailable right now." });
      }
      const result = {
        country: "us",
        metrics: metricsFrom(bulkItems?.find((i) => String(i?.app_id) === id)?.metrics),
        keywords: keywordsFrom(kwItems ?? []),
        competitors: competitorsFrom(compItems ?? [], appId).slice(0, 10),
      };
      // Only complete answers are kept for the week.
      if (kwItems && compItems && bulkItems) await store(key, "app", result);
      return json(200, { ok: true, cached: false, at: new Date().toISOString(), ...result });
    } catch (e) {
      return json(500, { ok: false, error: e instanceof Error ? e.message : "SEO lookup failed." });
    }
  }

  return json(400, { ok: false, error: "Unknown action." });
});
