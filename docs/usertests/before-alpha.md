# Vor der Alpha: was aus Lauf 3 geworden ist

Stand 25.12.2026. Alles, was hier steht, wurde auf dem Mac und im iPhone-Simulator geprüft, nicht auf einem echten Telefon. Echtes Gemini nur in der kurzen Prüfung am Ende (8 Anfragen).

## So wurde geprüft

- **Tests:** 535 automatische Tests, 526 grün, 0 rot, 9 übersprungen (echte Gemini-Prüfungen). Für jede Sprach-Änderung gibt es den Satz aus dem Lauf, 3 neue Formulierungen und 3 Sätze, die **nicht** erkannt werden dürfen.
- **Vier Wochen Hanna und Ben** (`PersonaRun3Tests`): dieselben Pläne und Sätze wie in Lauf 3, nichts am Drehbuch geändert.
  - Einzige Änderung: Der Testaufbau öffnet die App jetzt so wie die echte App (`ReturnFlow.noteOpening`). Vorher fehlte das, darum konnte Bens Rückkehr im Test gar nicht auftauchen.
- **Alle Sätze aus Lauf 1 bis 3** liefen zweimal:
  - einmal auf dem Stand vor diesen Änderungen (Commit `ac83f60`),
  - einmal auf dem neuen Stand.
  - Jede Antwort wurde verglichen (siehe „Schlechter geworden“).
- **Bilder:** iPhone-Simulator, normale und größte Schrift, mit Beispieldaten.

## Die Funde

