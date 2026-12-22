// The ASO server: Supabase edge functions. The publishable key is meant for browsers; paid API keys
// (SerpApi, SearchApi) stay in the functions' secrets.
import { tracked } from "./activity";
import { serviceChart, type Chart, type Device } from "./apple";

export const SUPABASE_URL = "https://qxicmbqqyedtggaowvrr.supabase.co";
export const PUBLISHABLE_KEY = "sb_publishable_2DraoIRP7pOVEWa6syJeFQ_iA6qyw5M";

export class ServerError extends Error {
  constructor(
    message: string,
    readonly status: number,
  ) {
    super(message);
  }
}

async function call<T>(fn: string, body: Record<string, unknown>): Promise<T> {
  // Background backups don't count as loading.
  if (fn === "aso-sync") return send<T>(fn, body);
  return tracked(() => send<T>(fn, body));
}

async function send<T>(fn: string, body: Record<string, unknown>): Promise<T> {
  const res = await fetch(`${SUPABASE_URL}/functions/v1/${fn}`, {
    method: "POST",
    headers: { "Content-Type": "application/json", apikey: PUBLISHABLE_KEY },
    body: JSON.stringify(body),
  });
  const data = await res.json().catch(() => ({}));
  if (!res.ok || data?.ok === false)
    throw new ServerError(data?.error ?? `Server answered ${res.status}`, res.status);
  return data as T;
}

// ---- Top charts ----

export type Range = "24h" | "72h" | "7d" | "30d" | "90d" | "1y";
export type RankPoint = {
  t: string;
  genreId: number;
  best: number;
  average: number;
  latest: number;
  samples: number;
};
export type History = {
  points: RankPoint[];
  genreId: number | null;
  watchingSince: string | null;
  lastSampledAt: string | null;
  bucket: string;
};

export const watchApps = (apps: { appId: number; country: string; genreId: number }[]) =>
  call<{ watching: number; backfilled: number }>("aso-charts", { action: "watch", apps });

export const chartHistory = (
  appId: number,
  country: string,
  chart: Chart,
  range: Range,
  genreId?: number | null,
  device: Device = "iphone",
) =>
  call<History>("aso-charts", {
    action: "history",
    appId,
    country,
    chart: serviceChart(chart, device),
    range,
    genreId: genreId ?? undefined,
  });

/** The latest recorded chart: app ids in rank order (to #200 for Top Free) and when it was read. */
export const recordedChart = (
  country: string,
  chart: Chart,
  genreId = 0,
  device: Device = "iphone",
) =>
  call<{ ids: number[]; at: string | null }>("aso-charts", {
    action: "chart",
    country,
    chart: serviceChart(chart, device),
    genreId,
  });

export type Where = Record<
  string,
  {
    topfree?: number;
    toppaid?: number;
    topgrossing?: number;
    topfreeipad?: number;
    toppaidipad?: number;
    topgrossingipad?: number;
    category?: Partial<Record<Chart, number>>;
  }
>;
export const chartsWhere = (appIds: number[], genreIds: Record<number, number | null> = {}) =>
  call<{ at: string | null; apps: Record<string, Where> }>("aso-charts", {
    action: "where",
    appIds,
    genreIds,
  });

// ---- Keywords (SerpApi, SearchApi fallback) ----

export type KeywordStatus = {
  serpapi: boolean;
  searchapi: boolean;
  usedToday: number;
  dailyLimit: number;
};
export type Hit = {
  id: number;
  title: string;
  developer: string;
  icon: string;
  rating: number | null;
  ratings: number | null;
};
export type KeywordCheck = {
  term: string;
  country: string;
  provider: string;
  checkedAt: string;
  cached: boolean;
  total: number;
  positions: Record<string, number | null>;
  top: Hit[];
};
export type TrendPoint = { t: number; v: number };
export type Trends = {
  term: string;
  /** What Google Trends was asked: the term plus "app" ("shop app"), for app-search intent. */
  query?: string;
  range: string;
  points: TrendPoint[];
  interest: number | null;
  fetchedAt: string;
  provider: string;
};
export type Visibility = {
  score: number;
  keywords: { term: string; position: number | null; checked: boolean; interest: number | null }[];
  series: { day: string; score: number }[];
};

