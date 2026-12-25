# Fatbike Sniper (Godot 4)

Native port of the web game (tag `v1.0-web`). Same Blender models, same gameplay.

```bash
scripts/sync-godot-assets.sh   # copy Blender exports + music into godot/assets
python3 scripts/gen_sfx.py     # render the synth sound effects to WAV
/Applications/Godot.app/Contents/MacOS/Godot --path godot            # play on the Mac
/Applications/Godot.app/Contents/MacOS/Godot --headless --path godot --export-debug "Android" build/android/fatbike-sniper.apk
```

Automated screenshot / smoke test: `Godot --path godot -- --autoshot=/tmp/shot.png [--autoplay] [--wait=8]`

Op je iPhone zetten (gratis Apple ID, verloopt na 7 dagen): `scripts/ios-deploy.sh` (zet hem op elke aangesloten iPhone en iPad)
Mac-app bouwen (universeel, met zip): `scripts/macos-build.sh`

## Light and materials

Everything has to run in the Mobile renderer (phones) and in Compatibility (browsers), so no SSAO, screen-space subsurface scattering or real volumetric fog: these are the affordable versions.

| Effect | Where |
|---|---|
| Procedural noise | `weather()` in `scripts/look.gdshaderinc`: stains, rain streaks and grime over the repeating brick and paving textures |
| Normal and roughness maps | `World.PBR`, `pbr_toon.gdshader` (the noise varies the roughness too) |
| Ambient occlusion | baked in Blender (`blender/bake_ao.py`): atlases on UV2, vertex colours on people |
| Soft shadows | `World._build_environment`; riders cast theirs with two simple shapes (`Riders._shadow_shapes`) |
| Subsurface scattering | backlight: skin and hair (`figure.gdshaderinc`), cloth, petals and ice cream (`Look.let_through`) |
| Planar reflection | `scripts/mirror.gd`: puddles, ice, and the canal when you are near it |
| Water caustics | `caustics()` in `look.gdshaderinc`: fountains (`pool.gdshader`), quay walls and the bridge |
| Fresnel rim light | `rim()` in `look.gdshaderinc` for people and bikes, `Look.edge` for the bosses |
| Fog and light shafts | depth fog plus soft cards (`scripts/haze.gd`), placed where the sun really comes past a roof or tree |

`shafts`, `mist` and `rim` in `World.MOODS` set the strength per square. Compare views without playing with `tests/look_view.tscn` (options at the top of `look_view.gd`).

## Co-op

- `scripts/net.gd` (autoload `Net`): the room and the connection. `scripts/coop.gd`: the round (snapshots, hearts, claims). `scripts/mate.gd`: the others at their tables. `scripts/qr.gd`: the QR code.
- The host's game is the real one. Guests see snapshots (15 per second) plus the method calls in `Net.MIRRORED`. A guest decides on its own screen what its shots hit and whether a knife hits it, and claims that; the host does the scoring.
- `server/relay.js` only passes messages on between the players of a room. In production it runs next to nginx in the same container (`docker/90-coop.sh`, `/coop` in `nginx.conf`).
- Changed what goes over the line? Raise `Net.PROTO`: players with different versions can't join each other then. The iPhone, Android and Mac apps need a new build after that.
- New effect, sound or boss move that guests must see: call `Net.tap(self, "method", [args])` at the start of the method and add it to `Net.MIRRORED`.

Test with two games on one Mac (the host prints the room code):

```bash
npm ci --prefix server && node server/relay.js
Godot --path godot -- --autoshot=/tmp/h.png --coop-host=2 --coop-url=ws://127.0.0.1:8787/coop --map=donut --bossfight --autoplay --wait=30
Godot --path godot -- --autoshot=/tmp/g.png --coop-join=CODE --coop-url=ws://127.0.0.1:8787/coop --autoplay --wait=30
```

`--coop-again` has the host start another round after the first. Relay tests: `npm test --prefix server`.
