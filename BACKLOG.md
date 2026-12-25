# Backlog

## Bezig
_Niets._

## Volgende
- [ ] **Eerst: één rooktest voor alles.** Speelt elk plein met eindbaas automatisch en geeft een foutcode bij `SCRIPT ERROR` (nu eindigt `--autoshot` altijd met 0)
- [ ] **Daarna: co-op-test met host en gast**, ook met een host die eerst alleen speelde. Nu test `server/` alleen het doorgeven van berichten
- [ ] Campagne in co-op (nu alleen Klassiek)
- [ ] Online ranglijst (scores staan nu alleen op het eigen apparaat)
- [ ] Contactadressen op de website invullen (nu `@example.com`)
- [ ] Store-knoppen op de website vervangen zodra de apps live staan

## Bekende bugs
- [ ] Heel soms (ca. 1 op de 1000 routes) schampt een fatbiker op het Donutplein een pilaar van de galerij ("pillar 1"). Te herhalen met `route_check`, dat daarom nu faalt.

## Testen
- [ ] Tests draaien niet vanzelf: een push naar `main` gaat live zonder controle
- [ ] De fix voor FATTE KERST (zie Klaar) is nog niet getest op telefoons en de website; de apps hebben een nieuwe build nodig
- [ ] `route_check` kent alleen het Donutplein; de andere pleinen hebben geen routecontrole

## Besluiten
- 2026-12-25: we werken met de plugin uit `smanenschijn/game-studio`. Algemene kennis hoort daar, kennis over deze game hier.

## Klaar
- [x] 2026-12-25: de Oude Markt heeft droge, grijze klinkers in visgraat zoals in het echt, in plaats van een spiegelend nat plein
- [x] 2026-12-25: het hoofd van FATTE KERST bleef zweven in de volgende ronde, waardoor hij in co-op stilhing bij de gasten. Test: `boss_replay_check`

Tot en met 25 december 2026: zie `git log`.
