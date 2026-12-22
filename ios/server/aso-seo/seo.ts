// Parsing for aso-seo: DataForSEO's App Store data (US storefront, English), reshaped for the apps.

export const validAppId = (a: unknown): a is number => Number.isInteger(a) && (a as number) > 0 && (a as number) < 1e11;

/** Keyword positions: how many keywords the app ranks for, by band. */
export type Metrics = { pos1: number; pos2to3: number; pos4to10: number; pos11to100: number; keywords: number; searchVolume: number };
export type RankedKeyword = { keyword: string; volume: number | null; rank: number | null };
export type Competitor = { appId: number; sharedKeywords: number; avgPosition: number | null; keywords: number; searchVolume: number };

// deno-lint-ignore no-explicit-any
type Any = any;

const num = (v: unknown): number | null => (typeof v === "number" && Number.isFinite(v) ? v : null);

/** The single result's items of a DataForSEO live response, or null when the task failed. */
export function items(response: Any): Any[] | null {
  if (response?.status_code !== 20000) return null;
  const task = response?.tasks?.[0];
  if (task?.status_code !== 20000) return null;
  return task?.result?.[0]?.items ?? [];
}

export function metricsFrom(m: Any): Metrics | null {
  const s = m?.app_store_search_organic;
  if (!s) return null;
  return {
    pos1: num(s.pos_1) ?? 0,
    pos2to3: num(s.pos_2_3) ?? 0,
    pos4to10: num(s.pos_4_10) ?? 0,
    pos11to100: num(s.pos_11_100) ?? 0,
    keywords: num(s.count) ?? 0,
    searchVolume: num(s.search_volume) ?? 0,
  };
}

export function keywordsFrom(list: Any[]): RankedKeyword[] {
  const out: RankedKeyword[] = [];
  for (const it of list) {
    const keyword = it?.keyword_data?.keyword;
    if (typeof keyword !== "string" || !keyword) continue;
    const serp = it?.ranked_serp_element?.serp_item;
    out.push({
      keyword,
      volume: num(it?.keyword_data?.keyword_info?.search_volume),
      rank: num(serp?.rank_group) ?? num(serp?.rank_absolute),
    });
  }
  return out;
}

export function competitorsFrom(list: Any[], self: number): Competitor[] {
  const out: Competitor[] = [];
  for (const it of list) {
    const appId = Number(it?.app_id);
    if (!validAppId(appId) || appId === self) continue;
    const m = metricsFrom(it?.full_metrics);
    out.push({
      appId,
      sharedKeywords: num(it?.intersections) ?? 0,
      avgPosition: num(it?.avg_position),
      keywords: m?.keywords ?? 0,
      searchVolume: m?.searchVolume ?? 0,
    });
  }
  return out;
}
