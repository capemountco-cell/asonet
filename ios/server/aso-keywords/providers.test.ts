// Run: node --experimental-strip-types --test ios/server/aso-keywords/providers.test.ts
import { test } from "node:test";
import assert from "node:assert/strict";
import { normTerm, parseResults, positionOf, providerError, searchURL, validCountry, validTerm } from "./providers.ts";

test("serpapi results parse in position order", () => {
  const body = {
    organic_results: [
      { position: 2, id: 222, title: "B", developer: { name: "Dev B" }, rating: [{ type: "All Times", rating: 4.5, count: 900 }],
        logos: [{ size: "60x60", link: "s" }, { size: "170x170", link: "m" }, { size: "512x512", link: "l" }] },
      { position: 1, id: 111, title: "A", developer: { name: "Dev A" }, rating: [{ type: "All Times", rating: 4.9, count: 10 }] },
    ],
  };
  const hits = parseResults(body);
  assert.deepEqual(hits.map((h) => h.id), [111, 222]);
  assert.equal(hits[1].icon, "m");
  assert.equal(hits[1].ratings, 900);
  assert.equal(hits[0].developer, "Dev A");
});

test("searchapi results parse with number ratings and reviews", () => {
  const body = { organic_results: [{ position: 1, id: "389801252", title: "Instagram", developer: { name: "Instagram, Inc." },
    rating: 4.70747, reviews: 28577967, logos: [{ link: "x", width: 60, height: 60 }] }] };
  const [h] = parseResults(body);
  assert.equal(h.id, 389801252);
  assert.equal(h.rating, 4.70747);
  assert.equal(h.ratings, 28577967);
  assert.equal(h.icon, "x");
});

test("bad rows and duplicates are dropped", () => {
  const hits = parseResults({ organic_results: [{ id: "x" }, { id: 5 }, { id: 5 }, null] });
  assert.deepEqual(hits.map((h) => h.id), [5]);
  assert.deepEqual(parseResults({}), []);
  assert.deepEqual(parseResults(null), []);
});

test("positions, terms, countries, errors", () => {
  assert.equal(positionOf([9, 8, 7], 7), 3);
  assert.equal(positionOf([9, 8, 7], 1), null);
  assert.equal(normTerm("  Photo   Editor "), "photo editor");
  assert.ok(validTerm("a") && !validTerm("  ") && !validTerm("x".repeat(101)));
  assert.ok(validCountry("us") && !validCountry("USA"));
  assert.equal(providerError({ error: "Invalid API key." }), "Invalid API key.");
  assert.equal(providerError({ organic_results: [] }), null);
});

test("search urls ask for 200 iPhone results", () => {
  const u = new URL(searchURL("serpapi", "photo editor", "gb", "k"));
  assert.equal(u.host, "serpapi.com");
  assert.equal(u.searchParams.get("num"), "200");
  assert.equal(u.searchParams.get("country"), "gb");
  assert.equal(new URL(searchURL("searchapi", "a", "us", "k")).host, "www.searchapi.io");
});

import { parseTrends, rankWeight, recentInterest, trendsURL, visibility } from "./providers.ts";

test("trends parse from timeline data", () => {
  const body = { interest_over_time: { timeline_data: [
    { date: "b", timestamp: "1700604800", values: [{ query: "x", value: "<1", extracted_value: 0 }] },
    { date: "a", timestamp: "1700000000", values: [{ query: "x", value: "64", extracted_value: 64 }] },
    { date: "c", timestamp: "bad", values: [] },
  ] } };
  assert.deepEqual(parseTrends(body), [{ t: 1700000000, v: 64 }, { t: 1700604800, v: 0 }]);
  assert.deepEqual(parseTrends({}), []);
  assert.equal(recentInterest([{ t: 1, v: 10 }, { t: 2, v: 20 }, { t: 3, v: 30 }], 2), 25);
  assert.equal(recentInterest([]), null);
});

test("trends urls name the window and country per provider", () => {
  const s = new URL(trendsURL("serpapi", "photo", "gb", "12m", "k"));
  assert.equal(s.searchParams.get("date"), "today 12-m");
  assert.equal(s.searchParams.get("geo"), "GB");
  const a = new URL(trendsURL("searchapi", "photo", "ww", "90d", "k"));
  assert.equal(a.searchParams.get("time"), "today 3-m");
  assert.equal(a.searchParams.get("geo"), null);
});

test("trends ask about the app, not the word", async () => {
  const { trendQuery } = await import("./providers.ts");
  assert.equal(trendQuery("Shop"), "shop app");
  assert.equal(trendQuery("  photo  editor "), "photo editor app");
  assert.equal(trendQuery("budget app"), "budget app");
  assert.equal(trendQuery("habit apps"), "habit apps");
  assert.equal(trendQuery("happy"), "happy app");
});

test("visibility weights interest by rank", () => {
  assert.equal(rankWeight(1), 1);
  assert.ok(rankWeight(2) > rankWeight(10) && rankWeight(10) > rankWeight(50) && rankWeight(50) > 0);
  assert.equal(rankWeight(null), 0);
  assert.equal(rankWeight(201), 0);
  assert.equal(visibility([{ position: 1, interest: 80 }, { position: 1, interest: 20 }]), 100);
  assert.equal(visibility([{ position: 1, interest: 80 }, { position: null, interest: 20 }]), 80);
  assert.equal(visibility([]), 0);
});
