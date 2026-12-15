// The App Store listing as it is now (screenshots you can enlarge, description) and how it changed:
// icon, name, screenshots, description and version history from the aso-meta function.
import * as DialogPrimitive from "@radix-ui/react-dialog";
import { useQuery } from "@tanstack/react-query";
import { ArrowRight, ChevronLeft, ChevronRight, History, X } from "lucide-react";
import { useEffect, useRef, useState } from "react";

import { Card } from "@/components/aso/ui";
import { metaHistory, type MetaChange, type MetaEntry } from "@/lib/aso/server";
import { cn } from "@/lib/utils";

/** Apple's image service resizes on request: ".../1.png/392x696bb.jpg" → ".../1.png/{w}x0w.jpg". */
export const sized = (url: string, w: number) =>
  url.replace(/\/[^/]*\d+x\d+[^/]*$/, `/${w}x0w.jpg`);

export function Lightbox({
  images,
  index,
  onClose,
  label,
}: {
  images: string[];
  index: number | null;
  onClose: () => void;
  label?: string | undefined;
}) {
  const [i, setI] = useState(index ?? 0);
  const startX = useRef<number | null>(null);
  useEffect(() => {
    if (index != null) setI(index);
  }, [index]);
  const go = (d: number) => setI((v) => Math.min(Math.max(v + d, 0), images.length - 1));
  const open = index != null && images.length > 0;
  return (
    <DialogPrimitive.Root open={open} onOpenChange={(o) => !o && onClose()}>
      <DialogPrimitive.Portal>
        <DialogPrimitive.Overlay className="fixed inset-0 z-50 bg-black" />
        <DialogPrimitive.Content
          aria-describedby={undefined}
          onKeyDown={(e) => {
            if (e.key === "ArrowLeft") go(-1);
            if (e.key === "ArrowRight") go(1);
          }}
          onPointerDown={(e) => (startX.current = e.clientX)}
          onPointerUp={(e) => {
            if (startX.current == null) return;
            const dx = e.clientX - startX.current;
            startX.current = null;
            if (Math.abs(dx) > 50) go(dx < 0 ? 1 : -1);
          }}
          className="fixed inset-0 z-50 flex flex-col items-center justify-center p-4 text-white outline-none"
        >
          <DialogPrimitive.Title className="sr-only">{label ?? "Screenshot"}</DialogPrimitive.Title>
          <div className="absolute top-3 right-3 left-3 flex items-center justify-between">
            <span className="rounded-md bg-white/10 px-2.5 py-1 text-sm tabular-nums">
              {i + 1} of {images.length}
              {label ? ` · ${label}` : ""}
            </span>
            <DialogPrimitive.Close
              aria-label="Close"
              className="flex size-11 items-center justify-center rounded-full bg-white/10 hover:bg-white/20"
            >
              <X className="size-5" />
            </DialogPrimitive.Close>
          </div>
          {open && (
            <img
              src={sized(images[i] ?? "", 1200)}
              alt={`Screenshot ${i + 1} of ${images.length}`}
              draggable={false}
              className="max-h-[82vh] max-w-full rounded-lg object-contain select-none"
            />
          )}
          <button
            aria-label="Previous screenshot"
            onClick={() => go(-1)}
            disabled={i === 0}
            className="absolute top-1/2 left-3 flex size-11 -translate-y-1/2 items-center justify-center rounded-full bg-white/10 hover:bg-white/20 disabled:opacity-30"
          >
            <ChevronLeft className="size-6" />
          </button>
          <button
            aria-label="Next screenshot"
            onClick={() => go(1)}
            disabled={i >= images.length - 1}
            className="absolute top-1/2 right-3 flex size-11 -translate-y-1/2 items-center justify-center rounded-full bg-white/10 hover:bg-white/20 disabled:opacity-30"
          >
            <ChevronRight className="size-6" />
          </button>
          <p className="absolute bottom-4 text-xs text-white/60">Swipe or use the arrow keys</p>
        </DialogPrimitive.Content>
      </DialogPrimitive.Portal>
    </DialogPrimitive.Root>
  );
}

