// Parsing and request building for the two keyword-rank providers, kept free of Deno and network
// code so it can be unit tested with node.

export type Provider = "serpapi" | "searchapi";
export type Hit = { id: number; title: string; developer: string; icon: string; rating: number | null; ratings: number | null };

export const validTerm = (t: unknown): t is string =>
  typeof t === "string" && t.trim().length > 0 && t.trim().length <= 100;
export const normTerm = (t: string) => t.trim().replace(/\s+/g, " ").toLowerCase();
export const validCountry = (c: unknown): c is string => typeof c === "string" && /^[a-z]{2}$/.test(c);

/** The search request for one provider: App Store search, iPhone results, up to 200 places. */
export function searchURL(provider: Provider, term: string, country: string, key: string): string {
  const base = provider === "serpapi" ? "https://serpapi.com/search" : "https://www.searchapi.io/api/v1/search";
  const q = new URLSearchParams({
    engine: "apple_app_store",
    term,
    country,
    device: "mobile",
    num: "200",
    api_key: key,
  });
  return `${base}?${q}`;
}

const num = (v: unknown): number | null => {
  const n = typeof v === "string" ? Number(v) : v;
  return typeof n === "number" && Number.isFinite(n) ? n : null;
};

function icon(logos: unknown): string {
  if (!Array.isArray(logos)) return "";
  // Prefer a mid-size picture: 100–200px wide is plenty for a list row.
  const sized = logos
    .filter((l) => l && typeof l.link === "string")
    .map((l) => {
      const w = num(l.width) ?? num(String(l.size ?? "").split("x")[0]) ?? 0;
      return { link: l.link as string, w };
    })
    .sort((a, b) => Math.abs(a.w - 160) - Math.abs(b.w - 160));
  return sized[0]?.link ?? "";
}

function rating(r: unknown): { rating: number | null; ratings: number | null } {
  if (Array.isArray(r)) {
    // SerpApi: [{ type: "All Times", rating, count }, ...]
    const all = r.find((x) => x && /all/i.test(String(x.type))) ?? r[0];
    return { rating: num(all?.rating), ratings: num(all?.count) };
  }
  return { rating: num(r), ratings: null };
}

/** App ids in search order, and details for each, from either provider's JSON. */
export function parseResults(body: unknown): Hit[] {
  const rows = (body as { organic_results?: unknown })?.organic_results;
  if (!Array.isArray(rows)) return [];
  const hits = rows
    .map((r, i) => {
      const id = num(r?.id);
      if (!id || !Number.isInteger(id) || id <= 0) return null;
      const rt = rating(r.rating);
      return {
        pos: num(r.position) ?? i + 1,
        hit: {
          id,
          title: typeof r.title === "string" ? r.title : "",
          developer: typeof r.developer === "string" ? r.developer : typeof r.developer?.name === "string" ? r.developer.name : "",
          icon: icon(r.logos),
          rating: rt.rating,
          ratings: rt.ratings ?? num(r.reviews),
        } as Hit,
      };
    })
    .filter((x): x is { pos: number; hit: Hit } => x !== null)
    .sort((a, b) => a.pos - b.pos);
  const seen = new Set<number>();
  return hits.map((h) => h.hit).filter((h) => !seen.has(h.id) && seen.add(h.id));
}

/** 1-based position of an app in a list of ids, or null when it isn't there. */
export const positionOf = (ids: number[], appId: number) => {
  const i = ids.indexOf(appId);
  return i < 0 ? null : i + 1;
};

/** The error message a provider put in its body, if any. */
export function providerError(body: unknown): string | null {
  const e = (body as { error?: unknown })?.error;
  if (typeof e === "string") return e;
  if (e && typeof (e as { message?: unknown }).message === "string") return (e as { message: string }).message;
  return null;
}

// ---- Google Trends (search interest) ----

export type TrendRange = "7d" | "30d" | "90d" | "12m" | "5y";
export const TREND_RANGES: Record<TrendRange, string> = {
  "7d": "now 7-d",
  "30d": "today 1-m",
  "90d": "today 3-m",
  "12m": "today 12-m",
  "5y": "today 5-y",
};
export type TrendPoint = { t: number; v: number };

/**
 * The Google Trends query for an App Store search: the term plus "app", so the interest measured
 * is people looking for an app ("shop app"), not the word's general web use ("shop").
 * Terms that already name apps are left as they are.
 */
export function trendQuery(term: string): string {
  const t = normTerm(term);
  return /(^|\s)(app|apps|application|applications)$/.test(t) ? t : `${t} app`;
}

/** Interest over time for one query in one country, from Google Trends (web search). */
export function trendsURL(provider: Provider, term: string, country: string, range: TrendRange, key: string): string {
  const base = provider === "serpapi" ? "https://serpapi.com/search" : "https://www.searchapi.io/api/v1/search";
  const q = new URLSearchParams({ engine: "google_trends", q: term, data_type: "TIMESERIES", api_key: key });
  // SerpApi calls the window `date`, SearchApi `time`; a worldwide request leaves geo out.
  q.set(provider === "serpapi" ? "date" : "time", TREND_RANGES[range]);
  if (country !== "ww") q.set("geo", country.toUpperCase());
  return `${base}?${q}`;
}

/** Timeline points (unix seconds, 0–100) from either provider's Trends JSON. */
export function parseTrends(body: unknown): TrendPoint[] {
  const rows = (body as { interest_over_time?: { timeline_data?: unknown } })?.interest_over_time?.timeline_data;
  if (!Array.isArray(rows)) return [];
  return rows
    .map((r) => {
      const t = num(r?.timestamp);
      const v0 = Array.isArray(r?.values) ? r.values[0] : null;
      // "<1" comes back as a string value with extracted_value 0.
      const v = num(v0?.extracted_value) ?? num(v0?.value);
      return t !== null && v !== null ? { t, v: Math.max(0, Math.min(100, v)) } : null;
    })
    .filter((p): p is TrendPoint => p !== null)
    .sort((a, b) => a.t - b.t);
}

/** Mean interest over the last n points: how much people search for the term lately. */
export function recentInterest(points: TrendPoint[], n = 4): number | null {
  if (!points.length) return null;
  const tail = points.slice(-n);
  return Math.round((tail.reduce((s, p) => s + p.v, 0) / tail.length) * 10) / 10;
}

// ---- Visibility ----

/** Share of a keyword's searchers who see an app at a search position: high at the top, falling
 *  fast down the list, zero past 200 or when the app isn't there. */
export function rankWeight(position: number | null): number {
  if (!position || position < 1 || position > 200) return 0;
  if (position <= 3) return [1, 0.75, 0.6][position - 1];
  if (position <= 10) return 0.5 * Math.pow(0.85, position - 4);
  return 0.18 * Math.pow(0.94, position - 11);
}

/** Visibility 0–100: search interest of each keyword, weighted by how well the app ranks for it,
 *  over the interest of all of them (so 100 = #1 for every keyword). Unknown interest counts as 50. */
export function visibility(rows: { position: number | null; interest: number | null }[]): number {
  const total = rows.reduce((s, r) => s + (r.interest ?? 50), 0);
  if (!total) return 0;
  const seen = rows.reduce((s, r) => s + (r.interest ?? 50) * rankWeight(r.position), 0);
  return Math.round((seen / total) * 1000) / 10;
}
