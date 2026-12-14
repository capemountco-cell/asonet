// aso-sync: cloud backup / restore for the ASO iOS app.
// Deployed to the Supabase project as the `aso-sync` edge function (verify_jwt off;
// the function authenticates each device with its own secret).
// The service-role key never leaves the server.
import { createClient } from "npm:@supabase/supabase-js@2";

const MAX_PAYLOAD_BYTES = 2_000_000;
const cors = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, apikey, content-type",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};

const json = (status: number, body: unknown) =>
  new Response(JSON.stringify(body), {
    status,
    headers: { ...cors, "Content-Type": "application/json" },
  });

async function sha256(text: string): Promise<string> {
  const digest = await crypto.subtle.digest("SHA-256", new TextEncoder().encode(text));
  return [...new Uint8Array(digest)].map((b) => b.toString(16).padStart(2, "0")).join("");
}

function timingSafeEqual(a: string, b: string): boolean {
  if (a.length !== b.length) return false;
  let diff = 0;
  for (let i = 0; i < a.length; i++) diff |= a.charCodeAt(i) ^ b.charCodeAt(i);
  return diff === 0;
}

const ID_PATTERN = /^[A-Za-z0-9-]{16,64}$/;

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: cors });
  if (req.method !== "POST") return json(405, { ok: false, error: "Use POST." });

  const raw = await req.text();
  if (raw.length > MAX_PAYLOAD_BYTES) return json(413, { ok: false, error: "Backup is too large." });

  let body: { action?: string; deviceId?: string; deviceSecret?: string; payload?: unknown };
  try {
    body = JSON.parse(raw);
  } catch {
    return json(400, { ok: false, error: "Invalid JSON." });
  }
  const { action, deviceId, deviceSecret } = body;
  if (!deviceId || !ID_PATTERN.test(deviceId) || !deviceSecret || deviceSecret.length < 24 || deviceSecret.length > 128) {
    return json(400, { ok: false, error: "Missing or invalid device credentials." });
  }

  const db = createClient(Deno.env.get("SUPABASE_URL")!, Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!, {
    auth: { persistSession: false },
  });
  const secretHash = await sha256(deviceSecret);
  const { data: existing, error: readError } = await db
    .from("aso_workspaces")
    .select("secret_hash, payload, updated_at")
    .eq("device_id", deviceId)
    .maybeSingle();
  if (readError) return json(500, { ok: false, error: "Could not read backup." });
  if (existing && !timingSafeEqual(existing.secret_hash, secretHash)) {
    return json(403, { ok: false, error: "This recovery code doesn't match the backup." });
  }

  if (action === "restore") {
    if (!existing) return json(200, { ok: true, payload: null });
    return json(200, { ok: true, payload: existing.payload, updatedAt: existing.updated_at });
  }

  if (action === "backup") {
    const payload = body.payload as { apps?: Array<{ keywords?: unknown[] }> } | undefined;
    if (!payload || !Array.isArray(payload.apps)) return json(400, { ok: false, error: "Missing payload." });
    const keywordCount = payload.apps.reduce((n, a) => n + (Array.isArray(a.keywords) ? a.keywords.length : 0), 0);
    const now = new Date().toISOString();
    const { error } = await db.from("aso_workspaces").upsert({
      device_id: deviceId,
      secret_hash: secretHash,
      payload,
      app_count: payload.apps.length,
      keyword_count: keywordCount,
      updated_at: now,
    });
    if (error) return json(500, { ok: false, error: "Could not save backup." });
    return json(200, { ok: true, updatedAt: now });
  }

  if (action === "delete") {
    if (existing) await db.from("aso_workspaces").delete().eq("device_id", deviceId);
    return json(200, { ok: true });
  }

  return json(400, { ok: false, error: "Unknown action." });
});
