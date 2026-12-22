import { useQuery } from "@tanstack/react-query";
import { createFileRoute, Link } from "@tanstack/react-router";
import { ExternalLink, Plus } from "lucide-react";
import { useMemo, useState } from "react";

import { ListingCards } from "@/components/aso/listing";
import { SeoCard } from "@/components/aso/seo";
import { ChartRankOverlay, type OverlayApp } from "@/components/aso/overlays";
import { AppIcon, AppSearch, Card, CountrySelect, Stat } from "@/components/aso/ui";
import { genreName, lookup, recentReviews, starSplit } from "@/lib/aso/apple";
import { countryName, flag } from "@/lib/aso/countries";
import { compact, rankText } from "@/lib/aso/format";
import { chartsWhere, keywordVisibility } from "@/lib/aso/server";
import {
  addCompetitor,
  followApp,
  removeCompetitor,
  setCountry,
  useWorkspace,
} from "@/lib/aso/workspace";

export const Route = createFileRoute("/app/$appId")({
  head: () => ({
    meta: [
      { title: "App · ASO" },
      {
        name: "description",
        content: "Rank history, ratings, keywords and countries for one app.",
      },
    ],
  }),
  component: AppPage,
});

function AppPage() {
  const appId = Number(Route.useParams().appId);
  const ws = useWorkspace();
  const mine = ws.apps.find((a) => a.appId === appId);
  const country = mine?.country ?? "us";
  const [countries, setCountries] = useState<string[] | null>(null);
  const [comparing, setComparing] = useState(false);
  const shown = countries ?? [country];
  const competitorIds = mine?.competitorIds ?? [];

  const info = useQuery({
    queryKey: ["lookup", [appId, ...competitorIds], country],
    queryFn: () => lookup([appId, ...competitorIds], country),
    staleTime: 30 * 60_000,
  });
  const app = info.data?.find((a) => a.id === appId);
  const where = useQuery({
    queryKey: ["where", [appId], app?.genreId],
    queryFn: () => chartsWhere([appId], { [appId]: app?.genreId ?? null }),
    enabled: !!app,
    staleTime: 10 * 60_000,
  });
  const reviews = useQuery({
    queryKey: ["reviews", appId, country],
    queryFn: () => recentReviews(appId, country, 2),
    staleTime: 60 * 60_000,
  });
  const terms = mine?.keywords.map((k) => k.term) ?? [];
  const vis = useQuery({
    queryKey: ["visibility", appId, country, terms],
    queryFn: () => keywordVisibility(appId, country, terms),
    enabled: terms.length > 0,
    staleTime: 10 * 60_000,
  });

  const overlayApps: OverlayApp[] = useMemo(() => {
    const all = [appId, ...competitorIds];
    return all.map((id) => {
      const a = info.data?.find((x) => x.id === id);
      return {
        id,
        name: a?.name ?? (id === appId ? (mine?.name ?? "This app") : `App ${id}`),
        icon: a?.icon,
        genreId: a?.genreId ?? (id === appId ? mine?.genreId : null),
      };
    });
  }, [info.data, appId, competitorIds, mine]);

  if (info.isLoading) return <p className="text-muted-foreground">Loading…</p>;
  if (!app)
    return (
      <p className="text-muted-foreground">
        This app isn't in the {countryName(country)} App Store.
      </p>
    );

  const w = where.data?.apps[appId] ?? {};
  const here = w[country];
  const todayChart = here?.topfree
    ? "Top free"
    : here?.toppaid
      ? "Top paid"
      : here?.topgrossing
        ? "Grossing"
        : null;
  const todayRank = here?.topfree ?? here?.toppaid ?? here?.topgrossing ?? null;
  const rows = Object.entries(w).sort(
    (a, b) => (a[1].topfree ?? a[1].toppaid ?? 999) - (b[1].topfree ?? b[1].toppaid ?? 999),
  );
  const split = starSplit(reviews.data ?? []);
  const anyChecked = vis.data?.keywords.some((k) => k.checked);
  const top10 = vis.data?.keywords.filter((k) => k.position && k.position <= 10).length;

  const csv = () => {
    const lines = [
      [
        "country",
        "top free",
        "top paid",
        "grossing",
        "category free",
        "category paid",
        "category grossing",
      ].join(","),
    ];
    for (const [c, r] of rows)
      lines.push(
        [
          countryName(c),
          r.topfree ?? "",
          r.toppaid ?? "",
          r.topgrossing ?? "",
          r.category?.topfree ?? "",
          r.category?.toppaid ?? "",
          r.category?.topgrossing ?? "",
        ].join(","),
      );
    const url = URL.createObjectURL(new Blob([lines.join("\n")], { type: "text/csv" }));
    Object.assign(document.createElement("a"), {
      href: url,
      download: `${app.name}-countries.csv`,
    }).click();
  };

  return (
    <div className="space-y-6">
      <div className="flex flex-wrap items-center gap-4">
        <AppIcon src={app.icon} name={app.name} size={64} />
        <div className="min-w-0 flex-1 basis-56">
          <h1 className="truncate text-2xl font-semibold">{app.name}</h1>
          <p className="text-sm text-muted-foreground">
            {app.developer} · {app.genre} ·{" "}
            <a
              href={app.url}
              target="_blank"
              rel="noreferrer"
              className="inline-flex items-center gap-1 underline-offset-2 hover:underline"
            >
              App Store <ExternalLink className="size-3" />
            </a>
          </p>
        </div>
        {mine ? (
          <CountrySelect
            className="w-full sm:w-auto"
            value={country}
            onChange={(c) => {
              setCountry(appId, c);
              setCountries(null);
            }}
          />
        ) : (
          <button
            onClick={() => followApp(app, country)}
            className="h-10 rounded-lg bg-primary px-4 text-sm font-medium text-primary-foreground"
          >
            Follow
          </button>
        )}
      </div>

      <div className="grid grid-cols-[repeat(auto-fit,minmax(170px,1fr))] gap-3">
        <Stat
          label={`Rank today ${flag(country)}`}
          value={where.isLoading ? "…" : rankText(todayRank)}
          note={todayChart ?? "Not charting"}
        />
        <Stat
          label="Rating"
          value={app.rating ? `★ ${app.rating.toFixed(2)}` : "–"}
          note={`${compact(app.ratings)} ratings in ${countryName(country)}`}
        />
        <Stat
          label="Charting in"
          value={where.isLoading ? "…" : `${rows.length} of 174`}
          note="countries, overall charts"
        />
        <Stat
          label="Keyword visibility"
          value={vis.data ? (anyChecked ? vis.data.score : "–") : terms.length ? "…" : "–"}
          note={
            terms.length
              ? anyChecked || !vis.data
                ? `${top10 ?? "…"} of ${terms.length} keywords in the top 10`
                : "Waiting for the first keyword check"
              : "Add keywords to measure it"
          }
        />
      </div>

      <Card title="Rank history">
        <ChartRankOverlay
          apps={overlayApps}
          countries={shown}
          onRemoveApp={(id) => removeCompetitor(appId, id)}
          onRemoveCountry={(c) => setCountries(shown.filter((x) => x !== c))}
          extra={
            <>
              <select
                aria-label="Add country"
                value=""
                onChange={(e) =>
                  e.target.value && setCountries([...new Set([...shown, e.target.value])])
                }
                className="h-9 rounded-full border border-dashed bg-background px-3 text-sm"
              >
                <option value="">+ Country</option>
                {rows.map(([c, r]) => (
                  <option key={c} value={c}>
                    {flag(c)} {countryName(c)} {r.topfree ? `#${r.topfree}` : ""}
                  </option>
                ))}
              </select>
              {mine && (
                <button
                  onClick={() => setComparing((v) => !v)}
                  className="inline-flex h-9 items-center gap-1 rounded-full border border-dashed px-3 text-sm"
                >
                  <Plus className="size-3.5" /> Compare app
                </button>
              )}
            </>
          }
        />
        {comparing && mine && (
          <div className="mt-4">
            <AppSearch
              country={country}
              autoFocus
              placeholder="Find an app to draw on the same chart"
              action={(a) => (
                <button
                  onClick={() => {
                    addCompetitor(appId, a.id);
                    setComparing(false);
                  }}
                  disabled={a.id === appId || competitorIds.includes(a.id)}
                  className="h-9 rounded-lg border px-3 text-sm disabled:opacity-40"
                >
                  Add
                </button>
              )}
            />
          </div>
        )}
      </Card>

      <ListingCards appId={appId} country={country} />

      <SeoCard appId={appId} />

      <div className="grid gap-6 lg:grid-cols-2">
        <Card title="Ratings">
          <div className="flex items-start gap-6">
            <div>
              <div className="text-4xl font-semibold">{app.rating?.toFixed(1) ?? "–"}</div>
              <div className="text-sm text-muted-foreground">{compact(app.ratings)} ratings</div>
            </div>
            <div className="flex-1 space-y-1.5">
              {[5, 4, 3, 2, 1].map((s) => {
                const n = split[s - 1] ?? 0,
                  total = split.reduce((a, b) => a + b, 0) || 1;
                return (
                  <div key={s} className="flex items-center gap-2 text-xs">
                    <span className="w-6 text-muted-foreground">{s}★</span>
                    <div className="h-2 flex-1 rounded-full bg-muted">
                      <div
                        className="h-2 rounded-full bg-[#2563EB]"
                        style={{ width: `${(n / total) * 100}%` }}
                      />
                    </div>
                    <span className="w-8 text-right tabular-nums text-muted-foreground">{n}</span>
                  </div>
                );
              })}
              <p className="pt-1 text-xs text-muted-foreground">
                Star split of the {reviews.data?.length ?? "…"} newest reviews in{" "}
                {countryName(country)}.
              </p>
            </div>
          </div>
        </Card>
        <Card
          title="Keywords"
          action={
            <Link to="/keywords" search={{ app: appId }} className="text-sm text-primary">
              Open keywords
            </Link>
          }
        >
          {!terms.length && (
            <p className="text-sm text-muted-foreground">
              No keywords yet. Add the searches you want to rank for on the Keywords page.
            </p>
          )}
          <ul className="divide-y text-sm">
            {(
              vis.data?.keywords ??
              terms.map((t) => ({ term: t, position: null, interest: null, checked: false }))
            )
              .slice(0, 8)
              .map((k) => (
                <li key={k.term} className="flex items-center justify-between py-2">
                  <span>{k.term}</span>
                  <span className="flex gap-4 tabular-nums">
                    <span className="text-xs text-muted-foreground">
                      {k.interest != null ? `interest ${Math.round(k.interest)}` : ""}
                    </span>
                    <span className="w-12 text-right font-medium">
                      {k.checked ? rankText(k.position) : vis.data ? "–" : "…"}
                    </span>
                  </span>
                </li>
              ))}
          </ul>
        </Card>
      </div>

      <Card
        title={`Ranked in ${rows.length} App Stores`}
        action={
          rows.length > 0 && (
            <button onClick={csv} className="h-9 rounded-lg border px-3 text-sm">
              Export CSV
            </button>
          )
        }
      >
        <div className="max-h-[28rem] overflow-auto">
          <table className="w-full text-sm">
            <thead className="sticky top-0 bg-card text-left text-xs text-muted-foreground">
              <tr>
                <th className="py-2 pr-4 font-medium">Country</th>
                <th className="py-2 pr-4 font-medium">Top free</th>
                <th className="py-2 pr-4 font-medium">Top paid</th>
                <th className="py-2 pr-4 font-medium">Grossing</th>
                <th className="py-2 font-medium">{genreName(app.genreId)}</th>
              </tr>
            </thead>
            <tbody className="divide-y tabular-nums">
              {rows.map(([c, r]) => (
                <tr key={c}>
                  <td className="py-2 pr-4">
                    <button
                      onClick={() => setCountries([...new Set([...shown, c])])}
                      className="text-left hover:underline"
                      title="Add to the chart"
                    >
                      {flag(c)} {countryName(c)}
                    </button>
                  </td>
                  <td className="py-2 pr-4">{rankText(r.topfree)}</td>
                  <td className="py-2 pr-4">{rankText(r.toppaid)}</td>
                  <td className="py-2 pr-4">{rankText(r.topgrossing)}</td>
                  <td className="py-2">
                    {rankText(
                      r.category?.topfree ?? r.category?.toppaid ?? r.category?.topgrossing,
                    )}
                  </td>
                </tr>
              ))}
            </tbody>
          </table>
          {!where.isLoading && !rows.length && (
            <p className="py-6 text-center text-sm text-muted-foreground">
              Not in any top chart right now.
            </p>
          )}
        </div>
      </Card>
    </div>
  );
}
