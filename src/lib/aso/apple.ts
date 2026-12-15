// Apple's public App Store endpoints. All of them send `Access-Control-Allow-Origin: *`, so the web
// app calls them straight from the browser: no server, no key.

import { tracked } from "./activity";

export type StoreApp = {
  id: number;
  name: string;
  developer: string;
  icon: string;
  rating: number | null;
  ratings: number | null;
  genre: string;
  genreId: number | null;
  price: string;
  url: string;
  version?: string;
  updated?: string;
};

export type Chart = "topfree" | "toppaid" | "topgrossing";
export const CHART_LABEL: Record<Chart, string> = {
  topfree: "Top free",
  toppaid: "Top paid",
  topgrossing: "Grossing",
};
export type Device = "iphone" | "ipad";
export const DEVICE_LABEL: Record<Device, string> = { iphone: "iPhone", ipad: "iPad" };
/** Apple's feed name, e.g. "topfreeipadapplications". */
export const feedName = (chart: Chart, device: Device = "iphone") =>
  `${chart}${device === "ipad" ? "ipad" : ""}applications`;
/** The chart service's name, e.g. "topfreeipad". */
export const serviceChart = (chart: Chart, device: Device = "iphone") =>
  device === "ipad" ? `${chart}ipad` : chart;
/** Top Free is recorded from the App Store's chart page (to #200); paid and grossing feeds stop at #100. */
export const chartDepth = (chart: Chart) => (chart === "topfree" ? 200 : 100);

export const GENRES: { id: number; name: string }[] = [
  { id: 6000, name: "Business" },
  { id: 6001, name: "Weather" },
  { id: 6002, name: "Utilities" },
  { id: 6003, name: "Travel" },
  { id: 6004, name: "Sports" },
  { id: 6005, name: "Social Networking" },
  { id: 6006, name: "Reference" },
  { id: 6007, name: "Productivity" },
  { id: 6008, name: "Photo & Video" },
  { id: 6009, name: "News" },
  { id: 6010, name: "Navigation" },
  { id: 6011, name: "Music" },
  { id: 6012, name: "Lifestyle" },
  { id: 6013, name: "Health & Fitness" },
  { id: 6014, name: "Games" },
  { id: 6015, name: "Finance" },
  { id: 6016, name: "Entertainment" },
  { id: 6017, name: "Education" },
  { id: 6018, name: "Books" },
  { id: 6020, name: "Medical" },
  { id: 6021, name: "Magazines & Newspapers" },
  { id: 6023, name: "Food & Drink" },
  { id: 6024, name: "Shopping" },
  { id: 6026, name: "Developer Tools" },
  { id: 6027, name: "Graphics & Design" },
];
export const GAMES = 6014;
/** Games sub-categories, alphabetically. */
export const GAME_GENRES: { id: number; name: string }[] = [
  { id: 7001, name: "Action" },
  { id: 7002, name: "Adventure" },
  { id: 7004, name: "Board" },
  { id: 7005, name: "Card" },
  { id: 7006, name: "Casino" },
  { id: 7003, name: "Casual" },
  { id: 7007, name: "Dice" },
  { id: 7008, name: "Educational" },
  { id: 7009, name: "Family" },
  { id: 7011, name: "Music" },
  { id: 7012, name: "Puzzle" },
  { id: 7013, name: "Racing" },
  { id: 7014, name: "Role Playing" },
  { id: 7015, name: "Simulation" },
  { id: 7016, name: "Sports" },
  { id: 7017, name: "Strategy" },
  { id: 7018, name: "Trivia" },
  { id: 7019, name: "Word" },
];
export const genreName = (id: number | null | undefined) =>
  GENRES.find((g) => g.id === id)?.name ?? GAME_GENRES.find((g) => g.id === id)?.name ?? "Category";

/* eslint-disable @typescript-eslint/no-explicit-any */
export function toStoreApp(r: any): StoreApp | null {
  if (!r || typeof r.trackId !== "number") return null;
  return {
    id: r.trackId,
    name: r.trackName ?? "",
    developer: r.artistName ?? r.sellerName ?? "",
    icon: r.artworkUrl100 ?? r.artworkUrl60 ?? "",
    rating: typeof r.averageUserRating === "number" ? r.averageUserRating : null,
    ratings: typeof r.userRatingCount === "number" ? r.userRatingCount : null,
    genre: r.primaryGenreName ?? "",
    genreId: r.primaryGenreId ? Number(r.primaryGenreId) : null,
    price: r.formattedPrice ?? (r.price ? `$${r.price}` : "Free"),
    url: r.trackViewUrl ?? `https://apps.apple.com/app/id${r.trackId}`,
    version: r.version,
    updated: r.currentVersionReleaseDate,
  };
}

function getJSON(url: string, tries = 2): Promise<any> {
  return tracked(() => fetchJSON(url, tries));
}

