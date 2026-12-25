#!/usr/bin/env bash
# Record the shots of the film trailer (godot/tools/trailer.gd) as 30 fps PNG frames + sound, with the real game.
#   scripts/promo/record_trailer.sh [shot ...]        all shots, or only these -> build/trailer/<shot>/
# Afterwards: python3 scripts/promo/make_trailer.py. Without a GPU a shot takes a few minutes (Mesa's lavapipe, in Xvfb);
# JOBS=2 records two at a time (5 to 7 GB of memory each: 16 GB is not enough for the winter square).
set -euo pipefail
cd "$(dirname "$0")/../.."
GODOT=${GODOT:-$( [ -x /Applications/Godot.app/Contents/MacOS/Godot ] && echo /Applications/Godot.app/Contents/MacOS/Godot || echo godot )}
OUT=$PWD/${OUT:-build/trailer}
SHOTS="ijsje:pleintje wiel:pleintje bende:pleintje sniper:pleintje salto:pleintje plein_shotgun:pleintje plein_langs:pleintje
  donut_markt:donut donut_boem:donut wollahbi_sprong:wollahbi wollahbi_looping:wollahbi markt_boem:oudemarkt markt_ijs:oudemarkt
  winter_sprong:winter winter_kegelen:winter finale:pleintje tron:pleintje"
# Movie Maker records at the project's window size: override it (2.39:1, the black bars come later)
printf '[display]\n\nwindow/size/window_width_override=1920\nwindow/size/window_height_override=804\n' > godot/override.cfg
trap 'rm -f godot/override.cfg' EXIT
record() {
  local name=${1%:*} D
  D=$OUT/$name
  rm -rf "$D" && mkdir -p "$D"
  "$GODOT" --path godot --resolution 1920x804 --write-movie "$D/f.png" --fixed-fps 30 --disable-vsync res://tools/trailer.tscn -- \
    --shot="$name" --map="${1#*:}" > "$D/log.txt" 2>&1
  grep -o 'first=[0-9]*' "$D/log.txt" | cut -d= -f2 > "$D/first.txt"
  echo "$name: $(ls "$D" | grep -c png) frames, starts at $(cat "$D/first.txt")"
}
for s in $SHOTS; do
  [ $# -eq 0 ] || [[ " $* " == *" ${s%:*} "* ]] || continue
  while [ "$(jobs -rp | wc -l)" -ge "${JOBS:-1}" ]; do wait -n; done
  record "$s" &
done
wait
