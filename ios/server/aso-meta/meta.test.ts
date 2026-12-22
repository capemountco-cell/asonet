import { test } from "node:test";
import assert from "node:assert/strict";
import { averageHash, changed, diff, fingerprint, hamming, imageKey, parseLookup, pngGray, timeline } from "./meta.ts";

const base = {
  trackName: "Bus Fever", sellerName: "Acme", description: "Drive buses.", version: "1.0",
  artworkUrl512: "https://is1-ssl.mzstatic.com/image/thumb/Purple1/v4/aa/AppIcon.png/512x512bb.jpg",
  screenshotUrls: ["https://is2-ssl.mzstatic.com/image/thumb/PurpleSource/v4/1.png/392x696bb.jpg"],
  ipadScreenshotUrls: [], formattedPrice: "Free", primaryGenreName: "Games",
};

test("imageKey drops host and size", () => {
  assert.equal(imageKey("https://is3-ssl.mzstatic.com/image/thumb/P/v4/x/1.png/392x696bb.jpg"), "/image/thumb/P/v4/x/1.png");
  assert.equal(imageKey("https://is1-ssl.mzstatic.com/image/thumb/P/v4/x/1.png/230x0w.webp"), "/image/thumb/P/v4/x/1.png");
});

test("same listing at another size or host is not a change", () => {
  const a = parseLookup(base);
  const b = parseLookup({ ...base, screenshotUrls: ["https://is4-ssl.mzstatic.com/image/thumb/PurpleSource/v4/1.png/600x1300bb.png"] });
  assert.equal(fingerprint(a), fingerprint(b));
  assert.equal(changed(a, b), false);
});

test("diff reports each changed field", () => {
  const a = parseLookup(base);
  const b = parseLookup({ ...base, trackName: "Bus Fever!", description: "Drive more buses.", version: "1.1", releaseNotes: "Fixes",
    screenshotUrls: ["https://is2-ssl.mzstatic.com/image/thumb/PurpleSource/v4/2.png/392x696bb.jpg"] });
  assert.deepEqual(diff(a, b).map((c) => c.field), ["name", "screenshots", "description", "version"]);
  assert.deepEqual(diff(a, b).find((c) => c.field === "version")?.after, { version: "1.1", notes: "Fixes" });
});

test("icon: a new URL with the same picture is not a change; a different picture is", () => {
  const a = { ...parseLookup(base), iconHash: "ffff0000ffff0000" };
  const sameNewUrl = { ...parseLookup({ ...base, artworkUrl512: "https://is1-ssl.mzstatic.com/image/thumb/Purple2/v4/bb/AppIcon.png/512x512bb.jpg" }), iconHash: "ffff0000ffff0001" };
  assert.equal(diff(a, sameNewUrl).length, 0);
  const other = { ...sameNewUrl, iconHash: "0000ffff0000ffff" };
  assert.deepEqual(diff(a, other).map((c) => c.field), ["icon"]);
});

test("averageHash and hamming", () => {
  const g = Array.from({ length: 64 }, (_, i) => (i < 32 ? 0 : 255));
  assert.equal(averageHash(g), "00000000ffffffff");
  assert.equal(hamming("00000000ffffffff", "00000000fffffffe"), 1);
  assert.equal(hamming("0", "00"), 64);
});

test("timeline is newest first and skips unchanged rows", () => {
  const a = parseLookup(base);
  const b = parseLookup({ ...base, trackName: "Bus Fever 2" });
  const t = timeline([{ at: "2026-12-01", snapshot: a }, { at: "2026-12-02", snapshot: a }, { at: "2026-12-03", snapshot: b }]);
  assert.equal(t.length, 2);
  assert.equal(t[0].at, "2026-12-03");
  assert.deepEqual(t[0].changes[0], { field: "name", before: "Bus Fever", after: "Bus Fever 2" });
  assert.equal(t[1].first, true);
});

test("pngGray reads a real 8×8 App Store icon", async () => {
  const { readFileSync } = await import("node:fs");
  const bytes = new Uint8Array(readFileSync(new URL("./fixtures/icon8.png", import.meta.url)));
  const gray = await pngGray(bytes);
  assert.equal(gray.length, 64);
  assert.ok(gray.every((g) => g >= 0 && g <= 255));
  assert.equal(averageHash(gray).length, 16);
});
