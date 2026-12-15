// The user's workspace: followed apps, their keywords and the apps they compare against. It is the
// same JSON the iOS and Mac apps back up (WorkspaceBackup, version 1), kept in localStorage and
// synced through the aso-sync function under a recovery code (ASO1-<deviceId>.<secret>), so the
// web app and the phone can share one workspace.
import { useSyncExternalStore } from "react";
import { syncBackup, syncRestore } from "./server";

export type Snapshot = { date: string; position?: number | null };
export type Keyword = {
  term: string;
  addedAt: string;
  volume?: number | null;
  difficulty?: number | null;
  opportunity?: number | null;
  resultCount?: number | null;
  competitorPositions: Record<string, number>;
  snapshots: Snapshot[];
};
export type WorkspaceApp = {
  appId: number;
  country: string;
  name: string;
  developer: string;
  iconURL?: string | null;
  addedAt: string;
  competitorIds: number[];
  draftTitle: string;
  draftSubtitle: string;
  draftKeywords: string;
  keywords: Keyword[];
  /** Web only (ignored by the iOS decoder): Apple's primary genre, for category charts. */
  genreId?: number | null;
};
/** A Compare screen saved under a label (SavedCompareView in the iOS app). Values follow iOS:
 * metric "chart" | "keyword", chartKind "topFree" | "topPaid" | "topGrossing", range "7d" etc. */
export type SavedView = {
  id: string;
  label: string;
  savedAt: string;
  metric: "chart" | "keyword";
  country: string;
  extraCountries: string[];
  term?: string | null;
  chartKind?: string | null;
  category?: boolean | null;
  range?: string | null;
  apps: { id: number; name: string; iconURL?: string | null; genreId?: number | null }[];
};
export type Workspace = {
  version: 1;
  exportedAt: string;
  apps: WorkspaceApp[];
  compareViews?: SavedView[];
  /** Pinned apps as "appId|country", first pinned first (same keys as iOS). */
  pinnedApps?: string[];
};

const KEY = "aso.workspace.v1";
const DEVICE = "aso.device.v1";
const EMPTY: Workspace = {
  version: 1,
  exportedAt: new Date(0).toISOString().replace(/\.\d+Z$/, "Z"),
  apps: [],
};

/** Swift's .iso8601 date strategy takes no fractional seconds. */
export const isoNow = () => new Date().toISOString().replace(/\.\d+Z$/, "Z");

// ---- recovery code ----

export type Device = { deviceId: string; secret: string };
const hex = (n: number) =>
  Array.from(crypto.getRandomValues(new Uint8Array(n)), (b) =>
    b.toString(16).padStart(2, "0"),
  ).join("");
export const formatCode = (d: Device) => `ASO1-${d.deviceId}.${d.secret}`;
export function parseCode(code: string): Device | null {
  const m = /^ASO1-([A-Za-z0-9-]{16,64})\.([A-Za-z0-9]{24,128})$/.exec(code.trim());
  return m && m[1] && m[2] ? { deviceId: m[1], secret: m[2] } : null;
}

// ---- store ----

let state: Workspace = EMPTY;
let loaded = false;
const listeners = new Set<() => void>();
let syncTimer: ReturnType<typeof setTimeout> | undefined;
export type SyncState = {
  status: "idle" | "saving" | "saved" | "error";
  at?: string | undefined;
  error?: string | undefined;
};
let sync: SyncState = { status: "idle" };

function load() {
  if (loaded || typeof window === "undefined") return;
  loaded = true;
  try {
    const raw = localStorage.getItem(KEY);
    if (raw) state = normalize(JSON.parse(raw));
  } catch {
    state = EMPTY;
  }
}

