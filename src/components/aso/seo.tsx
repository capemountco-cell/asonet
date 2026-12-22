import { useState } from "react";
import { useQuery } from "@tanstack/react-query";
import { Link } from "@tanstack/react-router";
import { PauseCircle, Search } from "lucide-react";
import { lookup } from "@/lib/aso/apple";
import { appSeo, seoPaused, top10, type SeoMetrics } from "@/lib/aso/server";
import { AppIcon, Card } from "./ui";

const fmt = (n: number) => n.toLocaleString("en-US");
const compact = (n: number) =>
  new Intl.NumberFormat("en-US", { notation: "compact", maximumFractionDigits: 1 }).format(n);

/** App Store search data from DataForSEO (US): ranked keywords with volume, position bands, competitors. */
export function SeoCard({ appId }: { appId: number }) {
  const q = useQuery({
    queryKey: ["seo", appId],
    queryFn: () => appSeo(appId),
    staleTime: 60 * 60_000,
    retry: (n, e) => !seoPaused(e) && n < 1,
  });
  const ids = q.data?.competitors.map((c) => c.appId) ?? [];
  const names = useQuery({
    queryKey: ["lookup-us", ids.join(",")],
    queryFn: () => lookup(ids, "us"),
    enabled: ids.length > 0,
    staleTime: 60 * 60_000,
  });
  const byId = new Map((names.data ?? []).map((a) => [a.id, a]));
  const [all, setAll] = useState(false);
  const data = q.data;

  return (
    <Card
      title={
        <span className="inline-flex items-center gap-2">
          <Search className="size-4" /> App Store SEO
          <span className="rounded-full bg-muted px-2 py-0.5 text-xs font-medium text-muted-foreground">
            US
          </span>
        </span>
      }
      action={
        <span className="text-xs text-muted-foreground">
          DataForSEO
          {data?.at ? ` · updated ${new Date(data.at).toLocaleDateString()}` : ""}
        </span>
      }
    >
      {q.isLoading && <p className="text-sm text-muted-foreground">Loading…</p>}
      {q.isError && seoPaused(q.error) && (
        <div className="flex items-start gap-3 rounded-md bg-muted px-3 py-3 text-sm text-muted-foreground">
          <PauseCircle className="mt-0.5 size-4 shrink-0 text-amber-500" />
          <div>
            Keyword volumes, rankings and competitors from DataForSEO show here. They're paused
            until the DataForSEO account is topped up.{" "}
            <button onClick={() => q.refetch()} className="min-h-9 font-medium text-primary">
              Check again
            </button>
          </div>
        </div>
      )}
      {q.isError && !seoPaused(q.error) && (
        <p className="text-sm text-muted-foreground">
          {q.error instanceof Error ? q.error.message : "Couldn't load SEO data."}{" "}
          <button onClick={() => q.refetch()} className="min-h-9 font-medium text-primary">
            Retry
          </button>
        </p>
      )}
      {data && (
        <div className="space-y-5">
          {data.metrics && (
            <>
              <div className="grid grid-cols-3 gap-3">
                <Mini label="Keywords" value={fmt(data.metrics.keywords)} />
                <Mini label="In top 10" value={fmt(top10(data.metrics))} />
                <Mini label="Search volume" value={compact(data.metrics.searchVolume)} />
              </div>
              <Bands m={data.metrics} />
            </>
          )}
          {data.keywords.length === 0 ? (
            <p className="text-sm text-muted-foreground">
              DataForSEO hasn't seen this app rank for any keywords in the US App Store yet.
            </p>
          ) : (
            <div>
              <table className="w-full text-sm">
                <thead>
                  <tr className="text-left text-xs text-muted-foreground">
                    <th className="pb-2 font-medium">Keyword</th>
                    <th className="pb-2 text-right font-medium">Volume</th>
                    <th className="pb-2 text-right font-medium">Rank</th>
                  </tr>
                </thead>
                <tbody>
                  {(all ? data.keywords : data.keywords.slice(0, 10)).map((k) => (
                    <tr key={k.keyword} className="border-t">
                      <td className="py-2 pr-2">{k.keyword}</td>
                      <td className="py-2 text-right text-muted-foreground tabular-nums">
                        {k.volume == null ? "–" : compact(k.volume)}
                      </td>
                      <td
                        className={
                          "py-2 text-right font-semibold tabular-nums " +
                          ((k.rank ?? 99) <= 10 ? "text-emerald-600 dark:text-emerald-400" : "")
                        }
                      >
                        {k.rank == null ? "–" : `#${k.rank}`}
                      </td>
                    </tr>
                  ))}
                </tbody>
              </table>
              {data.keywords.length > 10 && (
                <button onClick={() => setAll((v) => !v)} className="min-h-9 text-sm text-primary">
                  {all ? "Show fewer" : `Show all ${data.keywords.length} keywords`}
                </button>
              )}
            </div>
          )}
          {data.competitors.length > 0 && (
            <div>
              <h3 className="mb-2 text-sm font-semibold">Competing for the same searches</h3>
              <ul className="divide-y">
                {data.competitors.map((c) => {
                  const a = byId.get(c.appId);
                  return (
                    <li key={c.appId}>
                      <Link
                        to="/app/$appId"
                        params={{ appId: String(c.appId) }}
                        className="flex min-h-11 items-center gap-3 py-1.5"
                      >
                        <AppIcon src={a?.icon} name={a?.name ?? "?"} size={32} />
                        <div className="min-w-0 flex-1">
                          <div className="truncate">{a?.name ?? `App ${c.appId}`}</div>
                          <div className="text-xs text-muted-foreground">
                            {fmt(c.sharedKeywords)} shared keywords
                          </div>
                        </div>
                        {c.avgPosition != null && (
                          <span className="text-xs text-muted-foreground tabular-nums">
                            avg #{Math.round(c.avgPosition)}
                          </span>
                        )}
                      </Link>
                    </li>
                  );
                })}
              </ul>
            </div>
          )}
        </div>
      )}
    </Card>
  );
}

function Mini({ label, value }: { label: string; value: string }) {
  return (
    <div className="rounded-lg bg-muted px-3 py-2">
      <div className="text-lg font-semibold tabular-nums">{value}</div>
      <div className="truncate text-xs text-muted-foreground">{label}</div>
    </div>
  );
}

function Bands({ m }: { m: SeoMetrics }) {
  const bands = [
    { label: "#1", n: m.pos1, cls: "bg-emerald-500" },
    { label: "#2–3", n: m.pos2to3, cls: "bg-primary" },
    { label: "#4–10", n: m.pos4to10, cls: "bg-orange-500" },
    { label: "#11–100", n: m.pos11to100, cls: "bg-muted-foreground/40" },
  ];
  const total = Math.max(
    1,
    bands.reduce((s, b) => s + b.n, 0),
  );
  return (
    <div className="space-y-2">
      <div className="flex h-2.5 gap-0.5 overflow-hidden rounded">
        {bands
          .filter((b) => b.n > 0)
          .map((b) => (
            <div key={b.label} className={b.cls} style={{ width: `${(b.n / total) * 100}%` }} />
          ))}
      </div>
      <div className="flex flex-wrap gap-x-4 gap-y-1 text-xs text-muted-foreground">
        {bands.map((b) => (
          <span key={b.label} className="inline-flex items-center gap-1.5">
            <span className={"size-2 rounded-full " + b.cls} /> {b.label} {fmt(b.n)}
          </span>
        ))}
      </div>
    </div>
  );
}
