# Simulierter Nutzertest, Lauf 3: Vier Wochen

25.12.2026. Zwei ausgedachte Personen, je vier Wochen Tag für Tag (Mo. 4.1. bis So. 31.1.2027). Die Uhr ist simuliert. Gefahren wurde der echte Weg der App: Chat (`InteractionOrchestrator`), App-Start (`ProactiveMonitor`, Briefing, Wochenrückblick, Hinweise, Abendrückblick, Himmel) und der Mitteilungsplan (`NotificationPlanner`). Die Datenbank liegt nur im Speicher. Code: `DONNA/DONNATests/PersonaRun3Tests.swift`, Drehbuch: `docs/usertests/run-3-script.md`. Dazu ein Durchgang durch alle Bildschirme im iPhone-17-Pro-Simulator.

**So ist der Test entstanden**
- Pläne und Sätze der Personen standen um 14:47 fest. Danach habe ich keinen Code zum Verstehen von Sätzen mehr gelesen und nichts mehr an den Sätzen geändert. Den Code aus Teil A (heute geschrieben) kannte ich schon. Das steht auch im Drehbuch.
- Mitteilungen: Nach jedem Schritt wird der Plan neu berechnet, so wie `rescheduleAll` nach jedem Befehl. Zugestellt wird nur, was zu dem Zeitpunkt geplant ist. Ein Neuplanen im Hintergrund gibt es nicht. Das stimmt mit der App überein.
- Gemini: Im normalen Testlauf ist jede Anfrage gesperrt. Ein Schritt, der das Modell braucht, heißt hier **„nicht getestet“**. Im Test zeigt die App dann „Serverfehler (400)“. Das ist ein Test-Effekt.
- Echtes Gemini: 6 ausgewählte Sätze, höchstens 8 Anfragen (Wiederholungen eingerechnet, Grenze im Test), mindestens 20 s Abstand. 3 Antworten kamen, 3 Mal kam eine Zeitüberschreitung. Wie viele der 8 Anfragen genau verbraucht wurden, schreibt der Test nicht mit.
- Kennzeichen: **BEOBACHTET** (Testausgabe oder Bildschirmfoto), **CODE** (nur gelesen), **MEINUNG** (mein Urteil). Es gibt keine erfundenen Werte und keine Prozentzahlen.
- Eine Korrektur vor dem Lauf: Das Briefing las zwei Werte noch aus dem gemeinsamen Speicher statt aus dem Speicher der Person (Teil A3, Commit 3551c31). Danach lief alles noch einmal. Alle Zahlen hier stammen aus dem zweiten Lauf.

---

## 1. Die fünf wichtigsten Befunde

1. **Wer nach einer Pause zurückkommt, wird gezählt, nicht abgeholt.** Ben öffnet die App nach 10 stillen Tagen um 13:00. Er sieht vier Dinge auf einmal: „Guten Morgen. Heute: 4 Einträge, zuerst Vorlesung um 10:00 …“ (die Vorlesung ist vorbei), einen Hinweis „„Gym“ ist an 4 Tagen offen geblieben. Was soll damit passieren?“, die Frage „Wie lief „Meditieren“?“ und die Karte „Vitamine“. An den folgenden Tagen kommt jeden Abend ein neuer Hinweis mit größerer Zahl: „„Lesen“ ist an 15 Tagen offen geblieben“, „„Meditieren“ … an 16 Tagen“, „„Lesen“ … an 18 Tagen“. Einen kleineren Plan bietet das Gerät nicht an. „können wir das kleiner machen?“ geht an Gemini, und dort kam eine Zeitüberschreitung. (BEOBACHTET, R3-01, R3-05, R3-06)
2. **Mitteilungen laufen weiter, auch wenn niemand reagiert.** Ben tippt ab Tag 10 nichts mehr an und öffnet die App nicht. Trotzdem kommen 7 bis 13 Mitteilungen am Tag, darunter 33 Mal „Ist noch offen“. Erst als der 7-Tage-Plan aufgebraucht ist, wird es still (Tag 18 bis 20: keine). Bei Hanna kommt an jedem Arbeitstag „Arbeit – Beginnt um 09:00.“ (20 Mal). Im Mittel sind es 6 Mitteilungen am Tag bei Hanna und 7,5 bei Ben, höchstens 9 und 13. (BEOBACHTET, R3-08, R3-09)
3. **Das Gerät liest drei Sätze falsch, und einer davon löscht Daten.** „lösch das laufen heute“ ergibt die Karte „Routine „Laufen“ mit ihrem Verlauf löschen?“. Nach Ja ist die Routine weg, vier Tage später will Hanna sie abhaken und kann nicht (R3-03). „zahnarzt am dienstag nächste woche 16:30“ am Montag ergibt „Zahnarzt Nächste Woche“ am Dienstag, 5. Januar, also morgen statt in acht Tagen (R3-02). „kannst du das lernen heute auf 15 uhr schieben“ heißt danach „Lernen Schieben“, auch im Abendrückblick (R3-04). (BEOBACHTET, als erwartete Fehler in `Run3KnownBugsTests.swift`)
4. **Dieselben Sätze kommen jeden Tag.** In 46 Briefings steht 29 Mal „Soll ich dir helfen, mit einer Sache anzufangen?“ und 25 Mal „Im Kalender wartet ein Hinweis.“ Der Hinweis „Morgen sind rund 10 Stunden verplant“ kommt bei Hanna jede Woche, für einen normalen Arbeitstag mit Bouldern. Ab etwa dem dritten Tag wirkt das Briefing wie ein Formular. (BEOBACHTET + MEINUNG, R3-10, R3-11)
5. **Was gut ist, ist sehr gut, und das darf bleiben.** In vier Wochen kam keine einzige Erinnerung an etwas, das schon erledigt war. „In 1 Stunde“ und „Morgen“ bei Aufgaben funktionierten (17:31 → 18:32 → morgen). „verschieb bouldern auf freitag“ wurde richtig verschoben, mit Hinweis auf die Serie. Ein zweites „am samstag essen mit papa 19 uhr“ legte keinen zweiten Termin an. Bei Krankheit sagte das Modell: „Okay, ich reduziere heute. Deine offenen Routinen für heute werden optional, feste Termine bleiben.“ Ohne Verbindung sagt DONNA ehrlich, was trotzdem geht. (BEOBACHTET)

