import { describe, expect, it } from "vitest";
import { ServerError, seoPaused, top10 } from "@/lib/aso/server";

describe("seo helpers", () => {
  it("counts the top 10", () => {
    expect(
      top10({ pos1: 3, pos2to3: 4, pos4to10: 10, pos11to100: 80, keywords: 97, searchVolume: 1 }),
    ).toBe(17);
  });
  it("knows a paused account", () => {
    expect(seoPaused(new ServerError("paused", 402))).toBe(true);
    expect(seoPaused(new ServerError("nope", 502))).toBe(false);
    expect(seoPaused(new Error("x"))).toBe(false);
  });
});
