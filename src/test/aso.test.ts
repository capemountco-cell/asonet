import { describe, expect, it } from "vitest";

import { starSplit, toStoreApp } from "@/lib/aso/apple";
import { COUNTRIES, countryName, flag } from "@/lib/aso/countries";
import { rankDelta, seriesStyle } from "@/lib/aso/format";
import { formatCode, normalize, parseCode } from "@/lib/aso/workspace";

describe("workspace", () => {
  it("reads a backup from the iOS app and fills what it lacks", () => {
    const ws = normalize({
      version: 1,
      exportedAt: "2026-12-01T10:00:00Z",
      apps: [
        {
          appId: 389801252,
          country: "gb",
          name: "Instagram",
          developer: "Instagram, Inc.",
          addedAt: "2026-11-01T00:00:00Z",
          keywords: [{ term: "photo", addedAt: "2026-11-02T00:00:00Z" }],
        },
        { name: "no id" },
      ],
    });
    expect(ws.apps).toHaveLength(1);
    const app = ws.apps[0]!;
    expect(app.competitorIds).toEqual([]);
    expect(app.draftTitle).toBe("");
    expect(app.keywords[0]!.snapshots).toEqual([]);
    expect(app.keywords[0]!.competitorPositions).toEqual({});
  });

  it("round-trips recovery codes in the phone's format", () => {
    const d = { deviceId: "web-0123456789abcdef", secret: "a".repeat(48) };
    expect(parseCode(formatCode(d))).toEqual(d);
    expect(parseCode("ASO1-short.x")).toBeNull();
    expect(parseCode("hello")).toBeNull();
  });
});

describe("App Store data", () => {
  it("maps a lookup result", () => {
    const a = toStoreApp({
      trackId: 1,
      trackName: "X",
      artistName: "Dev",
      artworkUrl100: "i",
      averageUserRating: 4.5,
      userRatingCount: 10,
      primaryGenreId: 6008,
      primaryGenreName: "Photo & Video",
    });
    expect(a).toMatchObject({
      id: 1,
      name: "X",
      developer: "Dev",
      rating: 4.5,
      ratings: 10,
      genreId: 6008,
    });
    expect(toStoreApp({})).toBeNull();
  });
  it("splits stars", () => {
    expect(starSplit([{ rating: 5 }, { rating: 5 }, { rating: 1 }, { rating: 9 }])).toEqual([
      1, 0, 0, 0, 2,
    ]);
  });
  it("knows all 174 storefronts", () => {
    expect(COUNTRIES).toHaveLength(174);
    expect(countryName("gb")).toBe("United Kingdom");
    expect(flag("us")).toBe("🇺🇸");
  });
});

describe("formatting", () => {
  it("styles any number of series", () => {
    expect(seriesStyle(0).dash).toBeUndefined();
    expect(seriesStyle(12).dash).toBe("6 4");
    expect(seriesStyle(12).color).toBe(seriesStyle(2).color);
  });
  it("counts rank moves upward as positive", () => {
    expect(rankDelta(10, 4)).toBe(6);
    expect(rankDelta(null, 4)).toBeNull();
  });
});