---

## 2. Die vier Wochen als kurze Geschichten

### Hanna, 26, gleichmäßig
Hanna arbeitet von 9 bis 17 Uhr, geht montags und donnerstags bouldern, läuft morgens und liest abends. Ihre Routinen: Laufen, Lesen, die Schilddrüsentablette („Muss sein“) und Bettwäsche wechseln („Wenn fällig“).

**Woche 1.** Am ersten Abend schreibt sie „zahnarzt am dienstag nächste woche 16:30“. Die Karte sagt „am Dienstag, 5. Januar“, mit einer Warnung zur Arbeit. Sie bestätigt, wie die meisten es täten. Am nächsten Morgen liest sie: „Heute: Arbeit um 09:00 und Zahnarzt Nächste Woche um 16:30. Dabei überschneidet sich das mit Zahnarzt Nächste Woche.“ Ihr Satz „kannst du mich morgen um 18 uhr an die steuer erinnern“ legt die Aufgabe „Steuer“ an, obwohl schon „Steuerunterlagen sortieren“ um 18:00 dasteht. Am Mittwoch kommen deshalb zwei Erinnerungen. Bei einer tippt sie „In 1 Stunde“, dann „Morgen“, und am Donnerstag ist es erledigt. Die andere, „Steuer“, bleibt offen. Am Sonntag ist das Licht voll. Am Montag findet sie die „Nördliche Krone“.

**Woche 2 und 3.** Alles läuft. Zweimal kommt „Morgen sind rund 10 Stunden verplant. Soll etwas davon auf einen anderen Tag?“. Am Sonntag nach zwei stillen Tagen fragt das Briefing ruhig: „Noch offen ist „Steuer“. Heute erledigen oder auf einen anderen Tag legen?“ Das ist gut, nur ist es die doppelte Aufgabe. Am Wochenende in Woche 3 ist sie krank. „bin krank, liege flach. heute geht nichts“ ergibt mit echtem Gemini einen Erholungstag. Am Sonntagabend lässt sie „Lesen“ mit dem Grund „Keine Kraft“ aus. Fast gleichzeitig fragt DONNA: „„Laufen“ läuft seit drei Wochen. Soll es so bleiben, oder darf es etwas mehr sein?“ Am Montag: „wieder fit, was hab ich verpasst?“. Gemini antwortet: „Es gibt keine offenen Aufgaben oder verpassten Termine.“ Dabei ist „Steuer“ offen. Gemini sieht nur 12 Stunden (CODE).

**Woche 4.** „lösch das laufen heute“ löscht die ganze Routine. Am Freitag will sie Laufen abhaken, es gibt aber keinen Eintrag mehr. In Woche 4 kommt kein Fund, das Licht bleibt bei 0,87. Drei Funde insgesamt, alle verschieden, keiner doppelt.

### Ben, 22, eifrig, dann weg, dann zurück
Ben hat sechs Routinen: Meditieren, Vitamine („Muss sein“), Lernen, Gym, Lesen um 23 Uhr und Wohnung saugen („Wenn fällig“). Er geht um 0:30 schlafen.

