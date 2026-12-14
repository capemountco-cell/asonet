import { useQuery } from "@tanstack/react-query";
import { createFileRoute, useNavigate } from "@tanstack/react-router";
import { Plus } from "lucide-react";
import { useState } from "react";

import { ChartRankOverlay, KeywordRankOverlay, type OverlayApp } from "@/components/aso/overlays";
import { AppIcon, AppSearch, Card, CountrySelect, Segmented } from "@/components/aso/ui";
import { lookup } from "@/lib/aso/apple";
import { normTerm, useWorkspace } from "@/lib/aso/workspace";

type Search = {
  apps?: string | undefined;
  metric?: "charts" | "keyword" | undefined;
  term?: string | undefined;
  country?: string | undefined;
  countries?: string | undefined;
};

export const Route = createFileRoute("/compare")({
  validateSearch: (r: Record<string, unknown>): Search => {
    const s = r as {
      apps?: unknown;
      metric?: unknown;
      term?: unknown;
      country?: unknown;
      countries?: unknown;
    };
    return {
      apps: typeof s.apps === "string" || typeof s.apps === "number" ? String(s.apps) : undefined,
      metric: s.metric === "keyword" ? "keyword" : s.metric === "charts" ? "charts" : undefined,
      term: typeof s.term === "string" ? s.term : undefined,
      country:
        typeof s.country === "string" && /^[a-z]{2}$/.test(s.country) ? s.country : undefined,
      countries: typeof s.countries === "string" ? s.countries : undefined,
    };
  },
  head: () => ({
    meta: [
      { title: "Compare · ASO" },
      {
        name: "description",
        content: "Overlay any number of apps on one chart: top-chart rank and keyword rank.",
      },
    ],
  }),
  component: Compare,
});

function Compare() {
  const s = Route.useSearch();
  const nav = useNavigate({ from: "/compare" });
  const ws = useWorkspace();
  const set = (p: Partial<Search>) => nav({ search: (old) => ({ ...old, ...p }), replace: true });
  const ids = (s.apps ?? "")
    .split(",")
    .map(Number)
    .filter((n) => Number.isInteger(n) && n > 0);
  const country = s.country ?? "us";
  const countries = (s.countries ?? country).split(",").filter((c) => /^[a-z]{2}$/.test(c));
  const metric = s.metric ?? "charts";
  const [termDraft, setTermDraft] = useState(s.term ?? "");
  const info = useQuery({
    queryKey: ["lookup", ids, country],
    queryFn: () => lookup(ids, country),
    enabled: ids.length > 0,
    staleTime: 30 * 60_000,
  });
  const apps: OverlayApp[] = ids.map((id) => {
    const a = info.data?.find((x) => x.id === id);
    const w = ws.apps.find((x) => x.appId === id);
    return {
      id,
      name: a?.name ?? w?.name ?? `App ${id}`,
      icon: a?.icon ?? w?.iconURL,
      genreId: a?.genreId ?? w?.genreId,
    };
  });
  const setApps = (next: number[]) => set({ apps: next.join(",") || undefined });
  const add = (id: number) => !ids.includes(id) && setApps([...ids, id]);
  const remove = (id: number) => setApps(ids.filter((x) => x !== id));
  const suggestions = [...new Set(ws.apps.flatMap((a) => [a.appId, ...a.competitorIds]))].filter(
    (id) => !ids.includes(id),
  );

  return (
    <div className="space-y-6">
      <div className="flex flex-wrap items-end justify-between gap-3">
        <div>
          <h1 className="text-2xl font-semibold">Compare</h1>
          <p className="text-sm text-muted-foreground">
            Put as many apps as you like on one chart.
          </p>
        </div>
        <div className="flex flex-wrap items-center gap-2">
          <Segmented
            label="Measure"
            value={metric}
            onChange={(m) => set({ metric: m })}
            options={[
              { value: "charts", label: "Top charts" },
              { value: "keyword", label: "Keyword rank" },
            ]}
          />
          <CountrySelect
            value={country}
            onChange={(c) => set({ country: c, countries: undefined })}
          />
        </div>
      </div>

      <Card title="Apps">
        <AppSearch
          country={country}
          placeholder="Add any app: search or paste an App Store link"
          action={(a) => (
            <button
              onClick={() => add(a.id)}
              disabled={ids.includes(a.id)}
              className="h-9 rounded-lg border px-3 text-sm disabled:opacity-40"
            >
              {ids.includes(a.id) ? "Added" : "Add"}
            </button>
          )}
        />
        {suggestions.length > 0 && (
          <div className="mt-3 flex flex-wrap gap-2">
            {suggestions.slice(0, 12).map((id) => {
              const w = ws.apps.find((x) => x.appId === id);
              return (
                <button
                  key={id}
                  onClick={() => add(id)}
                  className="inline-flex min-h-9 items-center gap-2 rounded-full border border-dashed px-3 text-sm hover:bg-muted"
                >
                  <Plus className="size-3.5" />
                  {w && <AppIcon src={w.iconURL} name={w.name} size={18} />}
                  {w?.name ?? `App ${id}`}
                </button>
              );
            })}
          </div>
        )}
      </Card>

      {ids.length === 0 ? (
        <p className="rounded-xl border border-dashed p-10 text-center text-sm text-muted-foreground">
          Add two or more apps to see them side by side.
        </p>
      ) : metric === "charts" ? (
        <Card title="Top-chart rank">
          <ChartRankOverlay
            apps={apps}
            countries={countries}
            onRemoveApp={remove}
            onRemoveCountry={(c) => set({ countries: countries.filter((x) => x !== c).join(",") })}
            extra={
              <select
                aria-label="Add country"
                value=""
                onChange={(e) =>
                  e.target.value &&
                  set({ countries: [...new Set([...countries, e.target.value])].join(",") })
                }
                className="h-9 rounded-full border border-dashed bg-background px-3 text-sm"
              >
                <option value="">+ Country</option>
                {[
                  "us",
                  "gb",
                  "ca",
                  "au",
                  "de",
                  "fr",
                  "jp",
                  "br",
                  "in",
                  "mx",
                  "es",
                  "it",
                  "kr",
                  "nl",
                  "se",
                ].map((c) => (
                  <option key={c} value={c}>
                    {c.toUpperCase()}
                  </option>
                ))}
              </select>
            }
          />
        </Card>
      ) : (
        <Card
          title="Keyword rank"
          action={
            <form
              className="flex gap-2"
              onSubmit={(e) => {
                e.preventDefault();
                set({ term: normTerm(termDraft) || undefined });
              }}
            >
              <input
                value={termDraft}
                onChange={(e) => setTermDraft(e.target.value)}
                placeholder="Keyword, e.g. photo editor"
                className="h-10 w-56 rounded-lg border px-3 text-sm"
              />
              <button className="h-10 rounded-lg bg-primary px-4 text-sm font-medium text-primary-foreground">
                Show
              </button>
            </form>
          }
        >
          {s.term ? (
            <KeywordRankOverlay term={s.term} country={country} apps={apps} onRemoveApp={remove} />
          ) : (
            <p className="text-sm text-muted-foreground">
              Type a keyword to compare where each app shows up in App Store search.
            </p>
          )}
        </Card>
      )}
    </div>
  );
}
