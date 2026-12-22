import { useQuery } from "@tanstack/react-query";
import { Link } from "@tanstack/react-router";
import { LayoutGrid, LineChart, ListOrdered, Search, X } from "lucide-react";
import { useEffect, useState, type ReactNode } from "react";

import { useLoading } from "@/lib/aso/activity";
import { searchApps, type StoreApp } from "@/lib/aso/apple";
import { COUNTRIES, flag } from "@/lib/aso/countries";
import { useSyncState } from "@/lib/aso/workspace";
import { cn } from "@/lib/utils";

export function AppIcon({
  src,
  name,
  size = 40,
}: {
  src?: string | null | undefined;
  name: string;
  size?: number;
}) {
  return src ? (
    <img
      src={src}
      alt=""
      width={size}
      height={size}
      className="shrink-0 rounded-[22%] border bg-muted object-cover"
      style={{ width: size, height: size }}
    />
  ) : (
    <div
      className="flex shrink-0 items-center justify-center rounded-[22%] bg-muted font-semibold text-muted-foreground"
      style={{ width: size, height: size }}
    >
      {name.slice(0, 1)}
    </div>
  );
}

export function Card({
  title,
  action,
  children,
  className,
}: {
  title?: ReactNode;
  action?: ReactNode;
  children: ReactNode;
  className?: string;
}) {
  return (
    <section className={cn("rounded-3xl border bg-card p-5 sm:p-6", className)}>
      {(title || action) && (
        <div className="mb-4 flex flex-wrap items-center justify-between gap-3">
          {title && <h2 className="eyebrow">{title}</h2>}
          {action}
        </div>
      )}
      {children}
    </section>
  );
}

export function Stat({
  label,
  value,
  note,
}: {
  label: string;
  value: ReactNode;
  note?: ReactNode;
}) {
  return (
    <div className="rounded-3xl border bg-card p-4 sm:p-5">
      <div className="eyebrow truncate whitespace-nowrap">{label}</div>
      <div className="mt-1.5 text-2xl font-bold tracking-tight tabular-nums">{value}</div>
      {note && <div className="mt-1 text-xs text-muted-foreground">{note}</div>}
    </div>
  );
}

export function Segmented<T extends string>({
  value,
  options,
  onChange,
  label,
}: {
  value: T;
  options: { value: T; label: string }[];
  onChange: (v: T) => void;
  label: string;
}) {
  return (
    <div role="radiogroup" aria-label={label} className="inline-flex flex-wrap gap-2">
      {options.map((o) => (
        <button
          key={o.value}
          role="radio"
          aria-checked={o.value === value}
          onClick={() => onChange(o.value)}
          className={cn(
            "min-h-11 rounded-full border bg-background px-4 text-sm font-semibold whitespace-nowrap text-foreground transition-colors hover:border-foreground/40",
            o.value === value &&
              "border-primary bg-primary text-primary-foreground hover:border-primary",
          )}
        >
          {o.label}
        </button>
      ))}
    </div>
  );
}

export function CountrySelect({
  value,
  onChange,
  className,
}: {
  value: string;
  onChange: (c: string) => void;
  className?: string;
}) {
  return (
    <select
      aria-label="Country"
      value={value}
      onChange={(e) => onChange(e.target.value)}
      className={cn(
        "h-11 cursor-pointer rounded-full border bg-background px-4 text-sm font-semibold",
        className,
      )}
    >
      {COUNTRIES.map((c) => (
        <option key={c.code} value={c.code}>
          {flag(c.code)} {c.name}
        </option>
      ))}
    </select>
  );
}

function useDebounced<T>(v: T, ms = 350) {
  const [d, setD] = useState(v);
  useEffect(() => {
    const t = setTimeout(() => setD(v), ms);
    return () => clearTimeout(t);
  }, [v, ms]);
  return d;
}

/** Search the App Store and pick an app. `action` renders the button for each result. */
export function AppSearch({
  country,
  action,
  placeholder = "Search the App Store, or paste a link",
  autoFocus,
}: {
  country: string;
  action: (a: StoreApp) => ReactNode;
  placeholder?: string;
  autoFocus?: boolean;
}) {
  const [q, setQ] = useState("");
  const term = useDebounced(q.trim());
  const res = useQuery({
    queryKey: ["search", term, country],
    queryFn: () => searchApps(term, country, 12),
    enabled: term.length > 1,
  });
  return (
    <div>
      <label className="relative block">
        <Search className="absolute top-1/2 left-4 size-5 -translate-y-1/2 text-muted-foreground" />
        <input
          autoFocus={autoFocus}
          value={q}
          onChange={(e) => setQ(e.target.value)}
          placeholder={placeholder}
          className="h-12 w-full rounded-full border-0 bg-muted pr-12 pl-12 text-base outline-none focus:ring-2 focus:ring-ring"
        />
        {q && (
          <button
            aria-label="Clear"
            onClick={() => setQ("")}
            className="absolute top-1/2 right-1.5 flex size-10 -translate-y-1/2 items-center justify-center rounded-full hover:bg-background"
          >
            <X className="size-4" />
          </button>
        )}
      </label>
      {term.length > 1 && (
        <ul className="mt-3 max-h-96 divide-y overflow-auto rounded-3xl border">
          {res.isLoading && <li className="p-3 text-sm text-muted-foreground">Searching…</li>}
          {res.isError && (
            <li className="p-3 text-sm text-destructive">
              The App Store didn't answer. Try again in a moment.
            </li>
          )}
          {res.data?.length === 0 && (
            <li className="p-3 text-sm text-muted-foreground">No apps found.</li>
          )}
          {res.data?.map((a) => (
            <li key={a.id} className="flex min-h-16 items-center gap-3 px-4 py-2.5">
              <AppIcon src={a.icon} name={a.name} size={44} />
              <div className="min-w-0 flex-1">
                <div className="truncate font-semibold">{a.name}</div>
                <div className="truncate text-sm text-muted-foreground">
                  {a.developer} · {a.genre}
                </div>
              </div>
              {action(a)}
            </li>
          ))}
        </ul>
      )}
    </div>
  );
}

