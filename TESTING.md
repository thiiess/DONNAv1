# DONNA — Tests (ohne Bildschirm)

## Status
✅ Eingerichtet am 25.11.2026 — 54 Tests, alle grün (`xcodebuild test`, ~1 Min).
Hinweis: Xcode hatte das Test-Target zunächst als **visionOS** angelegt (`SDKROOT = xros`) →
„Could not find test host … Debug-xros". Auf `SDKROOT = auto`, iOS + macOS umgestellt.

## Einmalig einrichten (erledigt — nur zur Referenz)
1. `DONNA.xcodeproj` öffnen → **File → New → Target… → macOS → Unit Testing Bundle**
2. Product Name: **`DONNATests`**, Target to be Tested: **DONNA**, Language Swift, Testing System **XCTest** → Finish
3. Xcode legt einen Ordner `DONNATests` mit einer Beispieldatei an — die Beispieldatei löschen.
   Den vorhandenen Ordner `DONNA/DONNATests/` (mit `CoreLogicTests.swift`, `ScienceEngineTests.swift`)
   per Drag & Drop als **Folder** (blaues Symbol) zum Target `DONNATests` hinzufügen, falls Xcode ihn nicht selbst nimmt.
4. Einmal **⌘U** drücken. Danach kann Claude alles per Terminal ausführen.

## Ausführen
```bash
cd ~/Developer/DONNAv1/DONNA
xcodebuild test -scheme DONNA -destination 'platform=macOS' 2>&1 | grep -iE "test case|error:|executed|TEST (SUCCEEDED|FAILED)" | tail -40
```

## Was abgedeckt ist (`CoreLogicTests.swift`, In-Memory-Datenbank — echte Daten bleiben unberührt)
- Undo: Erstellen und Löschen rückgängig, Chat-Nachrichten überschreiben das Undo nicht
- Serientermine: 12 Wochen erzeugt, „diesen und alle folgenden" beendet die Serie, keine Neu-Erzeugung, Undo
- Schlafschutz gilt jede Nacht (nicht nur die Anlage-Nacht)
- Routinen werden 30 Tage vorrätig gehalten, ohne doppelte Tage
- Erholungstag macht heutige Routinen optional, Undo stellt sie wieder her
- Spalten-Layout überlappender Termine
- „Ändern"-Editor: Felder bleiben erhalten, Ende vor Beginn wird korrigiert

## `StructuredOutputTests.swift` (12.12.2026)
- Gemini antwortet als JSON (`responseMimeType` + `responseJsonSchema`), `InternalAssistantClient.taggedText(fromStructuredJSON:)` übersetzt es ins Tag-Format für `ResponseParser`
- Klärung, Vorschlag mit/ohne Daten, Erholungstag, Null-Felder fallen weg, Nicht-JSON bleibt unverändert

## `NotificationPlannerTests.swift` (15.12.2026)
- Nachfragen nach Routinen (Zeitpunkt, höchstens 2 am Tag, nachts keine), Morgen-/Abendtexte mit echten Fakten, keine Wiederholung innerhalb einer Woche, Limit, Knöpfe
- `rescheduleAll` ist in Testläufen abgeschaltet, damit echte Erinnerungen erhalten bleiben

## `WeeklyCheckInTests.swift` (15.12.2026)
- Ganzes Gespräch bis zur Zustimmung, Ablehnen, jederzeit aussteigen, fremde Anfragen, Krisen-Nachricht hat Vorrang
- Seltenere Routine entfernt geplante Tage, Undo stellt sie wieder her
- Gedächtnis (B5): nichts ohne Zustimmung, nächster Check-in nutzt es, abgelehnte Ideen kommen nicht wieder, löschbar
- Testläufe nutzen eine leere In-Memory-Datenbank (`TestEnvironment`), die echte bleibt unberührt

## `SkyTests.swift` (15.12.2026)
- Ein Stern je Erledigung, Sterne gehen nie verloren, Undo nimmt den Stern zurück, Positionen bleiben gleich, keine Titel in der Datei

## `DailyUseTests.swift`, `BackupTests.swift` (15.12.2026)
- Uhrzeit und Erinnerung von Aufgaben, Wiederöffnen, Wochentage und Pausieren von Routinen, Jahrestage, Schlafzeit
- Export und Import ohne Verlust, Ersetzen oder Ergänzen, rückgängig machbar

## `EntryTalkTests.swift` (15.12.2026)
- Sätze wie „auf Freitag 14 Uhr", „eine halbe Stunde später", „sag das ab"; Verneinungen ändern nichts
- Ablauf im Chat bis zur Bestätigung, Undo, Titel geht nie an das Modell

## `SeriesAndMultiDayTests.swift` (16.12.2026)
- Serie ab einem Termin ändern, Wochentag verschieben, Undo, Schlafenszeit blockiert ganz oder gar nicht
- Mehrtägige Termine: an jedem Tag sichtbar, per Chat verschieben, Vorschlag ändern

