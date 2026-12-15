import { useSyncExternalStore } from "react";

/** Light, dark or follow the device. */
export type Appearance = "system" | "light" | "dark";
/** The three dark looks: almost black, charcoal and grey. */
export type DarkTheme = "black" | "charcoal" | "graphite";

export const APPEARANCES: Appearance[] = ["system", "light", "dark"];
export const DARK_THEMES: {
  id: DarkTheme;
  label: string;
  canvas: string;
  card: string;
  border: string;
}[] = [
  { id: "black", label: "Black", canvas: "#0A0A0A", card: "#161616", border: "#2A2A2A" },
  { id: "charcoal", label: "Charcoal", canvas: "#141517", card: "#1C1D20", border: "#303236" },
  { id: "graphite", label: "Graphite", canvas: "#202226", card: "#2A2D32", border: "#42464D" },
];

const KEY_MODE = "aso.appearance";
const KEY_THEME = "aso.darkTheme";

export type ThemeState = { appearance: Appearance; darkTheme: DarkTheme };

export function parseTheme(mode: string | null, raw: string | null): ThemeState {
  const theme = raw === "navy" ? "charcoal" : raw;
  return {
    appearance: (APPEARANCES as string[]).includes(mode ?? "") ? (mode as Appearance) : "system",
    darkTheme: DARK_THEMES.some((t) => t.id === theme) ? (theme as DarkTheme) : "black",
  };
}

/** Whether the page should be dark for this setting and device preference. */
export function isDark(appearance: Appearance, prefersDark: boolean): boolean {
  return appearance === "dark" || (appearance === "system" && prefersDark);
}

const listeners = new Set<() => void>();
let state: ThemeState = { appearance: "system", darkTheme: "black" };
let loaded = false;

function load() {
  if (loaded || typeof window === "undefined") return;
  loaded = true;
  try {
    state = parseTheme(localStorage.getItem(KEY_MODE), localStorage.getItem(KEY_THEME));
  } catch {
    /* private mode: keep defaults */
  }
  window.matchMedia?.("(prefers-color-scheme: dark)").addEventListener?.("change", apply);
}

function apply() {
  if (typeof document === "undefined") return;
  const prefers = window.matchMedia?.("(prefers-color-scheme: dark)").matches ?? false;
  const root = document.documentElement;
  root.classList.toggle("dark", isDark(state.appearance, prefers));
  root.dataset["darkTheme"] = state.darkTheme;
}

export function setTheme(next: Partial<ThemeState>) {
  load();
  state = { ...state, ...next };
  try {
    localStorage.setItem(KEY_MODE, state.appearance);
    localStorage.setItem(KEY_THEME, state.darkTheme);
  } catch {
    /* ignore */
  }
  apply();
  listeners.forEach((l) => l());
}

const SERVER: ThemeState = { appearance: "system", darkTheme: "black" };

export function useTheme(): ThemeState {
  return useSyncExternalStore(
    (l) => {
      load();
      listeners.add(l);
      return () => listeners.delete(l);
    },
    () => (load(), state),
    () => SERVER,
  );
}

/** Runs before first paint (inlined in <head>) so a dark page never flashes white. */
export const THEME_BOOT = `(function(){try{var m=localStorage.getItem("${KEY_MODE}")||"system",t=localStorage.getItem("${KEY_THEME}")||"black",d=m==="dark"||(m==="system"&&matchMedia("(prefers-color-scheme: dark)").matches),r=document.documentElement;if(d)r.classList.add("dark");r.dataset.darkTheme=t;}catch(e){}})();`;
