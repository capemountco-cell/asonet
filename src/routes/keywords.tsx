import { useQueries, useQuery } from "@tanstack/react-query";
import { createFileRoute, Link, useNavigate } from "@tanstack/react-router";
import { Trash2 } from "lucide-react";
import { useEffect, useState } from "react";

import { LineChart } from "@/components/aso/LineChart";
import { KeywordRankOverlay, keywordError, type OverlayApp } from "@/components/aso/overlays";
import { AppIcon, Card, Stat } from "@/components/aso/ui";
import { lookup } from "@/lib/aso/apple";
import { countryName, flag } from "@/lib/aso/countries";
import { ago, rankDelta, rankText } from "@/lib/aso/format";
import { checkKeyword, keywordStatus, keywordTrends, keywordVisibility } from "@/lib/aso/server";
import { addKeywords, recordPosition, removeKeyword, useWorkspace } from "@/lib/aso/workspace";

export const Route = createFileRoute("/keywords")({
  validateSearch: (
    r: Record<string, unknown>,
  ): { app?: number | undefined; term?: string | undefined } => {
    const s = r as { app?: unknown; term?: unknown };
    return {
      app: Number.isInteger(Number(s.app)) && Number(s.app) > 0 ? Number(s.app) : undefined,
      term: typeof s.term === "string" ? s.term : undefined,
    };
  },
  head: () => ({
    meta: [
      { title: "Keywords · ASO" },
      {
        name: "description",
        content: "App Store search ranks, Google search interest and keyword visibility.",
      },
    ],
  }),
  component: Keywords,
});