| Fund | Was war | Stand | Wie geprüft |
|---|---|---|---|
| R3-01 | Hinweis zählt verpasste Tage („an 18 Tagen offen“), jeden Tag neu | **behoben**: „„Lesen“ ist noch offen. Was soll damit passieren?“, höchstens einmal pro Woche | Test, Lauf: 8 → 0 |
| R3-02 | „dienstag nächste woche“ wurde morgen, „Nächste Woche“ im Titel | **behoben** | Test, Lauf: jetzt „Zahnarzt“ am 12.1. |
| R3-03 | „lösch das laufen heute“ löschte die ganze Routine | **behoben**: „„Laufen“ heute auslassen? Die Routine selbst bleibt.“ | Test, Lauf |
| R3-04 | „lernen heute auf 15 uhr schieben“ wurde „Lernen Schieben“ | **behoben**: „„Lernen“ nur diesmal auf Mittwoch, 15:00 Uhr legen?“ | Test, Lauf |
| R3-05 | Um 13 Uhr „Guten Morgen“ und ein vergangener Termin zuerst | **behoben**: Gruß nach Uhrzeit, „Heute noch: …“ | Test, Lauf |
| R3-06 | Nach der Pause vier Dinge auf einmal, kein kleinerer Plan | **behoben**: eine Nachricht „Schön, dass du da bist. Was soll diese Woche bleiben?“ mit Knöpfen, der Rest pausiert nach einer Karte | Test, Lauf Ben Tag 21 |
| R3-07 | Erinnerung legte „Steuer“ neben „Steuerunterlagen sortieren“ an | **behoben**: „„Steuerunterlagen sortieren“ steht schon für morgen um 18:00 Uhr drin.“ | Test, Lauf |
| R3-08 | Bei Stille 7 bis 13 Mitteilungen am Tag | **behoben**: Routinen, Nachfragen und Abende nur 2 Tage im Voraus geplant, danach Morgen, „Muss sein“, Termine und Aufgaben (siehe unten) | Lauf Ben Tag 13–20: 1–3 am Tag statt 7–13 |
| R3-09 | „Arbeit – Beginnt um 09:00“ an jedem Arbeitstag | **behoben**: keine Erinnerung an Serien zur immer gleichen Zeit | Lauf Hanna: Termin-Erinnerungen 26 → 6 |
| R2-16 | zu viele Mitteilungen | **besser**, siehe Zahlen unten | Lauf |
| R3-10 | „Soll ich dir helfen …“ und „Im Kalender wartet ein Hinweis.“ fast täglich | **behoben** | Lauf: 35 → 0 und 33 → 0 |
| R3-11 | Arbeit zählt als „rund 10 Stunden verplant“ | **behoben** | Test |
| R3-12 | „darf es etwas mehr sein?“ am kranken Sonntag | **behoben** | Test |
| R3-13 | Abendmitteilung zählt „4 Routinen sind noch offen“ | **behoben**: nennt das Nächste („„Lesen“ um 22:00 steht noch an.“) | Lauf: 13 → 0 |
| R3-14 | Nachtnotiz fest ab 22 Uhr | **behoben**: ab eine Stunde vor der eigenen Schlafenszeit | Test |
| R3-15 | nach dem Erholungstag sofort „auf morgen legen?“ | **behoben**: „Heute ist alles freiwillig, feste Termine bleiben.“ | Test |
| R3-16 | Wochenrückblick ohne Knopf, „wochenrückblick“ ging ans Modell | **behoben**: Knöpfe „Ja, kurz“ / „Ein andermal“, beide Sätze auf dem Gerät | Test, Lauf |
| R3-17 | „was hab ich verpasst?“ falsch beantwortet | **behoben**: auf dem Gerät, nennt Offenes und einen Vorschlag | Test, Lauf 2 und 3 |
| R3-18 | „sorry ich war total weg“ ging ans Modell | **behoben**: feste warme Antwort auf dem Gerät | Test, Lauf |
| R3-19 | Einrichtung, größte Schrift: „Schla-fen ab“ | **behoben**: Uhrzeit rutscht unter das Wort | Bild |
| R3-20 | Kalender wächst nicht mit der Schrift | **behoben** für Tag/Woche/Monat, Stunden, Monatsraster. Die Tab-Leiste ist vom System | Bild |
| R3-21 | Mikrofon, Senden, Schließen, Wochentage unter 44 pt | **behoben**: Trefferfläche 44 pt, Bild bleibt klein. Auch „Ort löschen“ und die Chip-Kreuze | Code |
| R3-22 | Grau 3 in Ozean 4,4 : 1 | **behoben**: eine Stufe heller, jetzt mindestens 4,8 : 1 in jedem Thema | Test rechnet alle Themen |
| R3-23 | leere Sterne wirken wie eine Note | **behoben**: nur gefüllte Sterne, keine Zahl | Code, Test |
| R3-24 | drei Wege für den Tag einer Aufgabe | **behoben**: Datum erst nach „Anderer Tag“, Schalter weg. Alte Aufgaben mit eigenem Zeitraum behalten ihn | Test, Bild |
| R3-25 | Routinen doppelt unter „Heute“ und „Alle Routinen“ | **behoben**: „Alle Routinen“ eingeklappt | Bild |
| R3-26 | verschiedene Wörter für dasselbe | **behoben**: „Darf mal ausfallen“, „Nicht eingetragen“, Tab heißt überall „Einstellungen“ | Test |
| R3-27 | etwa 37 Steuerungen in den Einstellungen, Seite „Speicher“ | **behoben**: fünf Gruppen + Gemini-Schlüssel, „Speicher“ weg | Bild |
| neu | Nach einer Zeitüberschreitung war der Satz weg | **behoben**: Knopf „Nochmal versuchen“ schickt denselben Satz noch einmal | Test |

**Offen:**
- Die Routine-Erinnerung zur immer gleichen Zeit („Um 22:00 – wenn es heute passt.“ 25-mal bei Hanna). In Lauf 3 war das nur eine Meinung, kein Fund. Für die Alpha absichtlich gelassen. Wer sie nicht will, stellt die Routine auf „Am Vortag fragen“ um.
- Lange Wörter im Ganztags-Streifen des Kalenders trennen bei größter Schrift („Geburts-tag“). Klein, aber sichtbar.
- Echtes Gemini: nur kurz geprüft, siehe „Kurze Prüfung mit echtem Gemini“. „ich brauch einen tag pause“ ist nicht getestet (503), die Änderung am Prompt auch nicht.

