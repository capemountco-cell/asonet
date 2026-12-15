import { useSyncExternalStore } from "react";

// Counts network requests in flight so the header can show a loading bar.

let active = 0;
const listeners = new Set<() => void>();

function emit() {
  for (const l of listeners) l();
}

/** Runs `work` and counts it as loading until it settles. */
export async function tracked<T>(work: () => Promise<T>): Promise<T> {
  active += 1;
  emit();
  try {
    return await work();
  } finally {
    active -= 1;
    emit();
  }
}

export function activeLoads() {
  return active;
}

export function useLoading(): boolean {
  return useSyncExternalStore(
    (l) => {
      listeners.add(l);
      return () => listeners.delete(l);
    },
    () => active > 0,
    () => false,
  );
}
