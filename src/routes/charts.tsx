import { useQuery } from "@tanstack/react-query";
import { createFileRoute, Link } from "@tanstack/react-router";
import { useState } from "react";

import { AppIcon, CountrySelect, Segmented } from "@/components/aso/ui";
import { CHART_LABEL, GENRES, topChart, type Chart } from "@/lib/aso/apple";
import { followApp, useWorkspace } from "@/lib/aso/workspace";

export const Route = createFileRoute("/charts")({
  head: () => ({
    meta: [
      { title: "Top charts · ASO" },
      { name: "description", content: "Today's App Store top charts in any country and category." },
    ],
  }),
  component: Charts,
});

function Charts() {
  const ws = useWorkspace();
  const [country, setCountry] = useState("us");
  const [chart, setChart] = useState<Chart>("topfree");
  const [genre, setGenre] = useState(0);
  const q = useQuery({
    queryKey: ["topChart", country, chart, genre],
    queryFn: () => topChart(country, chart, genre, 100),
    staleTime: 15 * 60_000,
  });
  const mine = new Set(ws.apps.map((a) => a.appId));
  return (
    <div className="space-y-6">
      <div className="flex flex-wrap items-center justify-between gap-3">
        <h1 className="text-2xl font-semibold">Top charts</h1>
        <div className="flex flex-wrap gap-2">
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
            value={genre}
            onChange={(e) => setGenre(Number(e.target.value))}
            className="h-10 rounded-lg border bg-background px-3 text-sm"
          >
            <option value={0}>All categories</option>
            {GENRES.map((g) => (
              <option key={g.id} value={g.id}>
                {g.name}
              </option>
            ))}
          </select>
          <CountrySelect value={country} onChange={setCountry} />
        </div>
      </div>
      {q.isLoading && <p className="text-muted-foreground">Loading…</p>}
      {q.isError && (
        <p className="text-destructive">The App Store didn't answer. Try again in a moment.</p>
      )}
      <ol className="divide-y overflow-hidden rounded-xl border bg-card">
        {q.data?.map((r) => (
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
                    genreId: genre || null,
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
    </div>
  );
}