## Zahlen vorher und nachher (vier Wochen, gleiche Sätze)

| | vorher | nachher |
|---|---|---|
| Mitteilungen Hanna: Median / höchstens / Summe | 6 / 9 / 159 | 5 / 7 / 139 |
| Mitteilungen Ben: Median / höchstens / Summe | 7,5 / 13 / 209 | 5 / 11 / 145 |
| Ben in der stillen Woche (Tag 13–20) | 7–13 am Tag | 1–3 am Tag |
| Nachfragen „Wie lief es?“ bei Ben | 33 | 7 |
| Tage mit „Muss sein“-Erinnerung: Hanna / Ben | 28 / 23 | 28 / 28 |
| „Soll ich dir helfen …“ im Briefing | 35 | 0 |
| „Im Kalender wartet ein Hinweis.“ | 33 | 0 |
| Hinweise mit gezählten Tagen | 8 | 0 |
| Abend zählt offene Routinen | 13 | 0 |
| Fehlermeldungen statt Antwort (ohne Gemini) | 44 | 26 |

**Bens Rückkehr an Tag 21, in dieser Reihenfolge:**

| | vorher | nachher |
|---|---|---|
| Beim Öffnen | Briefing mit „Guten Morgen“ um 13 Uhr, Hinweis „„Gym“ ist an 4 Tagen offen geblieben“, Frage „Wie lief Meditieren?“, Karte Vitamine | **eine** Nachricht „Schön, dass du da bist. Was soll diese Woche bleiben?“ mit Routinen als Knöpfen, dazu die Karte Vitamine |
| „sorry ich war total weg …“ | Fehlermeldung | „Schön, dass du wieder da bist. Nichts ist verloren …“ |
| „ich weiß nicht wo ich anfangen soll“ | Fehlermeldung | „Das ist völlig in Ordnung. Wir machen es klein.“ |
| „können wir das kleiner machen?“ | Fehlermeldung | „Gern, machen wir es kleiner.“ |
| „nur noch gym und vitamine“ | Fehlermeldung | Karte: Gym und Vitamine bleiben, vier andere pausieren, nichts wird gelöscht → Bestätigen |
| „was steht heute an“ | „4 Einträge, zuerst Vorlesung um 10:00 …“ (lag schon zurück) | „Heute noch: Gym um 17:00.“ |

## Schlechter geworden und wieder behoben

Beim Vergleich aller Sätze aus Lauf 1 bis 3 fielen drei Dinge auf. Alle drei sind behoben und mit Tests abgesichert:

1. **Wochenrückblick blieb tagelang offen.** Schritt 5 hat „wochenrückblick“ auf das Gerät geholt. Danach hat der Rückblick Sätze von späteren Tagen geschluckt:
   - Ben, zwei Tage später: „heute nichts geschafft“ wurde als „Geholfen hat …“ gemerkt.
   - Hanna: „bin krank, liege flach“ bekam „Was davon würde es leichter machen?“.
   - Jetzt: Nach 6 Stunden ohne Antwort ist der Rückblick vorbei. Wer gerade krank ist („bin krank“, „ich werd krank“, „liege flach“), verlässt ihn sofort. „ich war krank“ bleibt eine Antwort.
2. **„ist das zu viel?“** (Lena fragt nach ihrem Plan) bekam die Rückkehr-Antwort „Wir machen es klein. Was soll diese Woche bleiben?“. Jetzt: Fragen, die mit „ist / wäre / sind …“ beginnen, lösen das nicht mehr aus.
3. **Bens drei Sätze nach der Rückkehr** wiederholten jedes Mal die ganze Frage. Jetzt: nur noch der warme Satz und „Tipp an, was bleiben soll. Sonst „Fertig“.“ Was schon angetippt ist, bleibt angetippt.

