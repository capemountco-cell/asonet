// The two overlay charts: top-chart rank and keyword rank, each for any number of apps (and, for
// chart ranks, any number of countries) drawn on one set of axes.
import { useQueries, useQuery } from "@tanstack/react-query";
import { useEffect, useState } from "react";

import {
  CHART_LABEL,
  chartDepth,
  DEVICE_LABEL,
  genreName,
  type Chart,
  type Device,
} from "@/lib/aso/apple";
import { countryName } from "@/lib/aso/countries";
import { seriesStyle } from "@/lib/aso/format";
import {
  chartHistory,
  checkKeyword,
  keywordHistory,
  keywordTrends,
  ServerError,
  watchApps,
  type Range,
} from "@/lib/aso/server";

import { LineChart, type Series } from "./LineChart";
import { Chip, Segmented } from "./ui";

export type OverlayApp = {
  id: number;
  name: string;
  icon?: string | null | undefined;
  genreId?: number | null | undefined;
};

const RANGES: { value: Range; label: string }[] = [
  { value: "24h", label: "24h" },
  { value: "72h", label: "72h" },
  { value: "7d", label: "7d" },
  { value: "30d", label: "30d" },
  { value: "90d", label: "90d" },
  { value: "1y", label: "1y" },
];

/** Start recording (and back-fill) each app/country once a session, then read its history. */
const watched = new Set<string>();
async function historyFor(
  app: OverlayApp,
  country: string,
  chart: Chart,
  range: Range,
  device: Device,
) {
  const k = `${app.id}:${country}`;
  if (!watched.has(k)) {
    watched.add(k);
    await watchApps([
      { appId: app.id, country, genreId: app.genreId && app.genreId >= 6000 ? app.genreId : 6000 },
    ]).catch(() => watched.delete(k));
  }
  return chartHistory(app.id, country, chart, range, app.genreId, device);
}

export type ChartSettings = { chart: Chart; scope: "overall" | "category"; range: Range };

export function ChartRankOverlay({
  apps,
  countries,
  onRemoveApp,
  onRemoveCountry,
  extra,
  initial,
  onSettingsChange,
}: {
  apps: OverlayApp[];
  countries: string[];
  onRemoveApp?: (id: number) => void;
  onRemoveCountry?: (c: string) => void;
  extra?: React.ReactNode;
  /** Chart, scope and range to open on (a saved view). Remount with a new key to apply again. */
  initial?:
    | {
        chart?: Chart | undefined;
        scope?: ChartSettings["scope"] | undefined;
        range?: Range | undefined;
      }
    | undefined;
  /** Told whenever the chart, scope or range changes, so the page can save them. */
  onSettingsChange?: ((s: ChartSettings) => void) | undefined;
}) {
  const [chart, setChart] = useState<Chart>(initial?.chart ?? "topfree");
  const [scope, setScope] = useState<"overall" | "category">(initial?.scope ?? "overall");
  const [range, setRange] = useState<Range>(initial?.range ?? "7d");
  const [device, setDevice] = useState<Device>("iphone");
  useEffect(() => {
    onSettingsChange?.({ chart, scope, range });
    // eslint-disable-next-line react-hooks/exhaustive-deps -- report changes only
  }, [chart, scope, range]);
  const pairs = apps.flatMap((a) => countries.map((c) => ({ a, c })));
  const results = useQueries({
    queries: pairs.map(({ a, c }) => ({
      queryKey: ["chartHistory", a.id, c, chart, range, device],
      queryFn: () => historyFor(a, c, chart, range, device),
      staleTime: 5 * 60_000,
    })),
  });
  const series: Series[] = pairs.map(({ a, c }, i) => {
    const h = results[i]?.data;
    const st = seriesStyle(i);
    const wantGenre = scope === "overall" ? 0 : (a.genreId ?? -1);
    return {
      id: `${a.id}:${c}`,
      label: [
        apps.length > 1 ? a.name : "",
        countries.length > 1 || apps.length === 1 ? countryName(c) : "",
      ]
        .filter(Boolean)
        .join(" · "),
      ...st,
      points: (h?.points ?? [])
        .filter((p) => p.genreId === wantGenre)
        .map((p) => ({ x: Date.parse(p.t), y: p.latest })),
    };
  });
  const loading = results.some((r) => r.isLoading);
  const hourly = ["24h", "72h", "7d"].includes(range);
  const label =
    scope === "overall"
      ? `${DEVICE_LABEL[device]} · ${CHART_LABEL[chart]} · all apps`
      : `${DEVICE_LABEL[device]} · ${CHART_LABEL[chart]} · ${apps.length === 1 ? genreName(apps[0]?.genreId) : "each app's category"}`;
  return (
    <div className="space-y-4">
      <div className="flex flex-wrap items-center gap-2">
        <Segmented
          label="Chart"
          value={chart}
          onChange={setChart}
          options={(["topfree", "toppaid", "topgrossing"] as Chart[]).map((c) => ({
            value: c,
            label: CHART_LABEL[c],
          }))}
        />
        <Segmented
          label="Device"
          value={device}
          onChange={setDevice}
          options={(["iphone", "ipad"] as Device[]).map((d) => ({
            value: d,
            label: DEVICE_LABEL[d],
          }))}
        />
        <Segmented
          label="Scope"
          value={scope}
          onChange={setScope}
          options={[
            { value: "overall", label: "Overall" },
            { value: "category", label: "Category" },
          ]}
        />
        <Segmented label="Range" value={range} onChange={setRange} options={RANGES} />
      </div>
      <div className="flex flex-wrap items-center gap-2">
        {pairs.map(({ a, c }, i) => (
          <Chip
            key={`${a.id}:${c}`}
            {...seriesStyle(i)}
            icon={apps.length > 1 ? a.icon : undefined}
            label={series[i]?.label || a.name}
            onRemove={
              apps.length > 1 && onRemoveApp && countries.length === 1
                ? () => onRemoveApp(a.id)
                : countries.length > 1 && onRemoveCountry && apps.length === 1
                  ? () => onRemoveCountry(c)
                  : undefined
            }
          />
        ))}
        {extra}
      </div>
      <LineChart
        series={series}
        mode="rank"
        empty={
          loading
            ? "Loading rank history…"
            : "Not in this chart in the period. Ranks are recorded every hour in all 174 countries."
        }
        xFormat={(x) =>
          new Date(x).toLocaleString(
            undefined,
            hourly
              ? { month: "short", day: "numeric", hour: "numeric" }
              : { month: "short", day: "numeric" },
          )
        }
      />
      <p className="text-xs text-muted-foreground">
        {label}. Top {chartDepth(chart)}. Hover the chart to read every line at once.
      </p>
    </div>
  );
}

