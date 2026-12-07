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
shoot 01-overview overview 8
shoot 02-app-keywords app-keywords 8
shoot 02b-app-rankings app-rankings 10
shoot 02c-app-rankings-72h app-rankings 10 -chartRange 72h
shoot 03-keyword-detail keyword 14
shoot 04-app-metadata app-metadata 8
shoot 05-app-competitors app-competitors 8
shoot 06-app-reviews app-reviews 10
shoot 07-keywords keywords 8
shoot 08-research-result research-result 16 -research "habit tracker"
shoot 09-charts charts 10 -chartKind grossing -chartCategory 6018
shoot 10-settings settings 6
ls -la "$OUT"