Sonst nichts schlechter. Anders, aber nicht schlechter: Lenas Samstag hatte vorher drei sich überlappende Lernblöcke, jetzt zwei.

## Auswahl pro Bildschirm (sichtbare Steuerungen, Beispieldaten, normale Schrift)

| Bildschirm | vorher | nachher | Was weg ist |
|---|---|---|---|
| Einstellungen | ≈ 37 | ≈ 21 | „Speicher“, Countdown-Schalter (nur noch sichtbar, wenn er aus ist), die vier Hinweis-Schalter und „Eigene Sportarten“ (jetzt unter „Was DONNA weiß“) |
| Routinen | ≈ 18 | ≈ 12 | „Alle Routinen“ eingeklappt |
| Neue Routine (täglich, zu) | 12 | 10 | „Mo–Fr“ (= „Bestimmte Tage“ mit Mo–Fr angehakt), „Ohne Uhrzeit“ |
| Routine bearbeiten (offen) | ≈ 25 | ≈ 23 | dieselben zwei |
| Aufgabe bearbeiten (offen) | ≈ 18 | ≈ 16 | Datumsfeld nur nach „Anderer Tag“, Schalter „Irgendwann bis dahin“ |

Keine Art von Routine ist verloren gegangen:
- Eine Routine „Mo–Fr“ wird weiter als Mo–Fr gespeichert.
- Wer schon „Ohne Uhrzeit“ hat, sieht die Wahl weiter.
- „Muss sein“ und „Wenn fällig“ können weiter ohne Uhrzeit sein.

Gespeicherte Aufbewahrungsfristen gelten weiter (Standard 6 und 3 Monate). Es wird nichts früher gelöscht.

## Letzter Schritt: was man eingetragen hat, kommt immer

**Fehler:** Erinnerungen an Aufgaben wurden mit den Routine-Erinnerungen nach 2 Tagen abgeschnitten. Eine Aufgabe mit Uhrzeit in 6 Tagen wurde nie angekündigt, wenn DONNA zu blieb. Aufgaben ohne Uhrzeit und Geburtstage standen bei eingeschaltetem Morgen nur in der Morgenmitteilung, und die endet nach 5 Tagen. Erst mit Tests nachgestellt (10 von 12 rot), dann behoben.

Jetzt:
- Aufgaben mit Uhrzeit: 30 Minuten vorher, so weit voraus wie Termine (30 Tage).
- Aufgaben mit Datum ohne Uhrzeit und Geburtstage: in den ersten 5 Tagen nennt sie die Morgenmitteilung. Danach, und wenn der Morgen aus ist, kommt um 9:00 eine eigene Mitteilung. Wer erst nach 9 aufsteht, bekommt sie zur Aufstehzeit, nie in der Schlafzeit. Nie zweimal am selben Tag.
- Aufgabe mit Zeitraum („bis Freitag“): einmal, am letzten Tag.
- Reihenfolge, wenn mehr als 63 anstehen (siehe „„Muss sein“ drängt nichts mehr weg“ unten):
  1. „Muss sein“ pünktlich für 7 Tage,
  2. Aufgaben, Termine und Geburtstage dieser 7 Tage,
  3. Morgen, Routinen und Abende der nächsten 2 Tage, „Muss sein“-Wiederholungen der nächsten 24 Stunden,
  4. „Muss sein“ pünktlich bis Tag 14, dann bis Tag 21, solange bis zu 10 Plätze für spätere Aufgaben und Termine frei bleiben,
  5. der Rest nach Datum.

  Eine Morgenmitteilung, die eine Aufgabe oder einen Geburtstag nennt, zählt wie die Aufgabe selbst.
