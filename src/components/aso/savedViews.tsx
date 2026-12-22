// Saved Compare views: the save dialog (label it), the list to open, rename, duplicate or delete,
// and the Undo toast shown after a one-tap reset.
import { Bookmark, Copy, Pencil, Search, Trash2 } from "lucide-react";
import { useEffect, useState } from "react";

import {
  Dialog,
  DialogContent,
  DialogDescription,
  DialogHeader,
  DialogTitle,
} from "@/components/ui/dialog";
import { CHART_LABEL, type Chart } from "@/lib/aso/apple";
import { flag } from "@/lib/aso/countries";
import type { Range } from "@/lib/aso/server";
import {
  cleanLabel,
  deleteView,
  duplicateView,
  filterViews,
  isoNow,
  newViewId,
  renameView,
  saveView,
  suggestedLabel,
  type SavedView,
} from "@/lib/aso/workspace";

import { AppIcon } from "./ui";

// iOS stores "topFree" and ranges such as "48h"; the web uses "topfree" and has no 48h.
export const chartToKind = (c: Chart) =>
  ({ topfree: "topFree", toppaid: "topPaid", topgrossing: "topGrossing" })[c];
export const kindToChart = (k?: string | null): Chart | undefined =>
  k
    ? (
        { topFree: "topfree", topPaid: "toppaid", topGrossing: "topgrossing" } as Record<
          string,
          Chart
        >
      )[k]
    : undefined;
const RANGES: Range[] = ["24h", "72h", "7d", "30d", "90d", "1y"];
export const toWebRange = (r?: string | null): Range | undefined =>
  r === "48h" ? "72h" : RANGES.find((x) => x === r);

export function viewSummary(v: SavedView): string {
  const flags = [v.country, ...v.extraCountries.filter((c) => c !== v.country)].map(flag).join(" ");
  if (v.metric === "keyword")
    return ["Search rank", v.term ? `“${v.term}”` : null, flags].filter(Boolean).join(" · ");
  const chart = kindToChart(v.chartKind);
  return [
    "Top chart rank",
    chart ? CHART_LABEL[chart] : null,
    v.category ? "Category" : "Overall",
    flags,
    v.range ? v.range.toUpperCase() : null,
  ]
    .filter(Boolean)
    .join(" · ");
}

function savedWhen(iso: string): string {
  const d = new Date(iso);
  const today = new Date();
  const y = new Date(today);
  y.setDate(today.getDate() - 1);
  if (d.toDateString() === today.toDateString())
    return `Saved today, ${d.toLocaleTimeString(undefined, { hour: "numeric", minute: "2-digit" })}`;
  if (d.toDateString() === y.toDateString()) return "Saved yesterday";
  return `Saved ${d.toLocaleDateString(undefined, { month: "short", day: "numeric" })}`;
}

export function StackedIcons({ apps, size = 24 }: { apps: SavedView["apps"]; size?: number }) {
  return (
    <span className="flex" aria-hidden>
      {apps.slice(0, 5).map((a, i) => (
        <span
          key={a.id}
          className="rounded-[24%] ring-2 ring-card"
          style={{ marginLeft: i ? -size * 0.3 : 0, zIndex: 10 - i }}
        >
          <AppIcon src={a.iconURL} name={a.name} size={size} />
        </span>
      ))}
    </span>
  );
}

