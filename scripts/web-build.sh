#!/usr/bin/env bash
# Import the Godot project and export the web build in small steps, for servers with little memory (Dockerfile).
# One big `--import` peaks around 2 GB; here every heavy model gets a Godot process of its own, single-threaded.
# Only meant for a throw-away copy: it changes project.godot and moves files around.
# Usage: scripts/web-build.sh <output index.html>     (GODOT=path to the binary)
set -euo pipefail
cd "$(dirname "$0")/.."
OUT=$1
GODOT=${GODOT:-godot}
P=godot
HOLD=$(mktemp -d)

run() {   # name, args...: keep the log short, but show it when the step fails
  local name=$1 log="$HOLD/step.log" code=0; shift
  echo "== $name"
  "$GODOT" --headless --path "$P" "$@" > "$log" 2>&1 || code=$?
  if [ $code -ne 0 ]; then
    tail -40 "$log"
    echo "!! $name failed with exit code $code (137 = killed, out of memory)"
    exit $code
  fi
}

grep -q '^import/use_multiple_threads' "$P/project.godot" ||
  printf '\n[editor]\n\nimport/use_multiple_threads=false\n' >> "$P/project.godot"

# the .import files go along: Godot drops the ones whose source is missing
mkdir -p "$HOLD/m"
mv "$P"/assets/models/*.glb "$P"/assets/models/*.glb.import "$HOLD/m/"
run "textures, sounds, weapons" --import
for f in "$HOLD"/m/*.glb; do
  mv "$f" "$f.import" "$P/assets/models/"
  run "$(basename "$f")" --import
done
run "export" --export-release "Web" "$OUT"
test -s "${OUT%.html}.pck"