- Routine-Erinnerungen, Nachfragen und Abende enden weiter nach 2 Tagen.
- „Öffne DONNA, damit die Erinnerungen weitergehen.“ steht genau einmal, am letzten geplanten „Muss sein“. Ohne „Muss sein“ steht es an der letzten Aufgabe oder dem letzten Termin, wenn etwas nicht mehr hineinpasste.

**Korrigiert (siehe unten):** Früher füllten drei „Muss sein“ zu drei verschiedenen Zeiten 3 Wochen lang alle 63 Plätze. Termine, Aufgaben, Morgen und Routinen bekamen dann keinen, auch wenn DONNA jeden Tag geöffnet wurde. Das war ein Fehler und ist behoben.

**Tests** (`AskedRemindersTests`): Aufgabe in 3, 6 und 20 Tagen, ohne die App zu öffnen. Aufgabe mit Zeitraum. Geburtstag in 10 Tagen, Morgen an und aus. Geburtstag in 2 Tagen nur im Morgen. Nie zweimal am Tag (30 Aufgaben, zwei Geburtstage). Aufstehen um 10. Drei „Muss sein“ am Tag mit 40 Terminen und 10 Aufgaben, einmal zu drei Zeiten, einmal zu einer. Monatswechsel. Zeitumstellung (28.3.2027).

**Vier Wochen Hanna und Ben, noch einmal:** gleiche Zahlen.

| | vorher | nachher |
|---|---|---|
| Hanna: Median / höchstens / Summe | 5 / 7 / 139 | 5 / 7 / 139 |
| Ben: Median / höchstens / Summe | 5 / 11 / 145 | 5 / 11 / 145 |
| Ben in der stillen Woche (Tag 13–20) | 1–3 am Tag | 1–3 am Tag |

## Kurze Prüfung mit echtem Gemini

8 echte Anfragen, Wiederholungen mitgezählt, mindestens 20 Sekunden Abstand, nur ausgedachte Daten (`AlphaGeminiCheckTests`). Vorher ohne Netz geprüft, welche Sätze überhaupt ans Modell gehen. Tageslimit nicht erreicht.

| Satz | Modell | Sekunden | Antwort | Urteil |
|---|---|---|---|---|
| „morgen 10 uhr zahnarzt, bis freitag muss die hausarbeit fertig sein, am wochenende will ich wieder laufen gehen und erinner mich dass ich milch kaufen muss“ | gemini-3.6-flash: nach 15 s keine Antwort, dann gemini-3.5-flash-lite | 21,2 | „Das sind mehrere Wünsche auf einmal. Bitte nenne mir jeweils nur eine Sache, damit ich sie eintragen kann.“ | ehrlich, aber mühsam. Bekannt seit Lauf 2 (R2-08), nicht geändert |
| „bin krank, heute geht nichts“ | gemini-3.5-flash-lite | 6,0 | Karte „Ich reduziere heute.“, Erholungstag | richtig |
| „ich brauch einen tag pause“ | flash-lite: nach 15 s keine Antwort, dann 3.6-flash: 503 | 60,8 | „DONNA ist vorübergehend nicht verfügbar …“ mit „Nochmal versuchen“ | **nicht getestet** (Überlastung) |
| „nächste woche hab ich drei klausuren: mathe am dienstag, bio am donnerstag und englisch am freitag. kannst du mir die woche davor so planen dass ich genug lerne?“ | flash-lite (200), Nachfrage an 3.6-flash nach 15 s abgebrochen | 32,5 | „Das kann ich nicht.“ | **falsch** |
| „ich will irgendwie mehr aus meinen abenden machen“ | flash-lite | 1,6 | „Das kann ich nicht. Ich kann Termine, Aufgaben oder Routinen für dich anlegen.“ | **falsch** |

Die Sekunden enthalten das Warten auf das zweite Modell. Die zweite Anfrage innerhalb eines Satzes muss im Test bis zu 20 Sekunden auf den Abstand warten. Das zählt in DONNAs 15 Sekunden Zeitlimit mit, die zwei Abbrüche dort gehen also wohl auf den Test zurück. Die erste Anfrage eines Satzes wartete nicht.

