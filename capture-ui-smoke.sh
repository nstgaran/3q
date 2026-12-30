#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
app="$PWD/build-simulator/Build/Products/Debug-iphonesimulator/TamQuocBumChiu.app"
test -d "$app"
mkdir -p build/ui-smoke
device="$(xcrun simctl list devices available -j | python3 -c 'import json,sys; d=json.load(sys.stdin); phones=[x for group in d["devices"].values() for x in group if x.get("isAvailable") and x["name"].startswith("iPhone")]; print(next((x["udid"] for x in phones if x["state"]=="Booted"), phones[0]["udid"]))')"
xcrun simctl boot "$device" 2>/dev/null || true
xcrun simctl bootstatus "$device" -b
xcrun simctl status_bar "$device" override --time '9:41' --batteryState charged --batteryLevel 100
xcrun simctl install "$device" "$app"
data="$(xcrun simctl get_app_container "$device" com.tamquocbumchiu.ios110 data)"
for screen in entry account; do
  ready="$data/Documents/ui-$screen-ready.json"
  rm -f "$ready"
  if [[ "$screen" == "account" ]]; then
    xcrun simctl launch --terminate-running-process "$device" com.tamquocbumchiu.ios110 --ui-smoke --show-account
  else
    xcrun simctl launch --terminate-running-process "$device" com.tamquocbumchiu.ios110 --ui-smoke
  fi
  # A first cold launch can take longer than four seconds on a hosted Simulator.
  # Wait for the scene's completed SpriteKit frame instead of photographing launch.
  for second in {1..90}; do
    [[ -f "$ready" ]] && break
    sleep 1
  done
  test -f "$ready" || { echo "Scene $screen did not report ready" >&2; exit 1; }
  cat "$ready"
  sleep 2
  xcrun simctl io "$device" screenshot "$PWD/build/ui-smoke/$screen.png"
done
echo '[ui] Captured entry and original-art account screens without using a player account.'