**Woche 1.** Er hakt fast alles ab. Am ersten Abend um 22:00 sagt DONNA: „Es ist spät. Du kannst mir auch morgen früh sagen, was du planst.“ Für ihn ist es nicht spät. Am Samstag ist das Licht voll (28 Sterne), sein erster Fund. Der Wochenrückblick sagt „17,5 Stunden … Wollen wir kurz zusammen draufschauen?“, aber einen Knopf dafür gibt es nicht. Sein getipptes „wochenrückblick“ geht an Gemini (nicht getestet).

**Woche 2.** Er schafft weniger, erst 3, dann 1, dann nichts. „heute nichts geschafft“ und „lernen fällt heute aus“ gehen ans Modell (nicht getestet). Ab Tag 10 öffnet er die App nicht mehr.

**Die stillen Tage 11 bis 20.** Am Tag kommen 7 bis 13 Mitteilungen: um 9 „Meditieren“, um 9:15 „Vitamine – Steht jetzt an.“ (bis zu drei Mal), um 14 „Lernen“, um 17 „Gym“, um 23 „Lesen“, dazu Nachfragen „Ist noch offen, wenn es heute passt.“ und abends der Rückblick. Ab Tag 18 ist der Plan aufgebraucht, und es kommt gar nichts mehr. Das ist Zufall und keine Absicht (CODE).

**Rückkehr, Montag 25.1., 13:00, genau in dieser Reihenfolge:**
1. Chat: „Guten Morgen. Heute: 4 Einträge, zuerst Vorlesung um 10:00. Dazu: Vitamine um 09:15. Soll ich dir helfen, mit einer Sache anzufangen? Bei den Routinen wartet ein Hinweis.“
2. Routinen-Tab: „„Lernen“ ist an 10 Tagen offen geblieben. Was soll damit passieren?“ [Erledigt] [Auslassen] (im Lauf ohne Modell: „„Gym“ … an 4 Tagen“)
3. Routinen-Tab: „Wie lief „Meditieren“?“
4. Karte „Noch offen für heute: Vitamine“
5. Er schreibt „sorry ich war total weg. hab alles schleifen lassen“. Echtes Gemini: Zeitüberschreitung, „Gerade erreiche ich Gemini nicht …“
6. „ich weiß nicht wo ich anfangen soll“ → Karte „Das ist okay. Soll ich für heute in den Pausenmodus schalten?“ → Ja → sofort die nächste Frage: „„Gym“ entfällt heute. Soll ich es auf morgen legen?“
7. „können wir das kleiner machen?“ → Zeitüberschreitung. „nur noch gym und vitamine“ → nicht getestet.
8. Er hakt Vitamine ab. Das ist sein erster kleiner Erfolg, nach etwa 6 Schritten.

Ruhig ist das nicht (MEINUNG). Strafe gibt es keine: Nichts wird abgezogen, das Licht bleibt bei 0,34. Aber die Zahl der offenen Tage ist ein stiller Vorwurf. In Woche 4 kommt jeden Abend ein neuer Zählhinweis. Das Licht wächst bis 0,69, ein zweiter Fund kommt nicht mehr. Für Ben gibt es also drei Wochen ohne sichtbares neues Ergebnis.

---

## 3. Befunde

Schwere: 4 = Datenverlust oder Schaden, 3 = hält vom Ziel ab, 2 = stört, 1 = Kleinigkeit.

