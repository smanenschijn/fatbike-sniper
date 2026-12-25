# Fatbike Sniper — Design

> Zit. Richt. Schiet. Hoeveel kun jij er neerhalen?

Je zit op een terras in een Hollandse winkelstraat met een ijsje, tot de fatbiker-invasie het plein komt verpesten. Je hebt 1 minuut om zoveel mogelijk fatbikers van hun fiets te schieten.

## Platform & tech
- Browsergame (Three.js / WebGL), gemaakt voor moderne Mac/PC: schaduwen, bloom, lens flares en post-processing mogen
- 3D-modellen worden met Python-scripts in **Blender 5.2** gebouwd, als losse onderdelen (lijf, hoofd, broccolikapsel, trainingspak, fatbike, wapens…), die worden samengevoegd en als `.glb` geëxporteerd
- Stijl: **stylized PBR** (Pixar/Fortnite-achtig), overdreven proporties, veel detail, zomerse terrassfeer
- Taal: Nederlands

## Speler
- Vaste plek op het terras, vrij rondkijken en richten met de muis (FPS-stijl, pointer lock)
- **3 hartjes**: een fatbiker die een mes gooit en raakt kost een hartje. Bij 0 hartjes ben je game over, ook als de minuut nog niet om is
- Je ijsje staat op het tafeltje in beeld en valt om bij een treffer

## Wapens (vrij wisselen met 1–5 / scrollwiel)
| Wapen | Rol | Schot |
|---|---|---|
| Katapult | Oneindige munitie, stil, de basis | Projectiel met boogbaan |
| Shotgun | Brede spreiding, sterk dichtbij, zwak op afstand | Hitscan-hagel |
| Sniper rifle | Rechtermuisknop = scope/zoom, schiet door meerdere fatbikers op een rij | Hitscan |
| Bazooka | Schaarse raketten, lang herladen, grote explosie | Projectiel |
| IJSMACHINE | Machinegeweer dat ijsbolletjes afvuurt: vasthouden, de lopen spinnen op tot ~13 bolletjes/s, bak van 60. Eén bolletje geeft breinvries (fatbiker remt af, bolletje blijft plakken), twee = van de fiets | Projectiel, volautomatisch |

Richten is arcade: directe treffers, behalve bij de katapult, de bazooka en de ijsmachine.

## Fatbikers
- Een **gemengd gezelschap**: de fatbike is de rode draad, de rijders zijn divers. 12 typen (zie `VARIANTS` in `blender/build_riders.py`): mannen en vrouwen van tiener tot opa/oma, met broccolikapsel, pet, knot, paardenstaart, staartjes, bob, krullen of kaal; trainingspak, t-shirt, tanktop, polo of vest; korte broek, spijkerbroek, legging of rok; sneakers, sokken in sandalen of oma-schoenen; oma heeft een mand met stokbrood
- Huidskleur, haarkleur en kledingkleuren worden per fatbiker los van elkaar gekozen (paletten in `src/config.js`), zodat geen enkel uiterlijk aan één groep vastzit
- Kreten zijn neutraal en per leeftijd (tieners, volwassenen, senioren), zonder straattaal
- Gedrag: rondjes racen over het plein langs routes, soms op je terras afrijden om een mes te gooien, toeteren en schelden (tekstwolkjes en audio)
- Missen ze hun kans, of mis jij, dan gooien ze een mes. Een mes kun je uit de lucht schieten (trickshot)
- Fietskleuren variëren ook (frame + accent)
- Maximaal ~15–20 tegelijk; hun aantal neemt toe naarmate de minuut verstrijkt
- Specials:
  - **Duo op één fiets**: de achterste gooit messen; één schot kan beiden raken
  - **Speaker-baas**: boombox op de bagagedrager, heeft meerdere treffers nodig, levert veel punten op
  - **Wheelie-snelheidsduivel**: supersnel op één wiel, moeilijk te raken
- Treffer = slapstick zonder bloed: ze vliegen van hun fiets (ragdoll), het broccolikapsel vliegt eraf, er verschijnen sterretjes, en de bazooka geeft een cartoonexplosie met rondvliegende wielen