export const keywordStatus = () => call<KeywordStatus>("aso-keywords", { action: "status" });
export const checkKeyword = (term: string, country: string, appIds: number[], fresh = false) =>
  call<KeywordCheck>("aso-keywords", { action: "check", term, country, appIds, fresh });
export const keywordHistory = (term: string, country: string, appId: number, days = 90) =>
  call<{ points: { at: string; position: number | null }[] }>("aso-keywords", {
    action: "history",
    term,
    country,
    appId,
    days,
  });
export const keywordTrends = (term: string, country: string, range = "90d") =>
  call<Trends>("aso-keywords", { action: "trends", term, country, range });
export const keywordVisibility = (appId: number, country: string, terms: string[], days = 30) =>
  call<Visibility>("aso-keywords", { action: "visibility", appId, country, terms, days });

// ---- Sync ----

export const syncBackup = (deviceId: string, deviceSecret: string, payload: unknown) =>
  call<{ updatedAt: string }>("aso-sync", { action: "backup", deviceId, deviceSecret, payload });
export const syncRestore = (deviceId: string, deviceSecret: string) =>
  call<{ payload: unknown | null; updatedAt?: string }>("aso-sync", {
    action: "restore",
    deviceId,
    deviceSecret,
  });

// ---- Listing history ----

export type MetaSnapshot = {
  name: string;
  developer: string;
  iconUrl: string | null;
  iconHash: string | null;
  description: string;
  version: string | null;
  releaseNotes: string | null;
  releasedAt: string | null;
  genre: string | null;
  price: string | null;
  screenshots: string[];
  ipadScreenshots: string[];
};
export type MetaField =
  | "icon"
  | "name"
  | "developer"
  | "description"
  | "version"
  | "screenshots"
  | "ipadScreenshots"
  | "price"
  | "genre";
export type MetaChange = { field: MetaField; before: unknown; after: unknown };
export type MetaEntry = {
  at: string;
  first: boolean;
  changes: MetaChange[];
  snapshot: MetaSnapshot;
};
export type MetaHistory = {
  appId: number;
  country: string;
  since: string | null;
  checkedAt: string | null;
  entries: MetaEntry[];
};

/** The app's App Store listing over time, newest first. Asking also starts daily watching. */
export const metaHistory = (appId: number, country: string) =>
  call<MetaHistory>("aso-meta", { action: "history", appId, country });

// ---- App Store SEO (DataForSEO, US store) ----

export type SeoMetrics = {
  pos1: number;
  pos2to3: number;
  pos4to10: number;
  pos11to100: number;
  keywords: number;
  searchVolume: number;
};
export type SeoKeyword = { keyword: string; volume: number | null; rank: number | null };
export type SeoCompetitor = {
  appId: number;
  sharedKeywords: number;
  avgPosition: number | null;
  keywords: number;
  searchVolume: number;
};
export type AppSeo = {
  country: string;
  at: string | null;
  cached?: boolean;
  metrics: SeoMetrics | null;
  keywords: SeoKeyword[];
  competitors: SeoCompetitor[];
};

/** Keywords the app ranks for with search volume, position bands and competitors. The DataForSEO login stays in Supabase. */
export const appSeo = (appId: number) => call<AppSeo>("aso-seo", { action: "app", appId });

/** A 402 from aso-seo means the DataForSEO account needs a top-up. */
export const seoPaused = (e: unknown) => e instanceof ServerError && e.status === 402;

export const top10 = (m: SeoMetrics) => m.pos1 + m.pos2to3 + m.pos4to10;