**Behoben:**
- **Vager Wunsch auf dem Gerät:** Ohne Netz hätte das Gerät „ich will irgendwie mehr aus meinen abenden machen“ selbst beantwortet, und zwar falsch: „Wie oft möchtest du „Irgendwie aus meinen abenden“ einplanen?“. Jetzt wird aus einem Wunsch mit „irgendwie / irgendwas / etwas“ oder „mehr aus … machen“ keine Routine, er geht ans Modell. „ich will öfter lesen“, „ich möchte wieder mehr klavier spielen“ und „ich möchte regelmäßig meine oma anrufen“ bleiben Routinen (`VagueWishTests`).
- **„Das kann ich nicht.“ bei Plänen für die eigenen Tage:** Die Grenzen-Regel im Prompt war zu breit. Neu steht dort: Wünsche und Pläne für die eigenen Tage, auch vage oder große, bekommen eine kurze Frage nach dem ersten Schritt. Nie „Das kann ich nicht.“. **Mit echtem Gemini nicht nachgeprüft**, die 8 Anfragen waren verbraucht. Das sollte die erste Sache in der Alpha sein, auf die man achtet.

**Nicht geändert:** die Nachricht mit mehreren Dingen. Eine Karte nur für das erste Ding würde die anderen still fallen lassen. Die jetzige Antwort ist wenigstens ehrlich.

## „Muss sein“ drängt nichts mehr weg

**Fehler:** Drei „Muss sein“ zu verschiedenen Zeiten belegten bei jeder Planung 3 × 21 = 63 Plätze. Aufgaben, Termine, Morgen und Routinen bekamen keinen, auch bei täglichem Öffnen. Erst mit Tests nachgestellt (`MustCrowdingTests`, beide rot), dann behoben. Die Reihenfolge steht oben unter „Letzter Schritt“.

**Zwei Abweichungen vom Auftrag, weil die Zahlen sonst nicht aufgehen:** Bei drei Zeiten am Tag brauchen 14 Tage ohne Lücke 42 Plätze, die erste Woche Aufgaben und Termine etwa 7, die Reserve 10. Für die nächsten zwei Tage blieben 4 Plätze. Allein die Wiederholungen von „Muss sein“ für zwei Tage sind aber 12. Streng nach Auftrag kam „Muss sein“ nur 9 Tage. Darum:
- In Schritt 3 stehen die Wiederholungen nur für die nächsten 24 Stunden, spätere kommen in Schritt 5.
- In Schritt 4 geht „Muss sein“ bis Tag 14 vor die Reserve. Bei drei Zeiten am Tag bleibt für spätere Aufgaben und Termine dann meist nur 1 Platz, bei einer oder zwei Zeiten die vollen 10.

**Ergebnis**, eine Planung, danach 3 Wochen nicht geöffnet (10 Aufgaben, 20 Termine über einen Monat, eine Routine, Morgen und Abend an):

| Zeiten am Tag | „Muss sein“ ohne Lücke | spätere Aufgaben/Termine | nächste 2 Tage |
|---|---|---|---|
| 1 | 25 Tage | 17 | vollständig |
| 2 | 18 Tage | 10 | vollständig |
| 3 | 14 Tage | 1 | vollständig |
| 5 | 8 Tage | 0 | vollständig |

- **Täglich geöffnet:** An allen 21 Tagen und bei allen vier Fällen fehlt in den nächsten 24 Stunden nichts.
- **Grenze:** Stehen in der ersten Woche viele Termine (14 im älteren Test mit 40 Terminen), reicht „Muss sein“ bei drei Zeiten 11 Tage statt 14. Schritte 1 bis 3 gehen vor.
- **Hanna und Ben:** gleiche Zahlen (5 / 7 / 139 und 5 / 11 / 145, stille Woche 1–3 am Tag).
