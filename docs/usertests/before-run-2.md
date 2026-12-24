# Vor Lauf 2: was gemacht wurde

Stand: 24.12.2026. Grundlage: `docs/usertests/run-1.md`. Lauf 2 ist **nicht** gestartet.

## Checkliste

- [x] Vorbereitung: Dokumente gelesen, `git status` geprüft, Lauf 1 auf GitHub
- [x] Phase 1: Sichere Tests (R1-22)
- [x] Phase 2: Verstehen (R1-01, kurze Wochentage, R1-03 Schicht)
- [x] Phase 3: Zurücknehmen und Überschneidungen (R1-06, R1-05)
- [x] Phase 4: Kleine Entscheidungen (R1-17, R1-09, R1-08, R1-02, R1-07, weitere)
- [x] Phase 5: Weniger Auswahl (Neue Routine, Neuer Termin, Neue Aufgabe, dazu Chat und Routinen-Tab bei großer Schrift)
- [x] Abschluss: Sätze aus Lauf 1 noch einmal, Bericht fertig

Am Ende: 324 Tests grün, Mac- und iPhone-Simulator-Build gelingen.

## Alle Befunde aus Lauf 1

„Test“ heißt: automatischer Test in `DONNATests`, ohne echtes Gemini. „Bild“ heißt: Bildschirmfoto im Simulator angesehen.

| Nr. | Worum es ging | Stand | Wie geprüft |
|-----|---------------|-------|-------------|
| R1-01 | „irgendwann nächste woche steuer“ wurde zum Wochenüberblick | **Behoben.** Wird jetzt eine Aufgabe für nächste Woche, auf dem Gerät gelesen (`TaskTalk`). Den Wochenüberblick gibt es nur noch bei echten Fragen. „nächste Woche“ allein: DONNA fragt, was dann ist. | Test (Satz aus dem Bericht und 5 neue), Personen-Lauf |
| R1-02 | „so 2 stunden am tag?“ beendete die Einrichtung der Routine | **Behoben.** Ein „?“ beendet die Einrichtung nur noch bei echten Fragen. Neu nach dem Personen-Lauf: „am Tag“ heißt täglich, und DONNA sagt, was sie verstanden hat („Notiert: mittags oder nachmittags.“). | Test (Satz und 5 neue), Personen-Lauf |
| R1-03 | „hab do doch keine schicht, dafür fr 15-20“ scheiterte | **Behoben.** Eine Karte verschiebt die Schicht auf Freitag 15–20. Mehrere Schichten: DONNA fragt, welche. Keine: DONNA sagt es und bietet eine neue an (`SwapTalk`). | Test (Satz und 5 neue), Personen-Lauf |
| R1-04 | Kurze Wochentage (mo … so) | **Behoben.** `DayWords` liest sie. „so“ zählt nur neben „am“/„nächsten“ oder direkt vor einer Uhrzeit oder Zeitspanne („so 10-16 flohmarkt“). Keine falschen Treffer bei „so um 15 uhr“, „mach das so“, „ich bin so müde“, „für so 2 stunden“. | Test (5 neue Sätze, 12 falsche Treffer) |
| R1-05 | Verschieben auf einen belegten Platz sagte nichts | **Behoben.** Die Karte nennt die Überschneidung und bietet „Lieber um …“ mit der nächsten freien Zeit an. Gilt für Termine und Routinen. | Test, Personen-Lauf |
| R1-06 | „doch nicht“ nach einer Änderung tat nichts | **Behoben.** „doch nicht“, „mach das rückgängig“, „nimm das zurück“: DONNA nennt die letzte Änderung und fragt einmal. Bei offener Karte lehnt „doch nicht“ die Karte ab. Gibt es nichts zurückzunehmen, sagt DONNA das. iPhone: Schütteln zeigt den Rückgängig-Hinweis wieder (ohne neues Menü). | Test (5 neue Sätze), Personen-Lauf. Schütteln: **nicht getestet** (nur am echten Gerät) |
| R1-07 | „was hab ich morgen“ ging an Gemini | **Behoben.** Antwort kommt vom Gerät. | Test, Personen-Lauf |
| R1-08 | Lange Wartezeiten | **Teilweise.** Zeitlimits nicht geändert (wie verlangt). Neu: In DEBUG-Builds steht je Anfrage eine Zeile mit Modell, Dauer und Ergebnis, ohne Inhalt. | Test |
| R1-09 | Ohne eigenen Schlüssel scheitert fast alles | **Teilweise, wie verlangt.** Schlüssel bleibt vorerst. Ohne Schlüssel sagt DONNA in einem freundlichen Satz, was trotzdem geht und wo man den Schlüssel einträgt. | Test |
| R1-10 | Zwei Termine in einer Nachricht | **Offen.** Im echten Test (siehe unten) kam nur der Zahnarzt, der Elternabend ging verloren, ohne Nachfrage. Das ist schlechter als in Lauf 1. | Echtes Gemini (1 Satz) |
| R1-11 | Routine mit Knöpfen: kein Nachmittag, max. 90 min, Knopftext als Name | **Teilweise.** Knöpfe „Nachmittags“ und „2 Stunden“ ergänzt. Offen: Der Knopftext („Fürs Studium lernen“) wird weiter zum Namen. | Test |
| R1-12 | Größte Schrift | **Behoben für Chat und Editoren.** Die Frage ist ganz lesbar, das Textfeld bleibt sichtbar, die Knöpfe unten brechen nicht mehr mitten im Wort, die Wochentage stehen in einer Reihe, „Tag“ steht über dem Datum. | Bild (vorher/nachher) |
| R1-13 | Auswahl-Chips zu klein | **Behoben.** Mindestens 44 pt hoch. | Bild |
| R1-14 | „(1 von 3)“ und „noch nichts abgehakt“ am Abend | **Behoben.** Kein Zähler mehr, Text: „Magst du kurz auf heute schauen?“ | Test, Personen-Lauf |
| R1-15 | Überblick am Abend blickt auf heute | **Offen.** | – |
| R1-16 | Schlafzeile jeden Tag im Briefing | **Offen** (kein Fehler, nur ein Vorschlag). | – |
| R1-17 | Morgenbriefing für neue Nutzer | **Behoben.** Für neue Nutzer an, eine bestehende Wahl bleibt, keine Frage nach Mitteilungen. | Test |
| R1-18 | Verpasste Tage als „Ausgelassen“-Liste | **Offen.** | – |
| R1-19 | Oben im Chat und in Routinen zu viel | **Behoben.** Chat oben: nur die offene Frage. Routinen oben: höchstens eine Karte (erst Frage, dann Hinweis, dann Fund der Woche). | Bild |
| R1-20 | Schnellantwort am Rand abgeschnitten | **Offen, aber harmlos.** Die Leiste lässt sich seitlich schieben; der zweite Knopf ist angeschnitten. | Bild |
| R1-21 | Hinweis nach Verschieben ohne Namen | **Behoben.** Rückgängig-Texte nennen den Eintrag („„Lernen“ verschoben“). | Test |
| R1-22 | Tests konnten echtes Gemini erreichen | **Behoben.** Eine zentrale Sperre (`ModelNetworkGate`) blockiert jede Anfrage in Tests, außer `DONNA_EVAL` ist gesetzt. | Test |
| R1-23 | Zu viele Mitteilungen (2 je Routine) | **Offen.** | – |

