// My apps cards: one card per followed app with chart rank, rating, reach and top-10 searches.
// Drag (touch or mouse) a card right to pin it, left to delete it; the same actions sit in
// buttons that appear on hover and focus, so keyboards and mice don't need to drag.
import { Link } from "@tanstack/react-router";
import { ChevronRight, Pin, PinOff, Star, Trash2 } from "lucide-react";
import { useRef, useState, type ReactNode } from "react";

import { type StoreApp } from "@/lib/aso/apple";
import { compact } from "@/lib/aso/format";
import type { Where } from "@/lib/aso/server";
import type { WorkspaceApp } from "@/lib/aso/workspace";

import { AppIcon } from "./ui";

const THRESHOLD = 96;
const CHART_NAME = {
  topfree: "Top Free",
  toppaid: "Top Paid",
  topgrossing: "Top Grossing",
} as const;

/** The best chart position in one country, e.g. { chart: "Top Free", rank: 64 }. */
export function headline(here: Where[string] | undefined) {
  if (!here) return null;
  const best = (["topfree", "toppaid", "topgrossing"] as const)
    .filter((c) => typeof here[c] === "number")
    .sort((a, b) => here[a]! - here[b]!)[0];
  return best ? { chart: CHART_NAME[best], rank: here[best]! } : null;
}

export function SwipeCard({
  pinned,
  onPin,
  onDelete,
  children,
}: {
  pinned: boolean;
  onPin: () => void;
  onDelete: () => void;
  children: ReactNode;
}) {
  const [dx, setDx] = useState(0);
  const [leaving, setLeaving] = useState(false);
  const start = useRef<{ x: number; y: number; dir: "h" | "v" | null; id: number } | null>(null);
  const moved = useRef(false);
  const end = () => {
    const s = start.current;
    start.current = null;
    if (!s || s.dir !== "h") return setDx(0);
    if (dx > THRESHOLD) {
      setDx(0);
      onPin();
    } else if (dx < -THRESHOLD) {
      setLeaving(true);
      setDx(-800);
      setTimeout(onDelete, 180);
    } else setDx(0);
  };
  const armed = Math.abs(dx) > THRESHOLD;
  return (
    <div className="group relative overflow-hidden rounded-2xl">
      {dx > 0 && (
        <div className="absolute inset-0 flex items-center gap-2 bg-amber-700 pl-6 text-sm font-semibold text-white">
          {pinned ? <PinOff className="size-5" /> : <Pin className="size-5" />}
          <span className={armed ? "scale-110 transition" : "transition"}>
            {pinned ? "Unpin" : "Pin"}
          </span>
        </div>
      )}
      {dx < 0 && (
        <div className="absolute inset-0 flex items-center justify-end gap-2 bg-red-700 pr-6 text-sm font-semibold text-white">
          <span className={armed ? "scale-110 transition" : "transition"}>Delete</span>
          <Trash2 className="size-5" />
        </div>
      )}
      <div
        className="relative touch-pan-y select-none"
        style={{
          transform: `translateX(${dx}px)`,
          transition: start.current && !leaving ? "none" : "transform .22s ease",
        }}
        onPointerDown={(e) => {
          if (e.button !== 0) return;
          start.current = { x: e.clientX, y: e.clientY, dir: null, id: e.pointerId };
          moved.current = false;
        }}
        onPointerMove={(e) => {
          const s = start.current;
          if (!s) return;
          const x = e.clientX - s.x;
          const y = e.clientY - s.y;
          if (!s.dir && Math.hypot(x, y) > 10) {
            s.dir = Math.abs(x) > Math.abs(y) * 1.2 ? "h" : "v";
            if (s.dir === "h") (e.currentTarget as HTMLElement).setPointerCapture(s.id);
          }
          if (s.dir !== "h") return;
          moved.current = true;
          const limit = THRESHOLD * 1.6;
          setDx(Math.abs(x) <= limit ? x : Math.sign(x) * (limit + (Math.abs(x) - limit) * 0.25));
        }}
        onPointerUp={end}
        onPointerCancel={end}
        // The card is a link: stop the browser's own link/image drag, which would cancel the swipe.
        onDragStart={(e) => e.preventDefault()}
        onClickCapture={(e) => {
          // A drag isn't a click: don't open the app after swiping.
          if (moved.current) {
            e.preventDefault();
            e.stopPropagation();
            moved.current = false;
          }
        }}
      >
        {children}
      </div>
      <div
        className={`absolute top-3 right-12 flex gap-1 opacity-0 transition group-hover:opacity-100 focus-within:opacity-100 ${dx !== 0 ? "invisible" : ""}`}
      >
        <button
          aria-label={pinned ? "Unpin" : "Pin to top"}
          title={pinned ? "Unpin" : "Pin to top"}
          onClick={onPin}
          className="flex size-10 items-center justify-center rounded-full bg-background/90 text-amber-700 shadow-sm hover:bg-muted"
        >
          {pinned ? <PinOff className="size-4" /> : <Pin className="size-4" />}
        </button>
        <button
          aria-label="Delete"
          title="Delete"
          onClick={onDelete}
          className="flex size-10 items-center justify-center rounded-full bg-background/90 text-red-700 shadow-sm hover:bg-muted"
        >
          <Trash2 className="size-4" />
        </button>
      </div>
    </div>
  );
}

