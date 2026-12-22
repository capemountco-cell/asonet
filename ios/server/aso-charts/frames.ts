// Packing for aso_chart_frames: one storefront's charts at one moment (SCOPES: iPhone and iPad, overall,
// every category and the Games sub-categories).
//
// A frame is a list of scopes (chart x category, in SCOPES order), each a list of up to 200
// dictionary keys (aso_chart_apps.k) in rank order. It's written as an Int32Array and gzipped:
//   keyframe: for each scope, its length n, then n keys
//   delta:    for each scope, its length n, then n values, each either
//             zigzag(j - i) >= 0  -> the app at index j of the same scope in the keyframe
//             -k            < 0   -> key k (not in that scope of the keyframe)
// Ranks barely move between frames, so a delta is mostly zeros and small numbers and
// compresses to a fraction of a keyframe.

// iPhone charts first (the original layout), then iPad.
export const CHARTS = ["topfree", "toppaid", "topgrossing"] as const;
export const IPAD_CHARTS = ["topfreeipad", "toppaidipad", "topgrossingipad"] as const;
export const ALL_CHARTS = [...CHARTS, ...IPAD_CHARTS] as const;
export type Chart = (typeof ALL_CHARTS)[number];
// Apple's top-level App Store categories (Games, Business, Education, ...).
export const GENRES = [6000, 6001, 6002, 6003, 6004, 6005, 6006, 6007, 6008, 6009, 6010, 6011, 6012, 6013,
  6014, 6015, 6016, 6017, 6018, 6020, 6021, 6023, 6024, 6026, 6027];
// Games sub-categories: Action, Adventure, Casual, Board, Card, Casino, Dice, Educational, Family, Music,
// Puzzle, Racing, Role Playing, Simulation, Sports, Strategy, Trivia, Word.
export const GAME_GENRES = [7001, 7002, 7003, 7004, 7005, 7006, 7007, 7008, 7009, 7011, 7012, 7013, 7014, 7015, 7016,
  7017, 7018, 7019];
/** Every category recorded in the frames. */
export const CATEGORY_GENRES = [...GENRES, ...GAME_GENRES];
/**
 * Frame layout. Append only: stored frames are read in this order, and older frames simply have
 * fewer scopes (read as empty). The first 78 are the original iPhone layout.
 */
export const SCOPES: Array<{ chart: Chart; genre: number }> = [
  ...CHARTS.flatMap((chart) => [0, ...GENRES].map((genre) => ({ chart, genre }))),
  ...CHARTS.flatMap((chart) => GAME_GENRES.map((genre) => ({ chart, genre }))),
  ...IPAD_CHARTS.flatMap((chart) => [0, ...CATEGORY_GENRES].map((genre) => ({ chart, genre }))),
];
export const scopeIndex = (chart: string, genre: number) =>
  SCOPES.findIndex((s) => s.chart === chart && s.genre === genre);

/** Top Free (iPhone or iPad) is read from the App Store's own chart page, which runs to #200. */
export const isDeepChart = (chart: string) => chart === "topfree" || chart === "topfreeipad";
export const chartPageURL = (country: string, chart: string, genre: number) =>
  `https://apps.apple.com/${country}/charts/${chart.endsWith("ipad") ? "ipad" : "iphone"}/top-free-apps/${genre || 36}`;

/**
 * App ids in rank order from an App Store chart page: the page embeds its data as JSON, with the first
 * entries in full and the rest (to #200) as ids. Empty when the layout isn't recognised.
 */
export function appIdsFromChartPage(html: string): number[] {
  const m = /<script[^>]*id="serialized-server-data"[^>]*>([\s\S]*?)<\/script>/.exec(html);
  if (!m) return [];
  try {
    const segments = JSON.parse(m[1])?.data?.[0]?.data?.segments;
    const seg = Array.isArray(segments) ? segments.find((s: { chart?: string }) => s?.chart === "top-free") : null;
    if (!seg) return [];
    const first = (seg.shelves?.[0]?.items ?? []).map((it: { adamId?: string }) => Number(it?.adamId));
    const rest = (seg.nextPage?.remainingContent ?? []).map((r: { id?: string }) => Number(r?.id));
    const ids = [...first, ...rest].filter((n) => Number.isSafeInteger(n) && n > 0);
    return [...new Set(ids)].slice(0, 200);
  } catch {
    return [];
  }
}

export type Frame = number[][];

/**
 * App ids from an Apple RSS feed, in chart order. A feed is ~400 KB of JSON; scanning the text for
 * each entry's id attribute (the one followed by im:bundleId, unlike a category's im:id) costs a
 * fraction of the CPU of parsing it, which keeps a 78-chart pass inside the edge function's limits.
 */