const NAV = [
  { to: "/", label: "My apps" },
  { to: "/compare", label: "Compare" },
  { to: "/keywords", label: "Keywords" },
  { to: "/charts", label: "Charts" },
] as const;

/** Thin sweeping bar along the bottom of the header while anything is loading. */
export function LoadingBar() {
  const loading = useLoading();
  return (
    <div
      role="progressbar"
      aria-label="Loading"
      aria-hidden={!loading}
      className={`pointer-events-none absolute inset-x-0 bottom-0 h-0.5 overflow-hidden bg-primary/15 transition-opacity duration-300 ${loading ? "opacity-100" : "opacity-0"}`}
    >
      <div className="aso-sweep h-full w-2/5 rounded-full bg-primary" />
    </div>
  );
}

export function Shell({ children }: { children: ReactNode }) {
  const sync = useSyncState();
  const syncLabel =
    sync.status === "saving"
      ? "Saving…"
      : sync.status === "error"
        ? "Not synced"
        : sync.status === "saved"
          ? "Synced"
          : "Sync";
  return (
    <div className="min-h-screen bg-background font-sans text-foreground">
      <header className="sticky top-0 z-20 border-b bg-background/90 backdrop-blur">
        <div className="mx-auto flex h-16 max-w-6xl items-center gap-3 px-4 sm:px-6">
          <Link to="/" aria-label="ASO home" className="flex min-h-11 items-center">
            <span className="bg-primary px-2 pt-0.5 font-display text-[22px] leading-[30px] tracking-[0.04em] text-primary-foreground">
              ASO
            </span>
          </Link>
          <nav aria-label="Main" className="hidden gap-1 sm:flex">
            {NAV.map((n) => (
              <Link
                key={n.to}
                to={n.to}
                activeOptions={{ exact: n.to === "/" }}
                className="flex min-h-11 items-center rounded-full px-4 text-[15px] font-semibold whitespace-nowrap hover:bg-muted"
                activeProps={{ className: "bg-primary text-primary-foreground hover:bg-primary" }}
              >
                {n.label}
              </Link>
            ))}
          </nav>
          <Link
            to="/settings"
            className="ml-auto flex min-h-11 items-center rounded-full border px-4 text-sm font-semibold whitespace-nowrap hover:border-foreground/40"
          >
            {syncLabel}
          </Link>
        </div>
        <LoadingBar />
      </header>
      <main className="mx-auto max-w-6xl px-4 pt-6 pb-28 sm:px-6 sm:pt-10 sm:pb-16">
        {children}
      </main>
      <nav
        aria-label="Main"
        className="fixed inset-x-0 bottom-0 z-20 grid grid-cols-4 border-t bg-background/95 pb-[env(safe-area-inset-bottom)] backdrop-blur sm:hidden"
      >
        {NAV.map((n) => (
          <Link
            key={n.to}
            to={n.to}
            activeOptions={{ exact: n.to === "/" }}
            className="flex min-h-16 flex-col items-center justify-center gap-1 text-[13px] font-medium text-muted-foreground"
            activeProps={{ className: "font-semibold text-foreground" }}
          >
            <TabIcon to={n.to} />
            {n.label}
          </Link>
        ))}
      </nav>
    </div>
  );
}

function TabIcon({ to }: { to: (typeof NAV)[number]["to"] }) {
  const Icon = {
    "/": LayoutGrid,
    "/compare": LineChart,
    "/keywords": Search,
    "/charts": ListOrdered,
  }[to];
  return <Icon className="size-6" strokeWidth={1.8} aria-hidden />;
}

export function Chip({
  color,
  dash,
  label,
  icon,
  onRemove,
}: {
  color: string;
  dash?: string | undefined;
  label: string;
  icon?: string | null | undefined;
  onRemove?: (() => void) | undefined;
}) {
  return (
    <span className="inline-flex min-h-11 items-center gap-2 rounded-full border bg-background py-1 pr-1 pl-3 text-sm font-semibold">
      <svg width="16" height="8" aria-hidden>
        <line
          x1="0"
          y1="4"
          x2="16"
          y2="4"
          stroke={color}
          strokeWidth="3"
          strokeDasharray={dash ? "4 3" : undefined}
        />
      </svg>
      {icon && <img src={icon} alt="" className="size-5 rounded-md" />}
      <span className="max-w-40 truncate">{label}</span>
      {onRemove && (
        <button
          aria-label={`Remove ${label}`}
          onClick={onRemove}
          className="flex size-9 items-center justify-center rounded-full hover:bg-muted"
        >
          <X className="size-3.5" />
        </button>
      )}
    </span>
  );
}
