// aso-meta: App Store listing history, so the apps can show what an app's icon, name, screenshots,
// description and version looked like before each change. Deployed as the `aso-meta` edge function
// (verify_jwt off). The App Store has no history API, so this keeps its own: each app someone looks at
// is watched (aso_app_meta_watch), its public listing is read from the iTunes lookup API, and a new row
// goes into aso_app_meta only when something a person would see changed. History starts when watching
// starts. pg_cron (aso-meta-refresh) re-reads watched apps about once a day.
//
// Apple gives the icon a new URL with every build, so the icon is compared by picture: an average
// hash of Apple's own 8×8 copy (meta.ts pngGray, averageHash), not by URL.
//
// Actions (POST JSON):
//   history { appId, country }            { since, checkedAt, entries[] } newest first; each entry has
//                                          `changes` [{ field, before, after }] and the full `snapshot`
//   refresh { limit? } (header x-aso-cron) re-read due watched apps
import { createClient, SupabaseClient } from "npm:@supabase/supabase-js@2";
import { averageHash, changed, fingerprint, imageKey, parseLookup, pngGray, type Snapshot, timeline, validAppId, validCountry } from "./meta.ts";

const H = 3600_000;
const FRESH_MS = 6 * H;
const REFRESH_AFTER_MS = 22 * H;
const KEEP_WATCHING_MS = 60 * 24 * H;

const cors = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, apikey, content-type, x-aso-cron, x-client-info",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};
const json = (status: number, body: unknown) =>
  new Response(JSON.stringify(body), { status, headers: { ...cors, "Content-Type": "application/json" } });

type Row = {
  captured_at: string; name: string; developer: string; icon_url: string | null; icon_hash: string | null; description: string;
  version: string | null; release_notes: string | null; released_at: string | null; genre: string | null; price: string | null;
  screenshots: string[]; ipad_screenshots: string[];
};

const toSnapshot = (r: Row): Snapshot => ({
  name: r.name, developer: r.developer, iconUrl: r.icon_url, iconHash: r.icon_hash, description: r.description,
  version: r.version, releaseNotes: r.release_notes, releasedAt: r.released_at, genre: r.genre, price: r.price,
  screenshots: r.screenshots ?? [], ipadScreenshots: r.ipad_screenshots ?? [],
});

async function digest(text: string): Promise<string> {
  const buf = await crypto.subtle.digest("SHA-256", new TextEncoder().encode(text));
  return Array.from(new Uint8Array(buf), (b) => b.toString(16).padStart(2, "0")).join("");
}

async function iconHash(url: string): Promise<string | null> {
  try {
    const small = url.replace(/\/[^/]*\d+x\d+[^/]*$/, "/8x8bb.png");
    const res = await fetch(small, { signal: AbortSignal.timeout(10_000) });
    if (!res.ok) return null;
    const gray = await pngGray(new Uint8Array(await res.arrayBuffer()));
    return averageHash(gray);
  } catch {
    return null;
  }
}

async function lookup(ids: number[], country: string): Promise<Map<number, Snapshot>> {
  const out = new Map<number, Snapshot>();
  const res = await fetch(`https://itunes.apple.com/lookup?id=${ids.join(",")}&country=${country}&entity=software`, { signal: AbortSignal.timeout(20_000) });
  if (!res.ok) throw new Error(`lookup HTTP ${res.status}`);
  const body = await res.json() as { results?: Record<string, unknown>[] };
  for (const r of body.results ?? []) if (r.kind === "software" || r.wrapperType === "software") out.set(Number(r.trackId), parseLookup(r));
  return out;
}

async function latest(db: SupabaseClient, appId: number, country: string): Promise<Snapshot | null> {
  const { data } = await db.from("aso_app_meta").select("*").eq("app_id", appId).eq("country", country)
    .order("captured_at", { ascending: false }).limit(1);
  return data?.[0] ? toSnapshot(data[0] as Row) : null;
}

