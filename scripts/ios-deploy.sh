#!/usr/bin/env bash
# Export the Godot project for iOS, build it signed (free personal team) and install it on iPhone/iPad.
# Usage: scripts/ios-deploy.sh [device-udid ...]   (default: every iPhone/iPad this Mac knows; unreachable ones are skipped)
# Exits non-zero when an install failed, a device you named was unreachable, or nothing was installed.
set -euo pipefail
cd "$(dirname "$0")/.."
GODOT=${GODOT:-/Applications/Godot.app/Contents/MacOS/Godot}
TEAM=4JPRJ9VXZ4
BUNDLE=nl.manenschijn.fatbikesniper
TRIES=3
TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT

# One line per physical iPhone/iPad: udid, state (ok|unavailable), name
list_devices() {
  xcrun devicectl list devices --json-output "$TMP/devices.json" >"$TMP/list.log" 2>&1 || { cat "$TMP/list.log" >&2; return 1; }
  python3 - "$TMP/devices.json" <<'PY'
import json, sys
for d in json.load(open(sys.argv[1]))["result"]["devices"]:
    hw = d.get("hardwareProperties", {})
    if hw.get("reality") == "physical" and hw.get("deviceType") in ("iPhone", "iPad") and hw.get("udid"):
        state = "unavailable" if d.get("connectionProperties", {}).get("tunnelState") == "unavailable" else "ok"
        print(hw["udid"], state, d.get("deviceProperties", {}).get("name") or hw["deviceType"], sep="\t")
PY
}
state_of() { awk -F'\t' -v d="$1" '$1 == d {print $2}' "$TMP/devices"; }
name_of() { awk -F'\t' -v d="$1" '$1 == d {print $3}' "$TMP/devices"; }

# Install on one device; only a dropped connection is worth another try.
install_app() {
  local try
  for ((try = 1; try <= TRIES; try++)); do
    if xcrun devicectl device install app --device "$1" "$APP" >"$TMP/install.log" 2>&1; then return 0; fi
    grep -qiE "connection (was invalidated|reset by peer|to this device could not be established)" "$TMP/install.log" || return 1
    if [ $try -lt $TRIES ]; then echo "Verbinding verbroken, nieuwe poging ($((try + 1))/$TRIES)..."; sleep 5; fi
  done
  return 1
}

list_devices >"$TMP/devices"
NAMED=$#
if [ $NAMED -gt 0 ]; then DEVICES="$*"; else DEVICES=$(cut -f1 "$TMP/devices"); fi
# a device you name but devicectl doesn't list still gets a try: it may only need pairing
REACHABLE=0
for DEVICE in $DEVICES; do [ "$(state_of "$DEVICE")" = unavailable ] || REACHABLE=1; done
[ $REACHABLE = 1 ] || { echo "Geen bereikbare iPhone/iPad: ontgrendel hem en sluit hem aan met een datakabel, of zet hem op hetzelfde wifi-netwerk."; exit 1; }

scripts/sync-godot-assets.sh
mkdir -p godot/build && touch godot/build/.gdignore
rm -rf godot/build/ios && mkdir -p godot/build/ios
"$GODOT" --headless --path godot --export-debug "iOS" build/ios/FatbikeSniper.xcodeproj >"$TMP/godot.log" 2>&1 \
  || { echo "Godot-export mislukt:"; tail -30 "$TMP/godot.log"; exit 1; }
cd godot/build/ios
xcodebuild -project FatbikeSniper.xcodeproj -scheme FatbikeSniper -configuration Debug \
  -destination 'generic/platform=iOS' -derivedDataPath DerivedData \
  -allowProvisioningUpdates -allowProvisioningDeviceRegistration DEVELOPMENT_TEAM=$TEAM build 2>&1 | grep -E "error:|BUILD"
APP=DerivedData/Build/Products/Debug-iphoneos/FatbikeSniper.app

INSTALLED=0
FAILED=0
list_devices >"$TMP/devices"   # the build takes minutes: devices may have come or gone
for DEVICE in $DEVICES; do
  NAME=$(name_of "$DEVICE")
  echo "== ${NAME:-$DEVICE}"
  if [ "$(state_of "$DEVICE")" = unavailable ]; then
    echo "Overgeslagen: niet bereikbaar"
    [ $NAMED = 0 ] || FAILED=1
    continue
  fi
  if ! install_app "$DEVICE"; then
    FAILED=1
    echo "NIET geïnstalleerd:"
    grep -m1 -A3 "ERROR" "$TMP/install.log" || tail -5 "$TMP/install.log"
    if grep -qi "must be paired" "$TMP/install.log"; then echo "Koppel hem eerst: xcrun devicectl manage pair --device $DEVICE"; fi
    continue
  fi
  INSTALLED=$((INSTALLED + 1))
  if xcrun devicectl device process launch --device "$DEVICE" $BUNDLE >"$TMP/launch.log" 2>&1; then
    echo "Geïnstalleerd en gestart"
  elif grep -q "explicitly trusted" "$TMP/launch.log"; then
    echo "Geïnstalleerd, maar vertrouw eerst het profiel: Instellingen > Algemeen > VPN en apparaatbeheer"
  elif grep -q "Locked" "$TMP/launch.log"; then
    echo "Geïnstalleerd; het apparaat is vergrendeld, open de app zelf"
  else
    echo "Geïnstalleerd, maar starten lukte niet:"
    grep -m1 -A3 "ERROR" "$TMP/launch.log" || tail -5 "$TMP/launch.log"
  fi
done
echo "Klaar: op $INSTALLED apparaat/apparaten geïnstalleerd"
[ $FAILED = 0 ] && [ $INSTALLED -gt 0 ]