async function fetchJSON(url: string, tries: number): Promise<any> {
  let last: unknown;
  for (let i = 0; i < tries; i++) {
    try {
      const res = await fetch(url);
      if (res.ok) return await res.json();
      last = new Error(`Apple answered ${res.status}`);
    } catch (e) {
      last = e;
    }
    await new Promise((r) => setTimeout(r, 600 * (i + 1)));
  }
  throw last instanceof Error ? last : new Error("Apple did not answer");
}

export async function lookup(ids: number[], country = "us"): Promise<StoreApp[]> {
  if (!ids.length) return [];
  const out: StoreApp[] = [];
  for (let i = 0; i < ids.length; i += 150) {
    const chunk = ids.slice(i, i + 150).join(",");
    const data = await getJSON(
      `https://itunes.apple.com/lookup?id=${chunk}&country=${country}&entity=software`,
    );
    for (const r of data?.results ?? []) {
      const a = toStoreApp(r);
      if (a) out.push(a);
    }
  }
  return out;
}

export async function searchApps(term: string, country = "us", limit = 25): Promise<StoreApp[]> {
  const t = term.trim();
  if (!t) return [];
  if (/^\d{6,12}$/.test(t)) return lookup([Number(t)], country);
  const idInURL = /id(\d{6,12})/.exec(t);
  if (idInURL) return lookup([Number(idInURL[1])], country);
  const q = new URLSearchParams({
    term: t,
    country,
    entity: "software",
    media: "software",
    limit: String(limit),
  });
  const data = await getJSON(`https://itunes.apple.com/search?${q}`);
  return (data?.results ?? []).map(toStoreApp).filter(Boolean) as StoreApp[];
}

export type ChartRow = {
  rank: number;
  id: number;
  name: string;
  developer: string;
  icon: string;
  genre: string;
};

/** Chart rows for app ids in rank order; ids the lookup doesn't know are left out, ranks unchanged. */
export function rowsFromIds(ids: number[], apps: StoreApp[]): ChartRow[] {
  const byId = new Map(apps.map((a) => [a.id, a]));
  return ids.flatMap((id, i) => {
    const a = byId.get(id);
    return a
      ? [{ rank: i + 1, id, name: a.name, developer: a.developer, icon: a.icon, genre: a.genre }]
      : [];
  });
}

export async function topChart(
  country: string,
  chart: Chart,
  genre = 0,
  limit = 100,
  device: Device = "iphone",
): Promise<ChartRow[]> {
  const g = genre ? `/genre=${genre}` : "";
  const data = await getJSON(
    `https://itunes.apple.com/${country}/rss/${feedName(chart, device)}/limit=${limit}${g}/json`,
  );
  let entries = data?.feed?.entry ?? [];
  if (!Array.isArray(entries)) entries = [entries];
  return entries.map((e: any, i: number) => ({
    rank: i + 1,
    id: Number(e?.id?.attributes?.["im:id"]),
    name: e?.["im:name"]?.label ?? "",
    developer: e?.["im:artist"]?.label ?? "",
    icon: (e?.["im:image"] ?? []).at(-1)?.label ?? "",
    genre: e?.category?.attributes?.label ?? "",
  }));
}

export type Review = {
  id: string;
  rating: number;
  title: string;
  text: string;
  author: string;
  version: string;
  date: string;
};

/** The newest reviews (up to 50 a page, 10 pages) Apple publishes for an app in one country. */
export async function recentReviews(appId: number, country = "us", pages = 2): Promise<Review[]> {
  const out: Review[] = [];
  for (let p = 1; p <= pages; p++) {
    let data: any;
    try {
      data = await getJSON(
        `https://itunes.apple.com/${country}/rss/customerreviews/page=${p}/id=${appId}/sortby=mostrecent/json`,
        1,
      );
    } catch {
      break;
    }
    let entries = data?.feed?.entry ?? [];
    if (!Array.isArray(entries)) entries = [entries];
    const rows = entries.filter((e: any) => e?.["im:rating"]);
    for (const e of rows) {
      out.push({
        id: e?.id?.label ?? "",
        rating: Number(e["im:rating"].label),
        title: e?.title?.label ?? "",
        text: e?.content?.label ?? "",
        author: e?.author?.name?.label ?? "",
        version: e?.["im:version"]?.label ?? "",
        date: e?.updated?.label ?? "",
      });
    }
    if (rows.length < 50) break;
  }
  return out;
}

/** Count of 1–5 star reviews, index 0 = one star. */
export const starSplit = (reviews: { rating: number }[]) => {
  const c = [0, 0, 0, 0, 0];
  for (const r of reviews)
    if (r.rating >= 1 && r.rating <= 5) c[r.rating - 1] = (c[r.rating - 1] ?? 0) + 1;
  return c;
};
