import { useQuery } from "@tanstack/react-query";
import { createFileRoute, Link } from "@tanstack/react-router";
import { Check, Plus, Trash2 } from "lucide-react";
import { useState } from "react";

import { AppIcon, AppSearch, Card, CountrySelect } from "@/components/aso/ui";
import { lookup } from "@/lib/aso/apple";
import { flag } from "@/lib/aso/countries";
import { compact, rankText } from "@/lib/aso/format";
import { chartsWhere } from "@/lib/aso/server";
import { followApp, unfollowApp, useWorkspace } from "@/lib/aso/workspace";

export const Route = createFileRoute("/")({
  head: () => ({
    meta: [
      { title: "My apps · ASO" },
      {
        name: "description",
        content: "Track App Store ranks, keywords and ratings for your apps.",
      },
    ],
  }),
  component: MyApps,
});

function MyApps() {
  const ws = useWorkspace();
  const [adding, setAdding] = useState(false);
  const [country, setCountry] = useState("us");
  const ids = ws.apps.map((a) => a.appId);
  const info = useQuery({
    queryKey: ["lookup", ids],
    queryFn: () => lookup(ids),
    enabled: ids.length > 0,
    staleTime: 30 * 60_000,
  });
  const where = useQuery({
    queryKey: ["where", ids],
    queryFn: () =>
      chartsWhere(
        ids.slice(0, 12),
        Object.fromEntries(ws.apps.map((a) => [a.appId, a.genreId ?? null])),
      ),
    enabled: ids.length > 0,
    staleTime: 10 * 60_000,
  });
  const showSearch = adding || ws.apps.length === 0;

  return (
    <div className="space-y-6">
      <div className="flex flex-wrap items-center justify-between gap-3">
        <div>
          <h1 className="text-2xl font-semibold">My apps</h1>
          <p className="text-sm text-muted-foreground">
            Ranks are recorded every hour in all 174 App Store countries.
          </p>
        </div>
        {ws.apps.length > 0 && (
          <button
            onClick={() => setAdding((v) => !v)}
            className="inline-flex h-10 items-center gap-2 rounded-lg bg-primary px-4 text-sm font-medium text-primary-foreground"
          >
            <Plus className="size-4" /> Add app
          </button>
        )}
      </div>

      {showSearch && (
        <Card
          title={ws.apps.length ? "Add an app" : "Follow your first app"}
          action={<CountrySelect value={country} onChange={setCountry} />}
        >
          <AppSearch
            country={country}
            autoFocus
            action={(a) =>
              ids.includes(a.id) ? (
                <span className="inline-flex h-9 items-center gap-1 px-3 text-sm text-muted-foreground">
                  <Check className="size-4" /> Following
                </span>
              ) : (
                <button
                  onClick={() => {
                    followApp(a, country);
                    setAdding(false);
                  }}
                  className="h-9 rounded-lg border px-3 text-sm font-medium hover:bg-muted"
                >
                  Follow
                </button>
              )
            }
          />
        </Card>
      )}

      {ws.apps.length > 0 && (
        <div className="overflow-hidden rounded-xl border bg-card">
          <table className="w-full text-sm">
            <thead className="bg-muted/50 text-left text-xs text-muted-foreground">
              <tr>
                <th className="px-4 py-3 font-medium">App</th>
                <th className="px-4 py-3 font-medium">Top free here</th>
                <th className="hidden px-4 py-3 font-medium sm:table-cell">Charting in</th>
                <th className="hidden px-4 py-3 font-medium md:table-cell">Rating</th>
                <th className="hidden px-4 py-3 font-medium md:table-cell">Keywords</th>
                <th className="w-12" />
              </tr>
            </thead>
            <tbody className="divide-y">
              {ws.apps.map((a) => {
                const live = info.data?.find((x) => x.id === a.appId);
                const w = where.data?.apps[a.appId] ?? {};
                const here = w[a.country];
                const rank = here?.topfree ?? here?.toppaid ?? here?.topgrossing;
                return (
                  <tr key={a.appId} className="hover:bg-muted/30">
                    <td className="px-4 py-3">
                      <Link
                        to="/app/$appId"
                        params={{ appId: String(a.appId) }}
                        className="flex items-center gap-3"
                      >
                        <AppIcon src={live?.icon ?? a.iconURL} name={a.name} />
                        <div className="min-w-0">
                          <div className="truncate font-medium">{a.name}</div>
                          <div className="truncate text-xs text-muted-foreground">
                            {a.developer}
                          </div>
                        </div>
                      </Link>
                    </td>
                    <td className="px-4 py-3 tabular-nums">
                      {where.isLoading ? "…" : rankText(rank)}{" "}
                      <span className="text-xs text-muted-foreground">{flag(a.country)}</span>
                    </td>
                    <td className="hidden px-4 py-3 tabular-nums sm:table-cell">
                      {where.isLoading ? "…" : `${Object.keys(w).length} of 174`}
                    </td>
                    <td className="hidden px-4 py-3 tabular-nums md:table-cell">
                      {live?.rating ? `★ ${live.rating.toFixed(1)}` : "–"}{" "}
                      <span className="text-xs text-muted-foreground">
                        {compact(live?.ratings)}
                      </span>
                    </td>
                    <td className="hidden px-4 py-3 tabular-nums md:table-cell">
                      {a.keywords.length}
                    </td>
                    <td className="px-2">
                      <button
                        aria-label={`Stop following ${a.name}`}
                        onClick={() => unfollowApp(a.appId)}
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
        </div>
      )}
    </div>
  );
}
