import { describe, expect, it } from "vitest";

import {
  chartDepth,
  feedName,
  GAME_GENRES,
  genreName,
  rowsFromIds,
  serviceChart,
  type StoreApp,
} from "@/lib/aso/apple";

const app = (id: number): StoreApp => ({
  id,
  name: `App ${id}`,
  developer: "Dev",
  icon: "",
  rating: null,
  ratings: null,
  genre: "Games",
  genreId: 6014,
  price: "Free",
  url: "",
});

describe("charts", () => {
  it("names iPad charts", () => {
    expect(feedName("topfree", "ipad")).toBe("topfreeipadapplications");
    expect(feedName("toppaid")).toBe("toppaidapplications");
    expect(serviceChart("topgrossing", "ipad")).toBe("topgrossingipad");
    expect(serviceChart("topfree")).toBe("topfree");
  });

  it("knows the Games sub-categories and depths", () => {
    expect(GAME_GENRES).toHaveLength(18);
    expect(genreName(7012)).toBe("Puzzle");
    expect(genreName(6014)).toBe("Games");
    expect(chartDepth("topfree")).toBe(200);
    expect(chartDepth("toppaid")).toBe(100);
  });

  it("keeps ranks to #200 when a lookup misses an app", () => {
    const ids = Array.from({ length: 200 }, (_, i) => 1000 + i + 1);
    const rows = rowsFromIds(ids, ids.filter((id) => id !== 1005).map(app));
    expect(rows).toHaveLength(199);
    expect(rows.find((r) => r.id === 1140)?.rank).toBe(140);
    expect(rows.at(-1)?.rank).toBe(200);
  });
});
