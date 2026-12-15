import { describe, expect, it } from "vitest";

import { chartToKind, kindToChart, toWebRange, viewSummary } from "@/components/aso/savedViews";
import {
  cleanLabel,
  filterViews,
  normalize,
  suggestedLabel,
  type SavedView,
} from "@/lib/aso/workspace";

const view: SavedView = {
  id: "v1",
  label: "Social video",
  savedAt: "2026-12-15T11:00:00Z",
  metric: "chart",
  country: "us",
  extraCountries: ["gb"],
  term: null,
  chartKind: "topGrossing",
  category: true,
  range: "30d",
  apps: [{ id: 1, name: "GoWish", iconURL: null, genreId: null }],
};

describe("saved compare views", () => {
  it("suggests labels like the iOS app", () => {
    expect(suggestedLabel([], "chart")).toBe("Comparison");
    expect(suggestedLabel(["frenzy", "PineDrama"], "chart")).toBe("frenzy vs PineDrama");
    expect(suggestedLabel(["a", "b", "c", "d"], "chart")).toBe("a vs 3 others");
    expect(suggestedLabel(["A", "B"], "keyword", "photo")).toBe("A vs B · “photo”");
  });

  it("cleans labels", () => {
    expect(cleanLabel("  Social   video  ", "x")).toBe("Social video");
    expect(cleanLabel("  ", "fallback")).toBe("fallback");
    expect(cleanLabel("a".repeat(200), "").length).toBe(80);
  });

  it("searches labels, apps and terms", () => {
    expect(filterViews([view], "social")).toHaveLength(1);
    expect(filterViews([view], "gowish")).toHaveLength(1);
    expect(filterViews([view], "camera")).toHaveLength(0);
  });

  it("keeps views from an iOS backup and drops broken ones", () => {
    const ws = normalize({
      version: 1,
      exportedAt: "2026-01-01T00:00:00Z",
      apps: [],
      compareViews: [view, { id: 3 }, { id: "x", label: "No apps" }],
    });
    expect(ws.compareViews).toEqual([view]);
    expect(normalize({ apps: [] }).compareViews).toEqual([]);
  });

  it("maps chart and range values between iOS and the web", () => {
    expect(chartToKind("topfree")).toBe("topFree");
    expect(kindToChart("topGrossing")).toBe("topgrossing");
    expect(kindToChart(null)).toBeUndefined();
    expect(toWebRange("48h")).toBe("72h");
    expect(toWebRange("30d")).toBe("30d");
    expect(viewSummary(view)).toContain("Grossing · Category");
  });
});
