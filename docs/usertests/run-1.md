# Simulierter Nutzertest, Lauf 1: Alltag

24.12.2026. Drei ausgedachte Personen, je ein Tag mit DONNA. Gefahren wurde der echte Chat-Weg (`InteractionOrchestrator`, wie `ChatView` ihn aufruft) mit einer Datenbank nur im Speicher, in `DONNA/DONNATests/PersonaTests.swift`. Bildschirme: iPhone-17-Pro-Simulator mit `-donna_demo YES`, normale und größte Schrift, dazu ein Mac-Bild mit `-donna_snapshot`.

**So ist der Test entstanden**
- Die Sätze der Personen standen fest, bevor ich Code zum Verstehen von Sätzen gelesen habe. Sie wurden danach nicht geändert. Nur die Reaktionen auf Fehler („Erholung“) sind später geschrieben, als Antwort auf den gesehenen Fehler.
- Gemini: Im Test hält eine Sperre jede Anfrage an Google auf. Ein Schritt, der das Modell gebraucht hätte, heißt hier „nicht getestet“. Echte Antworten gab es nur in einem eigenen Test: **8 Anfragen, 4 Sätze**.
- Chat-Schritte laufen auf der echten Uhr (24.12., 14:40–14:45 Uhr), denn `process()` hat keinen `now:`-Parameter. Morgenbriefing, Mitteilungen, Abendrückblick und Überblick sind mit `now:` auf andere Uhrzeiten gesetzt.
- Kennzeichen jeder Aussage: **BEOBACHTET** (Testausgabe oder Bildschirmfoto), **CODE** (nur gelesen), **MEINUNG** (mein Urteil in der Rolle der Person).
- Simulierte Nutzer ersetzen keine echten. Es gibt hier keine Zufriedenheitswerte, keine SUS-Werte und keine Prozentzahlen.

---

## 1. Die fünf wichtigsten Befunde

1. **Sabines Aufgabe geht verloren:** „irgendwann nächste woche steuer“ und sogar „aufgabe steuer nächste woche“ beantwortet DONNA mit dem Wochenüberblick. Eine Aufgabe wird nie angeboten. (R1-01, BEOBACHTET)
2. **Jonas' wichtigster Satz scheitert:** „hab do doch keine schicht, dafür fr 15-20“ findet die vorhandene Schicht nicht. Gemini antwortet: „Das kann ich nicht. Du kannst mir Termine, Aufgaben oder Routinen nennen.“ Kurze Wochentage wie „mi“, „do“, „fr“ liest das Gerät gar nicht. (R1-03, R1-04, BEOBACHTET)
3. **Frei formulierte Sätze kosten viel:** Jeder Satz brauchte heute etwa 20 Sekunden und 2 Anfragen, weil das Hauptmodell nach 15 s abbricht. Ohne eigenen API-Schlüssel versteht DONNA solche Sätze gar nicht, und den Schlüssel muss jede Person selbst bei Google holen. (R1-08 BEOBACHTET, R1-09 CODE)
4. **Zurücknehmen ist schwer:** Auf dem iPhone gibt es „Rückgängig“ nur 8 Sekunden lang im Hinweis unten. „doch nicht“ im Chat versteht DONNA nicht als Zurücknehmen. Das Verschieben von „Lernen“ auf morgen legt außerdem zwei gleiche Lernblöcke übereinander, ohne es zu sagen. (R1-06 BEOBACHTET+CODE, R1-05 BEOBACHTET)
5. **Thies' Beschwerde stimmt, am stärksten in den Editoren:** „Neue Routine“ zeigt rund 20 Entscheidungen, bevor man „Hinzufügen“ tippen kann, „Neuer Termin“ rund 19. Mit größter Schrift wird die Frage im Chat abgeschnitten, und das Eingabefeld verschwindet. (Tabelle in Abschnitt 4, R1-12, BEOBACHTET)

---

## 2. Die Personen

### Mira, 21, erstes Semester, hat nie einen Planer benutzt

