# Vor Lauf 2: was gemacht wurde

Stand: 24.12.2026. Grundlage: `docs/usertests/run-1.md`.

## Checkliste

- [x] Vorbereitung: Dokumente gelesen, `git status` geprüft, Lauf 1 auf GitHub
- [x] Phase 1: Sichere Tests (R1-22)
- [x] Phase 2: Verstehen (R1-01, kurze Wochentage, R1-03 Schicht)
- [x] Phase 3: Zurücknehmen und Überschneidungen (R1-06, R1-05)
- [x] Phase 4: Kleine Entscheidungen (R1-17, R1-09, R1-08, R1-02, R1-07, weitere)
- [x] Phase 5: Weniger Auswahl (Neue Routine, Neuer Termin, Neue Aufgabe, dazu Chat und Routinen-Tab bei großer Schrift)
- [ ] Abschluss: Sätze aus Lauf 1 noch einmal, Bericht fertig

## Notizen während der Arbeit

- Nicht von mir: geänderte `project.pbxproj` (nur von Xcode neu sortiert, gleicher Inhalt plus Sprache „de“), `Localizable.xcstrings` (von Xcode gesammelte Texte), `xcschememanagement.plist`, `.Rhistory`. Nicht angefasst, nicht eingecheckt.
- Phase 1: `ModelNetworkGate` stoppt Gemini in Tests zentral (291 Tests grün).
- Phase 2: `TaskTalk` (Wochen-Aufgaben), `DayWords.shortNames` (mo–so), `SwapTalk` („keine Schicht, dafür …“), Wochenüberblick nur bei echten Fragen. 304 Tests grün.
- Phase 3: `UndoTalk` („doch nicht“ → Karte „Zurücknehmen: …?“), Rückgängig-Texte mit Namen (auch R1-21), iPhone: Schütteln zeigt den Hinweis wieder, Überschneidung beim Verschieben inkl. Routinen mit „Lieber um …“. 315 Tests grün.
- Phase 4: Briefing für neue Nutzer an (`BriefingDefault`), Satz ohne Schlüssel, DEBUG-Zeile je Anfrage, „?“ in der Einrichtung, „was hab ich morgen“ auf dem Gerät, Abendkarte ohne Zähler (R1-14). 323 Tests grün.
- Phase 5: alle drei Editoren mit einer Zeile „Mehr Optionen“ (Zusammenfassung in Worten, beim Bearbeiten offen, wenn etwas vom Standard abweicht). Routinen-Tab oben nur noch eine Karte (`TopCard`), Chat oben nur die offene Frage. Größte Schrift: Frage ganz lesbar, Textfeld sichtbar, Knöpfe unten ohne Worttrennung, Wochentage in einer Reihe, „Tag“ steht über dem Datum statt „T…“. 323 Tests grün.
