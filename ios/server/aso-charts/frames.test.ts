// Run: node --experimental-strip-types --test ios/server/aso-charts/frames.test.ts
import { test } from "node:test";
import assert from "node:assert/strict";
import { appIdsFromFeed, decode, encodeDelta, encodeKeyframe, type Frame, fromHex, pack, ranksFrom, sameFrame, SCOPES, scopeIndex, toHex, unpack } from "./frames.ts";

function sample(seed: number): Frame {
  let x = seed;
  const rnd = () => (x = (x * 1103515245 + 12345) % 2147483648) / 2147483648;
  return SCOPES.map((_, s) => Array.from({ length: s % 7 === 6 ? 40 : 100 }, (_, i) => 1 + s * 300 + i * 2 + Math.floor(rnd() * 2)));
}
function shuffled(f: Frame): Frame {
  // Neighbouring apps swap places and a few new ones come in, as between two real samples.
  return f.map((scope, s) => {
    const out = [...scope];
    for (let i = 0; i + 1 < out.length; i += 9) [out[i], out[i + 1]] = [out[i + 1], out[i]];
    if (out.length > 50) out.splice(50, 1, 900_000 + s);
    return out;
  });
}

test("keyframes and deltas decode to what was stored", async () => {
  const key = sample(7);
  const next = shuffled(key);
  assert.ok(sameFrame(decode(await unpack(await pack(encodeKeyframe(key))), null), key));
  assert.ok(sameFrame(decode(await unpack(await pack(encodeDelta(next, key))), key), next));
  assert.ok(!sameFrame(key, next));
});

test("a delta is much smaller than a keyframe", async () => {
  const key = sample(3);
  const k = (await pack(encodeKeyframe(key))).length;
  const d = (await pack(encodeDelta(shuffled(key), key))).length;
  assert.ok(d * 3 < k, `delta ${d} vs keyframe ${k}`);
});

test("empty charts and hex round trip", async () => {
  const empty: Frame = SCOPES.map(() => []);
  assert.ok(sameFrame(decode(await unpack(await pack(encodeKeyframe(empty))), null), empty));
  const bytes = new Uint8Array([0, 1, 171, 255]);
  assert.equal(toHex(bytes), "\\x0001abff");
  assert.deepEqual(fromHex(toHex(bytes)), bytes);
});

test("each frame stands for every hour until the next one", () => {
  const H = 3_600_000;
  const t0 = Date.UTC(2026, 11, 1, 10, 7);
  const a: Frame = SCOPES.map(() => []);
  const b: Frame = SCOPES.map(() => []);
  a[scopeIndex("topfree", 0)] = [5, 42, 9];
  b[scopeIndex("topfree", 0)] = [42, 5];
  b[scopeIndex("topfree", 6014)] = [1, 42];
  const rows = ranksFrom([{ at: t0, ids: a }, { at: t0 + 3 * H, ids: b }], 42, [0, 6014], 0, t0 + 5 * H);
  const free = rows.filter((r) => r.genre_id === 0).map((r) => [r.rank, r.captured_at.slice(11, 16)]);
  assert.deepEqual(free, [[2, "10:07"], [2, "11:00"], [2, "12:00"], [2, "13:00"], [1, "13:07"], [1, "14:00"], [1, "15:00"]]);
  assert.deepEqual(rows.filter((r) => r.genre_id === 6014).map((r) => r.rank), [2, 2, 2]);
  // Older than the hourly window: one point per frame.
  assert.equal(ranksFrom([{ at: t0, ids: a }], 42, [0], t0 + H, t0 + 5 * H).length, 1);
});

test("app ids come out of a feed in chart order, skipping category ids", () => {
  const entry = (id: number) => ({
    id: { label: `https://apps.apple.com/us/app/x/id${id}`, attributes: { "im:id": String(id), "im:bundleId": `com.x.${id}` } },
    category: { attributes: { "im:id": "6014", term: "Games" } },
  });
  const feed = JSON.stringify({ feed: { entry: [entry(3), entry(1), entry(2)] } });
  assert.deepEqual(appIdsFromFeed(feed), [3, 1, 2]);
  // Apple's own spacing.
  assert.deepEqual(appIdsFromFeed(feed.replaceAll('","im:bundleId"', '", "im:bundleId"')), [3, 1, 2]);
  assert.deepEqual(appIdsFromFeed(JSON.stringify({ feed: { entry: { id: { attributes: { "im:id": "9" } } } } })), [9]);
  assert.deepEqual(appIdsFromFeed(JSON.stringify({ feed: {} })), []);
});