export function SaveViewDialog({
  open,
  onOpenChange,
  draft,
  existing,
  onSaved,
}: {
  open: boolean;
  onOpenChange: (o: boolean) => void;
  draft: Omit<SavedView, "id" | "label" | "savedAt">;
  existing?: SavedView | undefined;
  onSaved: (v: SavedView) => void;
}) {
  const auto = suggestedLabel(
    draft.apps.map((a) => a.name),
    draft.metric,
    draft.term,
  );
  const [label, setLabel] = useState(existing?.label ?? auto);
  useEffect(() => {
    if (open) setLabel(existing?.label ?? auto);
    // eslint-disable-next-line react-hooks/exhaustive-deps -- reset when opened
  }, [open]);
  const chart = kindToChart(draft.chartKind);
  const what =
    draft.metric === "keyword"
      ? draft.term
        ? `“${draft.term}”`
        : "Search rank"
      : chart
        ? CHART_LABEL[chart]
        : "Top charts";
  const date = new Date().toLocaleDateString(undefined, { month: "short", day: "numeric" });
  const suggestions = [
    ...new Set([auto, `${what} — ${draft.country.toUpperCase()}`, `${date} check-in`]),
  ];
  const save = (asNew: boolean) => {
    const v: SavedView = {
      ...draft,
      id: existing && !asNew ? existing.id : newViewId(),
      label: cleanLabel(label, auto),
      savedAt: isoNow(),
    };
    saveView(v);
    onSaved(v);
  };
  const preview = { ...draft, id: "", label, savedAt: isoNow() };
  return (
    <Dialog open={open} onOpenChange={onOpenChange}>
      <DialogContent className="sm:max-w-md">
        <DialogHeader>
          <DialogTitle>{existing ? "Update view" : "Save view"}</DialogTitle>
          <DialogDescription>
            Label this comparison so you can come back to it later.
          </DialogDescription>
        </DialogHeader>
        <form
          className="space-y-5"
          onSubmit={(e) => {
            e.preventDefault();
            save(false);
          }}
        >
          <div className="space-y-2">
            <label htmlFor="view-label" className="text-sm font-medium text-muted-foreground">
              Label
            </label>
            <input
              id="view-label"
              autoFocus
              value={label}
              onChange={(e) => setLabel(e.target.value)}
              placeholder="e.g. Social video — Top Free US"
              className="h-12 w-full rounded-lg border bg-background px-3 text-base focus:outline-none focus:ring-2 focus:ring-primary"
            />
            <div className="flex flex-wrap gap-2">
              {suggestions.map((s) => (
                <button
                  type="button"
                  key={s}
                  onClick={() => setLabel(s)}
                  className={`min-h-9 rounded-full px-3 text-sm ${s === label ? "bg-primary text-primary-foreground" : "bg-muted hover:bg-muted/70"}`}
                >
                  {s}
                </button>
              ))}
            </div>
          </div>
          <div className="space-y-2">
            <div className="text-sm font-medium text-muted-foreground">What’s saved</div>
            <div className="divide-y rounded-lg border">
              <div className="flex min-h-12 items-center justify-between px-3 text-sm">
                <span>Apps</span>
                <span className="flex items-center gap-2 text-muted-foreground">
                  <StackedIcons apps={draft.apps} />
                  {draft.apps.length}
                </span>
              </div>
              <div className="flex min-h-12 items-center justify-between gap-4 px-3 text-sm">
                <span>Saved as</span>
                <span className="text-right text-muted-foreground">{viewSummary(preview)}</span>
              </div>
            </div>
            <p className="text-xs text-muted-foreground">
              Opening a saved view loads the latest ranks. Saved views sync with the iPhone and Mac
              app through your recovery code.
            </p>
          </div>
          <div className="flex flex-col gap-2 sm:flex-row-reverse">
            <button className="h-11 flex-1 rounded-lg bg-primary px-4 text-sm font-semibold text-primary-foreground">
              {existing ? "Save changes" : "Save view"}
            </button>
            {existing && (
              <button
                type="button"
                onClick={() => save(true)}
                className="h-11 flex-1 rounded-lg border px-4 text-sm font-medium"
              >
                Save as a new view
              </button>
            )}
          </div>
        </form>
      </DialogContent>
    </Dialog>
  );
}

