#!/bin/bash
# Screenshot e brevi video dal simulatore, per guardare grafica e animazioni dei giochi.
# Uso: bash scripts/anteprima.sh <udid del simulatore>
set -u
SIM=$1
ID=it.scacchiinvolo.app
APP=$(ls -d sim/Build/Products/Debug-iphonesimulator/ScacchiMesh.app)
xcrun simctl install "$SIM" "$APP"
mkdir -p anteprima

launch() { xcrun simctl launch "$SIM" $ID -scacchi.name Andrea -scacchi.room volo -giochi.screenshot YES "$@"; }
stop() { xcrun simctl terminate "$SIM" $ID || true; }
state() { xcrun simctl spawn "$SIM" defaults write $ID scacchi.state -data "$(printf '%s' "$1" | xxd -p | tr -d '\n')"; }

# shot nome attesa argomenti...
shot() { local name=$1 wait=$2; shift 2; launch "$@"; sleep "$wait"; xcrun simctl io "$SIM" screenshot "anteprima/$name.png"; stop; }

# video nome attesa durata argomenti...
video() {
  local name=$1 wait=$2 secs=$3; shift 3
  launch "$@"; sleep "$wait"
  xcrun simctl io "$SIM" recordVideo --codec=h264 --force "anteprima/$name.mp4" & local pid=$!
  sleep "$secs"; kill -INT $pid; wait $pid
  xcrun simctl io "$SIM" screenshot "anteprima/$name-fine.png"
  stop
}

if [ -f scripts/anteprima-giochi.sh ]; then source scripts/anteprima-giochi.sh; fi
