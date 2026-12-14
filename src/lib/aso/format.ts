export const SERIES_COLORS = [
  "#2563EB",
  "#E8711A",
  "#0E9384",
  "#8B5CF6",
  "#DB2777",
  "#65A30D",
  "#A16207",
  "#0891B2",
  "#DC2626",
  "#475569",
];
/** Colour and dash for the n-th series: ten colours, then the same colours dashed. */
export const seriesStyle = (n: number) => ({
  color: SERIES_COLORS[n % SERIES_COLORS.length] ?? "#2563EB",
  dash: n >= SERIES_COLORS.length ? "6 4" : undefined,
});

export const compact = (n: number | null | undefined) =>
  n == null
    ? "–"
    : Intl.NumberFormat("en", { notation: "compact", maximumFractionDigits: 1 }).format(n);
export const rankText = (n: number | null | undefined) => (n == null ? "–" : `#${n}`);
export const ago = (iso: string | null | undefined) => {
  if (!iso) return "never";
  const s = (Date.now() - Date.parse(iso)) / 1000;
  if (s < 90) return "just now";
  if (s < 5400) return `${Math.round(s / 60)} min ago`;
  if (s < 129600) return `${Math.round(s / 3600)} h ago`;
  return `${Math.round(s / 86400)} days ago`;
};
/** Rank change: positive = moved up (a smaller number). */
export const rankDelta = (before: number | null | undefined, now: number | null | undefined) =>
  before == null || now == null ? null : before - now;