**Ihr Tag.** Mira geht durch die fünf Einrichtungsseiten. Sie lässt die Vorgaben stehen und tippt „Lernen“ an. DONNA fragt: „Du möchtest dir regelmäßig Zeit nehmen für Lernen. Sollen wir kurz klären, wie oft und wann?“ Mira schreibt erst „hallo“: Das geht an Gemini (nicht getestet), und ohne Schlüssel käme laut Code „API-Schlüssel fehlt: Trag ihn in den Einstellungen unter „Gemini“ ein …“. Auf „was kannst du“ kommt eine klare, feste Antwort vom Gerät. Dann tippt sie „Ja, gern“. DONNA fragt: „Was möchtest du regelmäßig lernen?“ Sie: „ich will mehr lernen“. DONNA: „Wie oft möchtest du „Lernen“ einplanen?“ Sie antwortet unsicher „so 2 stunden am tag?“, und das Fragezeichen beendet das Gespräch über die Routine (R1-02). Ihre nächsten Antworten „nachmittags“ und „ja“ gehen ohne Zusammenhang an Gemini. Am Ende hat sie keine Routine.

Mit echtem Gemini wurde „morgen 10 uhr vorlesung mathe“ richtig verstanden: Karte „Termin „Vorlesung Mathe“ am Freitag, 25. Dezember von 10:00 bis 11:00 Uhr.“, ein Tipp, „Erledigt.“. Nicht getestet (Budget aufgebraucht): „ich muss noch das buch für ana bestellen“ und „was hab ich morgen“. Die zweite Frage geht laut Code an Gemini, das nur die nächsten 12 Stunden ohne Titel sieht (R1-07).

Derselbe Weg nur mit Knöpfen klappt: 6 Tipps plus „Bestätigen“, 5 Fragen nacheinander. Ergebnis: „Routine „Fürs Studium lernen“ täglich um 07:00 Uhr, 20 Minuten.“ Aber Mira wollte nachmittags und 2 Stunden. Die Knöpfe bieten nur „Morgens | Abends | Mal so, mal so | Feste Uhrzeit“ und höchstens „90 Minuten“, und der Knopftext wird zum Namen der Routine (R1-11).

- **Bester Moment:** Die Antwort auf „was kannst du“ und danach die Knöpfe, die sie Schritt für Schritt führen. (BEOBACHTET)
- **Schlimmster Moment:** Sie antwortet ehrlich mit einer Frage, und DONNA vergisst, worüber sie gerade sprachen. (BEOBACHTET)
- **Würde sie morgen wiederkommen?** Eher nicht ohne Hilfe. Nach 5 Minuten weiß sie, dass Knöpfe funktionieren und eigene Sätze oft nicht. Am nächsten Morgen sagt DONNA „Heute steht nichts Festes an.“, weil nichts gespeichert wurde. (MEINUNG)

### Jonas, 24, Student mit Café-Job und wechselnden Schichten

**Sein Tag.** Briefing um 8:45: „Guten Morgen. Heute: Lernen um 15:00, Gym um 17:00 und Schicht um 18:00. Dein geplantes Schlaffenster: 8,0 h. Soll ich dir helfen, mit einer Sache anzufangen?“ Sechs Mitteilungen sind für den Tag geplant (je Routine eine davor und ein „Wie war es für dich?“ danach, dazu Schicht und Abend). „hab do doch keine schicht, dafür fr 15-20“ scheitert mit echtem Gemini: „Das kann ich nicht.“ Jonas formuliert neu: „lösch die schicht heute“ → Karte „„Schicht“ am Donnerstag, 24. Dezember löschen?“ → bestätigt. „schicht fr 15-20“ geht wieder ans Modell, weil das Gerät „fr“ nicht liest (nicht getestet). „heute fußball statt gym“ und „fußball war geil 2h“ gehen ans Modell (nicht getestet). „verschieb das lernen auf morgen“ versteht das Gerät: „„Lernen“ nur diesmal auf Freitag, 25. Dezember, 15:00 Uhr legen?“. Nach der Bestätigung stehen am Freitag zwei „Lernen“ um 15:00 (R1-05). Er schreibt „doch nicht“: Das geht ans Modell und nimmt nichts zurück (R1-06). Abends sagt die Karte „Dein Abend“: „Heute ist noch nichts abgehakt.“