/** Store `snap` if it differs from the last stored listing. The icon is hashed only when its URL moved. */
async function record(db: SupabaseClient, appId: number, country: string, snap: Snapshot): Promise<boolean> {
  const prev = await latest(db, appId, country);
  if (snap.iconUrl) {
    snap.iconHash = prev?.iconUrl && imageKey(prev.iconUrl) === imageKey(snap.iconUrl) ? prev.iconHash : await iconHash(snap.iconUrl);
    // Could not read the new icon: keep the last one for now, and try again at the next check.
    if (!snap.iconHash && prev?.iconHash) Object.assign(snap, { iconUrl: prev.iconUrl, iconHash: prev.iconHash });
  }
  const now = new Date().toISOString();
  await db.from("aso_app_meta_watch").update({ last_checked_at: now }).eq("app_id", appId).eq("country", country);
  if (!changed(prev, snap)) return false;
  const { error } = await db.from("aso_app_meta").insert({
    app_id: appId, country, hash: await digest(fingerprint(snap)), name: snap.name, developer: snap.developer, icon_url: snap.iconUrl, icon_hash: snap.iconHash,
    description: snap.description, version: snap.version, release_notes: snap.releaseNotes, released_at: snap.releasedAt,
    genre: snap.genre, price: snap.price, screenshots: snap.screenshots, ipad_screenshots: snap.ipadScreenshots,
  });
  if (error) throw new Error(error.message);
  return true;
}

async function history(db: SupabaseClient, body: Record<string, unknown>) {
  const country = String(body.country ?? "us").toLowerCase();
  if (!validAppId(body.appId) || !validCountry(country)) return json(400, { error: "appId and a two-letter country are required" });
  const appId = Number(body.appId);
  const { data: w } = await db.from("aso_app_meta_watch").select("last_checked_at").eq("app_id", appId).eq("country", country).maybeSingle();
  await db.from("aso_app_meta_watch").upsert({ app_id: appId, country, last_requested_at: new Date().toISOString(), last_checked_at: w?.last_checked_at ?? null });
  let checkedAt = w?.last_checked_at as string | null;
  if (!checkedAt || Date.now() - Date.parse(checkedAt) > FRESH_MS) {
    const snap = (await lookup([appId], country)).get(appId);
    if (snap) {
      await record(db, appId, country, snap);
      checkedAt = new Date().toISOString();
    }
  }
  const { data } = await db.from("aso_app_meta").select("*").eq("app_id", appId).eq("country", country)
    .order("captured_at", { ascending: true }).limit(200);
  const rows = (data ?? []) as Row[];
  const entries = timeline(rows.map((r) => ({ at: r.captured_at, snapshot: toSnapshot(r) }))).slice(0, 50);
  return json(200, { appId, country, since: rows[0]?.captured_at ?? null, checkedAt, entries });
}

async function refresh(db: SupabaseClient, body: Record<string, unknown>) {
  const limit = Math.min(Math.max(Number(body.limit ?? 400) || 400, 1), 1000);
  const { data } = await db.from("aso_app_meta_watch").select("app_id, country, last_checked_at")
    .gte("last_requested_at", new Date(Date.now() - KEEP_WATCHING_MS).toISOString())
    .or(`last_checked_at.is.null,last_checked_at.lt.${new Date(Date.now() - REFRESH_AFTER_MS).toISOString()}`)
    .order("last_checked_at", { ascending: true, nullsFirst: true }).limit(limit);
  const byCountry = new Map<string, number[]>();
  for (const r of data ?? []) byCountry.set(r.country, [...(byCountry.get(r.country) ?? []), Number(r.app_id)]);
  let stored = 0, checked = 0, failed = 0;
  for (const [country, ids] of byCountry) {
    for (let i = 0; i < ids.length; i += 100) {
      const chunk = ids.slice(i, i + 100);
      try {
        const found = await lookup(chunk, country);
        for (const id of chunk) {
          const snap = found.get(id);
          checked++;
          if (!snap) {
            await db.from("aso_app_meta_watch").update({ last_checked_at: new Date().toISOString() }).eq("app_id", id).eq("country", country);
            continue;
          }
          if (await record(db, id, country, snap)) stored++;
        }
      } catch {
        failed += chunk.length;
      }
    }
  }
  return json(200, { due: data?.length ?? 0, checked, stored, failed });
}

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response(null, { headers: cors });
  if (req.method !== "POST") return json(405, { error: "POST only" });
  const db = createClient(Deno.env.get("SUPABASE_URL")!, Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!, { auth: { persistSession: false } });
  const body = await req.json().catch(() => ({})) as Record<string, unknown>;
  try {
    switch (body.action) {
      case "history": return await history(db, body);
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
