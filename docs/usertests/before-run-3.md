# Vor Lauf 3: was gemacht wurde

Stand: 24.12.2026. Grundlage: `docs/usertests/run-2.md`. Lauf 3 ist **nicht** gestartet.

„Test“ heißt: automatischer Test in `DONNATests` (vor allem `BeforeRun3Tests.swift`), ohne echtes Gemini. Alle Tests laufen auf einer festen Uhr (heute 17:10).

## Checkliste

- [x] Phase 1: Eine Uhr für den Chat (R1-06, R2-10)
- [ ] Phase 2: Nie der falsche Eintrag (R2-01, R2-02, R2-05)
- [ ] Phase 3: Eine offene Karte korrigieren (R2-04, R2-06, R2-11)
- [ ] Phase 4: Ehrliche und sichere Antworten vom Gerät (R2-03, R2-09, R2-19, R2-21, R2-14)
- [ ] Phase 5: Schlaf, höfliche Sätze, Tempo (R2-07, R2-20, R2-08, R2-12, R2-18)
- [ ] Phase 6: Kleinigkeiten (R2-13, R2-15, R2-22)
- [ ] Abschluss: Sätze aus Lauf 1 und 2 noch einmal, Bericht fertig

## Phase 1: Eine Uhr für den Chat

**Was gemacht wurde:** `InteractionOrchestrator` und `CommandHandler` bekommen eine Uhr (`now`). Ohne Angabe ist es die echte Uhr, die App verhält sich wie vorher. Der Chat gibt seine Uhr an alles weiter, was er aufruft: Sätze lesen, Karten bauen, Speichern. Die Personen-Tests aus Lauf 1 und 2 laufen jetzt immer um 17:10 Uhr.

**Warum `testR1_06` von der Uhrzeit abhing (und R2-10):** Eine neue Routine bekam für heute keinen Eintrag, sobald ihre Uhrzeit vorbei war, auch wenn der Block noch lief. Der Test legt „Lernen“ kurz vor dem Satz an. Nach 17 Uhr hatte „Lernen“ (17:00, 2 Stunden) deshalb heute keinen Eintrag. „verschieb das lernen auf morgen“ fand nichts zum Verschieben und ging ans Modell. Bei R2-10 war es genauso (Block vor 3 Stunden begonnen, 4 Stunden lang).

**Kleinste Lösung:** Ein Block, der heute schon begonnen hat und noch läuft, behält seinen Eintrag für heute. Ist er schon vorbei, beginnt die Routine wie bisher morgen. Wenn es heute nichts mehr zu verschieben gibt, sagt DONNA das auf dem Gerät („… steht heute nicht mehr offen im Plan …“) und nennt den nächsten Termin, statt den Satz ans Modell zu geben.

**Wie getestet:** `testR1_06` und `testR2_10` sind grün, ohne `XCTExpectFailure`. Neu: Block hat begonnen und Block beginnt in 10 Minuten, je vier Sätze („verschieb das lernen von heute auf morgen“, „das lernen heute bitte auf morgen verlegen“, „das lernen bitte auf morgen verschieben“, „verschieb das lernen auf morgen“): immer eine Karte, nie das Modell. Drei Sätze, die nichts verschieben dürfen („lernen war heute echt zäh“, „wann ist morgen lernen?“, „ich hab heute nicht gelernt“): nie eine Karte. Dazu: die eingesetzte Uhr gilt für Chat und Speichern (Termin „morgen“ von einem Tag in 3 Tagen aus), die Standard-Uhr ist die echte.