- **Bester Moment:** „lösch die schicht heute“, sofort eine klare Karte mit Tag und Datum. (BEOBACHTET)
- **Schlimmster Moment:** „Das kann ich nicht.“ auf genau den Satz, für den er die App hat. (BEOBACHTET)
- **Würde er morgen wiederkommen?** Vielleicht, wenn er lernt, wie DONNA es gern hätte. Aber sein Leben besteht aus Sätzen wie „do keine schicht, dafür fr“, und genau die scheitern. (MEINUNG)

### Sabine, 43, zwei Kinder, Teilzeit, 30 Sekunden und eine Hand frei

**Ihr Tag.** Das Briefing erscheint laut Code gar nicht, weil es ab Werk aus ist (R1-17). Im Test erzwungen sagt es: „Guten Morgen. Heute: Spazieren um 15:30. Dein geplantes Schlaffenster: 7,8 h. Soll ich dir helfen, mit einer Sache anzufangen?“. Mit echtem Gemini ergibt „zahnarzt mi 8.30 elternabend do 19uhr“ die Rückfrage „Welchen Termin möchtest du zuerst eintragen?“ mit den Knöpfen „Zahnarzt | Elternabend“ (R1-10). „geschenk für lea bis samstag“ wird richtig: „Aufgabe „Geschenk für Lea“, fällig am Samstag, 26. Dezember.“. Aber das Modell brauchte rund 20 Sekunden je Satz (R1-08). „irgendwann nächste woche steuer“ beantwortet DONNA mit „Deine nächsten sieben Tage: Routinen: 7× geplant (Spazieren).“ und legt nichts an (R1-01). Einzeln getippt gingen „zahnarzt mi 8:30“ und „elternabend donnerstag 19 uhr“ ans Modell (ohne Budget nicht getestet). „was steht heute an“ beantwortet das Gerät sofort, hängt aber wieder „Dein geplantes Schlaffenster: 7,8 h.“ an.

- **Bester Moment:** Die Aufgaben-Karte für das Geschenk, mit dem richtigen Samstag. (BEOBACHTET)
- **Schlimmster Moment:** Sie diktiert „steuer nächste woche“ und bekommt eine Liste vorgelesen statt einer Aufgabe. Sie merkt vielleicht nicht einmal, dass nichts gespeichert ist. (BEOBACHTET + MEINUNG)
- **Würde sie morgen wiederkommen?** Nur wenn es schneller wird. Zwei Sätze mit je 20 s Wartezeit und dann eine Rückfrage passen nicht in ihre 30 Sekunden. (MEINUNG)

---

## 3. Befunde

Schwere: 4 = blockiert oder verliert Daten, 3 = ernst, 2 = störend, 1 = kosmetisch. Die Prinzipien sind Nielsen (N1–N10) und ISO 9241-110.