## `OvernightTests.swift` (16.12.2026)
- Termine über Mitternacht, Schlafzeit nur nach Rückfrage, Einzeltermin wird Serie und zurück
- Belastungstest mit einem halben Jahr Daten (1260 Routine-Einträge, 500 Termine, 300 Aufgaben)

## `HintTests.swift`, `ExternalCalendarTests.swift`, `ChatToolsAndTasksTests.swift` (16.12.2026)
- Welche Regel sich wann meldet (und wann nicht), Knöpfe mit Undo, drei Ablehnungen, gelernte produktive Zeit
- Fremde Kalender: warnen statt blockieren, nichts wird gespeichert, Titel bleiben lokal, gleiche IDs nach jedem Einlesen
- Nachricht bearbeiten / neu antworten nur beim letzten unbestätigten Wortwechsel, wartende Aufgaben eine Ebene tief, Nachtfarben, Siri-Antworten, Gemini-Tageslimit

## `AlphaTests.swift`, `HintFlowTests.swift` (16.12.2026)
- Vorschläge schriftlich beantworten (später, länger, ja, nein, etwas anderes), über Mitternacht, Überschneidung auf der Karte mit freier Zeit
- Lernzeit vor Prüfungen, Erholungstag auf morgen, Lerngewohnheit, eigene Sportarten, bester Wochentag, „Merk dir, dass …"
- Widget-Daten, Countdown-Auswahl, Briefing nicht vor dem Aufwachen
- Jeder Hinweisknopf vom Erkennen bis zur Ausführung; `TEST_RUNNER_DONNA_STORE=/kopie.store` öffnet die Kopie einer echten Datenbank

## `RoutineSetupTests.swift` (16.12.2026)
- Gespräch von „Ich möchte ins Gym" bis zur Routine, mehrere Bereiche aus der Einrichtung, Aussteigen, Termine werden nicht verwechselt
- Uhrzeit am Vortag: freie Zeiten zwischen Terminen, Frage im Chat und als Mitteilung mit Knöpfen, Briefing folgt der Aufstehzeit

