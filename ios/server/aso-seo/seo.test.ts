import { test } from "node:test";
import assert from "node:assert/strict";
import { competitorsFrom, items, keywordsFrom, metricsFrom, validAppId } from "./seo.ts";

const ok = (list: unknown[]) => ({ status_code: 20000, tasks: [{ status_code: 20000, result: [{ items: list }] }] });

test("items returns null for a failed task", () => {
  assert.equal(items({ status_code: 40100 }), null);
  assert.equal(items({ status_code: 20000, tasks: [{ status_code: 40501 }] }), null);
  assert.deepEqual(items({ status_code: 20000, tasks: [{ status_code: 20000, result: [{ items: null }] }] }), []);
  assert.equal(items(ok([1, 2]))!.length, 2);
});

test("keywordsFrom reads keyword, volume and rank", () => {
  const list = [
    { keyword_data: { keyword: "tiktok", keyword_info: { search_volume: 90500 } }, ranked_serp_element: { serp_item: { rank_group: 1, rank_absolute: 2 } } },
    { keyword_data: { keyword: "video", keyword_info: {} }, ranked_serp_element: { serp_item: { rank_absolute: 7 } } },
    { keyword_data: {} },
  ];
  assert.deepEqual(keywordsFrom(list), [
    { keyword: "tiktok", volume: 90500, rank: 1 },
    { keyword: "video", volume: null, rank: 7 },
  ]);
});

test("metricsFrom maps position bands", () => {
  assert.equal(metricsFrom(null), null);
  assert.deepEqual(metricsFrom({ app_store_search_organic: { pos_1: 3, pos_2_3: 4, pos_4_10: 10, pos_11_100: 80, count: 97, search_volume: 12345 } }), {
    pos1: 3, pos2to3: 4, pos4to10: 10, pos11to100: 80, keywords: 97, searchVolume: 12345,
  });
});

test("competitorsFrom drops the app itself and bad ids", () => {
  const list = [
    { app_id: "835599320", intersections: 900 },
    { app_id: "389801252", intersections: 120, avg_position: 14.2, full_metrics: { app_store_search_organic: { count: 500, search_volume: 9000 } } },
    { app_id: "nope" },
  ];
  assert.deepEqual(competitorsFrom(list, 835599320), [
    { appId: 389801252, sharedKeywords: 120, avgPosition: 14.2, keywords: 500, searchVolume: 9000 },
  ]);
});

test("validAppId", () => {
  assert.ok(validAppId(835599320));
  assert.ok(!validAppId("835599320"));
  assert.ok(!validAppId(0));
  assert.ok(!validAppId(1.5));
});