| ID | Person | Situation | Problem | Prinzip | Beleg | Schwere | Kleinste Lösung |
|---|---|---|---|---|---|---|---|
| R1-01 | Sabine | „irgendwann nächste woche steuer“ | Wird als Wochenüberblick beantwortet, die Aufgabe wird nie angeboten; ebenso „aufgabe steuer nächste woche“ | N2 Passung zur realen Welt, ISO Aufgabenangemessenheit | BEOBACHTET, Test `testR1_01` | 4 | In `OverviewAnswers.detect` nur echte Fragen zählen (Fragewort oder „?“), Sätze mit Inhaltswörtern wie „aufgabe“, „steuer“ ausschließen |
| R1-02 | Mira | Einrichtung der Routine, Antwort „so 2 stunden am tag?“ | Ein Fragezeichen beendet das Gespräch (`WeeklyCheckIn.isUnrelated`), die Antwort geht ohne Zusammenhang ans Modell | N3 Kontrolle, ISO Fehlertoleranz | BEOBACHTET, Test `testR1_02` | 3 | „?“ während der Einrichtung nicht als Ausstieg werten, wenn `RoutineSetup.read` etwas erkennt |
| R1-03 | Jonas | „hab do doch keine schicht, dafür fr 15-20“ | `EntryTalk.mentionedEntry` findet die heutige „Schicht“ nicht; Gemini: „Das kann ich nicht.“ | N2, ISO Aufgabenangemessenheit | BEOBACHTET (echtes Gemini), Test `testR1_03` | 3 | Titel ohne Tageswort suchen, wenn es heute genau einen Eintrag mit dem Namen gibt; „keine X“ heißt löschen |
| R1-04 | Jonas, Sabine | „mi 8:30“, „do“, „fr 15-20“ | `DayWords` liest kurze Wochentage nicht, also entscheidet das Modell das Datum (CLAUDE.md: „Dates: the device decides“) | N2, N5 Fehler vermeiden | BEOBACHTET, Test `testR1_04` | 3 | „mo di mi do fr sa so“ als Wochentage, wenn eine Zahl oder Uhrzeit danebensteht |
| R1-05 | Jonas | „verschieb das lernen auf morgen“ | Morgen stehen zwei „Lernen“ um 15:00, die Karte sagt nichts | N1 Sichtbarkeit des Zustands, N5 | BEOBACHTET, Test `testR1_05` | 3 | Die Karte nennt es („Morgen steht Lernen schon um 15:00“) und bietet die nächste freie Zeit an, wie `proposalWarning` bei Terminen |
| R1-06 | Jonas | „doch nicht“ direkt nach einer Änderung | Geht ans Modell, das nichts zurücknehmen kann; „Rückgängig“ gibt es auf dem iPhone nur 8 s im Hinweis (Menü nur auf dem Mac, `DONNAApp.swift:116`) | N3 Kontrolle, ISO Fehlertoleranz | BEOBACHTET + CODE, Test `testR1_06` | 3 | „doch nicht“ / „rückgängig“ innerhalb von `correctionWindow` auf dem Gerät als `.undo` ausführen |
| R1-07 | Mira | „was hab ich morgen“ | Geht an Gemini, das nur die nächsten 12 Stunden ohne Titel sieht; eine richtige Antwort ist kaum möglich | N2, ISO Aufgabenangemessenheit | CODE + Test `testR1_07` (Modellantwort nicht getestet) | 3 | `OverviewAnswers` um „morgen“ ergänzen; `DayOverview.sentence` kann jeden Tag |
| R1-08 | alle | Jeder frei formulierte Satz | `gemini-3.6-flash` brach heute jedes Mal nach 15 s ab, dann antwortete das kleine Modell: rund 20 s und 2 Anfragen je Satz (8 Anfragen für 4 Sätze) | N1, ISO Steuerbarkeit | BEOBACHTET (eine Messung am 24.12., Last bei Google möglich) | 3 | Erst messen: Wenn das große Modell öfter abbricht, das kleine zuerst nehmen (`ModelChoice.chat`) und die Wartezeit sichtbar machen |
| R1-09 | Mira | Erster Start | Ohne eigenen Google-API-Schlüssel scheitert fast jeder eigene Satz; der Weg führt über aistudio.google.com und die Einstellungen | N10 Hilfe, ISO Erlernbarkeit | CODE (`PrivacyStep`, `missingAPIKey`) | 3 (für alle außer Thies 4) | Bewusste Entscheidung für die Alpha? Wenn ja, in der Einrichtung klar sagen, was ohne Schlüssel geht (Knöpfe, Überblick, „lösch …“) |
| R1-10 | Sabine | Zwei Termine in einer Nachricht | „Welchen Termin möchtest du zuerst eintragen?“, statt beide als Karten anzubieten | N7 Effizienz | BEOBACHTET (echtes Gemini) | 2 | Zwei Karten nacheinander oder `createEvents`, eine Bestätigung |
| R1-11 | Mira | Routine mit Knöpfen | Kein „Nachmittags“, keine Länge über 90 min, der Knopftext wird zum Namen („Fürs Studium lernen“) | N2, N4 Konsistenz | BEOBACHTET | 2 | „Nachmittags“ ergänzen, „2 Stunden“ anbieten, Name „Lernen“ behalten und den Knopf als Art speichern |
| R1-12 | alle | Größte Schrift (iPhone) | Chat: Frage „Wann passt…“ auf eine Zeile gekürzt, Eingabefeld verdeckt; Termin-Editor: „Ta / g“; Tagesansicht: Zeiten „1…“; Aufgabenliste: Kreis überdeckt Text | WCAG 1.4.4 / 1.4.10, HIG Dynamic Type | BEOBACHTET (Bilder `L1`, `L2`) | 3 | `lineLimit(1)` auf Karten entfernen, Labels über die Steuerung stellen ab `.accessibility1`, Zeitspalte mit fester Mindestbreite |
| R1-13 | alle | Auswahl-Chips in allen Editoren | Etwa 36 pt hoch (subheadline + 2×8 pt), unter 44 pt | HIG, WCAG 2.5.8 | CODE (`ChoiceChip`), im Bild etwa 34 pt | 2 | `.frame(minHeight: 44)` |
| R1-14 | Jonas, Sabine | Karte „Dein Abend“ | „Heute ist noch nichts abgehakt.“ und „Noch offen: „Wasser trinken“ (1 von 3)“; CLAUDE.md: „never write x von y about routines“ | Selbstbestimmungstheorie: Kompetenz; V2-S11 | BEOBACHTET (Bild `14-recap`) | 2 | Ohne Zähler; statt „noch nichts“: „Magst du kurz auf heute schauen?“ |
| R1-15 | Jonas, Sabine | Überblick am Abend | Um 21:30: „… Soll ich dir helfen, mit einer Sache anzufangen?“ bzw. „Was möchtest du heute planen?“ | N2 | BEOBACHTET | 1 | Ab dem Abend auf morgen blicken (wie die Mitteilung um 20:30) |
| R1-16 | alle | Morgenbriefing und Überblick | Vier Sätze, darunter jeden Tag „Dein geplantes Schlaffenster: 8,0 h.“; V2-S11 sagt höchstens zwei Sätze | N8 minimalistisch | BEOBACHTET; der Inhalt ist laut Spezifikation V2-S2 **gewollt** | 1 | Kein Fehler. Vorschlag: Schlafzeile nur, wenn das Fenster kürzer als üblich ist |
| R1-17 | Sabine, Mira | Morgenbriefing | Ab Werk aus (`briefingEnabled = false`), der Abendrückblick ist an; die Spezifikation nennt „default: 8:00 Uhr“ | N1, ISO Erwartungskonformität | CODE | 2 | Klären, ob gewollt; sonst an, zur Aufstehzeit (`BriefingTime`) |
| R1-18 | alle | Wochenansicht, Routine-Details | Verpasste Tage stehen als ⊖ bzw. Liste „Ausgelassen, Ausgelassen, …“, wie ein Protokoll des Scheiterns | Selbstbestimmungstheorie: Kompetenz | BEOBACHTET (Bilder `03`, `19`), Bewertung MEINUNG | 2 | Vergangene offene Tage leer lassen, nur Erledigtes zeigen (wie beim Himmel) |
| R1-19 | alle | Oben in Chat und Routinen | Bis zu drei Karten stapeln sich (Fund, „Uhrzeit offen“, „Dein Abend“); bei großer Schrift füllt die Fund-Karte den ganzen Bildschirm | N8, eine klare Hauptaktion | BEOBACHTET | 2 | Höchstens eine Karte oben; der Fund lebt nur im Himmel bzw. als Punkt am Tab |
| R1-20 | alle | Schnellantworten im Chat | „Was steht diese Woche an?“ am rechten Rand abgeschnitten | N8 | BEOBACHTET (Bild `01`) | 1 | Horizontal scrollbar machen oder kürzer: „Diese Woche?“ |
| R1-21 | Jonas | Hinweis nach dem Verschieben eines einzelnen Tags | Rückgängig heißt „Routine geändert“, obwohl nur ein Tag verschoben wurde | N1 | BEOBACHTET | 1 | Eigenes `undoLabel` für `rescheduleOccurrence`: „Lernen verschoben“ |
| R1-22 | (Projekt) | Testläufe | Der Test-Host liest den echten Schlüssel aus dem Schlüsselbund, und nichts in `TestEnvironment` sperrt das Netz. Ein Test, der zufällig ans Modell geht, verbraucht echtes Kontingent | Sorgfalt mit Thies' Kontingent | CODE; `PersonaNetworkGuard` zeigt einen Weg | 2 | In `GeminiModel.answer` bei `TestEnvironment.isRunningTests` ohne Eval-Flag sofort werfen |
| R1-23 | Jonas | Mitteilungen | 6 am Tag bei 2 Routinen und 1 Schicht, je Routine 2 (davor + „Wie war es?“) | N8; ob es nervt, kann nur ein echter Mensch sagen | BEOBACHTET (Zahl), MEINUNG (Last) | 2 | Für Routinen nur eine der beiden Mitteilungen |

