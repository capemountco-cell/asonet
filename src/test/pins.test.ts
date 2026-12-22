import { afterEach, describe, expect, it, vi } from "vitest";

import { headline } from "@/components/aso/appCards";
import {
  followApp,
  getWorkspace,
  normalize,
  orderByPins,
  pinKey,
  removeApp,
  restoreApp,
  togglePin,
} from "@/lib/aso/workspace";

const app = (appId: number) => ({ appId, country: "us" });

describe("pins", () => {
  afterEach(() => vi.useRealTimers());

  it("orders pinned apps first, in pin order", () => {
    const r = orderByPins([app(1), app(2), app(3), app(4)], ["4|us", "2|us", "9|us"]);
    expect(r.pinned.map((a) => a.appId)).toEqual([4, 2]);
    expect(r.others.map((a) => a.appId)).toEqual([1, 3]);
    expect(pinKey({ appId: 7, country: "GB" })).toBe("7|gb");
  });

  it("reads pins from an iOS backup", () => {
    expect(normalize({ apps: [], pinnedApps: ["1|us", 3] }).pinnedApps).toEqual(["1|us"]);
    expect(normalize({ apps: [] }).pinnedApps).toEqual([]);
  });

  it("pins, deletes and undoes a delete in place", () => {
    vi.useFakeTimers(); // keep the debounced cloud sync from running
    const store = (id: number) => ({
      id,
      name: `App ${id}`,
      developer: "",
      icon: "",
      genreId: null,
    });
    [11, 12, 13].forEach((id) => followApp(store(id)));
    const second = getWorkspace().apps.find((a) => a.appId === 12)!;
    togglePin(second);
    expect(getWorkspace().pinnedApps).toContain("12|us");
    const removed = removeApp(12)!;
    expect(getWorkspace().apps.map((a) => a.appId)).not.toContain(12);
    expect(getWorkspace().pinnedApps).not.toContain("12|us");
    restoreApp(removed);
    expect(
      getWorkspace()
        .apps.map((a) => a.appId)
        .slice(-3),
    ).toEqual([11, 12, 13]);
    expect(getWorkspace().pinnedApps).toContain("12|us");
  });

  it("picks the best chart for the headline", () => {
    expect(headline({ topfree: 64, topgrossing: 12 })).toEqual({ chart: "Top Grossing", rank: 12 });
    expect(headline({})).toBeNull();
    expect(headline(undefined)).toBeNull();
  });
});