function Tile({
  label,
  value,
  suffix,
  unit,
  star,
}: {
  label: string;
  value: string;
  suffix?: string | undefined;
  unit?: string | undefined;
  star?: boolean;
}) {
  return (
    <div className="min-w-0 rounded-xl bg-muted/60 px-1.5 py-2 sm:px-2.5">
      <div className="truncate text-[clamp(9px,2.5vw,11px)] font-semibold tracking-tight whitespace-nowrap text-muted-foreground">
        {label}
      </div>
      <div className="flex items-baseline gap-0.5 text-lg font-bold tabular-nums">
        {value}
        {suffix && <span className="text-xs font-semibold text-muted-foreground">{suffix}</span>}
        {star && <Star className="size-3 self-center fill-amber-500 text-amber-500" />}
      </div>
      {unit && <div className="truncate text-[10px] text-muted-foreground">{unit}</div>}
    </div>
  );
}

export function AppCard({
  app,
  live,
  where,
  loading,
  pinned,
}: {
  app: WorkspaceApp;
  live?: StoreApp | undefined;
  where: Where;
  loading: boolean;
  pinned: boolean;
}) {
  const head = headline(where[app.country]);
  const reach = Object.values(where).filter((w) => headline(w)).length;
  const top10 = app.keywords.filter((k) => {
    const p = k.snapshots.at(-1)?.position;
    return typeof p === "number" && p <= 10;
  }).length;
  return (
    <Link
      to="/app/$appId"
      params={{ appId: String(app.appId) }}
      draggable={false}
      className="block space-y-3 rounded-2xl border bg-card p-3.5 transition hover:border-primary/30"
    >
      <div className="flex items-center gap-3">
        <AppIcon src={live?.icon ?? app.iconURL} name={app.name} size={52} />
        <div className="min-w-0 flex-1">
          <div className="flex items-center gap-1.5">
            <span className="truncate font-semibold">{app.name}</span>
            {pinned && (
              <Pin
                aria-label="Pinned"
                className="size-3.5 shrink-0 fill-amber-700 text-amber-700"
              />
            )}
          </div>
          <div className="flex items-center gap-1.5 text-sm text-muted-foreground">
            <span className="truncate">{live?.genre || "App"}</span>
            <span className="rounded-md bg-muted px-1.5 text-[11px] font-bold text-foreground/70">
              {app.country.toUpperCase()}
            </span>
          </div>
        </div>
        <ChevronRight className="size-4 text-muted-foreground" />
      </div>
      <div className="grid grid-cols-4 gap-1">
        <Tile
          label={head?.chart ?? "Chart rank"}
          value={head ? `#${head.rank}` : loading ? "…" : "–"}
          unit={head ? app.country.toUpperCase() : "not ranked"}
        />
        <Tile
          label="Rating"
          value={live?.rating ? live.rating.toFixed(1) : "–"}
          unit={live?.ratings ? `${compact(live.ratings)} ratings` : undefined}
          star={!!live?.rating}
        />
        <Tile label="Charting" value={loading ? "…" : String(reach)} unit="countries" />
        <Tile
          label="Top 10"
          value={app.keywords.length ? String(top10) : "–"}
          suffix={app.keywords.length ? `/${app.keywords.length}` : undefined}
          unit="searches"
        />
      </div>
    </Link>
  );
}
