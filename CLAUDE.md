# Fatbike Sniper

Je zit op een terras en schiet fatbikers van hun fiets. Ontwerp: [DESIGN.md](DESIGN.md). Voortgang: [BACKLOG.md](BACKLOG.md). Techniek van de Godot-versie: [godot/README.md](godot/README.md).

**Nieuw werk gaat in `godot/`.** Dat is de versie voor telefoon, Mac en de website (`/speel/`). `src/` is de oorspronkelijke Three.js-versie.

**Een push naar `main` zet de website automatisch live.** Werk op een branch.

## Commando's

`godot` is hieronder Godot 4.7.2. Op de Mac: `/Applications/Godot.app/Contents/MacOS/Godot`. Op Linux:

```bash
curl -sSLo /tmp/godot.zip https://github.com/godotengine/godot/releases/download/4.7.2-stable/Godot_v4.7.2-stable_linux.x86_64.zip
unzip -q /tmp/godot.zip -d /tmp && install /tmp/Godot_v4.7.2-stable_linux.x86_64 /usr/local/bin/godot
```

| Wat | Commando |
|---|---|
| Eerst, na een verse clone (ca. 1 min) | `scripts/sync-godot-assets.sh && godot --headless --path godot --import` |
| Spelen | `godot --path godot` |
| Routes van de fatbikers (foutcode bij een botsing) | `godot --headless --path godot res://tests/route_check.tscn` |
| Co-op-relay | `npm ci --prefix server && npm test --prefix server` |
| Screenshot van een ronde | `godot --path godot -- --autoshot=/tmp/shot.png --autoplay --god --wait=8` |
| Screenshot op Linux zonder scherm (ca. 30 s) | `xvfb-run -a godot --rendering-driver opengl3 --path godot --resolution 640x360 --fixed-fps 10 -- --autoshot=/tmp/shot.png --autoplay --fast --god --wait=3` |
| Plein, licht en materialen bekijken | `godot/tests/look_view.tscn`, opties bovenin `look_view.gd` |
| Een val bekijken | `godot/tests/fall_check.tscn`, opties bovenin `fall_check.gd` |
| Geluiden maken | `python3 scripts/gen_sfx.py [naam ...]` |

- Kies met `--map=`, `--weapon=`, `--bossfight`, `--phase=` en meer meteen de situatie die je wilt zien. Alle opties staan in `_parse_auto_args` in `godot/scripts/main.gd`.
- Zonder scherm draait de Compatibility-renderer (die van de website), niet de Mobile-renderer van de telefoons. Meldingen over ALSA en V-Sync zijn daar normaal.
- Modellen bouw je met Blender 5.2: `blender -b -P blender/build_<naam>.py`, daarna opnieuw syncen en importeren.

## Regels
- Alles moet draaien in de Mobile-renderer én in Compatibility. Wat dat betekent voor licht en materialen staat in `godot/README.md`.
- Pas nooit de gegenereerde bestanden aan, maar het script erachter: `assets/models/` en de `_ao_`-texturen (`blender/`), `godot/assets/sfx/` (`scripts/gen_sfx.py`), en de kopieën in `godot/assets/` (`scripts/sync-godot-assets.sh`).
- Een effect, geluid of baas-actie die medespelers ook moeten zien, gaat via `Net.tap` en `Net.MIRRORED`. Veranderen de berichten, verhoog dan `Net.PROTO`.
- Tekst in de game is Nederlands, code en commits zijn Engels.
- Humor zonder bloed. Uiterlijk en kreten van fatbikers verwijzen nooit naar één bevolkingsgroep (zie DESIGN.md).