Ebenfalls offen: Eine **dauerhafte** Änderung der Uhrzeit einer Routine prüft keine Überschneidungen (nur das einmalige Verschieben tut das).

## Weniger Auswahl: Entscheidungen beim ersten Blick

Gezählt wird, was man vor dem Speichern sieht und entscheiden kann. Alles andere steht hinter **einer** Zeile „Mehr Optionen“. Darunter steht in Worten, was eingestellt ist (zum Beispiel „Ohne Ort, einmalig, ohne Vorbereitung“). Beim Bearbeiten ist die Zeile schon offen, wenn etwas vom Standard abweicht. Keine Funktion und keine Daten fallen weg, keine neue Einstellung.

| Bildschirm | Vorher | Nachher | Hinter „Mehr Optionen“ |
|------------|--------|---------|------------------------|
| Neue Routine | 8 (Name, Art, Wie oft, Wann, Uhrzeit, weitere Uhrzeit, Dauer, Bereich; rund 20 Knöpfe) | 4 (Name, Wie oft, Wann, Uhrzeit) | Art, Dauer, mehrmals am Tag, Bereich |
| Neuer Termin | 10 (Name, Tag, ganztägig, von, bis, Ort, Wiederholen, Vorbereitung, fest, Notizen) | 5 (Name, Tag, ganztägig, von, bis) | Ort, Wiederholen, Vorbereitung, fest, Notizen |
| Neue Aufgabe | 5 (Name, Wann, Priorität, wartet auf, Notizen) | 2 (Name, Wann) | Priorität, wartet auf, Notizen |

Bilder: `docs/usertests/before-run-2/vorher-*.png` und `nachher-*.png`, je in normaler und größter Schrift (Routine, Termin, Aufgabe, Chat, Routinen-Tab). Alle angesehen. Was beim Ansehen auffiel und behoben wurde: abgeschnittene Frage im Chat, Knöpfe unten mit Worttrennung („Spei-chern“), zerfallene Wochentag-Kreise, „Tag“ als „T…“, Schnellantworten zu niedrig.