export function SavedViewsDialog({
  open,
  onOpenChange,
  views,
  currentId,
  onOpen,
}: {
  open: boolean;
  onOpenChange: (o: boolean) => void;
  views: SavedView[];
  currentId?: string | undefined;
  onOpen: (v: SavedView) => void;
}) {
  const [query, setQuery] = useState("");
  const [editing, setEditing] = useState<string | null>(null);
  const [draft, setDraft] = useState("");
  const shown = filterViews(views, query);
  return (
    <Dialog open={open} onOpenChange={onOpenChange}>
      <DialogContent className="max-h-[85vh] overflow-y-auto sm:max-w-lg">
        <DialogHeader>
          <DialogTitle>Saved views</DialogTitle>
          <DialogDescription>Open a comparison you saved, or tidy the list.</DialogDescription>
        </DialogHeader>
        {views.length === 0 ? (
          <div className="flex flex-col items-center gap-2 py-10 text-center">
            <Bookmark className="size-8 text-muted-foreground" />
            <div className="font-medium">No saved views yet</div>
            <p className="max-w-xs text-sm text-muted-foreground">
              Set up a comparison, then press Save view to keep it here with a label.
            </p>
          </div>
        ) : (
          <div className="space-y-3">
            <label className="flex h-10 items-center gap-2 rounded-lg bg-muted px-3 text-sm">
              <Search className="size-4 text-muted-foreground" />
              <input
                aria-label="Search saved views"
                value={query}
                onChange={(e) => setQuery(e.target.value)}
                placeholder="Search labels and apps"
                className="flex-1 bg-transparent outline-none"
              />
            </label>
            {shown.length === 0 && (
              <p className="text-sm text-muted-foreground">No saved views match “{query}”.</p>
            )}
            <ul className="space-y-2">
              {shown.map((v) => (
                <li key={v.id} className="rounded-xl border bg-card p-3">
                  {editing === v.id ? (
                    <form
                      className="flex gap-2"
                      onSubmit={(e) => {
                        e.preventDefault();
                        renameView(v.id, draft);
                        setEditing(null);
                      }}
                    >
                      <input
                        autoFocus
                        aria-label="New label"
                        value={draft}
                        onChange={(e) => setDraft(e.target.value)}
                        className="h-10 flex-1 rounded-lg border bg-background px-3 text-sm"
                      />
                      <button className="h-10 rounded-lg bg-primary px-3 text-sm font-medium text-primary-foreground">
                        Save
                      </button>
                      <button
                        type="button"
                        onClick={() => setEditing(null)}
                        className="h-10 rounded-lg border px-3 text-sm"
                      >
                        Cancel
                      </button>
                    </form>
                  ) : (
                    <div className="flex items-start gap-2">
                      <button
                        onClick={() => onOpen(v)}
                        className="min-w-0 flex-1 space-y-1.5 rounded-lg text-left"
                      >
                        <div className="flex items-center gap-2">
                          <span className="truncate font-semibold">{v.label}</span>
                          {v.id === currentId && (
                            <span className="rounded-full bg-primary/10 px-2 py-0.5 text-xs font-semibold text-primary">
                              Open
                            </span>
                          )}
                        </div>
                        <div className="flex items-center gap-2 text-xs text-muted-foreground">
                          <StackedIcons apps={v.apps} size={22} />
                          {v.apps.length} app{v.apps.length === 1 ? "" : "s"}
                        </div>
                        <div className="text-xs text-muted-foreground">{viewSummary(v)}</div>
                        <div className="text-xs text-muted-foreground/80">
                          {savedWhen(v.savedAt)}
                        </div>
                      </button>
                      <div className="flex shrink-0">
                        <IconButton
                          label={`Rename ${v.label}`}
                          onClick={() => {
                            setDraft(v.label);
                            setEditing(v.id);
                          }}
                        >
                          <Pencil className="size-4" />
                        </IconButton>
                        <IconButton
                          label={`Duplicate ${v.label}`}
                          onClick={() => duplicateView(v.id)}
                        >
                          <Copy className="size-4" />
                        </IconButton>
                        <IconButton
                          label={`Delete ${v.label}`}
                          onClick={() => deleteView(v.id)}
                          danger
                        >
                          <Trash2 className="size-4" />
                        </IconButton>
                      </div>
                    </div>
                  )}
                </li>
              ))}
            </ul>
          </div>
        )}
      </DialogContent>
    </Dialog>
  );
}

function IconButton({
  label,
  onClick,
  danger,
  children,
}: {
  label: string;
  onClick: () => void;
  danger?: boolean;
  children: React.ReactNode;
}) {
  return (
    <button
      aria-label={label}
      title={label.split(" ")[0]}
      onClick={onClick}
      className={`flex size-11 items-center justify-center rounded-full hover:bg-muted ${danger ? "text-destructive" : "text-muted-foreground"}`}
    >
      {children}
    </button>
  );
}

/** Shown for a few seconds after Reset, with Undo. */
export function UndoToast({
  message,
  onUndo,
  onDone,
  seconds = 6,
}: {
  message: string;
  /** Leave out for a plain notice with no Undo. */
  onUndo?: (() => void) | undefined;
  onDone: () => void;
  seconds?: number;
}) {
  useEffect(() => {
    const t = setTimeout(onDone, seconds * 1000);
    return () => clearTimeout(t);
  }, [onDone, seconds, message]);
  return (
    <div
      role="status"
      className="fixed inset-x-4 bottom-24 z-50 mx-auto flex max-w-md items-center justify-between rounded-full bg-slate-900 py-1.5 pr-1.5 pl-5 sm:bottom-6 text-white shadow-lg animate-in slide-in-from-bottom-4 fade-in"
    >
      <span className="text-sm">{message}</span>
      {onUndo && (
        <button
          onClick={onUndo}
          className="h-11 rounded-lg px-4 text-sm font-bold text-sky-300 hover:bg-white/10"
        >
          Undo
        </button>
      )}
    </div>
  );
}
