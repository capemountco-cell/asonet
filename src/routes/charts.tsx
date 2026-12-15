import { useQuery } from "@tanstack/react-query";
import { createFileRoute, Link } from "@tanstack/react-router";
import { useState } from "react";

import { AppIcon, CountrySelect, Segmented } from "@/components/aso/ui";
import {
  CHART_LABEL,
  DEVICE_LABEL,
  GAME_GENRES,
  GAMES,
  GENRES,
  lookup,
  rowsFromIds,
  topChart,
  type Chart,
  type ChartRow,
  type Device,
} from "@/lib/aso/apple";
import { recordedChart } from "@/lib/aso/server";
import { followApp, useWorkspace } from "@/lib/aso/workspace";

export const Route = createFileRoute("/charts")({
  head: () => ({
    meta: [
      { title: "Top charts · ASO" },
      {
        name: "description",
        content: "Today's App Store top charts for iPhone and iPad in any country and category.",
      },
    ],
  }),
  component: Charts,
});

/**
 * The recorded chart (to #200 for Top Free, read by the server every hour, categories daily),
 * falling back to Apple's own feed (to #100) when the server has no list.
 */
async function loadChart(
  country: string,
  chart: Chart,
  genre: number,
  device: Device,
): Promise<{ rows: ChartRow[]; at: string | null }> {
  try {
    const rec = await recordedChart(country, chart, genre, device);
    if (rec.ids.length >= 50) {
      const rows = rowsFromIds(rec.ids, await lookup(rec.ids, country));
      if (rows.length) return { rows, at: rec.at };
    }
  } catch {
    // Fall through to Apple's feed.
  }
  return { rows: await topChart(country, chart, genre, 100, device), at: null };
}

const ago = (t: string) => {
  const m = Math.max(0, Math.round((Date.now() - Date.parse(t)) / 60_000));
  if (m < 60) return `${m} min ago`;
  const h = Math.round(m / 60);
  return h < 48 ? `${h} h ago` : `${Math.round(h / 24)} days ago`;
};

function Charts() {
  const ws = useWorkspace();
  const [country, setCountry] = useState("us");
  const [chart, setChart] = useState<Chart>("topfree");
  const [device, setDevice] = useState<Device>("iphone");
  const [category, setCategory] = useState(0);
  const [sub, setSub] = useState(0);
  const genre = category === GAMES && sub ? sub : category;
  const q = useQuery({
    queryKey: ["topChart", country, chart, genre, device],
    queryFn: () => loadChart(country, chart, genre, device),
    staleTime: 15 * 60_000,
  });
  const rows = q.data?.rows;
  const mine = new Set(ws.apps.map((a) => a.appId));
  return (
    <div className="space-y-6">
      <div className="flex flex-wrap items-center justify-between gap-3">
        <div>
          <h1 className="text-2xl font-semibold">Top charts</h1>
          {q.data?.at && (
            <p className="text-sm text-muted-foreground">
              {DEVICE_LABEL[device]} · top {rows?.at(-1)?.rank} · updated {ago(q.data.at)}
            </p>
          )}
        </div>
        <div className="flex flex-wrap gap-2">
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
            label="Chart"
            value={chart}
            onChange={setChart}
            options={(["topfree", "toppaid", "topgrossing"] as Chart[]).map((c) => ({
              value: c,
              label: CHART_LABEL[c],
            }))}
          />
          <select
            aria-label="Category"
            value={category}
            onChange={(e) => {
              setCategory(Number(e.target.value));
              setSub(0);
            }}
            className="h-10 rounded-lg border bg-background px-3 text-sm"
          >
            <option value={0}>All categories</option>
            {GENRES.map((g) => (
              <option key={g.id} value={g.id}>
                {g.name}
              </option>
            ))}
          </select>
          {category === GAMES && (
            <select
              aria-label="Game type"
              value={sub}
              onChange={(e) => setSub(Number(e.target.value))}
              className="h-10 rounded-lg border bg-background px-3 text-sm"
            >
              <option value={0}>All games</option>
              {GAME_GENRES.map((g) => (
                <option key={g.id} value={g.id}>
                  {g.name}
                </option>
              ))}
            </select>
          )}
          <CountrySelect value={country} onChange={setCountry} />
        </div>
      </div>
      {q.isLoading && <p className="text-muted-foreground">Loading…</p>}
      {q.isError && (
        <p className="text-destructive">The App Store didn't answer. Try again in a moment.</p>
      )}
      <ol className="divide-y overflow-hidden rounded-xl border bg-card">
        {rows?.map((r) => (
          <li key={r.id} className="flex items-center gap-3 px-4 py-2.5">
            <span className="w-8 text-right text-sm font-semibold tabular-nums text-muted-foreground">
              {r.rank}
            </span>
            <AppIcon src={r.icon} name={r.name} size={40} />
            <Link to="/app/$appId" params={{ appId: String(r.id) }} className="min-w-0 flex-1">
              <div className="truncate text-sm font-medium">{r.name}</div>
              <div className="truncate text-xs text-muted-foreground">
                {r.developer} · {r.genre}
              </div>
            </Link>
            <Link
              to="/compare"
              search={{ apps: String(r.id), country }}
              className="hidden h-9 items-center rounded-lg px-3 text-sm text-muted-foreground hover:bg-muted sm:inline-flex"
            >
              Compare
            </Link>
            <button
              disabled={mine.has(r.id)}
              onClick={() =>
                followApp(
                  {
                    id: r.id,
                    name: r.name,
                    developer: r.developer,
                    icon: r.icon,
                    genreId: category || null,
                  },
                  country,
                )
              }
              className="h-9 rounded-lg border px-3 text-sm disabled:opacity-40"
            >
              {mine.has(r.id) ? "Following" : "Follow"}
            </button>
          </li>
        ))}
      </ol>
      {rows && rows.length > 0 && (
        <p className="text-center text-xs text-muted-foreground">
          That's the top {rows.at(-1)?.rank}.
        </p>
      )}
    </div>
  );
}
