#!/usr/bin/env bash
# Runs the built Mac app against real App Store data and captures its window.
set -euo pipefail
cd "$(dirname "$0")/.."
source scripts/tour.env
OUT="${1:-screenshots/mac}"
mkdir -p "$OUT"
APP="$PWD/build/mac/Build/Products/Release/ASO.app"
BIN="$APP/Contents/MacOS/ASO"
MARKER="$HOME/Library/Application Support/aso-seed-done"
rm -f "$MARKER"

cat > /tmp/winid.swift <<'SWIFT'
import CoreGraphics
let list = (CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]]) ?? []
let mine = list.filter { ($0[kCGWindowOwnerName as String] as? String) == "ASO" && ($0[kCGWindowLayer as String] as? Int) == 0 }
let best = mine.max { a, b in
    let ra = (a[kCGWindowBounds as String] as? [String: Double]) ?? [:], rb = (b[kCGWindowBounds as String] as? [String: Double]) ?? [:]
    return (ra["Width"] ?? 0) * (ra["Height"] ?? 0) < (rb["Width"] ?? 0) * (rb["Height"] ?? 0)
}
if let id = best?[kCGWindowNumber as String] { print(id) }
SWIFT
swiftc -O /tmp/winid.swift -o /tmp/winid

run() { "$BIN" "$@" >/tmp/aso-mac.log 2>&1 & echo $! > /tmp/aso.pid; }
stop() { kill "$(cat /tmp/aso.pid)" 2>/dev/null || true; sleep 2; }

capture() { # name
  osascript -e 'tell application "System Events" to set frontmost of (first process whose name is "ASO") to true' 2>/dev/null || true
  sleep 1
  local wid; wid=$(/tmp/winid || true)
  if [ -n "$wid" ]; then
    screencapture -x -o -l "$wid" "$OUT/$1.png"
  else
    screencapture -x "$OUT/$1.png"
  fi
  echo "captured $1 (window ${wid:-none})"
}

run
sleep 8
capture "00-onboarding"
stop

run -seedApps "$SEED_APPS" -seedKeywords "$SEED_KEYWORDS" -seedCompetitors "$SEED_COMPETITORS"
for i in $(seq 1 120); do [ -f "$MARKER" ] && break; sleep 5; done
[ -f "$MARKER" ] || echo "::warning::Seeding did not finish in time"
stop

shoot() { # name screen wait [args]
  local name=$1 screen=$2 wait=$3; shift 3
  run -screen "$screen" "$@"
  sleep "$wait"
  capture "$name"
  stop
}
shoot 01-my-apps apps 10
shoot 01b-my-apps-pinned apps-pinned 8
shoot 02-app app 14
shoot 02b-app-month app 14 -chartRange 30d
shoot 03-compare compare 14
shoot 04-compare-search compare-keyword 16
shoot 04b-compare-reset compare-reset 10
shoot 04c-compare-save compare-save 10
shoot 04d-saved-views compare-saved 10
shoot 05-keywords keywords 14
shoot 06-search-detail keyword 14
shoot 07-charts charts 10
shoot 07b-charts-end charts-end 12
shoot 07c-charts-ipad charts 12 -chartDevice ipad
shoot 07d-charts-games-puzzle charts 12 -chartCategory 7012
shoot 08-search-term research-result 16 -research "habit tracker"
shoot 09-full-history app-rankings 10 -chartRange 72h
shoot 10-competitors app-competitors 8
shoot 11-store-sheet store-sheet 14
shoot 12-screenshot-viewer store-viewer 16
shoot 13-app-listing app-listing 14
shoot dark-01-my-apps-black apps 10 -appearance dark -darkTheme black
shoot dark-01-my-apps-charcoal apps 10 -appearance dark -darkTheme charcoal
shoot dark-01-my-apps-graphite apps 10 -appearance dark -darkTheme graphite
ls -la "$OUT"