| ID | Bereich | Was passiert | Beleg | Art | Schwere | Kleinste Lösung |
|---|---|---|---|---|---|---|
| R3-01 | Ton | Hinweis zählt verpasste Tage: „„Lesen“ ist an 18 Tagen offen geblieben“. Jeden Tag kommt ein neuer Hinweis, weil der Schlüssel mit jedem Tag wechselt | `ProactiveMonitor.swift:351`, Test | BEOBACHTET + CODE | 3 | Keine Zahl („… ist eine Weile offen geblieben“), ein Schlüssel je Routine und Woche |
| R3-02 | Datum | „dienstag nächste woche“ wird morgen, „Nächste Woche“ landet im Titel | Test | BEOBACHTET | 3 | „nächste woche“ + Wochentag in `DayWords`, Wörter aus dem Titel nehmen |
| R3-03 | Daten | „lösch das laufen heute“ löscht die Routine mit Verlauf | Test | BEOBACHTET | 3 | Routine + Tageswort = nur diesen Tag auslassen |
| R3-04 | Titel | „lernen heute auf 15 uhr schieben“ wird „Lernen Schieben“ | Test | BEOBACHTET | 2 | „schieben“ als Verb erkennen |
| R3-05 | Briefing | Um 13:00 „Guten Morgen“ und zuerst ein vorbeigegangener Termin | Test | BEOBACHTET | 2 | Erst ab jetzt aufzählen, Gruß nach Uhrzeit |
| R3-06 | Rückkehr | Nach Pause vier Dinge zugleich, kein kleinerer Plan auf dem Gerät, „kleiner machen“ nur über Gemini | Log Tag 21 | BEOBACHTET + MEINUNG | 3 | Erster Start nach ≥ 5 Tagen: alte Hinweise und Fragen weglassen, eine Nachricht „Schön, dass du da bist. Was soll diese Woche bleiben?“ mit Routinen als Knöpfe, der Rest wird pausiert (gibt es schon) |
| R3-07 | Doppelt | Erinnerungssatz legt „Steuer“ neben „Steuerunterlagen sortieren“ an, zwei Erinnerungen um 18:00 | Log Tag 1–2 | BEOBACHTET, MEINUNG ob Fehler | 2 | Offene Aufgabe mit gleichem Wortanfang: Karte „Erinnerung an „Steuerunterlagen sortieren“?“ |
| R3-08 | Mitteilungen | Keine Dämpfung bei Stille: 7–13 am Tag ohne jede Reaktion, 33 Nachfragen | Log Tag 10–17 | BEOBACHTET | 3 | Nach 2 Tagen ohne App und ohne Knopf: nur „Muss sein“ und Morgen, keine Nachfragen (verwandt mit R2-16) |
| R3-09 | Mitteilungen | „Arbeit – Beginnt um 09:00.“ an jedem Arbeitstag; Morgen und Abend jeden Tag | Log | BEOBACHTET + MEINUNG | 2 | Keine Erinnerung an Serientermine zur immer gleichen Zeit |
| R3-10 | Wiederholung | „Soll ich dir helfen …“ 29×, „Im Kalender wartet ein Hinweis.“ 25× in 46 Briefings | Log | BEOBACHTET | 2 | Hinweis nur einmal nennen, Schlussfrage weglassen oder drehen |
| R3-11 | Hinweis | „rund 10 Stunden verplant“ jede Woche für Arbeit + Bouldern | Log | BEOBACHTET + MEINUNG | 2 | Arbeit (fest, Serie) nicht mitzählen |
| R3-12 | Ton | „darf es etwas mehr sein?“ am kranken Sonntag, direkt nach „Keine Kraft“ | Log Tag 20 | BEOBACHTET | 2 | Kein `PlanFit` in einer Woche mit Erholungstag oder „Keine Kraft“ |
| R3-13 | Ton | Abendmitteilung zählt: „4 Routinen sind noch offen“ | Log | BEOBACHTET + MEINUNG | 1 | Stattdessen das Nächste nennen: „Lesen um 22:00 steht noch an.“ |
| R3-14 | Ton | Nachtnotiz fest ab 22:00, auch bei Schlafenszeit 0:30 | `ProactiveMonitor.swift:166` | CODE (so gewollt) | 1 | Ab eine Stunde vor der eigenen Schlafenszeit |
| R3-15 | Fragen | Nach „Pausenmodus“-Karte sofort „Soll ich es auf morgen legen?“ | echtes Gemini | BEOBACHTET | 2 | An einem Erholungstag keine Frage zum Verschieben |
| R3-16 | Rückblick | „Wollen wir kurz zusammen draufschauen?“ ohne Knopf; „wochenrückblick“ und „können wir die woche durchgehen“ gehen ans Modell | Log | BEOBACHTET | 2 | Knopf „Ja, kurz“ unter dem Rückblick startet den Check-in |
| R3-17 | Gedächtnis | „was hab ich verpasst?“: Gemini sagt „keine offenen Aufgaben“, „Steuer“ war offen | echtes Gemini, `ContextBuilder` 12 h | BEOBACHTET + CODE | 2 | Auf dem Gerät beantworten (`leftOver` gibt es schon) |
| R3-18 | Rückkehr | Schuldsätze („sorry ich war total weg“) gehen ans Modell; bei Zeitüberschreitung ist die erste Antwort eine Fehlermeldung | echtes Gemini | BEOBACHTET | 2 | Feste warme Antwort auf dem Gerät für wenige Muster |
| R3-19 | Schrift | Einrichtung, größte Schrift: „Schla-fen ab“ bricht im Wort, das Symbol liegt im Text | X-onboarding | BEOBACHTET | 2 | Wie in R2-15: Uhrzeit unter das Wort |
| R3-20 | Schrift | Tab-Leiste, Tag/Woche/Monat, Stunden im Kalender, Wochentagskreise wachsen nicht mit | X-Bilder | BEOBACHTET | 2 | Tab-Leiste ist System; Rest mit Dynamic Type |
| R3-21 | Ziele | Mikrofon und Senden 32×32 pt, Schließen im Abendrückblick 28×28 pt, Wochentagskreise etwa 40 pt (unter 44) | `ChatView.swift:139/153`, `EveningRecapCard.swift:112` | CODE | 2 | Trefferfläche auf 44 pt, Bild bleibt klein |
| R3-22 | Kontrast | Alle Themen über 4,5:1, außer Ozean: Grau 3 auf Karte 4,4:1 | gerechnet, Tabelle unten | BERECHNET | 1 | Grau 3 eine Stufe heller |
| R3-23 | Himmel | Sterne je Routine ★★★☆☆ wirken wie eine Note („3 von 5“); „12 Sterne“ als Zahl auf dem Fund | L-sheet-sky, L-sheet-find | MEINUNG | 2 | Sterne ohne leere Plätze zeigen, Zahl weglassen |
| R3-24 | Bedienung | Aufgabe bearbeiten: Wann-Chips + Tag-Feld + Schalter „Irgendwann bis dahin“ sind drei Wege für dasselbe | L-sheet-taskEdit | BEOBACHTET + MEINUNG | 2 | Tag-Feld nur nach „Anderer Tag“; Schalter weg |
| R3-25 | Bedienung | Routinen-Tab zeigt dieselben Routinen unter „Heute“ und „Alle Routinen“ | L-routines | BEOBACHTET | 1 | „Alle Routinen“ einklappen |
| R3-26 | Wörter | „Art: Aufbauen“, „Irgendwann bis dahin“, „Nicht geschützt“, „Mehr“-Tab heißt „Einstellungen“ | Bilder | MEINUNG | 1 | Wörter angleichen |
| R3-27 | Einstellungen | Etwa 37 Steuerungen auf einer Seite, dazu „Speicher“ mit KB und Aufbewahrungsfristen | Code-Zählung, Bilder | CODE + MEINUNG | 2 | Siehe Auswahl-Last |