Tests mit `XCTExpectFailure` und Befund-ID: R1-01 bis R1-07.

---

## 4. Auswahl-Last je Bildschirm

Gezählt im Bildschirmfoto (iPhone, Demo-Daten, normale Schrift): sichtbare Steuerungen und Entscheidungen, bevor die Hauptaktion möglich ist. Die Tab-Leiste (5) ist nicht mitgezählt.

| Bildschirm | Steuerungen | Entscheidungen vor der Hauptaktion | Nötig ist nur | Rest |
|---|---|---|---|---|
| Neue Routine | ≈ 20 (Name, Art 3, Wann 4, Zeitart 3, Um, „Weitere Uhrzeit“, Dauer ±, Bereich ≥4, …) | Name + bis zu 6 Gruppen mit Vorgabe | Name, wie oft, Uhrzeit | Art und Bereich: DONNA kann sie aus dem Namen schließen; „Weitere Uhrzeit“: verstecken |
| Neuer Termin | ≈ 19 (Titel, Tag, Ganztägig, Von, Bis, Ort, Wiederholen 4, Vorbereitung 4, Fester Termin, Notizen, 2 Knöpfe) | Titel, Tag, Von | Titel, Tag, Uhrzeit | Wiederholen, Vorbereitung, Fester Termin, Ort: unter „Mehr“; Vorbereitung lieber DONNA im Chat anbieten lassen |
| Neue Aufgabe | ≈ 14 (Titel, Wann 5, Priorität 4, Wartet auf, Notizen, 2 Knöpfe) | Titel | Titel, Wann | Priorität und „Wartet auf“: unter „Mehr“ |
| Einrichtung (5 Seiten) | ≈ 13 + Weiter/Zurück | Keine Pflicht, aber 5 Seiten | Schlafzeit, Bereiche | „Produktive Zeit“ und „Kalender“ als Vorgabe oder später im Chat |
| Chat (Demo) | ≈ 9 (Fund-Karte, 3 Knöpfe „Uhrzeit offen“, 2 Schnellantworten, Feld, Mikrofon, Senden) | 0, aber zwei Karten konkurrieren mit dem Feld | Feld | Fund-Karte nicht im Chat |
| Routinen (mit Abend) | ≈ 18 (Mond, +, Fund-Karte, Abendkarte mit 3, je Zeile Kreis + „…“) | 0 | Kreis zum Abhaken | Fund-Karte weg; „…“ reicht als Wischen/langes Drücken |
| Einstellungen | lang, nicht vollständig gezählt | – | – | Lauf 3 |