## Score
- Basispunten per treffer
- Extra punten voor headshots en trickshots (meerdere tegelijk raken, een mes uit de lucht schieten, doorboring met de sniper)
- Een voetganger of terrasgast raken levert strafpunten op

## Wereld
- Indeling (Blender-meters, +Y = noord, speler kijkt naar het noorden):
  - Plein x ∈ [-22, 22], y ∈ [-14, 16]; speler zit op het terras van Café 't Pleintje aan de zuidkant (~(0, -11.8), ooghoogte 1,15 m)
  - Hoofdstraat west (y -8…-1) en oost (y -8…-1), brede straat noord (x -5…5), steegje noordwest (x -14,5…-12), steegje oost (y 6…8,5)
  - Kerk met toren aan de noordoostkant, fontein in het midden
  - Markers in de GLB: `PlayerEye`, `Spawn_*`
- Verzonnen, generiek Hollands plein met kerktoren, trapgevels, klinkers, terrassen, parasols, bomen en fietsenrekken
- 4–5 toegangswegen: een hoofdstraat links en rechts, twee steegjes en een brede straat recht tegenover je
- Sfeer: warm zomers middaglicht, lange schaduwen, lens flares
- Terrasgasten die juichen als je een fatbiker raakt
- Duiven en meeuwen die opfladderen bij geschiet

## Audio
- Gratis CC0-geluidseffecten (schoten, explosies, fietsbellen, terrasgeroezemoes) en een opzwepend arcadedeuntje

## Flow
- Speeltijd 1, 3 of 5 minuten en niveau makkelijk, normaal of moeilijk (zie `LEVELS` in `src/config.js`). Lange rondes golven in drukte en de ober brengt elke minuut een nieuw ijsje (+1 hartje)
- Titelscherm → ronde van 60 s → eindscherm met statistieken (score, treffers, headshots, nauwkeurigheid, beste trickshot, grappige titel)
- Highscores voorlopig lokaal; de code is zo opgezet dat er later een online leaderboard (Supabase/Firebase) achter kan

## Uitgebreid in de Godot-versie
Het ontwerp hierboven begon als browsergame. Nieuw werk gebeurt in Godot, voor iPhone, iPad, Android, Mac en de website. Alle getallen staan in `godot/scripts/config.gd`.

- **Klassiek:** één plein, met naar keuze een eindbaas als de tijd om is
- **Campagne:** lopend van plein naar plein, met hinderlagen onderweg: 't Pleintje → Henri Donutplein → Wollahbi → Oude Markt, met een feest als slot
- **Bullet time:** treffers vullen een meter; vol = 4,5 seconden vertraagde tijd
- **Chill:** extra niveau zonder hartjes, zonder messen en met oneindige munitie

| Plein | Sfeer | Eindbaas in Klassiek |
|---|---|---|
| 't Pleintje | dorpsplein met kerk en fontein | FATBIKETRON |
| Henri Donutplein | Nijverdal: galerij, gemeentehuis, markt | FATBIKETRON |
| Wollahbi | poort van een pretpark, met achtbaan | FATBIKETRON |
| Oude Markt | Enschede bij schemering, met fatbikeverbod | LA STOERIS |
| De Elfbiketocht (alleen Klassiek) | bevroren gracht: wakken schieten en kegelen | FATTE KERST |

## Co-op (Godot-versie)
- Tot 4 spelers, ieder op z'n eigen scherm, naast elkaar op het terras; kamer met code, link of QR
- Score is van het team, met per speler een eigen bijdrage. Ieder heeft z'n eigen hartjes: ijsje op = 12 seconden wachten op de ober. Pas als iedereen tegelijk zonder zit is de ronde voorbij
- Meer spelers: meer fatbikers en een taaiere eindbaas (+60% per extra speler), die telkens iemand anders uitkiest
- Alleen Klassiek; de campagne is solo

## Werkwijze — stap voor stap met check-ins
1. Fatbiker + fatbike in Blender → renders ter goedkeuring
2. Plein en terras in Blender → renders
3. Wapens en ijsje in Blender → renders
4. Three.js-game: besturing, wapens, spawning/AI, score, HUD
5. Audio, effecten, titel- en eindscherm, polish