`Run3KnownBugsTests.swift` hält R3-01 bis R3-05 als `XCTExpectFailure` mit der ID fest.

---

## 4. Die Fragen aus dem Auftrag

**Mitteilungen pro Tag (BEOBACHTET)**

| | Median | Höchstens | Summe 28 Tage | Häufigste Arten |
|---|---|---|---|---|
| Hanna | 6 | 9 | 159 | Routine 36, Muss sein 31, Morgen 28, Abend 28, Termin 26 |
| Ben | 7,5 | 13 | 209 | Routine 74, Nachfrage 33, Muss sein 32, Abend 25, Morgen 23 |

Was niemand vermissen würde (MEINUNG): die tägliche Erinnerung an die Arbeit (20×), die Routine-Erinnerung zur immer gleichen Zeit „Um 22:00 – wenn es heute passt.“ (25×), die Nachfragen an jemanden, der seit Tagen nicht reagiert. Morgen und Abend jeden Tag sind zusammen schon zwei. Das ist dasselbe Muster wie R2-16.

**Wiederholte Sätze.** Die Mitteilungstexte wechseln (5 Schlusssätze am Morgen, je 6–8 Mal). Das Briefing in der App aber nicht: „Soll ich dir helfen, mit einer Sache anzufangen?“ steht ab Tag 1 fast täglich da. Ab etwa Tag 3 wirkt es mechanisch (MEINUNG).

**Himmel.** Erster Fund: Hanna Tag 7 (17 Sterne), Ben Tag 6 (28 Sterne). Funde: Hanna 3, Ben 1. Alle verschieden. Gerecht für wenige und viele Routinen? Ja. Wer mehr plant, braucht mehr Sterne, aber gleich viel Zeit (BEOBACHTET). Wochen ohne neues Ergebnis: Hanna 1 (Woche 4), Ben 3 (Woche 2–4). Das Licht wächst sichtbar weiter, nur langsam.

**Druck, Kontrolle, Strafe.** Es wird nichts abgezogen und nichts verliert sich (BEOBACHTET). Druck entsteht durch Zählen (R3-01, R3-13), durch Weglassen (keine Pause und kein kleinerer Plan auf dem Gerät nach einer Woche Stille, R3-06, R3-08) und durch das Timing (R3-12).

---

## 5. Häufige Kritik an ähnlichen Apps, mit Beleg geprüft

