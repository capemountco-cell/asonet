import { describe, expect, it } from "vitest";

import { isDark, parseTheme } from "@/lib/aso/theme";

describe("theme", () => {
  it("defaults to system and black", () => {
    expect(parseTheme(null, null)).toEqual({ appearance: "system", darkTheme: "black" });
    expect(parseTheme("weird", "pink")).toEqual({ appearance: "system", darkTheme: "black" });
  });
  it("keeps valid values", () => {
    expect(parseTheme("dark", "charcoal")).toEqual({ appearance: "dark", darkTheme: "charcoal" });
    expect(parseTheme("dark", "navy").darkTheme).toBe("charcoal");
    expect(parseTheme("light", "graphite")).toEqual({ appearance: "light", darkTheme: "graphite" });
  });
  it("decides dark from the setting and the device", () => {
    expect(isDark("dark", false)).toBe(true);
    expect(isDark("light", true)).toBe(false);
    expect(isDark("system", true)).toBe(true);
    expect(isDark("system", false)).toBe(false);
  });
});