export function Screenshots({
  urls,
  onOpen,
  height = 220,
  label = "Screenshot",
}: {
  urls: string[];
  onOpen: (i: number) => void;
  height?: number;
  label?: string | undefined;
}) {
  return (
    <div className="-mx-1 flex gap-2 overflow-x-auto px-1 pb-1">
      {urls.map((u, i) => (
        <button
          key={u}
          onClick={() => onOpen(i)}
          aria-label={`${label} ${i + 1}, enlarge`}
          className="shrink-0 overflow-hidden rounded-md border bg-muted transition hover:opacity-90 focus-visible:ring-2 focus-visible:ring-ring"
        >
          <img src={sized(u, 400)} alt="" loading="lazy" style={{ height }} className="w-auto" />
        </button>
      ))}
    </div>
  );
}

const day = (iso: string) =>
  new Date(iso).toLocaleDateString(undefined, { month: "short", day: "numeric", year: "numeric" });

const FIELD_LABEL: Record<MetaChange["field"], string> = {
  icon: "New app icon",
  name: "Name changed",
  developer: "Developer changed",
  description: "Description updated",
  version: "New version",
  screenshots: "Screenshots changed",
  ipadScreenshots: "iPad screenshots changed",
  price: "Price changed",
  genre: "Category changed",
};

/** Lines of `after` not in `before` and the other way round: enough to see what a rewrite touched. */
export function lineDiff(before: string, after: string) {
  const a = before
    .split("\n")
    .map((l) => l.trim())
    .filter(Boolean);
  const b = after
    .split("\n")
    .map((l) => l.trim())
    .filter(Boolean);
  const inA = new Set(a),
    inB = new Set(b);
  return { removed: a.filter((l) => !inB.has(l)), added: b.filter((l) => !inA.has(l)) };
}

export type Seg = { text: string; kind: "same" | "del" | "add" };

/** Word-level diff of two short texts (longest common subsequence), merged into runs. */
export function wordDiff(before: string, after: string): Seg[] {
  const a = before.split(/(\s+)/).filter(Boolean),
    b = after.split(/(\s+)/).filter(Boolean);
  if (a.length * b.length > 250_000)
    return [
      { text: before, kind: "del" },
      { text: after, kind: "add" },
    ];
  const L = Array.from({ length: a.length + 1 }, () => new Array<number>(b.length + 1).fill(0));
  for (let i = a.length - 1; i >= 0; i--)
    for (let j = b.length - 1; j >= 0; j--)
      L[i]![j] = a[i] === b[j] ? L[i + 1]![j + 1]! + 1 : Math.max(L[i + 1]![j]!, L[i]![j + 1]!);
  const out: Seg[] = [];
  const push = (text: string, kind: Seg["kind"]) => {
    const last = out[out.length - 1];
    if (last && last.kind === kind) last.text += text;
    else out.push({ text, kind });
  };
  let i = 0,
    j = 0;
  while (i < a.length || j < b.length) {
    if (i < a.length && j < b.length && a[i] === b[j]) {
      push(a[i++]!, "same");
      j++;
    } else if (i < a.length && (j >= b.length || L[i + 1]![j]! >= L[i]![j + 1]!))
      push(a[i++]!, "del");
    else push(b[j++]!, "add");
  }
  return out;
}

function Swap({ before, after }: { before: string; after: string }) {
  return (
    <div className="flex flex-wrap items-center gap-x-2 gap-y-1 text-sm">
      <span className="text-muted-foreground line-through decoration-red-500/70">
        {before || "–"}
      </span>
      <ArrowRight className="size-3.5 text-muted-foreground" />
      <span className="font-medium text-emerald-600 dark:text-emerald-400">{after || "–"}</span>
    </div>
  );
}