export function appIdsFromFeed(text: string): number[] {
  const ids: number[] = [];
  for (const m of text.matchAll(/"im:id"\s*:\s*"(\d+)"\s*,\s*"im:bundleId"/g)) ids.push(Number(m[1]));
  if (ids.length || !text.includes('"entry"')) return ids;
  // Unexpected layout: fall back to parsing.
  let entries = JSON.parse(text)?.feed?.entry ?? [];
  if (!Array.isArray(entries)) entries = [entries];
  return entries
    .map((e: { id?: { attributes?: Record<string, string> } }) => Number(e?.id?.attributes?.["im:id"]))
    .filter((n: number) => Number.isFinite(n) && n > 0);
}

const zig = (n: number) => (n >= 0 ? n * 2 : -n * 2 - 1);
const unzig = (z: number) => (z % 2 === 0 ? z / 2 : -(z + 1) / 2);

export function encodeKeyframe(frame: Frame): Int32Array {
  const out: number[] = [];
  for (const scope of frame) out.push(scope.length, ...scope);
  return Int32Array.from(out);
}

export function encodeDelta(frame: Frame, base: Frame): Int32Array {
  const out: number[] = [];
  frame.forEach((scope, s) => {
    const where = new Map<number, number>();
    (base[s] ?? []).forEach((k, j) => where.set(k, j));
    out.push(scope.length);
    scope.forEach((k, i) => {
      const j = where.get(k);
      out.push(j === undefined ? -k : zig(j - i));
    });
  });
  return Int32Array.from(out);
}

export function decode(values: Int32Array, base: Frame | null): Frame {
  const frame: Frame = [];
  let p = 0;
  for (let s = 0; s < SCOPES.length && p < values.length; s++) {
    const n = values[p++];
    const scope: number[] = [];
    for (let i = 0; i < n; i++) {
      const v = values[p++];
      if (!base) scope.push(v);
      else scope.push(v < 0 ? -v : base[s][i + unzig(v)]);
    }
    frame.push(scope);
  }
  while (frame.length < SCOPES.length) frame.push([]);
  return frame;
}

export const sameFrame = (a: Frame, b: Frame) =>
  a.length === b.length && a.every((s, i) => s.length === b[i].length && s.every((k, j) => k === b[i][j]));

async function pipe(bytes: Uint8Array, stream: CompressionStream | DecompressionStream): Promise<Uint8Array> {
  const out = new Response(new Blob([bytes]).stream().pipeThrough(stream));
  return new Uint8Array(await out.arrayBuffer());
}

export async function pack(values: Int32Array): Promise<Uint8Array> {
  return pipe(new Uint8Array(values.buffer, values.byteOffset, values.byteLength), new CompressionStream("gzip"));
}

export async function unpack(bytes: Uint8Array): Promise<Int32Array> {
  const raw = await pipe(bytes, new DecompressionStream("gzip"));
  return new Int32Array(raw.buffer, raw.byteOffset, raw.byteLength / 4);
}

/** PostgREST sends and takes bytea as "\x" + hex. */
export const toHex = (b: Uint8Array) => "\\x" + Array.from(b, (x) => x.toString(16).padStart(2, "0")).join("");
export function fromHex(s: string): Uint8Array {
  const h = s.startsWith("\\x") ? s.slice(2) : s;
  const out = new Uint8Array(h.length / 2);
  for (let i = 0; i < out.length; i++) out[i] = parseInt(h.substr(i * 2, 2), 16);
  return out;
}

/**
 * Rank rows for one app from a run of frames. Frames are only stored when the charts change, so
 * inside the hourly window (`hourlySince`) each frame stands for every hour until the next one;
 * older frames are one point each.
 */
export function ranksFrom(
  frames: Array<{ at: number; ids: number[][] }>,
  app: number,
  genres: number[],
  hourlySince: number,
  until: number,
): Array<{ chart: Chart; genre_id: number; rank: number; captured_at: string }> {
  const H = 3_600_000;
  const rows: Array<{ chart: Chart; genre_id: number; rank: number; captured_at: string }> = [];
  frames.forEach((f, n) => {
    const end = Math.min(frames[n + 1]?.at ?? until, until);
    const times = [f.at];
    if (f.at >= hourlySince) for (let t = Math.floor(f.at / H) * H + H; t < end; t += H) times.push(t);
    for (const genre of genres) for (const chart of ALL_CHARTS) {
      const s = scopeIndex(chart, genre);
      if (s < 0) continue;
      const i = f.ids[s]?.indexOf(app) ?? -1;
      if (i < 0) continue;
      for (const t of times) rows.push({ chart, genre_id: genre, rank: i + 1, captured_at: new Date(t).toISOString() });
    }
  });
  return rows;
}