## Die Sätze aus Lauf 1 noch einmal

Mit `PersonaTests`, gleiche Personen, gleiche Sätze, ohne echtes Gemini (Sperre aus R1-22).

| Person | Lauf 1 | Jetzt |
|--------|--------|-------|
| Jonas | „hab do doch keine schicht, dafür fr 15-20“ → „Das kann ich nicht.“ | Eine Karte: Schicht auf Freitag 15–20, mit Hinweis auf die Überschneidung mit „Lernen“ |
| Jonas | „verschieb das lernen auf morgen“ → zwei „Lernen“ um 15:00, ohne Hinweis | Karte mit „Überschneidet sich mit …“ |
| Jonas | „doch nicht“ → ging ans Modell, nichts passierte | „Zurücknehmen: „Lernen“ verschoben?“ → zurückgenommen |
| Jonas | 10 Schritte, Ziel nicht erreicht | 10 Schritte, 0 Rückfragen, Ziel erreicht |
| Sabine | „irgendwann nächste woche steuer“ → Wochenüberblick | Karte „Aufgabe „Steuer“ für nächste Woche“, „ja“ → „Erledigt.“ |
| Sabine | Abendkarte mit „(1 von 3)“ | „Magst du kurz auf heute schauen?“ |
| Mira | „so 2 stunden am tag?“ beendete die Einrichtung, am Ende keine Routine | Bleibt in der Einrichtung: täglich, 2 Stunden, nachmittags werden übernommen; danach fragt DONNA nur noch nach der Uhrzeit |
| Mira | „was hab ich morgen“ → an Gemini | Antwort vom Gerät |

Noch immer ans Modell (ohne Schlüssel daher **nicht getestet**): „hallo“, „ok danke“, „zwischen den schichten lernen“, „fußball war geil 2h“, „schicht sa 8-14“, „schicht fr 15-20“, „zahnarzt mi 8:30“, „elternabend donnerstag 19 uhr“.

### Echte Gemini-Anfragen: 5 von 5 verbraucht

| Satz | Ergebnis |
|------|----------|
| „zahnarzt mi 8.30 elternabend do 19uhr“ (3 Anfragen) | Karte „Zahnarzt“ Mittwoch 30.12., 08:30–09:30, richtig. **Elternabend fehlt** (R1-10). |
| „geschenk für lea bis samstag“ (2 Anfragen) | Aufgabe „Geschenk für Lea“, fällig Samstag 26.12., richtig. |
| „heute fußball statt gym“, „morgen 10 uhr vorlesung mathe“, „ich muss noch das buch für ana bestellen“ | **Nicht getestet** (Budget verbraucht). |

Ein Satz brauchte drei Anfragen (wohl eine Nachfrage an das Modell, weil Daten fehlten). Das kostet bei etwa 20 Anfragen am Tag spürbar.

## Was Thies selbst anschauen sollte

1. **Schütteln zum Rückgängigmachen** auf dem iPhone: nach einer Änderung schütteln, der Hinweis „Rückgängig“ sollte wiederkommen. Im Simulator nicht prüfbar.
2. **Die drei Editoren** (Routine, Termin, Aufgabe): Reicht „Mehr Optionen“, oder fehlt dir etwas auf dem ersten Blick? Beim Bearbeiten einer Routine mit anderer Dauer muss die Zeile offen sein.
3. **Größte Schrift** (Einstellungen → Bedienungshilfen → Anzeige & Textgröße): Chat mit offener Frage, Editoren.
4. **Morgenbriefing**: Bei dir bleibt deine bisherige Einstellung. Neu installiert sollte es an sein, ohne Frage nach Mitteilungen.
5. **Ohne Schlüssel**: in den Einstellungen den Schlüssel kurz entfernen und einen freien Satz schreiben. Passt der Satz von DONNA?
6. **R1-10** entscheiden: Zwei Termine in einer Nachricht gehen gerade still verloren. Das sollte vor Lauf 2 gelöst werden (Vorschlag: zwei Karten nacheinander).

## Nicht von mir, nicht eingecheckt

Geänderte `project.pbxproj` (nur von Xcode neu sortiert, gleicher Inhalt plus Sprache „de“), `Localizable.xcstrings` (von Xcode gesammelte Texte), `UserInterfaceState.xcuserstate`, `xcschememanagement.plist`, `.Rhistory`. Angesehen, kein Schlüssel und keine persönlichen Daten gefunden, nicht verändert und nicht verworfen.