| Kritik | Bei DONNA | Beleg |
|---|---|---|
| Kein einfaches „später“ | Aufgaben: „In 1 Stunde“, „Morgen“. Muss sein: „In 30 Minuten“. **Routinen nur „Erledigt / Heute nicht“**, Termine ohne Knopf | BEOBACHTET |
| Alles täglich abhaken müssen | Es gibt keine Serie, die reißt. Aber Offenes kommt als Nachfrage und als Zählhinweis zurück | BEOBACHTET (R3-01, R3-08) |
| Belohnungen wiederholen sich | Keine Wiederholung in 4 Funden. Seltene Funde kamen in 4 Wochen nicht vor | BEOBACHTET |
| KI verwechselt Daten, löscht, verdoppelt | Datum falsch (R3-02), Routine gelöscht (R3-03), Aufgabe doppelt (R3-07). Kein doppelter Termin bei gleichem Satz | BEOBACHTET |
| Erinnerung an Erledigtes | **0 Mal in 4 Wochen** | BEOBACHTET (Auswertung aller Mitteilungen gegen alle Haken) |
| Einrichtung überfordert | Einrichtung hat 5 Seiten, Routinen danach im Chat. Ben mit 6 Routinen war in Woche 2 überfordert. Ob das an der App liegt: nicht prüfbar | MEINUNG |
| Kleine Fehler schwer zu korrigieren | Rückgängig gibt es, aber das Banner verschwindet auf dem iPhone nach 8 s. Den falschen Titel „Lernen Schieben“ korrigiert man nur im Editor | BEOBACHTET + CODE |

---

## 6. Bildschirme auf dem iPhone

Geprüft: alle Tabs, alle Editoren (neu und bearbeiten), Routine-Detail, „Was DONNA weiß“, Speicher, Eigene Sportarten, Himmel, Fund, Sammlung, Platz wählen, Abendrückblick, Einrichtung, je voll und leer, normale und größte Schrift. Alle Bilder habe ich angesehen. Hell gibt es nicht: Die App erzwingt dunkel, auch wenn das iPhone auf hell steht (BEOBACHTET, so gewollt). VoiceOver habe ich nicht gestartet. Gezählt: 22 `accessibilityLabel`, die Symbolknöpfe oben nutzen `Label` mit Text (CODE).

**Kontrast (WCAG 2.2 AA, gerechnet)**

| Thema | Akzent / Hintergrund | Akzent / Karte | Akzent auf leerem Chip | Schrift auf Akzent | Grau 2 / Karte | Grau 3 / Karte | Grau 3 / Vorschlagskarte |
|---|---|---|---|---|---|---|---|
| Bernstein | 8,6 | 7,8 | 5,9 | 8,6 | 8,5 | 5,2 | 4,7 |
| Salbei | 9,4 | 8,4 | 6,2 | 9,5 | 8,3 | 5,1 | 4,5 |
| Ozean | 8,3 | 7,4 | 5,5 | 8,4 | 8,2 | 5,0 | **4,4** |
| Lavendel | 8,6 | 7,8 | 5,8 | 8,7 | 8,4 | 5,1 | 4,7 |
| Koralle | 8,0 | 7,3 | 5,6 | 8,0 | 8,5 | 5,2 | 4,7 |
| Graphit | 12,8 | 11,7 | 8,1 | 12,7 | 8,6 | 5,2 | 4,7 |

Nur über die Farbe läuft fast nichts: Die Priorität steht auch als Überschrift da, und gewählte Chips sind gefüllt statt nur andersfarbig.

**Auswahl-Last** (sichtbare Steuerungen ohne Tab-Leiste, Demo-Daten, normale Schrift)

| Bildschirm | Steuerungen | Nötig ist nur | Gegenüber Lauf 1 |
|---|---|---|---|
| DONNA | 8 (Karte 3, 2 Vorschläge, Feld, Mikrofon, Senden) | Feld | gleich |
| Kalender Tag | 6 + Einträge | Einträge | gleich |
| Aufgaben | + und je Zeile 2 (≈ 15) | Kreis | gleich |
| Routinen | ≈ 18 (Mond, +, Karte 3, je Zeile Kreis + „…“, dazu „Alle Routinen“ doppelt) | Kreis | gleich |
| **Einstellungen** | ≈ 37 | Schlaf, Mitteilungen, Aussehen | neu gezählt |
| Neue Aufgabe | 9 (zu) / ≈ 18 (bearbeiten, offen) | Titel, Wann | besser („Mehr Optionen“) |
| Neuer Termin | 8 (zu) / ≈ 19 (offen) | Titel, Tag, Zeit | besser |
| Neue Routine | 12 (zu) / **≈ 25** (bearbeiten, offen, mit 7 Tageskreisen und Art) | Name, wie oft, wann | besser, offen noch viel |
| Platz am Himmel | 7 | An den Himmel | – |