/** Fills fields an older or foreign backup may lack, so the iOS decoder accepts what we write back. */
export function normalize(raw: unknown): Workspace {
  const r = (raw ?? {}) as Partial<Workspace>;
  const apps = (Array.isArray(r.apps) ? r.apps : [])
    .filter((a) => a && Number.isInteger(a.appId))
    .map((a) => ({
      appId: a.appId,
      country: typeof a.country === "string" ? a.country : "us",
      name: a.name ?? "",
      developer: a.developer ?? "",
      iconURL: a.iconURL ?? null,
      addedAt: a.addedAt ?? isoNow(),
      competitorIds: Array.isArray(a.competitorIds) ? a.competitorIds.filter(Number.isInteger) : [],
      draftTitle: a.draftTitle ?? "",
      draftSubtitle: a.draftSubtitle ?? "",
      draftKeywords: a.draftKeywords ?? "",
      keywords: (Array.isArray(a.keywords) ? a.keywords : [])
        .filter((k) => k && typeof k.term === "string")
        .map((k) => ({
          ...k,
          addedAt: k.addedAt ?? isoNow(),
          competitorPositions: k.competitorPositions ?? {},
          snapshots: Array.isArray(k.snapshots) ? k.snapshots : [],
        })),
      genreId: a.genreId ?? null,
    }));
  return {
    version: 1,
    exportedAt: r.exportedAt ?? isoNow(),
    apps,
    compareViews: normalizeViews(r.compareViews),
    pinnedApps: Array.isArray(r.pinnedApps)
      ? r.pinnedApps.filter((k): k is string => typeof k === "string")
      : [],
  };
}

export function normalizeViews(raw: unknown): SavedView[] {
  if (!Array.isArray(raw)) return [];
  return raw
    .filter((v) => v && typeof v.id === "string" && Array.isArray(v.apps))
    .map((v) => ({
      id: v.id,
      label: typeof v.label === "string" && v.label ? v.label : "Comparison",
      savedAt: typeof v.savedAt === "string" ? v.savedAt : isoNow(),
      metric: v.metric === "keyword" ? "keyword" : "chart",
      country: typeof v.country === "string" ? v.country : "us",
      extraCountries: Array.isArray(v.extraCountries)
        ? v.extraCountries.filter((c: unknown) => typeof c === "string")
        : [],
      term: typeof v.term === "string" ? v.term : null,
      chartKind: typeof v.chartKind === "string" ? v.chartKind : null,
      category: typeof v.category === "boolean" ? v.category : null,
      range: typeof v.range === "string" ? v.range : null,
      apps: (v.apps as SavedView["apps"])
        .filter((a) => a && Number.isInteger(a.id))
        .map((a) => ({
          id: a.id,
          name: a.name ?? `App ${a.id}`,
          iconURL: a.iconURL ?? null,
          genreId: a.genreId ?? null,
        })),
    }));
}

function emit() {
  for (const l of listeners) l();
}

function commit(next: Workspace, push = true) {
  state = { ...next, exportedAt: isoNow() };
  try {
    localStorage.setItem(KEY, JSON.stringify(state));
  } catch {
    /* storage full or blocked: keep in memory */
  }
  emit();
  if (push) scheduleSync();
}

export function getDevice(): Device {
  try {
    const d = JSON.parse(localStorage.getItem(DEVICE) ?? "null");
    if (d?.deviceId && d?.secret) return d;
  } catch {
    /* fall through */
  }
  const d = { deviceId: `web-${hex(10)}`, secret: hex(24) };
  localStorage.setItem(DEVICE, JSON.stringify(d));
  return d;
}

function scheduleSync() {
  clearTimeout(syncTimer);
  syncTimer = setTimeout(pushNow, 1500);
}

export async function pushNow() {
  const d = getDevice();
  sync = { status: "saving" };
  emit();
  try {
    const { apps, ...rest } = state;
    const r = await syncBackup(d.deviceId, d.secret, { ...rest, apps });
    sync = { status: "saved", at: r.updatedAt };
  } catch (e) {
    sync = { status: "error", error: (e as Error).message };
  }
  emit();
}

/** Switch to the workspace saved under another recovery code (from the phone, say). */
export async function applyRecoveryCode(code: string): Promise<number> {
  const d = parseCode(code);
  if (!d) throw new Error("That isn't a recovery code. It starts with ASO1-.");
  const r = await syncRestore(d.deviceId, d.secret);
  localStorage.setItem(DEVICE, JSON.stringify(d));
  const ws = r.payload ? normalize(r.payload) : state;
  commit(ws, !r.payload);
  sync = { status: "saved", at: r.updatedAt };
  emit();
  return ws.apps.length;
}

