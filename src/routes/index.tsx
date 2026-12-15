import { useQuery } from "@tanstack/react-query";
import { createFileRoute, Link } from "@tanstack/react-router";
import { Check, Plus } from "lucide-react";
import { useCallback, useState } from "react";

import { AppCard, SwipeCard } from "@/components/aso/appCards";
import { UndoToast } from "@/components/aso/savedViews";

import { AppIcon, AppSearch, Card, CountrySelect } from "@/components/aso/ui";
import { lookup } from "@/lib/aso/apple";
import { chartsWhere } from "@/lib/aso/server";
import {
  followApp,
  orderByPins,
  pinKey,
  removeApp,
  restoreApp,
  togglePin,
  useWorkspace,
  type Removed,
} from "@/lib/aso/workspace";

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
  const pins = ws.pinnedApps ?? [];
  const groups = orderByPins(ws.apps, pins);
  const [undo, setUndo] = useState<Removed | null>(null);
  const [toast, setToast] = useState<string | null>(null);
  const flash = (t: string) => setToast(t);
  const clearToast = useCallback(() => {
    setToast(null);
    setUndo(null);
  }, []);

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
        <div className="space-y-6">
          {[
            { title: "Pinned", list: groups.pinned },
            { title: groups.pinned.length ? "All apps" : null, list: groups.others },
          ]
            .filter((g) => g.list.length > 0)
            .map((g) => (
              <section key={g.title ?? "all"} className="space-y-2.5">
                {g.title && (
                  <h2 className="text-xs font-semibold tracking-wide text-muted-foreground uppercase">
                    {g.title}
                  </h2>
                )}
                <div className="grid gap-3.5 sm:grid-cols-2 xl:grid-cols-3">
                  {g.list.map((a) => {
                    const pinned = pins.includes(pinKey(a));
                    return (
                      <SwipeCard
                        key={a.appId}
                        pinned={pinned}
                        onPin={() => {
                          togglePin(a);
                          setUndo(null);
                          flash(`${pinned ? "Unpinned" : "Pinned"} ${a.name}`);
                        }}
                        onDelete={() => {
                          setUndo(removeApp(a.appId));
                          flash(`Removed ${a.name}`);
                        }}
                      >
                        <AppCard
                          app={a}
                          live={info.data?.find((x) => x.id === a.appId)}
                          where={where.data?.apps[a.appId] ?? {}}
                          loading={where.isLoading}
                          pinned={pinned}
                        />
                      </SwipeCard>
                    );
                  })}
                </div>
              </section>
            ))}
          <p className="text-center text-xs text-muted-foreground">
            Swipe or drag a card right to pin it, left to delete it.
          </p>
        </div>
      )}
      {toast && (
        <UndoToast
          message={toast}
          seconds={undo ? 6 : 2}
          onUndo={
            undo
              ? () => {
                  restoreApp(undo);
                  setUndo(null);
                  setToast(null);
                }
              : undefined
          }
          onDone={clearToast}
        />
      )}
    </div>
  );
}
