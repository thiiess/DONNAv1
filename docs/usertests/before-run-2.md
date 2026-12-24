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
- [x] Letzte Fixes, Teil 1: einfache Einträge auf dem Gerät
- [x] Letzte Fixes, Teil 2: mehrere Einträge in einer Nachricht (R1-10)
- [x] Letzte Fixes, Teil 3: Fehler bei „aber/dafür“ (SwapTalk)
- [x] Letzte Fixes, Teil 4: größte Schrift
- [x] Letzte Fixes, Teil 5: R1-11, R1-15, R1-18, Überschneidungen bei neuer Uhrzeit

Am Ende: 343 Tests grün, Mac- und iPhone-Simulator-Build gelingen. Keine echte Gemini-Anfrage bei den letzten Fixes.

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
| R1-10 | Zwei Termine in einer Nachricht | **Behoben.** Eine Karte mit allen Einträgen, Überschneidung je Zeile, jede Zeile änderbar oder entfernbar, ein „Bestätigen“, ein Rückgängig für alles. Was DONNA nicht verstanden hat, steht auf der Karte. Auch wenn Gemini nur einen Eintrag liefert, ergänzt das Gerät die übrigen (ohne weitere Anfrage). | Test |
| R1-11 | Routine mit Knöpfen: kein Nachmittag, max. 90 min, Knopftext als Name | **Behoben.** Knöpfe „Nachmittags“ und „2 Stunden“ ergänzt. „Fürs Studium lernen“ (auch „für die Uni lernen“) ergibt den Namen „Lernen“, der Bereich bleibt Lernen. | Test |
| R1-12 | Größte Schrift | **Behoben** (Korrektur: Die frühere Angabe „behoben für Chat und Editoren“ stimmte nicht. Auf `nachher-chat-large.png` waren die Knöpfe der Frage abgeschnitten, Mikrofon und Pfeil lagen übereinander, und auf `nachher-routines-large.png` berührte der Kreis den Titel.) Jetzt: Fragekarte ganz sichtbar, Symbole im Textfeld getrennt, Kreis mit Abstand, Kalendertag mit Datum in einer Zeile und ganzen Uhrzeiten. | Bild: `final-chat-large.png`, `final-routines-large.png`, `final-calendar-large.png`, `final-tasks-large.png` |
| R1-13 | Auswahl-Chips zu klein | **Behoben.** Mindestens 44 pt hoch. | Bild |
| R1-14 | „(1 von 3)“ und „noch nichts abgehakt“ am Abend | **Behoben.** Kein Zähler mehr, Text: „Magst du kurz auf heute schauen?“ | Test, Personen-Lauf |
| R1-15 | Überblick am Abend blickt auf heute | **Behoben.** Ab der Abendzeit (Standard 20:30) beginnt der Überblick mit „Guten Abend.“ und nennt morgen. „Was steht heute an?“ am Abend nennt heute und morgen. | Test |
| R1-16 | Schlafzeile jeden Tag im Briefing | **Offen** (kein Fehler, nur ein Vorschlag). | – |
| R1-17 | Morgenbriefing für neue Nutzer | **Behoben.** Für neue Nutzer an, eine bestehende Wahl bleibt, keine Frage nach Mitteilungen. | Test |
| R1-18 | Verpasste Tage als „Ausgelassen“-Liste | **Behoben.** Vergangene Tage zeigen nur, was erledigt wurde (Wochen- und Tagesansicht, Routine-Details „Zuletzt“). Offene und ausgelassene Tage bleiben leer. Es werden keine Daten gelöscht. | Test |
| R1-19 | Oben im Chat und in Routinen zu viel | **Behoben.** Chat oben: nur die offene Frage. Routinen oben: höchstens eine Karte (erst Frage, dann Hinweis, dann Fund der Woche). | Bild |
| R1-20 | Schnellantwort am Rand abgeschnitten | **Offen, aber harmlos.** Die Leiste lässt sich seitlich schieben; der zweite Knopf ist angeschnitten. | Bild |
| R1-21 | Hinweis nach Verschieben ohne Namen | **Behoben.** Rückgängig-Texte nennen den Eintrag („„Lernen“ verschoben“). | Test |
| R1-22 | Tests konnten echtes Gemini erreichen | **Behoben.** Eine zentrale Sperre (`ModelNetworkGate`) blockiert jede Anfrage in Tests, außer `DONNA_EVAL` ist gesetzt. | Test |
| R1-23 | Zu viele Mitteilungen (2 je Routine) | **Offen.** | – |