**Einfachere Fassung der drei schlimmsten Bildschirme**
1. **Einstellungen:** fünf Gruppen statt zehn. Schlaf · Mitteilungen (Morgen, Abend, Wochenrückblick, je ein Schalter mit Uhrzeit) · Aussehen · Andere Kalender · Daten (Export, Import, Sicherung, Chat löschen, „Was DONNA weiß“). Ganz weg: „Speicher“ mit KB und Aufbewahrungsfristen (läuft auch von allein), „Eigene Sportarten“ (das geht im Chat), „Countdown vor Terminen“ als eigener Schalter. Von etwa 37 auf etwa 15.
2. **Routine bearbeiten:** Name → Wie oft (Täglich · Bestimmte Tage · Jeden 2. Tag) → Uhrzeit oder „Am Vortag fragen“ → Speichern. „Mo–Fr“ ist „Bestimmte Tage“ mit Vorauswahl, „Ohne Uhrzeit“ fällt in „Am Vortag fragen“. Art, Dauer und Bereich bleiben unter „Mehr“. Von etwa 25 auf etwa 10.
3. **Aufgabe bearbeiten:** Wann (Kein Datum · Heute · Morgen · Anderer Tag …). Erst „Anderer Tag“ zeigt das Datum. Der Schalter „Irgendwann bis dahin“ fällt weg, „Diese Woche“ und „Nächste Woche“ sagen das schon. Priorität und „Wartet auf“ bleiben unter „Mehr“. Von etwa 18 auf etwa 10.

---

## 7. Gesamtbild aus drei Läufen

**Offene Punkte nach Nutzen und Aufwand**

| Nutzen | Aufwand | Punkte |
|---|---|---|
| hoch | klein | R3-01 (Zahl weg), R3-08 + R3-09 + R2-16 (weniger Mitteilungen), R3-03 (heute = nur heute), R3-02 (nächste Woche), R3-10 (Briefingsatz), R3-12 (kein „mehr“ bei Krankheit) |
| hoch | mittel | R3-06 (ruhige Rückkehr mit kleinerem Plan), R3-17 + R3-18 (Rückkehr- und Verpasst-Sätze auf dem Gerät) |
| mittel | klein | R3-05, R3-04, R3-07, R3-11, R3-15, R3-16, R3-21, R3-22, R3-19 |
| mittel | mittel | Einstellungen und Editoren kürzen (R3-24, R3-27), R3-20, R3-23 |
| klein | klein | R3-13, R3-14, R3-25, R3-26 |

**Die 3 Dinge, die DONNA am meisten wie eine echte Sekretärin wirken lassen würden**
1. **Ruhig abholen nach einer Pause:** ein Satz, ein kleiner Plan, der Rest wartet. Keine Zahlen, keine alten Fragen.
2. **Weniger und klügere Mitteilungen:** still werden, wenn niemand reagiert, und keine Erinnerung an das, was jeden Tag gleich ist.
3. **Wissen, was offen ist:** „was hab ich verpasst?“ auf dem Gerät richtig beantworten und Tagesangaben wie „nächste Woche“ sicher lesen.

**3 Dinge zum Weglassen oder Zusammenlegen**
1. Die Hinweise „… ist an n Tagen offen geblieben“ in die Rückkehr und den Abendrückblick legen, nicht als eigene Hinweise.
2. Die Seite „Speicher“ samt Aufbewahrungsfristen und den Briefingsatz „Im Kalender wartet ein Hinweis.“ (das Abzeichen am Tab reicht).
3. Doppelte Wege in den Editoren (Tag-Feld neben Chips, „Irgendwann bis dahin“, „Mo–Fr“ neben „Bestimmte Tage“) und „Alle Routinen“ unter „Heute“.

**Was funktioniert und nicht angefasst werden darf**
- Kartentexte aus den Daten, jede Änderung nur nach Ja, Rückgängig.
- Keine Erinnerung an Erledigtes. „In 1 Stunde“ und „Morgen“ bei Aufgaben.
- Der Himmel verliert nie etwas, Funde wiederholen sich nicht.
- Verschieben auf dem Gerät mit Hinweis auf die Serie, kein doppelter Termin.
- Ehrliche Meldung ohne Verbindung. Erholungstag mit „feste Termine bleiben“.
- Das ruhige Nachfragen zu einer liegengebliebenen Aufgabe („Noch offen ist … Heute erledigen oder auf einen anderen Tag legen?“).

**Sekretärinnen-Prüfung über drei Läufe** (0–2 Punkte)

