import { useQuery } from "@tanstack/react-query";
import { Link } from "@tanstack/react-router";
import { Search, X } from "lucide-react";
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
    <section className={cn("rounded-xl border bg-card p-5", className)}>
      {(title || action) && (
        <div className="mb-4 flex flex-wrap items-center justify-between gap-3">
          {title && <h2 className="text-base font-semibold">{title}</h2>}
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
    <div className="rounded-xl border bg-card p-4">
      <div className="truncate text-xs whitespace-nowrap text-muted-foreground">{label}</div>
      <div className="mt-1 text-2xl font-semibold tabular-nums">{value}</div>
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
    <div role="radiogroup" aria-label={label} className="inline-flex rounded-lg bg-muted p-1">
      {options.map((o) => (
        <button
          key={o.value}
          role="radio"
          aria-checked={o.value === value}
          onClick={() => onChange(o.value)}
          className={cn(
            "min-h-9 rounded-md px-3 text-sm font-medium text-muted-foreground transition-colors",
            o.value === value && "bg-background text-foreground shadow-sm",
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
      className={cn("h-10 rounded-lg border bg-background px-3 text-sm", className)}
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
        <Search className="absolute top-1/2 left-3 size-4 -translate-y-1/2 text-muted-foreground" />
        <input
          autoFocus={autoFocus}
          value={q}
          onChange={(e) => setQ(e.target.value)}
          placeholder={placeholder}
          className="h-11 w-full rounded-lg border bg-background pr-10 pl-9 text-sm outline-none focus:ring-2 focus:ring-ring"
        />
        {q && (
          <button
            aria-label="Clear"
            onClick={() => setQ("")}
            className="absolute top-1/2 right-2 flex size-8 -translate-y-1/2 items-center justify-center rounded-md hover:bg-muted"
          >
            <X className="size-4" />
          </button>
        )}
      </label>
      {term.length > 1 && (
        <ul className="mt-2 max-h-80 divide-y overflow-auto rounded-lg border">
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
            <li key={a.id} className="flex items-center gap-3 p-2.5">
              <AppIcon src={a.icon} name={a.name} size={36} />
              <div className="min-w-0 flex-1">
                <div className="truncate text-sm font-medium">{a.name}</div>
                <div className="truncate text-xs text-muted-foreground">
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
  return (
    <div className="min-h-screen bg-background text-foreground">
      <header className="sticky top-0 z-20 border-b bg-background/90 backdrop-blur">
        <div className="mx-auto flex h-14 max-w-6xl items-center gap-4 px-4">
          <Link to="/" className="flex items-center gap-2 font-semibold">
            <span className="flex size-7 items-center justify-center rounded-lg bg-primary text-xs text-primary-foreground">
              ASO
            </span>
          </Link>
          <nav className="flex gap-1 overflow-x-auto">
            {NAV.map((n) => (
              <Link
                key={n.to}
                to={n.to}
                activeOptions={{ exact: n.to === "/" }}
                className="flex min-h-10 items-center rounded-md px-3 text-sm font-medium whitespace-nowrap text-muted-foreground hover:text-foreground"
                activeProps={{ className: "bg-muted text-foreground" }}
              >
                {n.label}
              </Link>
            ))}
          </nav>
          <Link
            to="/settings"
            className="ml-auto text-xs whitespace-nowrap text-muted-foreground hover:text-foreground"
          >
            {sync.status === "saving"
              ? "Saving…"
              : sync.status === "error"
                ? "Not synced"
                : sync.status === "saved"
                  ? "Synced"
                  : "Sync"}
          </Link>
        </div>
        <LoadingBar />
      </header>
      <main className="mx-auto max-w-6xl px-4 py-6">{children}</main>
    </div>
  );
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
    <span className="inline-flex min-h-9 items-center gap-2 rounded-full border bg-background py-1 pr-1 pl-2 text-sm">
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
          className="flex size-7 items-center justify-center rounded-full hover:bg-muted"
        >
          <X className="size-3.5" />
        </button>
      )}
    </span>
  );
}