export function KeywordRankOverlay({
  term,
  country,
  apps,
  onRemoveApp,
  extra,
  showTrends = true,
}: {
  term: string;
  country: string;
  apps: OverlayApp[];
  onRemoveApp?: (id: number) => void;
  extra?: React.ReactNode;
  showTrends?: boolean;
}) {
  const [days, setDays] = useState<"30" | "90" | "365">("90");
  // A check first: it reads today's results if there are none yet and keeps the term on the daily list.
  const check = useQuery({
    queryKey: ["kwCheck", term, country],
    queryFn: () =>
      checkKeyword(
        term,
        country,
        apps.map((a) => a.id),
      ),
    staleTime: 30 * 60_000,
    retry: false,
  });
  const results = useQueries({
    queries: apps.map((a) => ({
      queryKey: ["kwHistory", term, country, a.id, days, check.data?.checkedAt],
      queryFn: () => keywordHistory(term, country, a.id, Number(days)),
      enabled: !check.isLoading,
      staleTime: 5 * 60_000,
    })),
  });
  const trends = useQuery({
    queryKey: ["trends", term, country, days === "365" ? "12m" : "90d"],
    queryFn: () => keywordTrends(term, country, days === "365" ? "12m" : "90d"),
    enabled: showTrends,
    staleTime: 60 * 60_000,
    retry: false,
  });
  const series: Series[] = apps.map((a, i) => ({
    id: String(a.id),
    label: a.name,
    ...seriesStyle(i),
    points: (results[i]?.data?.points ?? []).map((p) => ({ x: Date.parse(p.at), y: p.position })),
  }));
  const backdrop = trends.data?.points.length
    ? {
        label: "Google interest",
        points: trends.data.points.map((p) => ({ x: p.t * 1000, y: p.v })),
      }
    : null;
  return (
    <div className="space-y-4">
      <div className="flex flex-wrap items-center gap-2">
        <Segmented
          label="Range"
          value={days}
          onChange={setDays}
          options={[
            { value: "30", label: "30d" },
            { value: "90", label: "90d" },
            { value: "365", label: "1y" },
          ]}
        />
        {backdrop && (
          <span className="inline-flex items-center gap-2 rounded-full bg-[#0E9384]/10 px-3 py-1.5 text-xs text-[#0E9384]">
            Shaded: Google search interest for “{trends.data?.query ?? `${term} app`}”, 0–100
          </span>
        )}
      </div>
      <div className="flex flex-wrap items-center gap-2">
        {apps.map((a, i) => (
          <Chip
            key={a.id}
            {...seriesStyle(i)}
            icon={a.icon}
            label={a.name}
            onRemove={onRemoveApp && apps.length > 1 ? () => onRemoveApp(a.id) : undefined}
          />
        ))}
        {extra}
      </div>
      <LineChart
        series={series}
        mode="rank"
        backdrop={backdrop}
        empty={
          check.isLoading || results.some((r) => r.isLoading)
            ? "Checking App Store search…"
            : check.error
              ? keywordError(check.error)
              : "No checks yet. Ranks are checked when you add a keyword, then every day."
        }
      />
      <p className="text-xs text-muted-foreground">
        App Store search position for “{term}” in {countryName(country)} (iPhone, top 200). Every
        app's position comes from the same daily check, so any app can be compared.
      </p>
    </div>
  );
}

export function keywordError(e: unknown): string {
  const m = e instanceof ServerError ? e.message : String(e);
  if (m === "no_keys")
    return "Keyword ranks need a SerpApi or SearchApi key on the server. See Sync → Keyword data.";
  if (m === "daily_limit") return "Today's keyword checks are used up. They start again tomorrow.";
  return `Couldn't check this keyword: ${m}`;
}