| Kriterium | Lauf 1 | Lauf 2 | Lauf 3 | Beleg Lauf 3 (wörtlich) |
|---|---|---|---|---|
| Versteht beim ersten Mal | 1 | 1 | 1 | Gut: „verschieb bouldern auf freitag“. Schlecht: „Termin „Zahnarzt Nächste Woche“ am Dienstag, 5. Januar“ |
| Höchstens eine nötige Frage | 1 | 1 | 1 | Nach „Soll ich für heute in den Pausenmodus schalten?“ sofort „Soll ich es auf morgen legen?“ |
| Denkt voraus | 1 | 1 | 1 | Gut: „Noch offen ist „Steuer“. Heute erledigen oder auf einen anderen Tag legen?“. Schlecht: „darf es etwas mehr sein?“ am kranken Sonntag |
| Schlägt Konkretes vor | 2 | 2 | 2 | „Wann passt dir „Yoga“ heute? [Um 18:00]“ |
| Erinnert sich | – | 1 | 1 | Gut: Steuer nach 12 Tagen. Schlecht: „Es gibt keine offenen Aufgaben oder verpassten Termine.“ |
| Richtiger Ton | 1 | 1 | 1 | Gut: „Das ist okay.“ Schlecht: „„Lesen“ ist an 18 Tagen offen geblieben.“ |
| Handelt nur nach Zustimmung | 2 | 2 | 2 | Alles über Karten. Einschränkung: „Routine „Laufen“ mit ihrem Verlauf löschen?“ auf „lösch das laufen heute“ |

Über die drei Läufe bleibt das Bild gleich. Die Fixes zwischen den Läufen haben gehalten (Teil A wurde in Lauf 3 benutzt und lief). Neu durch die vier Wochen: Was über Tage passiert (Zählen, Wiederholen, Weiterklingeln), war in den Ein-Tages-Läufen nicht zu sehen.

---

## 8. Nicht getestet

- Alle Sätze, die ans Modell gehen, außer den 6 ausgewählten. Von diesen 6 kamen 3 Antworten, 3 Zeitüberschreitungen. Nicht getestet sind also auch „können wir das kleiner machen?“, „nur noch gym und vitamine“ und „wie war mein monat?“.
- Ob Mitteilungen wirklich gelesen werden. Das Simulieren zeigt nur, was zugestellt wird.
- Was die Personen mit den Hinweisknöpfen tun. Sie tippen sie im Drehbuch nicht an (so geplant). Ein echter Mensch würde vielleicht „Auslassen“ tippen.
- Hell-Modus (gibt es nicht), VoiceOver gesprochen, echtes iPhone (Regel), iPad.
- Die Einrichtung Schritt für Schritt mit Routinen im Chat. Die Personen starten mit fertig angelegten Routinen.
- Wie sich Schuld und Motivation anfühlen. Das kann nur ein echter Mensch sagen.

---

## 9. Plan für eine echte Alpha (2–3 Wochen, Thies und 2–3 andere)

**Höchstens 5 Fragen, einmal pro Woche:**
1. Welche Mitteilung hast du diese Woche weggewischt, ohne hinzusehen?
2. Gab es einen Satz von DONNA, nach dem du dich schlechter gefühlt hast? Welcher?
3. Was hast du zuletzt im Chat geändert, und stimmte die Karte?
4. Wenn du ein paar Tage nicht drin warst: Was hast du beim Zurückkommen zuerst gemacht?
5. Welchen Knopf oder welche Einstellung hast du nie benutzt?

**Worauf achten:** Mitteilungen pro Tag (Bildschirmzeit des iPhones zählt sie), Tage ohne Öffnen und was danach passiert, wie oft „Rückgängig“ gebraucht wird, Sätze, die ans Modell gehen oder bei denen die Antwort ausbleibt, und ob jemand die Mitteilungen ganz abschaltet. Das wäre das deutlichste Zeichen für zu viel.

---

## Testsuite und Builds

Vollständige Testsuite auf dem Mac und Build für den iOS-Simulator: siehe Commit „auto: simulated user test run 3 (build-verified)“.

## Anhang: So wird der Test wiederholt

```bash
# ohne Modell (Standard), Protokoll in eine Datei
TEST_RUNNER_RUN3_LOG=/pfad/run3.log xcodebuild test -scheme DONNA -destination 'platform=macOS' -only-testing:DONNATests/PersonaRun3Tests
# mit echtem Gemini für 6 Sätze, höchstens 8 Anfragen, 20 s Abstand
TEST_RUNNER_DONNA_EVAL=1 TEST_RUNNER_RUN3_REAL=1 TEST_RUNNER_RUN3_LOG=/pfad/run3.log xcodebuild test -scheme DONNA -destination 'platform=macOS' -only-testing:DONNATests/PersonaRun3Tests
```