function ChangeView({
  c,
  open,
}: {
  c: MetaChange;
  open: (images: string[], i: number, label: string) => void;
}) {
  const [more, setMore] = useState(false);
  switch (c.field) {
    case "icon":
      return (
        <div className="flex items-center gap-3">
          <img
            src={sized(String(c.before), 128)}
            alt="Old icon"
            className="size-12 rounded-[22%] border opacity-80"
          />
          <ArrowRight className="size-4 text-muted-foreground" />
          <img
            src={sized(String(c.after), 128)}
            alt="New icon"
            className="size-12 rounded-[22%] border"
          />
        </div>
      );
    case "screenshots":
    case "ipadScreenshots": {
      const before = (c.before as string[]) ?? [],
        after = (c.after as string[]) ?? [];
      return (
        <div className="space-y-2">
          {[
            ["Before", before],
            ["After", after],
          ].map(([label, urls]) => (
            <div key={label as string}>
              <p className="mb-1 text-xs font-medium text-muted-foreground">
                {label as string} · {(urls as string[]).length}
              </p>
              <Screenshots
                urls={urls as string[]}
                height={110}
                label={`${label} screenshot`}
                onOpen={(i) => open(urls as string[], i, `${label as string} this change`)}
              />
            </div>
          ))}
        </div>
      );
    }
    case "description": {
      const d = lineDiff(String(c.before ?? ""), String(c.after ?? ""));
      // A reworded paragraph pairs with the one that replaced it: show just the words that changed.
      const pairs = Math.min(d.removed.length, d.added.length);
      const rows: { kind: "pair" | "del" | "add"; a: string; b: string }[] = [
        ...d.removed
          .slice(0, pairs)
          .map((r, i) => ({ kind: "pair" as const, a: r, b: d.added[i] ?? "" })),
        ...d.removed.slice(pairs).map((r) => ({ kind: "del" as const, a: r, b: "" })),
        ...d.added.slice(pairs).map((r) => ({ kind: "add" as const, a: "", b: r })),
      ];
      const shown = more ? rows : rows.slice(0, 3);
      return (
        <div className="space-y-1.5 text-sm">
          {shown.map((r, i) =>
            r.kind === "pair" ? (
              <p key={i} className="rounded-sm bg-muted/60 px-2 py-1">
                {wordDiff(r.a, r.b).map((s, k) =>
                  s.kind === "same" ? (
                    <span key={k}>{s.text}</span>
                  ) : s.kind === "del" ? (
                    <del
                      key={k}
                      className="bg-red-500/15 text-muted-foreground decoration-red-500/70"
                    >
                      {s.text}
                    </del>
                  ) : (
                    <ins key={k} className="bg-emerald-500/20 no-underline">
                      {s.text}
                    </ins>
                  ),
                )}
              </p>
            ) : r.kind === "del" ? (
              <p
                key={i}
                className="rounded-sm bg-red-500/10 px-2 py-1 text-muted-foreground line-through"
              >
                {r.a}
              </p>
            ) : (
              <p key={i} className="rounded-sm bg-emerald-500/10 px-2 py-1">
                {r.b}
              </p>
            ),
          )}
          {rows.length > 3 && (
            <button onClick={() => setMore((v) => !v)} className="min-h-9 text-sm text-primary">
              {more ? "Show less" : `Show all ${rows.length} changed paragraphs`}
            </button>
          )}
        </div>
      );
    }
    case "version": {
      const after = c.after as { version: string | null; notes: string | null };
      return (
        <div className="space-y-1">
          <Swap before={String(c.before ?? "")} after={after?.version ?? ""} />
          {after?.notes && (
            <p className="line-clamp-3 text-sm whitespace-pre-line text-muted-foreground">
              {after.notes}
            </p>
          )}
        </div>
      );
    }
    default:
      return <Swap before={String(c.before ?? "")} after={String(c.after ?? "")} />;
  }
}

