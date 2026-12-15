#!/usr/bin/env bash
# Builds the iOS app for the simulator, tracks a real app, then captures every
# main screen in light and dark mode with `simctl io screenshot`.
set -euo pipefail
cd "$(dirname "$0")/.."
source scripts/tour.env
OUT="${1:-screenshots/ios}"
mkdir -p "$OUT"
BUNDLE=com.capemount.aso

UDID=$(xcrun simctl list devices available -j | python3 -c "
import json,sys
d=json.load(sys.stdin)['devices']
ios=sorted([(k,v) for k,v in d.items() if 'iOS' in k], key=lambda kv: [int(x) for x in kv[0].split('iOS-')[-1].split('-')])
for k,v in reversed(ios):
    phones=[x for x in v if x['name'].startswith('iPhone')]
    if phones:
        pro=[x for x in phones if x['name'] in ('iPhone 16 Pro','iPhone 17 Pro')]
        print((pro or phones)[0]['udid']); sys.exit()
")
echo "Simulator: $UDID"

xcodebuild build -project ASO.xcodeproj -scheme ASO -configuration Debug \
  -destination "platform=iOS Simulator,id=$UDID" -derivedDataPath build/sim \
  CODE_SIGNING_ALLOWED=NO 2>&1 | grep -E "error:|\*\* BUILD"
APP=build/sim/Build/Products/Debug-iphonesimulator/ASO.app

xcrun simctl boot "$UDID" || true
xcrun simctl bootstatus "$UDID" -b
xcrun simctl status_bar "$UDID" override --time "9:41" --batteryState charged --batteryLevel 100 --cellularBars 4 --wifiBars 3 || true
xcrun simctl ui "$UDID" appearance light || true
xcrun simctl install "$UDID" "$APP"

# Onboarding first (fresh install).
xcrun simctl launch "$UDID" "$BUNDLE" >/dev/null
sleep 6
xcrun simctl io "$UDID" screenshot "$OUT/00-onboarding.png"

# Track a real app and check its ranks.
xcrun simctl launch --terminate-running-process "$UDID" "$BUNDLE" \
  -seedApps "$SEED_APPS" -seedKeywords "$SEED_KEYWORDS" -seedCompetitors "$SEED_COMPETITORS" >/dev/null
DATA=$(xcrun simctl get_app_container "$UDID" "$BUNDLE" data)
for i in $(seq 1 120); do
  [ -f "$DATA/Library/Application Support/aso-seed-done" ] && break
  sleep 5
done
ls "$DATA/Library/Application Support/" || true
[ -f "$DATA/Library/Application Support/aso-seed-done" ] || echo "::warning::Seeding did not finish in time"

shoot() { # name screen wait [extra args...]
  local name=$1 screen=$2 wait=$3; shift 3
  xcrun simctl launch --terminate-running-process "$UDID" "$BUNDLE" -screen "$screen" "$@" >/dev/null
  sleep "$wait"
  xcrun simctl io "$UDID" screenshot "$OUT/$name.png"
  echo "captured $name"
}

tour() { # prefix
  local p=$1
  shoot "${p}01-my-apps" apps 10
  shoot "${p}01b-my-apps-pinned" apps-pinned 8
  shoot "${p}02-app" app 12
  shoot "${p}02b-app-week" app 12 -chartRange 7d
  shoot "${p}03-compare" compare 12
  shoot "${p}04-compare-search" compare-keyword 14
  shoot "${p}04b-compare-reset" compare-reset 8
  shoot "${p}04c-compare-save" compare-save 8
  shoot "${p}04d-saved-views" compare-saved 8
  shoot "${p}05-keywords" keywords 12
  shoot "${p}06-search-detail" keyword 12
  shoot "${p}07-charts" charts 8
  shoot "${p}07b-charts-end" charts-end 10
  shoot "${p}08-charts-grossing-books" charts 8 -chartKind grossing -chartCategory 6018
  shoot "${p}08b-charts-ipad" charts 10 -chartDevice ipad
  shoot "${p}08c-charts-games-puzzle" charts 10 -chartCategory 7012
  shoot "${p}09-search-term" research-result 14 -research "habit tracker"
  shoot "${p}10-full-history" app-rankings 8
  shoot "${p}11-competitors" app-competitors 6
  shoot "${p}12-reviews" app-reviews 8
  shoot "${p}13-settings" settings 5
  shoot "${p}14-store-sheet" store-sheet 12
  shoot "${p}15-screenshot-viewer" store-viewer 14
  shoot "${p}16-app-listing" app-listing 12
}

tour ""
xcrun simctl ui "$UDID" appearance dark || true
shoot "dark-01-my-apps" apps 10 -darkTheme black
shoot "dark-01-my-apps-charcoal" apps 8 -darkTheme charcoal
shoot "dark-01-my-apps-graphite" apps 8 -darkTheme graphite
shoot "dark-13-settings-charcoal" settings 5 -darkTheme charcoal
shoot "dark-02-app" app 12 -darkTheme black
shoot "dark-03-compare" compare 12
shoot "dark-05-keywords" keywords 12
ls -la "$OUT"