const subscribe = (l: () => void) => {
  load();
  listeners.add(l);
  return () => listeners.delete(l);
};

export function useWorkspace(): Workspace {
  return useSyncExternalStore(
    subscribe,
    () => (load(), state),
    () => EMPTY,
  );
}
export function useSyncState(): SyncState {
  return useSyncExternalStore(
    subscribe,
    () => sync,
    () => sync,
  );
}
export const getWorkspace = () => (load(), state);

// ---- edits ----

const update = (fn: (apps: WorkspaceApp[]) => WorkspaceApp[]) =>
  commit({ ...getWorkspace(), apps: fn(getWorkspace().apps) });
const editApp = (appId: number, fn: (a: WorkspaceApp) => WorkspaceApp) =>
  update((apps) => apps.map((a) => (a.appId === appId ? fn(a) : a)));

export function followApp(
  a: { id: number; name: string; developer: string; icon: string; genreId: number | null },
  country = "us",
) {
  if (getWorkspace().apps.some((x) => x.appId === a.id)) return;
  update((apps) => [
    ...apps,
    {
      appId: a.id,
      country,
      name: a.name,
      developer: a.developer,
      iconURL: a.icon,
      addedAt: isoNow(),
      competitorIds: [],
      draftTitle: "",
      draftSubtitle: "",
      draftKeywords: "",
      keywords: [],
      genreId: a.genreId,
    },
  ]);
}
export const unfollowApp = (appId: number) =>
  update((apps) => apps.filter((a) => a.appId !== appId));
export const setCountry = (appId: number, country: string) =>
  editApp(appId, (a) => ({ ...a, country }));

export const addCompetitor = (appId: number, other: number) =>
  editApp(appId, (a) =>
    a.competitorIds.includes(other) || other === appId
      ? a
      : { ...a, competitorIds: [...a.competitorIds, other] },
  );
export const removeCompetitor = (appId: number, other: number) =>
  editApp(appId, (a) => ({ ...a, competitorIds: a.competitorIds.filter((x) => x !== other) }));

export const normTerm = (t: string) => t.trim().replace(/\s+/g, " ").toLowerCase();
export function addKeywords(appId: number, text: string): number {
  const terms = [
    ...new Set(
      text
        .split(/[,\n]/)
        .map(normTerm)
        .filter((t) => t && t.length <= 100),
    ),
  ];
  let added = 0;
  editApp(appId, (a) => {
    const have = new Set(a.keywords.map((k) => k.term));
    const fresh = terms.filter((t) => !have.has(t));
    added = fresh.length;
    return {
      ...a,
      keywords: [
        ...a.keywords,
        ...fresh.map((term) => ({
          term,
          addedAt: isoNow(),
          competitorPositions: {},
          snapshots: [],
        })),
      ],
    };
  });
  return added;
}
export const removeKeyword = (appId: number, term: string) =>
  editApp(appId, (a) => ({ ...a, keywords: a.keywords.filter((k) => k.term !== term) }));

/** Keep the newest rank of a keyword on the device too, one snapshot a day, as the iOS app does. */
export function recordPosition(
  appId: number,
  term: string,
  position: number | null,
  competitorPositions: Record<string, number>,
) {
  const day = isoNow().slice(0, 10);
  editApp(appId, (a) => ({
    ...a,
    keywords: a.keywords.map((k) => {
      if (k.term !== term) return k;
      const last = k.snapshots.at(-1);
      if (last?.date.slice(0, 10) === day && last.position === position) return k;
      const snaps = last?.date.slice(0, 10) === day ? k.snapshots.slice(0, -1) : k.snapshots;
      return {
        ...k,
        competitorPositions,
        snapshots: [...snaps, { date: isoNow(), position }].slice(-400),
      };
    }),
  }));
}

// ---- saved Compare views ----

