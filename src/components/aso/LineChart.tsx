import { useEffect, useMemo, useRef, useState } from "react";

export type Series = {
  id: string;
  label: string;
  color: string;
  dash?: string | undefined;
  points: { x: number; y: number | null }[];
};

type Props = {
  series: Series[];
  /** "rank": 1 at the top, log scale to 200. "linear": 0 at the bottom. */
  mode?: "rank" | "linear";
  yMax?: number;
  /** A 0–100 series drawn as a soft area behind the lines, on its own right-hand scale (Google Trends). */
  backdrop?: { label: string; points: { x: number; y: number }[] } | null;
  height?: number;
  xFormat?: (x: number) => string;
  yFormat?: (y: number) => string;
  empty?: string;
};

const RANK_TICKS = [1, 5, 10, 25, 50, 100, 200];
const PAD = { l: 44, r: 40, t: 12, b: 26 };

export function LineChart({
  series,
  mode = "rank",
  yMax,
  backdrop,
  height = 280,
  xFormat,
  yFormat,
  empty = "No data yet",
}: Props) {
  const box = useRef<HTMLDivElement>(null);
  const [w, setW] = useState(720);
  const [hover, setHover] = useState<number | null>(null);
  useEffect(() => {
    if (!box.current) return;
    const ro = new ResizeObserver((e) => setW(Math.max(280, e[0]?.contentRect.width ?? 720)));
    ro.observe(box.current);
    return () => ro.disconnect();
  }, []);

  const all = series.flatMap((s) => s.points.filter((p) => p.y != null));
  const xs = [...all.map((p) => p.x), ...(backdrop?.points.map((p) => p.x) ?? [])];
  const x0 = Math.min(...xs),
    x1 = Math.max(...xs);
  const iw = w - PAD.l - PAD.r,
    ih = height - PAD.t - PAD.b;
  const maxRank = Math.max(10, ...all.map((p) => p.y as number));
  const top =
    mode === "rank"
      ? Math.min(200, RANK_TICKS.find((t) => t >= maxRank) ?? 200)
      : (yMax ?? Math.max(1, ...all.map((p) => p.y as number)) * 1.1);
  const X = (x: number) => PAD.l + (x1 === x0 ? iw / 2 : ((x - x0) / (x1 - x0)) * iw);
  const Y = (y: number) =>
    mode === "rank"
      ? PAD.t + (Math.log(Math.min(y, top)) / Math.log(top)) * ih
      : PAD.t + ih - (Math.min(y, top) / top) * ih;
  const ticks =
    mode === "rank"
      ? RANK_TICKS.filter((t) => t <= top)
      : [0, top / 4, top / 2, (3 * top) / 4, top];
  const fmtX =
    xFormat ??
    ((x: number) => new Date(x).toLocaleDateString(undefined, { month: "short", day: "numeric" }));
  const fmtY =
    yFormat ?? ((y: number) => (mode === "rank" ? `#${Math.round(y)}` : String(Math.round(y))));

  const paths = useMemo(
    () =>
      series.map((s) => {
        let d = "";
        let pen = false;
        for (const p of [...s.points].sort((a, b) => a.x - b.x)) {
          if (p.y == null) {
            pen = false;
            continue;
          }
          d += `${pen ? "L" : "M"}${X(p.x).toFixed(1)},${Y(p.y).toFixed(1)}`;
          pen = true;
        }
        return d;
      }),
    // eslint-disable-next-line react-hooks/exhaustive-deps
    [series, w, height, top, x0, x1, mode],
  );

  if (!xs.length) {
    return (
      <div
        ref={box}
        className="flex items-center justify-center rounded-lg bg-muted/40 text-sm text-muted-foreground"
        style={{ height }}
      >
        {empty}
      </div>
    );
  }

  const bx = backdrop?.points ?? [];
  const BY = (v: number) => PAD.t + ih - (v / 100) * ih;
  const bFirst = bx[0],
    bLast = bx[bx.length - 1];
  const area =
    bFirst && bLast
      ? `M${X(bFirst.x)},${PAD.t + ih}` +
        bx.map((p) => `L${X(p.x).toFixed(1)},${BY(p.y).toFixed(1)}`).join("") +
        `L${X(bLast.x)},${PAD.t + ih}Z`
      : "";
  const nTicks = Math.max(2, Math.min(6, Math.floor(iw / 120)));
  const xTicks = Array.from({ length: nTicks }, (_, i) => x0 + ((x1 - x0) * i) / (nTicks - 1));

  // Nearest x across all series for the hover readout.
  const near: number | null =
    hover == null
      ? null
      : xs.reduce((b, x) => (Math.abs(x - hover) < Math.abs(b - hover) ? x : b), xs[0] ?? 0);
  const at = (pts: { x: number; y: number | null }[]): number | null => {
    const first = pts[0];
    if (near == null || !first) return null;
    const p = pts.reduce((b, q) => (Math.abs(q.x - near) < Math.abs(b.x - near) ? q : b), first);
    return Math.abs(p.x - near) <= (x1 - x0) / 40 + 1 ? p.y : null;
  };

  return (
    <div ref={box} className="relative w-full select-none">
      <svg
        width={w}
        height={height}
        role="img"
        aria-label={series.map((s) => s.label).join(", ")}
        onMouseMove={(e) => {
          const r = (e.currentTarget as SVGSVGElement).getBoundingClientRect();
          const px = e.clientX - r.left;
          setHover(x0 + ((px - PAD.l) / iw) * (x1 - x0));
        }}
        onMouseLeave={() => setHover(null)}
      >
        {area && <path d={area} fill="#0E9384" opacity={0.1} />}
        {ticks.map((t) => (
          <g key={t}>
            <line
              x1={PAD.l}
              x2={w - PAD.r}
              y1={Y(t)}
              y2={Y(t)}
              stroke="currentColor"
              className="text-border"
              strokeWidth={1}
            />
            <text
              x={PAD.l - 8}
              y={Y(t) + 4}
              textAnchor="end"
              className="fill-muted-foreground text-[11px]"
            >
              {fmtY(t)}
            </text>
          </g>
        ))}
        {bx.length > 0 &&
          [0, 50, 100].map((v) => (
            <text key={v} x={w - PAD.r + 6} y={BY(v) + 4} className="fill-[#0E9384] text-[10px]">
              {v}
            </text>
          ))}
        {xTicks.map((x, i) => (
          <text
            key={i}
            x={X(x)}
            y={height - 6}
            textAnchor={i === 0 ? "start" : i === xTicks.length - 1 ? "end" : "middle"}
            className="fill-muted-foreground text-[11px]"
          >
            {fmtX(x)}
          </text>
        ))}
        {series.map((s, i) => (
          <path
            key={s.id}
            d={paths[i]}
            fill="none"
            stroke={s.color}
            strokeWidth={2}
            strokeDasharray={s.dash}
            strokeLinejoin="round"
            strokeLinecap="round"
          />
        ))}
        {series.map((s) => {
          const pts = s.points.filter((p) => p.y != null);
          const only = pts.length === 1 ? pts[0] : undefined;
          if (!only) return null;
          return (
            <circle key={s.id + "dot"} cx={X(only.x)} cy={Y(only.y!)} r={3.5} fill={s.color} />
          );
        })}
        {near != null && (
          <line
            x1={X(near)}
            x2={X(near)}
            y1={PAD.t}
            y2={PAD.t + ih}
            stroke="currentColor"
            className="text-muted-foreground"
            strokeDasharray="3 3"
          />
        )}
        {near != null &&
          series.map((s) => {
            const y = at(s.points);
            return y == null ? null : (
              <circle
                key={s.id + "h"}
                cx={X(near)}
                cy={Y(y)}
                r={4}
                fill="white"
                stroke={s.color}
                strokeWidth={2}
              />
            );
          })}
      </svg>
      {near != null && (
        <div
          className="pointer-events-none absolute top-2 z-10 min-w-40 rounded-md border bg-popover px-3 py-2 text-xs shadow-md"
          style={X(near) > w / 2 ? { right: w - X(near) + 12 } : { left: X(near) + 12 }}
        >
          <div className="mb-1 font-medium">{fmtX(near)}</div>
          {series.map((s) => (
            <div key={s.id} className="flex items-center justify-between gap-3">
              <span className="flex items-center gap-1.5 truncate">
                <span
                  className="inline-block size-2 rounded-full"
                  style={{ background: s.color }}
                />
                <span className="max-w-36 truncate">{s.label}</span>
              </span>
              <span className="tabular-nums">
                {at(s.points) == null ? "–" : fmtY(at(s.points)!)}
              </span>
            </div>
          ))}
          {backdrop && at(backdrop.points) != null && (
            <div className="mt-1 flex justify-between gap-3 text-[#0E9384]">
              <span>{backdrop.label}</span>
              <span className="tabular-nums">{Math.round(at(backdrop.points)!)}</span>
            </div>
          )}
        </div>
      )}
    </div>
  );
}