## `RoutineTalkTests.swift` (16.12.2026, zweite Alpha-Rückmeldung)
- „Mach mal Sport jeden 2. Tag, und variabel …" ändert die vorhandene Routine, samt Rückgängig; was keine Änderung ist; doppelte Routinen
- Termin zählt als Routine (Hinweis, Karte, Rückgängig, „zusätzlich"), „Morgen Uni", erfundene Uhrzeiten, Return im mehrzeiligen Feld
- Gemini: `ModelEvalTests/testRhythmsKindsAndAmbiguity` (7 Anfragen): 6 von 7, der siebte Fall wird seitdem auf dem Gerät abgefangen

## `CorrectionTests.swift` (16.12.2026, dritte Alpha-Rückmeldung)
- Wochentage und Daten auf dem Gerät, Korrektur statt zweitem Termin, keine Tags im Text, ein Tag einer Routine, Rhythmus ab einem Tag, Ablehnen
- Gemini: `ModelEvalTests/testScreenshotSentences` (5 Anfragen, ganzer Weg durch den Chat)

## `PlaceTests.swift` (16.12.2026)
- Ort an Terminen, Serien, Karte und per Chat; Links zu Apple Karten und Google Maps
- „Fußball" als „Sport" abhaken: Karte nach dem echten Ende und am Morgen danach, Mitteilung

## `EveningRecapTests.swift` (16.12.2026)
- Abendrückblick: erledigt, offen, noch geplant; Mitteilung mit aktuellem Stand; Gründe im Wochenrückblick und Check-in

## `LearnTests.swift`, `SkyFindTests.swift` (16.12.2026)
- 15 bis 19 Uhr, Pause um 16 Uhr: nächste Erinnerung 90 Minuten nach dem Ende der Pause; später, länger, ohne Erinnerung; Pausen bleiben beim Verschieben
- Hinweis auf einem Tab: keine Zahl und keine Antwort im Chat
- Wochenziele mit Puffer, gleiche Gewichtung, Übertrag, Erholungstage, Licht sinkt nie, alte Funde bleiben
- Kein zweites Ziehen, nichts doppelt; Platz wählen, tauschen, herunternehmen, höchstens sechs am Himmel; kürzer zählt, echte Lernzeit, Plan-Anpassung
- Im Simulator geprüft: `-donna_learn YES`, `-donna_live YES` (Sperrbildschirm), `-donna_find YES`, `-donna_finds YES`, `-donna_sheet sky|find|finds|place`

## `RoutineKindTests.swift` (16.12.2026)
- Vorschlag nach Namen, gemeinsame Mitteilung mit zwei Wiederholungen, alle auf einmal, verfällt am nächsten Tag, mehrere Uhrzeiten, Erholungstag, Licht
- „Wenn fällig": zählt ab dem letzten Mal, bleibt offen, Rückgängig, „Morgen"; im Simulator mit `-donna_must YES`
### Alpha 12: Routine löschen, Aufgaben im Überblick, Zeitraum
- Routine öffnen, „Routine löschen“ → „Löschen“: zurück in der Liste, kein Absturz, „Rückgängig“ holt sie zurück.
- Aufgabe auf heute: Morgen-/Abendüberblick nennt sie mit Namen („Zu erledigen: …“).
- Aufgabe → „Diese Woche“ / „Nächste Woche“ oder Tag + „Irgendwann bis dahin“: Liste zeigt „Diese Woche“ bzw. „Bis …“, Hinweis nennt den ruhigsten Tag; an diesem Tag sagt der Überblick „Heute passt gut für …“, am letzten Tag ist sie fällig.


Mitteilung antippen lässt sich nur mit einem UI-Test über `com.apple.springboard` prüfen (`simctl push`, Banner antippen, App muss laufen).

Farbwechsel im laufenden Betrieb: `-donna_switch salbei`.

Gemini am 16.12.2026 mit dem kleineren Modell: 22 von 22 beantworteten Sätzen richtig, zwei Mal 503.

Große Schrift: `xcrun simctl ui <gerät> content_size accessibility-large`.

Nur von Hand prüfbar: Mikrofon und Kalenderfreigabe (Systemfrage), Siri-Sätze, Haptik.

## `TaskLaterTests.swift` (25.12.2026)
- Aufgaben-Erinnerung: „In 1 Stunde“ (eine Erinnerung, bleibt bei jedem Neuplanen, nie im Schlaf, verfällt bei erledigt/verschoben/gelöscht), „Morgen“ (Uhrzeit bleibt, Monatsende, Zeitraum, Rückgängig), Aufgabe vorher erledigt oder gelöscht, angezeigte Erinnerungen gehen mit

## `BeforeRun3PartATests.swift` (25.12.2026)
- „verschieb das lernen auf morgen“, wenn morgen schon gelernt wird: „Morgen lernst du schon um 18:00. Den Block von heute zusätzlich um 15:30?“ mit wirklich freier Zeit (jede halbe Stunde geprüft), „Heute einfach auslassen“ als zweiter Weg, nichts frei → nur Auslassen
- „erinner mich morgen um 9 an …“ und die höfliche Form werden eine Aufgabe mit Uhrzeit auf dem Gerät; Zweifelsfälle (gegen 9, halb 10, jeden Morgen, zwei Tage, schon vorbei) gehen den alten Weg
- Größte Schrift: Platzhalter „Nachricht“, lange Ganztags-Titel zweizeilig (nur Bilder)

## `SimulatedClockTests.swift` (25.12.2026)
- `ProactiveMonitor(now:defaults:)`: Briefing, Wochenrückblick, Hinweise und vergessene Routinen zu einer gegebenen Zeit; gesehene Schlüssel und Einstellungen je Person in eigener Ablage. Chat-Nachrichten tragen die Uhr des `CommandHandler`. Ohne Angabe: echte Uhr, `UserDefaults.standard`

## Kein Netz zu Gemini in Tests (R1-22, 24.12.2026)
`ModelNetworkGate` (in `TestEnvironment.swift`) stoppt jede Anfrage von `GeminiModel` und `ExternalResearchClient`, solange Tests laufen, schon bevor der Schlüssel gelesen wird. Offen nur mit `TEST_RUNNER_DONNA_EVAL=…`. Persona-Tests mit echtem Modell brauchen zusätzlich `TEST_RUNNER_PERSONA_REAL=1`.

## `ModelEvalTests.swift`: echte Modelle messen (sonst übersprungen)
```bash
TEST_RUNNER_DONNA_EVAL=1 xcodebuild test -scheme DONNA -destination 'platform=macOS' -only-testing:DONNATests/ModelEvalTests
xcrun xcresulttool export diagnostics --path <….xcresult> --output-path /tmp/diag && grep -rha '^EVAL' /tmp/diag
```
Verbraucht Gemini-Kontingent (etwa 18 Anfragen). `TEST_RUNNER_DONNA_EVAL=apple` misst das Modell auf dem Mac.

Hinweis Xcode 27: Testzeilen heißen jetzt `Test case '…' passed` (klein geschrieben).

`ScienceEngineTests.swift` stammt aus V1 und wurde nie gebaut — falls es nach dem Einrichten nicht kompiliert, ist das der erste Fix.

## Visuelle Gesamtprüfung (später, mit mehr Nutzungslimit)
Per Bildschirmfreigabe alles durchklicken, inkl. Randfälle: leere Datenbank, viele Termine an einem Tag,
Serien über Monatsgrenzen, Themenwechsel in jedem Tab, iPhone-Layout, Gemini offline / ohne Schlüssel.