/** "frenzy vs PineDrama", "frenzy vs 6 others", plus the search term. Same rule as iOS. */
export function suggestedLabel(names: string[], metric: string, term?: string | null): string {
  const n = names.map((x) => x.trim()).filter(Boolean);
  const base =
    n.length === 0
      ? "Comparison"
      : n.length === 1
        ? n[0]!
        : n.length === 2
          ? `${n[0]} vs ${n[1]}`
          : `${n[0]} vs ${n.length - 1} others`;
  const t = term?.trim();
  return metric === "keyword" && t ? `${base} · “${t}”` : base;
}
export const cleanLabel = (raw: string, fallback: string) =>
  (raw.trim().replace(/\s+/g, " ") || fallback).slice(0, 80);

export function filterViews(list: SavedView[], query: string): SavedView[] {
  const q = query.trim().toLowerCase();
  if (!q) return list;
  return list.filter(
    (v) =>
      v.label.toLowerCase().includes(q) ||
      v.apps.some((a) => a.name.toLowerCase().includes(q)) ||
      (v.term ?? "").toLowerCase().includes(q),
  );
}

const setViews = (fn: (v: SavedView[]) => SavedView[]) => {
  const ws = getWorkspace();
  commit({ ...ws, compareViews: fn(ws.compareViews ?? []) });
};
export const newViewId = () =>
  typeof crypto.randomUUID === "function" ? crypto.randomUUID() : `v-${hex(12)}`;
export const saveView = (view: SavedView) =>
  setViews((list) =>
    [view, ...list.filter((v) => v.id !== view.id)].sort((a, b) =>
      b.savedAt.localeCompare(a.savedAt),
    ),
  );
export const renameView = (id: string, label: string) =>
  setViews((list) =>
    list.map((v) => (v.id === id ? { ...v, label: cleanLabel(label, v.label) } : v)),
  );
export const deleteView = (id: string) => setViews((list) => list.filter((v) => v.id !== id));
export function duplicateView(id: string) {
  const v = (getWorkspace().compareViews ?? []).find((x) => x.id === id);
  if (v)
    saveView({
      ...v,
      id: newViewId(),
      label: cleanLabel(`${v.label} copy`, v.label),
      savedAt: isoNow(),
    });
}

// ---- pins and undo ----

export const pinKey = (a: { appId: number; country: string }) =>
  `${a.appId}|${a.country.toLowerCase()}`;

/** Pinned apps first (in pin order), then the rest as added. Same rule as iOS. */
export function orderByPins<T extends { appId: number; country: string }>(
  apps: T[],
  pins: string[],
): { pinned: T[]; others: T[] } {
  const rank = new Map(pins.map((k, i) => [k, i]));
  const pinned = apps
    .filter((a) => rank.has(pinKey(a)))
    .sort((a, b) => rank.get(pinKey(a))! - rank.get(pinKey(b))!);
  return { pinned, others: apps.filter((a) => !rank.has(pinKey(a))) };
}

export function togglePin(app: WorkspaceApp) {
  const ws = getWorkspace();
  const k = pinKey(app);
  const pins = ws.pinnedApps ?? [];
  commit({ ...ws, pinnedApps: pins.includes(k) ? pins.filter((x) => x !== k) : [...pins, k] });
}

export type Removed = { app: WorkspaceApp; index: number; pinIndex: number };

/** Unfollows an app and returns what Undo needs to put it back where it was. */
export function removeApp(appId: number): Removed | null {
  const ws = getWorkspace();
  const index = ws.apps.findIndex((a) => a.appId === appId);
  const app = ws.apps[index];
  if (!app) return null;
  const pins = ws.pinnedApps ?? [];
  const pinIndex = pins.indexOf(pinKey(app));
  commit({
    ...ws,
    apps: ws.apps.filter((a) => a.appId !== appId),
    pinnedApps: pins.filter((k) => k !== pinKey(app)),
  });
  return { app, index, pinIndex };
}

export function restoreApp(r: Removed) {
  const ws = getWorkspace();
  if (ws.apps.some((a) => a.appId === r.app.appId)) return;
  const apps = [...ws.apps];
  apps.splice(Math.min(r.index, apps.length), 0, r.app);
  const pins = [...(ws.pinnedApps ?? [])];
  if (r.pinIndex >= 0) pins.splice(Math.min(r.pinIndex, pins.length), 0, pinKey(r.app));
  commit({ ...ws, apps, pinnedApps: pins });
}