function Keywords() {
  const s = Route.useSearch();
  const nav = useNavigate({ from: "/keywords" });
  const ws = useWorkspace();
  const app = ws.apps.find((a) => a.appId === s.app) ?? ws.apps[0];
  const [draft, setDraft] = useState("");
  const status = useQuery({
    queryKey: ["kwStatus"],
    queryFn: keywordStatus,
    staleTime: 5 * 60_000,
  });
  const terms = app?.keywords.map((k) => k.term) ?? [];
  const country = app?.country ?? "us";
  const others = app?.competitorIds ?? [];
  const checks = useQueries({
    queries: terms.map((t) => ({
      queryKey: ["kwCheck", t, country],
      queryFn: () => checkKeyword(t, country, [app!.appId, ...others]),
      enabled: !!app,
      staleTime: 30 * 60_000,
      retry: false,
    })),
  });
  const trends = useQueries({
    queries: terms.map((t) => ({
      queryKey: ["trends", t, country, "90d"],
      queryFn: () => keywordTrends(t, country, "90d"),
      staleTime: 60 * 60_000,
      retry: false,
    })),
  });
  const checkedAll = checks.every((c) => !c.isLoading) && trends.every((c) => !c.isLoading);
  const vis = useQuery({
    queryKey: ["visibility", app?.appId, country, terms, checkedAll],
    queryFn: () => keywordVisibility(app!.appId, country, terms, 90),
    enabled: !!app && terms.length > 0 && checkedAll,
  });
  const compInfo = useQuery({
    queryKey: ["lookup", others, country],
    queryFn: () => lookup(others, country),
    enabled: others.length > 0,
  });

  // Keep the newest position on the device too (and in the phone's backup).
  const stamp = checks.map((c) => c.data?.checkedAt ?? "").join("|");
  useEffect(() => {
    if (!app) return;
    checks.forEach((c, i) => {
      if (!c.data) return;
      const comp = Object.fromEntries(
        Object.entries(c.data.positions).filter(([id, p]) => Number(id) !== app.appId && p != null),
      ) as Record<string, number>;
      recordPosition(app.appId, terms[i]!, c.data.positions[app.appId] ?? null, comp);
    });
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [stamp]);

  if (!app) {
    return (
      <div className="rounded-xl border border-dashed p-10 text-center text-sm text-muted-foreground">
        Follow an app first on{" "}
        <Link to="/" className="text-primary">
          My apps
        </Link>
        , then add the searches you want it to rank for.
      </div>
    );
  }

  const selected = s.term && terms.includes(s.term) ? s.term : terms[0];
  const overlay: OverlayApp[] = [
    { id: app.appId, name: app.name, icon: app.iconURL },
    ...others.map((id) => {
      const a = compInfo.data?.find((x) => x.id === id);
      return { id, name: a?.name ?? `App ${id}`, icon: a?.icon };
    }),
  ];
  const noKeys = status.data && !status.data.serpapi && !status.data.searchapi;
  const top10 = checks.filter((c) => (c.data?.positions[app.appId] ?? 999) <= 10).length;

  return (
    <div className="space-y-6">
      <div className="flex flex-wrap items-center justify-between gap-3">
        <div>
          <h1 className="text-2xl font-semibold">Keywords</h1>
          <p className="text-sm text-muted-foreground">
            App Store search rank (iPhone) in {flag(country)} {countryName(country)}, with Google
            search interest.
          </p>
        </div>
        <select
          aria-label="App"
          value={app.appId}
          onChange={(e) => nav({ search: { app: Number(e.target.value) } })}
          className="h-10 rounded-lg border bg-background px-3 text-sm"
        >
          {ws.apps.map((a) => (
            <option key={a.appId} value={a.appId}>
              {a.name}
            </option>
          ))}
        </select>
      </div>

      {noKeys && (
        <div className="rounded-xl border border-amber-300 bg-amber-50 p-4 text-sm text-amber-900">
          Keyword ranks and Google Trends come from SerpApi (with SearchApi as backup). Add a key as
          the Supabase secret SERPAPI_API_KEY or SEARCHAPI_API_KEY and they start working here, on
          iPhone and on Mac.
        </div>
      )}

      <div className="grid grid-cols-[repeat(auto-fit,minmax(170px,1fr))] gap-3">
        <Stat
          label="Visibility"
          value={
            checks.some((c) => c.data)
              ? (vis.data?.score ?? "…")
              : checks.some((c) => c.isLoading)
                ? "…"
                : "–"
          }
          note="100 = #1 for every keyword"
        />
        <Stat
          label="In the top 10"
          value={checks.some((c) => c.data) ? `${top10} of ${terms.length}` : "–"}
          note="keywords"
        />
        <Stat
          label="Last checked"
          value={
            <span className="text-lg">
              {ago(
                checks
                  .map((c) => c.data?.checkedAt)
                  .filter(Boolean)
                  .sort()
                  .at(-1),
              )}
            </span>
          }
          note="Checked again every day"
        />
      </div>

      <Card title="Add keywords">
        <form
          className="flex flex-wrap gap-2"
          onSubmit={(e) => {
            e.preventDefault();
            addKeywords(app.appId, draft);
            setDraft("");
          }}
        >
          <input
            value={draft}
            onChange={(e) => setDraft(e.target.value)}
            placeholder="photo editor, collage maker, …"
            className="h-11 min-w-0 flex-1 rounded-lg border px-3 text-sm"
          />
          <button className="h-11 rounded-lg bg-primary px-5 text-sm font-medium text-primary-foreground">
            Add
          </button>
        </form>
        <p className="mt-2 text-xs text-muted-foreground">
          Separate several with commas. Each one is checked now, then every day.
        </p>
      </Card>

      {terms.length > 0 && (
        <div className="overflow-hidden rounded-xl border bg-card">
          <table className="w-full text-sm">
            <thead className="bg-muted/50 text-left text-xs text-muted-foreground">
              <tr>
                <th className="px-4 py-3 font-medium">Keyword</th>
                <th className="px-4 py-3 font-medium">Rank</th>
                <th className="hidden px-4 py-3 font-medium sm:table-cell">Change</th>
                <th className="px-4 py-3 font-medium">Google interest</th>
                <th className="hidden px-4 py-3 font-medium md:table-cell">#1 in search</th>
                <th className="w-12" />
              </tr>
            </thead>
            <tbody className="divide-y">
              {terms.map((t, i) => {
                const c = checks[i]!;
                const tr = trends[i]!;
                const pos = c.data?.positions[app.appId] ?? null;
                const snaps = app.keywords[i]?.snapshots ?? [];
                const weekAgo = snaps
                  .filter((x) => Date.parse(x.date) < Date.now() - 6.5 * 864e5)
                  .at(-1)?.position;
                const d = rankDelta(weekAgo, pos);
                const pts = tr.data?.points ?? [];
                return (
                  <tr
                    key={t}
                    onClick={() => nav({ search: { app: app.appId, term: t } })}
                    className={`cursor-pointer hover:bg-muted/30 ${t === selected ? "bg-muted/40" : ""}`}
                  >
                    <td className="px-4 py-3 font-medium">{t}</td>
                    <td className="px-4 py-3 tabular-nums">
                      {c.isLoading ? (
                        "…"
                      ) : c.error ? (
                        <span className="text-xs text-muted-foreground">–</span>
                      ) : pos ? (
                        rankText(pos)
                      ) : (
                        <span className="text-muted-foreground">200+</span>
                      )}
                    </td>
                    <td className="hidden px-4 py-3 tabular-nums sm:table-cell">
                      {d == null ? (
                        <span className="text-muted-foreground">–</span>
                      ) : d > 0 ? (
                        <span className="text-emerald-700">▲ {d}</span>
                      ) : d < 0 ? (
                        <span className="text-red-700">▼ {-d}</span>
                      ) : (
                        "="
                      )}
                    </td>
                    <td className="px-4 py-3">
                      {pts.length ? (
                        <span className="flex items-center gap-2">
                          <Spark points={pts.map((p) => p.v)} />
                          <span className="tabular-nums">{Math.round(tr.data!.interest ?? 0)}</span>
                        </span>
                      ) : (
                        <span className="text-muted-foreground">{tr.isLoading ? "…" : "–"}</span>
                      )}
                    </td>
                    <td className="hidden px-4 py-3 md:table-cell">
                      {c.data?.top[0] ? (
                        <span className="flex items-center gap-2">
                          <AppIcon src={c.data.top[0].icon} name={c.data.top[0].title} size={22} />
                          <span className="max-w-48 truncate">{c.data.top[0].title}</span>
                        </span>
                      ) : (
                        "–"
                      )}
                    </td>
                    <td className="px-2">
                      <button
                        aria-label={`Remove ${t}`}
                        onClick={(e) => {
                          e.stopPropagation();
                          removeKeyword(app.appId, t);
                        }}
                        className="flex size-10 items-center justify-center rounded-lg text-muted-foreground hover:bg-muted hover:text-destructive"
                      >
                        <Trash2 className="size-4" />
                      </button>
                    </td>
                  </tr>
                );
              })}
            </tbody>
          </table>
          {checks.find((c) => c.error) && (
            <p className="border-t px-4 py-3 text-xs text-muted-foreground">
              {keywordError(checks.find((c) => c.error)!.error)}
            </p>
          )}
        </div>
      )}

      {selected && (
        <Card title={`“${selected}”`}>
          <KeywordRankOverlay term={selected} country={country} apps={overlay} />
        </Card>
      )}

      {vis.data && vis.data.series.length > 1 && (
        <Card title="Visibility over time">
          <LineChart
            mode="linear"
            yMax={100}
            height={200}
            series={[
              {
                id: "v",
                label: "Visibility",
                color: "#2563EB",
                points: vis.data.series.map((p) => ({ x: Date.parse(p.day), y: p.score })),
              },
            ]}
          />
        </Card>
      )}
    </div>
  );
}

function Spark({ points }: { points: number[] }) {
  if (points.length < 2) return null;
  const w = 64,
    h = 20;
  const d = points
    .map(
      (v, i) =>
        `${i ? "L" : "M"}${((i / (points.length - 1)) * w).toFixed(1)},${(h - (v / 100) * h).toFixed(1)}`,
    )
    .join("");
  return (
    <svg width={w} height={h} aria-hidden>
      <path d={d} fill="none" stroke="#0E9384" strokeWidth={1.5} />
    </svg>
  );
}
