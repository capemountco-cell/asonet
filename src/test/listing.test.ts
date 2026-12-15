import { describe, expect, it } from "vitest";

import { lineDiff, sized } from "@/components/aso/listing";

describe("listing helpers", () => {
  it("asks Apple's image service for another width", () => {
    expect(sized("https://is1-ssl.mzstatic.com/image/thumb/P/v4/a/1.png/392x696bb.jpg", 1200)).toBe(
      "https://is1-ssl.mzstatic.com/image/thumb/P/v4/a/1.png/1200x0w.jpg",
    );
  });
  it("lists lines that were removed and added", () => {
    expect(lineDiff("Fast\nFun\n\nFree", "Fast\nVery fun\nFree")).toEqual({
      removed: ["Fun"],
      added: ["Very fun"],
    });
  });
});

describe("wordDiff", () => {
  it("marks only the words that changed", async () => {
    const { wordDiff } = await import("@/components/aso/listing");
    expect(wordDiff("propel your interests today", "propel your curiosity today")).toEqual([
      { text: "propel your ", kind: "same" },
      { text: "interests", kind: "del" },
      { text: "curiosity", kind: "add" },
      { text: " today", kind: "same" },
    ]);
  });
});