**Einfachere Fassung der drei schlimmsten Bildschirme**

1. **Neue Routine:** Name → „Wie oft?“ (Täglich · Bestimmte Tage · Jeden 2. Tag) → „Wann?“ (Uhrzeit · Am Vortag fragen) → Hinzufügen. Art, Bereich, Dauer und weitere Uhrzeiten kommen unter „Mehr“ oder werden aus dem Namen geschlossen („Kreatin“ = Muss sein). Von etwa 20 auf etwa 8 Steuerungen.
2. **Neuer Termin:** Titel, Tag, Von–Bis, Hinzufügen. Ein einziger Knopf „Mehr“ klappt Ort, Wiederholen, Vorbereitung, Fest und Notizen auf. Die Überschneidungswarnung bleibt sichtbar, denn sie ist gut. Von etwa 19 auf etwa 7.
3. **Oberer Bereich in Chat und Routinen:** höchstens eine Karte, und zwar die, die eine Antwort braucht („Uhrzeit offen“ oder „Dein Abend“). Der Fund erscheint nur als Punkt am Himmel.

**Aufwand (Schritte):**

| Vorgang | Per Chat | Von Hand | Beleg |
|---|---|---|---|
| Termin anlegen | 1 Satz + 1 Tipp (heute rund 20 s Wartezeit) | +, Titel, Tag, Von, Bis, Hinzufügen ≈ 6 | BEOBACHTET / CODE |
| Verschieben | 1 Satz + 1 Tipp, auf dem Gerät („verschieb das lernen auf morgen“) | Eintrag öffnen, Zeit ändern, Speichern ≈ 4 | BEOBACHTET |
| Löschen | 1 Satz + 1 Tipp („lösch die schicht heute“) | öffnen, Löschen, bestätigen ≈ 3 | BEOBACHTET |
| Erledigen | – | 1 Tipp auf den Kreis | BEOBACHTET |
| Rückgängig | geht nicht („doch nicht“) | 1 Tipp, aber nur 8 s lang (iPhone) | BEOBACHTET + CODE |
| Routine einrichten | Knöpfe: 6 Tipps + Bestätigen, 5 Fragen | Editor ≈ 8–20 Steuerungen | BEOBACHTET |