export function HistoryTimeline({
  entries,
  open,
}: {
  entries: MetaEntry[];
  open: (images: string[], i: number, label: string) => void;
}) {
  return (
    <ol className="relative space-y-5 border-l pl-5">
      {entries.map((e) => (
        <li key={e.at} className="relative">
          <span
            className={cn(
              "absolute top-1.5 -left-[25px] size-2.5 rounded-full border-2 border-card",
              e.first ? "bg-muted-foreground" : "bg-primary",
            )}
          />
          <p className="text-xs font-medium text-muted-foreground">{day(e.at)}</p>
          {e.first ? (
            <p className="mt-1 text-sm">
              Started tracking this listing
              {e.snapshot.version ? ` at version ${e.snapshot.version}` : ""}.
            </p>
          ) : (
            <div className="mt-1 space-y-3">
              {e.changes.map((c) => (
                <div key={c.field} className="space-y-1.5">
                  <p className="text-sm font-semibold">{FIELD_LABEL[c.field]}</p>
                  <ChangeView c={c} open={open} />
                </div>
              ))}
            </div>
          )}
        </li>
      ))}
    </ol>
  );
}

/** Screenshots (tap to enlarge), description, and the listing's change history. */
export function ListingCards({ appId, country }: { appId: number; country: string }) {
  const q = useQuery({
    queryKey: ["meta-history", appId, country],
    queryFn: () => metaHistory(appId, country),
    staleTime: 30 * 60_000,
  });
  const [box, setBox] = useState<{ images: string[]; i: number; label?: string } | null>(null);
  const [full, setFull] = useState(false);
  const now = q.data?.entries[0]?.snapshot;
  const changes = q.data?.entries.filter((e) => !e.first).length ?? 0;
  const shots = now?.screenshots.length ? now.screenshots : (now?.ipadScreenshots ?? []);

  return (
    <>
      <div className="grid gap-6 lg:grid-cols-2">
        <Card title="Listing">
          {q.isLoading && <p className="text-sm text-muted-foreground">Loading…</p>}
          {q.isError && (
            <p className="text-sm text-muted-foreground">
              Couldn't load the listing. Try again later.
            </p>
          )}
          {now && (
            <div className="space-y-4">
              {shots.length > 0 ? (
                <Screenshots urls={shots} onOpen={(i) => setBox({ images: shots, i })} />
              ) : (
                <p className="text-sm text-muted-foreground">No screenshots in this country.</p>
              )}
              <div>
                <p className={cn("text-sm whitespace-pre-line", !full && "line-clamp-5")}>
                  {now.description || "No description."}
                </p>
                {now.description.length > 280 && (
                  <button
                    onClick={() => setFull((v) => !v)}
                    className="min-h-9 text-sm text-primary"
                  >
                    {full ? "Less" : "More"}
                  </button>
                )}
              </div>
            </div>
          )}
        </Card>
        <Card
          title={
            <span className="inline-flex items-center gap-2">
              <History className="size-4" /> History
            </span>
          }
          action={
            q.data?.since && (
              <span className="text-xs text-muted-foreground">
                {changes ? `${changes} change${changes === 1 ? "" : "s"} · ` : ""}since{" "}
                {day(q.data.since)}
              </span>
            )
          }
        >
          {q.data && (
            <div className="space-y-4">
              <HistoryTimeline
                entries={q.data.entries}
                open={(images, i, label) => setBox({ images, i, label })}
              />
              {!changes && (
                <p className="rounded-md bg-muted px-3 py-2 text-xs text-muted-foreground">
                  The listing is checked every day. When the icon, name, screenshots, description or
                  version change, the old and new versions show up here.
                </p>
              )}
            </div>
          )}
        </Card>
      </div>
      <Lightbox
        images={box?.images ?? []}
        index={box ? box.i : null}
        label={box?.label}
        onClose={() => setBox(null)}
      />
    </>
  );
}