Ebenfalls erledigt: Eine **dauerhafte** neue Uhrzeit einer Routine prüft jetzt die nächsten zwei Wochen. Die Karte nennt den ersten Tag mit Überschneidung und wie viele Tage es sind.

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

Noch immer ans Modell (ohne Schlüssel daher **nicht getestet**): „hallo“, „ok danke“, „zwischen den schichten lernen“, „fußball war geil 2h“. Seit den letzten Fixes auf dem Gerät: „schicht sa 8-14“, „schicht fr 15-20“, „zahnarzt mi 8:30“, „elternabend donnerstag 19 uhr“.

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
6. **Die Karte mit mehreren Einträgen** (R1-10): Schreib zum Beispiel „zahnarzt mi 8.30 elternabend do 19uhr“. Ist die Karte verständlich, auch mit „Entfernen“ und „Ändern“ je Zeile?
7. **Abends** nach 20:30 „Was steht heute an?“ fragen: Passt der Blick auf morgen?

## Letzte Fixes vor Lauf 2

### 1. Einfache Einträge auf dem Gerät

Klare Sätze werden ohne Gemini zur Karte (`SimpleEntry`): „zahnarzt mi 8:30“, „elternabend donnerstag 19 uhr“, „schicht fr 15-20“, „Zahnarzt morgen um 10“. Titel mit Frist wird eine Aufgabe: „geschenk für lea bis samstag“. Streng: Bleibt ein Wort übrig oder ist etwas unklar, geht der Satz den bisherigen Weg. Fragen, Änderungen, Verneinungen, Routinen und Rhythmen werden nicht erfasst. Die bestehenden Rückfragen bleiben („morgen Uni“, fehlende Uhrzeit). „8.30“ neben einem Wochentag ist eine Uhrzeit, „27.12.“ bleibt ein Datum.

**Die 30 Alltagssätze** (`EverydaySentencesTests`, vor dem Lesecode geschrieben, danach nicht geändert): 15 sollen auf dem Gerät klappen, 15 dürfen nicht erfasst werden. Ehrliches erstes Ergebnis: 15 von 15 und 15 von 15 beim ersten Lauf. Aber: Mein erster Entwurf hätte „Zahnarzt morgen um 10“ (Stunde ohne „uhr“ nach „um“) nicht erkannt. Das fiel mir beim Durchlesen des Codes vor dem ersten Lauf auf, nicht durch den Test.

### 2. Mehrere Einträge in einer Nachricht (R1-10)

Siehe Tabelle oben. Termine und Aufgaben lassen sich mischen. Scheitert beim Speichern ein Eintrag, wird keiner gespeichert. Ist nur noch eine Zeile übrig, wird daraus die normale Karte.

### 3. Fehler bei „aber/dafür“

Nachgestellt: „hab morgen keine vorlesung, aber um 15 uhr zahnarzt“ und „heute kein gym, dafür fußball um 18“ verschoben die Vorlesung bzw. Gym auf die neue Uhrzeit. Jetzt: Kommt nach „aber/dafür/stattdessen“ etwas anderes, bietet eine Karte an, den alten Eintrag für diesen Tag zu streichen (Termin) oder auszulassen (Routine) und den neuen einzutragen. Ein Rückgängig für beides. „hab do keine schicht, dafür fr 15-20“ verschiebt weiter die Schicht. Wird der alte Eintrag nicht gefunden, gibt es nur den neuen.

### 4. Größte Schrift

Siehe R1-12. Kalender und Aufgaben angesehen: lesbar. Bleibt: Im Kalendertag überdecken sich bei größter Schrift Blöcke, die nah beieinander liegen (zum Beispiel „Sport 17:00“ und eine Aufgabe um 18:00). Der Text ist dort angeschnitten, aber der Block lässt sich antippen.

### 5. Kleine Punkte

R1-11, R1-15, R1-18 und die neue Uhrzeit einer Routine: siehe oben. R1-16, R1-20 und R1-23 bleiben wie verlangt.

### Ein wackliger Test

`RoutineSetupTests.testSeveralFromOnboardingAndLeaving` schlug einmal in der ganzen Suite fehl und lief allein und beim zweiten Mal durch. Vermutlich teilen sich parallel laufende Tests einen Eintrag in den `UserDefaults`. Nicht behoben.

## Nicht von mir, nicht eingecheckt

Geänderte `project.pbxproj` (nur von Xcode neu sortiert, gleicher Inhalt plus Sprache „de“), `Localizable.xcstrings` (von Xcode gesammelte Texte), `UserInterfaceState.xcuserstate`, `xcschememanagement.plist`, `.Rhistory`. Angesehen, kein Schlüssel und keine persönlichen Daten gefunden, nicht verändert und nicht verworfen.