---

## 5. Sekretärinnen-Prüfung (0–2 Punkte)

| Kriterium | Punkte | Beleg (wörtlich) |
|---|---|---|
| Versteht beim ersten Mal | 1 | Gut: „Termin „Vorlesung Mathe“ am Freitag, 25. Dezember von 10:00 bis 11:00 Uhr.“ Schlecht: „Das kann ich nicht. Du kannst mir Termine, Aufgaben oder Routinen nennen.“ und „Deine nächsten sieben Tage: …“ auf „irgendwann nächste woche steuer“ |
| Fragt höchstens eine nötige Frage | 1 | Unnötig: „Welchen Termin möchtest du zuerst eintragen?“ Fünf Fragen in Folge beim Einrichten: „Was möchtest du regelmäßig lernen?“ … „Wie lange dauert „Fürs Studium lernen“ ungefähr?“ |
| Denkt voraus | 1 | Gut: „Überschneidet sich mit „Schicht im Café“ (15:00–17:00).“ im Editor. Fehlt: zwei „Lernen“ um 15:00 nach dem Verschieben, kein Wort dazu |
| Schlägt Konkretes vor | 2 | „Wann passt dir „Yoga“ heute?“ mit „Um 18:00 · Andere Uhrzeit · Heute nicht“; „„Lernen“ nur diesmal auf Freitag, 25. Dezember, 15:00 Uhr legen?“ |
| Erinnert sich an Gesagtes | – | Nicht getestet. Gegenbeispiel aus dem Verlauf: Nach „so 2 stunden am tag?“ ist das Thema Lernen vergessen |
| Richtiger Ton (V2-S11) | 1 | Ruhig, ohne Ausrufezeichen: „Um 15:00 – wenn es heute passt.“ Aber: „Heute ist noch nichts abgehakt.“, „(1 von 3)“ und vier Sätze im Briefing |
| Handelt nur nach Zustimmung | 2 | Jede Änderung ging über eine Karte: „„Schicht“ am Donnerstag, 24. Dezember löschen?“ → erst nach „Bestätigen“ gelöscht |

