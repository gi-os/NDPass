#!/bin/bash
# Portfolio screenshots on the iPhone Duo simulator (and a Pro Max), with the demo tickets.
# Overrides the kit's screenshots step on this branch only. PNGs go to /tmp/gios-shots.
set -uo pipefail
[ "${DUO_SHOTS:-}" = 1 ] || { echo "Duo screenshots run in their own workflow"; exit 0; }
source ci/app.env
OUT=/tmp/gios-shots
DD=/tmp/gios-dd
rm -rf "$OUT" && mkdir -p "$OUT"
BID="${TARGETS%%,*}"; BID="${BID#*:}"
APP=""
for a in "$DD"/Build/Products/*-iphonesimulator/*.app; do
  [ -d "$a" ] || continue
  [ "$(/usr/libexec/PlistBuddy -c 'Print CFBundleIdentifier' "$a/Info.plist" 2>/dev/null)" = "$BID" ] && APP="$a" && break
done
if [ -z "$APP" ]; then
  echo "Building for the simulator"
  xcodebuild build -project "${PROJECT:-$SCHEME}.xcodeproj" -scheme "$SCHEME" -destination "generic/platform=iOS Simulator" \
    -derivedDataPath "$DD" CODE_SIGNING_ALLOWED=NO -quiet 2>&1 | tail -30
  for a in "$DD"/Build/Products/*-iphonesimulator/*.app; do
    case "$a" in *-Runner.app) ;; *) [ -d "$a" ] && APP="$a" && break ;; esac
  done
fi
[ -n "$APP" ] || { echo "No simulator build of $BID in $DD"; exit 1; }
xcrun simctl list devices available | grep -iE "duo|fold|pro max" || true
pick() { # newest available simulator whose name matches $1
  xcrun simctl list devices available -j | python3 -c '
import json,sys,re
pat=re.compile(sys.argv[1],re.I); best=None
for rt,devs in json.load(sys.stdin)["devices"].items():
    m=re.search(r"iOS-(\d+)-(\d+)",rt)
    if not m: continue
    v=(int(m.group(1)),int(m.group(2)))
    for x in devs:
        if pat.search(x["name"]) and (best is None or v>best[0]): best=(v,x["udid"])
print(best[1] if best else "")' "$1"
}
run() { # label device-udid
  local L="$1" DEV="$2" n=1 tab name err id size
  [ -n "$DEV" ] || { echo "::warning::No simulator for $L"; return 0; }
  echo "Simulator for $L: $(xcrun simctl list devices | grep -m1 "$DEV" | sed 's/^ *//')"
  xcrun simctl boot "$DEV" >/dev/null 2>&1 || true
  xcrun simctl bootstatus "$DEV" -b >/dev/null 2>&1 & bp=$!
  for i in $(seq 1 150); do kill -0 $bp 2>/dev/null || break; sleep 5; done
  kill $bp 2>/dev/null || true
  xcrun simctl list devices | grep "$DEV" || true
  xcrun simctl status_bar "$DEV" override --time 9:41 --batteryState charged --batteryLevel 100 \
    --cellularMode active --cellularBars 4 --wifiBars 3 >/dev/null 2>&1 || true
  xcrun simctl ui "$DEV" appearance dark >/dev/null 2>&1 || true
  xcrun simctl install "$DEV" "$APP"
  xcrun simctl privacy "$DEV" grant all "$BID" >/dev/null 2>&1 || true
  for tab in 0 1 2 3; do
    name=$(printf '%s-%02d-%s' "$L" "$n" "$(echo tonight collection calendar stats | cut -d' ' -f$((tab + 1)))")
    xcrun simctl terminate "$DEV" "$BID" >/dev/null 2>&1 || true
    TZ=America/New_York xcrun simctl launch "$DEV" "$BID" -demo -shot-tab "$tab" >/dev/null 2>&1 || echo "::warning::launch failed for $name"
    sleep 7
    if err=$(xcrun simctl io "$DEV" screenshot "$OUT/$name.png" 2>&1); then echo "Took $name.png"; else
      while read -r id size; do
        xcrun simctl io "$DEV" screenshot --display="$id" "$OUT/$name-$size.png" >/dev/null 2>&1 && echo "Took $name-$size.png"
      done < <(printf '%s\n' "$err" | sed -nE 's/.*--display=([0-9]+) .* ([0-9]+x[0-9]+) *$/\1 \2/p')
      echo "$err" | head -5
    fi
    n=$((n + 1))
  done
  xcrun simctl shutdown "$DEV" >/dev/null 2>&1 || true
}
run duo "$(pick 'duo|fold')"
ls -la "$OUT"
ls "$OUT"/*.png >/dev/null 2>&1 || { echo "No screenshots taken"; exit 1; }