**Das funktioniert gut und sollte so bleiben**
- Karten-Texte entstehen aus den Daten, nie aus dem Text des Modells. Dadurch stimmte der Wochentag immer. (BEOBACHTET)
- Löschen und Verschieben mit Namen auf dem Gerät: schnell, kein Kontingent, klare Karte. (BEOBACHTET)
- Die Einrichtung einer Routine mit Knöpfen führt zuverlässig ans Ziel. (BEOBACHTET)
- Die Überschneidungswarnung im Termin-Editor. (BEOBACHTET)
- Kontrast: Alle Textfarben im Thema Bernstein erreichen mindestens 4,5:1 (Haupttext 18,6:1 auf dem Hintergrund, schwächster Text 4,7:1 und Rot 4,5:1 auf der erhöhten Fläche, Text auf Akzent 8,6:1). Die Abhak-Kreise sind 44 pt groß. Priorität wird über die Überschrift genannt, nicht nur über die Farbe. (CODE, nachgerechnet)
- Die Mitteilungen sind ruhig formuliert („wenn es heute passt“), „Irgendwann – Ohne Datum – kein Druck.“ und die Beispielsätze im leeren Chat. (BEOBACHTET)
- „was kannst du“ bekommt eine feste, richtige Antwort statt einer geratenen. (BEOBACHTET)

---

## 6. Nicht getestet, und warum

- **Gemini-Antworten für:** Miras „hallo“, „nachmittags“, „ja“, „ich muss noch das buch für ana bestellen“, „was hab ich morgen“, „ok danke“; Jonas' „schicht sa 8-14“, „zwischen den schichten lernen“, „heute fußball statt gym“, „fußball war geil 2h“, „doch nicht“, „schicht fr 15-20“; Sabines Einzelsätze „zahnarzt mi 8:30“ und „elternabend donnerstag 19 uhr“. Grund: Das Limit von 8 Anfragen war nach 4 Sätzen erreicht, weil jeder Satz 2 Anfragen brauchte.
- **Chat zu anderen Tageszeiten:** `process()` nutzt die echte Uhr. Alle Chat-Schritte liefen am 24.12. zwischen 14:40 und 14:45 Uhr.
- **Der fehlende API-Schlüssel im Chat:** Der Schlüssel auf diesem Mac wurde nicht angefasst. Die Meldung ist aus dem Code abgelesen.
- **Einrichtung per Antippen:** nachgestellt mit dem, was `OnboardingView.finish()` speichert, nicht durchgeklickt (keine Bildschirmsteuerung).
- **Mitteilungen wirklich zugestellt**, VoiceOver im Gebrauch, Haptik, Spracheingabe, Siri: nur auf einem echten Gerät prüfbar. Thies' iPhone wurde nicht benutzt.
- **Erinnern über mehrere Tage**, Wochenrückblick und Check-in: gehören zu Lauf 3.
- **Feiertage:** DONNA kennt keine Feiertage. Dass Jonas am 1. Weihnachtstag eine Schicht hat, wurde nicht bewertet.

**Das kann nur ein echter Mensch beantworten**
- Motivieren die Funde und der Himmel, oder lenken sie ab?
- Sind sechs Mitteilungen am Tag hilfreich oder zu viel?
- Versteht man „Aufbauen · Muss sein · Wenn fällig“ ohne Erklärung?
- Würde Sabine diktieren, tippen oder lieber den Editor nehmen?
- Fühlt sich „Heute ist noch nichts abgehakt.“ wie ein Vorwurf an?

---

## Anhang: So wird der Test wiederholt

```bash
cd ~/Developer/DONNAv1/DONNA
# ohne Modell (Standard): jede Anfrage an Google wird gestoppt
TEST_RUNNER_PERSONA_LOG=/tmp/persona.log xcodebuild test -scheme DONNA -destination 'platform=macOS' -only-testing:DONNATests/PersonaTests
# mit echtem Gemini, höchstens 8 Anfragen
TEST_RUNNER_PERSONA_REAL=1 TEST_RUNNER_PERSONA_LOG=/tmp/persona.log xcodebuild test -scheme DONNA -destination 'platform=macOS' -only-testing:DONNATests/PersonaTests/testRealModelSentences
```
Bildschirmfotos (nicht im Repo): `simctl launch … -donna_demo YES -donna_onboarding_completed YES -donna_tab <tab> [-donna_sheet …]`, große Schrift mit `xcrun simctl ui <gerät> content_size accessibility-extra-extra-extra-large`. Ohne `-donna_onboarding_completed YES` zeigt ein frischer Simulator nur die Einrichtung.
