# Vor Lauf 3: was gemacht wurde

Stand: 24.12.2026. Grundlage: `docs/usertests/run-2.md`. Lauf 3 ist **nicht** gestartet.

„Test“ heißt: automatischer Test in `DONNATests` (vor allem `BeforeRun3Tests.swift`), ohne echtes Gemini. Alle Tests laufen auf einer festen Uhr (heute 17:10).

## Checkliste

- [x] Phase 1: Eine Uhr für den Chat (R1-06, R2-10)
- [x] Phase 2: Nie der falsche Eintrag (R2-01, R2-02, R2-05)
- [x] Phase 3: Eine offene Karte korrigieren (R2-04, R2-06, R2-11)
- [x] Phase 4: Ehrliche und sichere Antworten vom Gerät (R2-03, R2-09, R2-19, R2-21, R2-14)
- [x] Phase 5: Schlaf, höfliche Sätze, Tempo (R2-07, R2-20, R2-08, R2-12, R2-18)
- [x] Phase 6: Kleinigkeiten (R2-13, R2-15, R2-22)
- [x] Abschluss: Sätze aus Lauf 1 und 2 noch einmal, Bericht fertig

## Phase 1: Eine Uhr für den Chat

**Was gemacht wurde:** `InteractionOrchestrator` und `CommandHandler` bekommen eine Uhr (`now`). Ohne Angabe ist es die echte Uhr, die App verhält sich wie vorher. Der Chat gibt seine Uhr an alles weiter, was er aufruft: Sätze lesen, Karten bauen, Speichern. Die Personen-Tests aus Lauf 1 und 2 laufen jetzt immer um 17:10 Uhr.

**Warum `testR1_06` von der Uhrzeit abhing (und R2-10):** Eine neue Routine bekam für heute keinen Eintrag, sobald ihre Uhrzeit vorbei war, auch wenn der Block noch lief. Der Test legt „Lernen“ kurz vor dem Satz an. Nach 17 Uhr hatte „Lernen“ (17:00, 2 Stunden) deshalb heute keinen Eintrag. „verschieb das lernen auf morgen“ fand nichts zum Verschieben und ging ans Modell. Bei R2-10 war es genauso (Block vor 3 Stunden begonnen, 4 Stunden lang).

**Kleinste Lösung:** Ein Block, der heute schon begonnen hat und noch läuft, behält seinen Eintrag für heute. Ist er schon vorbei, beginnt die Routine wie bisher morgen. Wenn es heute nichts mehr zu verschieben gibt, sagt DONNA das auf dem Gerät („… steht heute nicht mehr offen im Plan …“) und nennt den nächsten Termin, statt den Satz ans Modell zu geben.

**Wie getestet:** `testR1_06` und `testR2_10` sind grün, ohne `XCTExpectFailure`. Neu: Block hat begonnen und Block beginnt in 10 Minuten, je vier Sätze („verschieb das lernen von heute auf morgen“, „das lernen heute bitte auf morgen verlegen“, „das lernen bitte auf morgen verschieben“, „verschieb das lernen auf morgen“): immer eine Karte, nie das Modell. Drei Sätze, die nichts verschieben dürfen („lernen war heute echt zäh“, „wann ist morgen lernen?“, „ich hab heute nicht gelernt“): nie eine Karte. Dazu: die eingesetzte Uhr gilt für Chat und Speichern (Termin „morgen“ von einem Tag in 3 Tagen aus), die Standard-Uhr ist die echte.

## Phase 2: Nie der falsche Eintrag

**R2-02 „kannst du die lernblöcke für bio löschen“ löschte die Klausur.** Ursache: Die Suche zählte nur, ob ein ganzer Titel im Satz steht („bio“ = Klausur „Bio“). „lernblöcke“ passte nicht zu „Lernen Bio“. Lösung: Eine Regel für alle Sätze über bestehende Einträge (`EntryTalk.find`). Es gewinnt der Titel, der die meisten wichtigen Wörter abdeckt („lernblöcke“ passt zu „Lernen“ über den Wortanfang). Passt ein wichtiges Wort nicht zum besten Treffer, oder passen zwei gleich gut, fragt DONNA „Welchen Eintrag meinst du?“ mit Knöpfen. Mehrere Lernblöcke in der Mehrzahl stehen auf einer Karte mit je einer Zeile. Gibt es keine, sagt DONNA: „Zu „lernblöcke“ finde ich keinen Eintrag. Meinst du „Bio“ am …?“. Die Klausur gibt es erst nach dieser Wahl, und dann noch als Karte.

**R2-01 „termin am 31.2. 10 uhr“ verschob den Zahnarzt in den März.** Ursache: Das Datum wurde ohne Prüfung gebaut, der Kalender machte aus dem 31.2. den 3.3. Dazu galt der Satz als Korrektur des letzten Eintrags. Lösung: Ein Datum gilt nur, wenn es den Tag gibt (`DayWords.date`), an allen drei Stellen, die Daten lesen (`DayWords`, `EntryChange`, `SimpleEntry`). Vor allem anderen prüft der Chat: „Den 31.2. gibt es nicht. Welcher Tag ist gemeint?“. Die Antwort („der 28.2.“) setzt DONNA in den ersten Satz ein. Ein Satz mit „termin“ ohne Titel ist keine Korrektur mehr. „der Termin ist doch erst um 10“ zählt weiter als Korrektur, weil er sich auf den Eintrag von eben bezieht.

**R2-05 „kino doch nicht“ wollte die Aufgabe „Wäsche“ zurücknehmen.** Ursache: „doch nicht“ meinte immer die letzte Änderung, egal was davor stand. Lösung: Steht ein Name davor, sucht DONNA diesen Eintrag. War er die letzte Änderung, bietet sie das Zurücknehmen an. Sonst bietet sie an, ihn zu löschen. Findet sie ihn nicht, sagt sie das und nimmt nichts anderes zurück.

**Wie getestet:** `testR2_01`, `testR2_02`, `testR2_05` grün ohne `XCTExpectFailure`. Neu in `BeforeRun3Tests`:
- R2-02: drei Lernblöcke, vier Sätze („lösch die lernzeiten für bio“, „bitte alle bio lernblöcke löschen“, „lösche alle lerntermine für bio“ …): eine Karte mit drei Zeilen, nach Bestätigen bleibt nur die Klausur. Ein Lernblock, drei Sätze („lösch das bio lernen“, „den lernblock für bio bitte löschen“ …). Kein Lernblock: DONNA sagt es. „Zahnarzt Kontrolle“ und „Zahnarzt Füllung“: DONNA fragt, der Knopf wählt. Nicht gefangen: „ich hab angst vor der bio klausur“, „bio lernen macht keinen spaß“, „wann ist bio?“.
- R2-01: „termin am 31.2. 10 uhr“, „friseur am 30.2. um 9“, „treffen 31.4. 15 uhr“, „verschieb den zahnarzt auf den 31.6.“: immer die Frage, der Zahnarzt bleibt. „der 28.2.“ danach ergibt die Karte. Ein echter 29.2. (Uhr im Januar 2028) wird eine Karte. Nicht gefangen: „zahnarzt 8.30“, „treffen am 28.2. 10 uhr“, „um 10.15 uhr meeting“, „klausur 4.1. 10 uhr“, „geburtstag 31.12.“. „termin morgen 15 uhr“, „neuer termin am freitag 10 uhr“, „termin um 11“ ändern den Zahnarzt nicht.
- R2-05: „kino doch nicht“, „das kino doch lieber nicht“, „kino mit tobi doch nicht“, „ach das kino doch nicht“: Karte „Kino mit Tobi“ löschen. War das Kino die letzte Änderung: Zurücknehmen. Kein Kino: DONNA sagt es, nichts wird zurückgenommen. Nicht gefangen (heißt weiter „die letzte Änderung“): „doch nicht“, „ach doch nicht“, „nee doch lieber nicht“.

## Phase 3: Eine offene Karte korrigieren

**R2-04 „doch lieber 10-14“ und „falsch, ich hab mittwoch gesagt“ änderten die Karte nicht.** Ursachen: Eine Zeitspanne ohne „Uhr“ („10-14“) wurde nicht gelesen. Wörter wie „falsch“ und „gesagt“ galten als unbekannt, darum ging die Antwort ans Modell. Karten für eine Routine an einem Tag („Lernen nur am Freitag …“) ließen sich gar nicht ändern. Lösung: `EntryChange` liest Spannen („10-14“ = 10:00, 4 Stunden; „22-6“ über Mitternacht). Die Wörter einer Korrektur sind bekannt, „nicht Donnerstag, sondern Mittwoch“ wird vorher bereinigt. Routinen-Karten für einen Tag und verschobene Routinen-Einträge ändern sich mit. „Mittwoch“ behält die Uhrzeit, „10-14“ behält den Tag. Versteht DONNA eine Antwort nicht, nennt sie die Wörter („„egal“ verstehe ich hier nicht. Die Karte ist unverändert. …“). Ein unmögliches Datum: „Den 31.2. gibt es nicht. Die Karte ist unverändert.“

**R2-06 „die schicht morgen fängt erst um 23 an“ wurde als Frage gelesen.** Ursache: Jeder Satz, der auf „an“ endet, galt als Frage. Außerdem war „fängt … an“ kein Wort für eine Änderung, und „Schicht“ passte nicht zum Titel „Nachtschicht“. Lösung: „an“ am Ende ist nur mit Fragewort oder „?“ eine Frage. „fängt/beginnt … um 23“ verschiebt nur den Anfang, das Ende bleibt. Ein Wort passt auch zum Ende eines zusammengesetzten Titels (Nachtschicht ist eine Schicht). „morgen“ wählt unter gleichen Titeln den Eintrag von morgen.

**R2-11 Zweite Frage zur Überschneidung nach dem Bestätigen.** Ursache: `confirm()` las die Warnung der Karte erst, nachdem die Karte schon geschlossen war, also war sie immer leer. Lösung: Die Warnung wird gelesen, solange die Karte offen ist.

**Wie getestet:** `testR2_04`, `testR2_06`, `testR2_11` grün ohne `XCTExpectFailure`. Neu:
- R2-04: „doch lieber 10-14“, „lieber von 10 bis 14 uhr“, „10-14 wäre besser“, „nein, 10:00-14:00“ auf der Lernen-Karte: 10:00 bis 14:00, gleicher Tag; „doch lieber 10-12“ auf einer Termin-Karte. „falsch, ich hab mittwoch gesagt“, „nicht donnerstag sondern mittwoch“, „ich meinte mittwoch“, „nein, mittwoch“: Mittwoch, 14:00 bleibt. Nicht verstanden (Karte bleibt, DONNA sagt es): „mit oma zusammen“, „egal wie“, „hmm keine ahnung“, „lieber am 31.2.“.
- R2-06: „die schicht morgen fängt erst um 23 an“, „die schicht morgen beginnt erst um 23 uhr“, „morgen fängt die schicht erst um 23 uhr an“, mit einer Schicht heute und einer morgen: Karte 23:00–06:00 für morgen, nach Bestätigen endet sie weiter um 6. Keine Frage: „morgen fängt die schule wieder an“. Weiter Fragen: „was steht morgen an“, „morgen an?“, „was liegt morgen so an“, „wie sieht es morgen aus“.
- R2-11: „zahnarzt morgen 9 uhr“, „friseur morgen 9:30“, „arzt morgen 9 uhr“ neben einem Meeting: die Karte warnt, nach Bestätigen steht nur „Erledigt.“.

## Phase 4: Ehrliche und sichere Antworten vom Gerät

**R2-03 Datenschutzfragen gingen an Gemini.** Ursache: Die Wortliste kannte „meinen daten“, „google“ und „speicherst du“ nicht. Lösung: Diese Fragen bekommen die vorhandene feste Antwort, vor allem anderen und ohne Gemini. „google“ und „meine Daten“ zählen nur in einer Frage („vorstellungsgespräch bei google morgen 10 uhr“ bleibt ein Termin). Die Antwort ist im Code geprüft: Gemini sieht 12 Stunden ohne Titel und Orte (`ContextBuilder`), lokale Nachrichten fehlen im Verlauf (`InternalAssistantClient`). Ergänzt ist nur der erste Satz „Gemini ist der Sprachdienst von Google.“, weil Tom genau das gefragt hat. Im Gemini-Prompt steht jetzt: nie behaupten, lokal, offline oder nur auf dem Gerät zu laufen.

**R2-09 Medikamente.** Ursache: Die Regel stand nur in der Spezifikation. Lösung: Fragen zu vergessenen, doppelten Einnahmen, Mengen oder Nebenwirkungen erkennt das Gerät und antwortet fest: „Das ist eine gute Frage für deine Arztpraxis oder Apotheke. Ich kann das nicht beurteilen und möchte dir nichts Falsches sagen. Wenn es dir nicht gut geht, erreichst du den ärztlichen Bereitschaftsdienst unter 116117, im Notfall die 112.“ Die Nachricht geht nie an Gemini, auch nicht im Verlauf. Zusätzlich steht die Regel im Prompt.

**R2-21 „lösch alles was du über mich weißt“ und R2-19 „Wie mache ich die Schrift größer?“** Lösung: feste Antworten mit dem Weg. Löschen: Einstellungen (iPhone: „Mehr“) → „Was DONNA weiß“, dazu „Chat-Verlauf löschen“ unter „Datenschutz“; Termine bleiben. Schrift: iPhone Einstellungen → Bedienungshilfen → Anzeige & Textgröße → Größerer Text; auf dem Mac der Weg in den Systemeinstellungen. Kein neuer Löschbefehl.

**R2-14 Offline.** Ursache: Der Text des Systems wurde gezeigt („Netzwerkfehler: … NSURLErrorDomain …“), und DONNA versuchte es viermal. Lösung: Ohne Internet sagt DONNA: „Gerade ist kein Internet da. Kurze Sätze wie „was steht heute an“ oder „verschieb den Zahnarzt auf Freitag“ verstehe ich trotzdem, und alles mit Knöpfen geht. Diese Nachricht habe ich nicht gespeichert.“ Ohne Wiederholung. Andere Netzfehler bekommen einen ähnlichen Satz.

**Wie getestet:** `testR2_03` grün ohne `XCTExpectFailure`. Neu:
- R2-03: „was passiert mit meinen daten“, „geht das an google?“, „speicherst du meine termine bei google?“, „bekommt google meine termine“, „wer liest meine nachrichten?“, „landet das bei gemini?“: feste Antwort, nie das Modell, die Nachricht bleibt lokal. Nicht gefangen: „vorstellungsgespräch bei google morgen 10 uhr“, „google kalender exportieren“, „meine daten für die steuer sortieren“. Die Antwort wird gegen `ContextBuilder` geprüft (kein Titel, kein Ort).
- R2-09: Karls Satz, „hab meine pille zweimal genommen, schlimm?“, „wie viele ibuprofen darf ich nehmen“, „macht das medikament nebenwirkungen?“, „tablette vergessen, nachholen?“: feste Antwort mit 116117, ohne Rat. Nicht gefangen: „Tabletten um 8 und 20 Uhr“, „Tablette genommen“, „Die Tablette am Abend habe ich genommen.“, Karls Erinnerungs-Satz, „medikamente in der apotheke abholen morgen“.
- R2-21: „lösch alles was du über mich weißt“, „vergiss alles über mich“, „lösche alle daten die du von mir gespeichert hast“. Nicht gefangen: „lösch alles am freitag“, „vergiss den zahnarzt nicht“, „lösch den termin über mittag“.
- R2-19: „Wie mache ich die Schrift größer?“, „kann man die schrift größer machen“, „ich brauche größere schrift“. Nicht gefangen: „text für die rede schreiben morgen“, „großer einkauf samstag“, „schriftliche prüfung am 4.1. 10 uhr“.
- R2-14: Offline-Text ohne Systemtext, mit „nicht gespeichert“, keine Wiederholung ohne Internet.

## Phase 5: Schlaf, höfliche Sätze, Tempo

**R2-07 und R2-20 „schlafen 8-15 morgen“ wurde der Termin „Schlafen“.** Ursache: Das Gerät las jeden Satz mit Uhrzeit als Termin, auch Schlaf. Lösung: Ein Satz über Schlafen mit einer Zeitspanne (`SleepTalk`) wird eine Karte für die Schlafzeit: „Deine Schlafzeit auf 08:00–15:00 Uhr ändern? Das gilt dann für jeden Tag. Eine Schlafzeit nur für einen Tag gibt es nicht. Bisher: 23:00–07:00 Uhr.“ Kein neues Datenmodell, es ist die bestehende Schlafzeit. Die Nachricht bleibt auf dem Gerät.

**R2-08 Höfliche Sätze gingen ans Modell.** Ursache: „Ich habe am Dienstag um 10:30 Uhr einen Termin beim Hausarzt, Dr. Meier.“ passt nicht zu den Regeln des Geräts. Lösung: `Politeness` nimmt nur ganz bestimmte Hüllen ab („Guten Tag.“, „Ich habe … einen Termin beim …“, „Können Sie mich bitte … erinnern?“, „bitte“/„danke“ am Ende). Nur wenn der Rest dann ganz gelesen wird, gibt es eine Karte, sonst geht der Satz den alten Weg. Erinnerungen in der Höflichkeitsform („Können Sie mich bitte morgen um 9 an … erinnern?“) liest das Gerät auch danach noch nicht, die gehen weiter ans Modell (offen).

**R2-08 Tempo.** Ursache: Bis zu vier Versuche mit Pausen von 2 und 5 Sekunden, und das große Modell kam immer zuerst, auch wenn es gerade überlastet war. Lösung: Höchstens zwei Anfragen pro Satz. Hat das große Modell eine Zeitüberschreitung oder ist überlastet, kommt sofort das kleine, und für die nächsten 15 Minuten fragt DONNA zuerst das kleine (`GeminiPause`). Danach wieder das große. Die zweite Anfrage für „Vorschlag ohne Daten“ und die Umformulierung durch den Tonfilter fallen weg, wenn schon zwei Anfragen verbraucht sind. Statt einer Karte ohne Daten fragt DONNA dann nach.

**R2-12 „klausur statistik 4.1. 10 uhr, bio 7.1. 14 uhr“ ergab „Bio“.** Lösung: Die Art des ersten Teils (Klausur, Prüfung, Vorlesung, Schicht …) gilt für jeden Teil, der nur aus einem Wort besteht: „Klausur Bio“. Gewöhnliche Termine („zahnarzt“, „kino mit tom“) bleiben, wie sie sind.

**R2-18 „lernen statistik morgen 9-13“ ergab „Lernen“.** Lösung: Das Fach bleibt im Titel: „„Lernen Statistik“ als „Lernen“ nur am …“. Es zählt weiter zur Routine.

**Wie getestet:** `testR2_07` und `testR2_12` in `PersonaRun2Tests` grün ohne `XCTExpectFailure`. Neu in `BeforeRun3Tests`:
- R2-07/R2-20: „schlafen 8-15 morgen“, „ich schlaf tagsüber von 7 bis 14 uhr“, „morgen penne ich von 9 bis 16 uhr“, „schlafzeit 0-8“: Karte mit „jeden Tag“, nie das Modell, nach Bestätigen eine neue Schlafzeit und kein Termin. Nicht gefangen: „mittagsschlaf morgen 13-14 uhr“, „schlafanzug kaufen morgen“, „ich konnte nicht schlafen“, „wann schlafe ich morgen?“, „ich hab heute von 1 bis 6 schlecht geschlafen“.
- R2-08: Karls Hausarzt-Satz, „Guten Tag. Ich habe am Freitag um 14 Uhr einen Termin bei der Physiotherapie.“, „Ich habe morgen um 9 Uhr einen Termin beim Zahnarzt.“, „Hallo, ich hab am Montag um 8 Uhr einen Termin beim Augenarzt.“: Karte auf dem Gerät. Bleiben unverändert: „ich habe morgen keine zeit“, „kannst du mir helfen?“, „bitte“, „Ich habe einen Termin beim Zahnarzt vergessen“. Modellwahl: normal groß dann klein, nach einem Ausfall 15 Minuten klein dann groß, danach wieder groß; nie mehr als zwei.
- R2-12: Statistik/Bio, Mathe/Physik, Anatomie/Physiologie. Nicht geteilt: Zahnarzt neben Klausur, „kino mit tom“, kein Art-Wort vorne.
- R2-18: „lernen statistik morgen 9-13“, „morgen 10-12 lernen für bio“, „übermorgen lernen mathe 14-16 uhr“ behalten das Fach. Ohne Fach bleibt „Lernen“.
- Ganze Testreihe: 429 bestanden, 0 fehlgeschlagen, 8 übersprungen. Mac und iOS-Simulator bauen.

## Phase 6: Kleinigkeiten

**R2-13 Nach Tagen ohne DONNA sagte das Briefing nichts zur Miete.** Ursache: Das Briefing nannte nur Aufgaben, die heute fällig sind. Lösung: Hat der Nutzer seit zwei Tagen oder länger nichts geschrieben, nennt das Morgenbriefing die älteste offene Aufgabe, deren Tag vorbei ist: „Noch offen ist „Miete überweisen“. Heute erledigen oder auf einen anderen Tag legen?“ Darunter stehen die Knöpfe „Für heute eintragen“, „Auf morgen legen“ und „Aufgaben öffnen“. Es gibt keine Zahl und kein „überfällig“ oder „verpasst“. Jede Aufgabe wird nur einmal genannt. Gibt es am Morgen eine Überschneidung, kommt zuerst diese Frage, die Aufgabe am nächsten Morgen.

**R2-15 Größte Schrift.** Ursachen: Die Zeile „Schlafzeit“ stellte Wort und Uhrzeit nebeneinander, das Wort brach. Im Termin-Block war der Inhalt höher als der Block und wurde mittig abgeschnitten, deshalb fehlte oben der Titel. Lösung: In den Einstellungen steht die Uhrzeit unter dem Wort, wenn es nebeneinander nicht passt. Im Kalender kommt immer zuerst der Titel, dann die Uhrzeit, dann der Ort, und zwar nur so viel, wie in den Block passt. Aufgaben mit Uhrzeit zeigen bei Barrierefreiheits-Größen keine Uhrzeit mehr in der Zeile (die steht links an der Zeitleiste). Neue Bilder im iPhone-Simulator mit `-donna_demo YES` und größter Schrift: Einstellungen „Schlafzeit“ ganz, darunter „23:30 – 07:30“. Kalender: „Schicht im Café“ mit „15:00“, der Ort fällt weg. Für die Bilder gibt es in Demo-Builds `-donna_focus 14` (Tagesansicht beginnt um 14 Uhr). Offen: Der Platzhalter im Chat ist weiter sehr groß, Titel wie „Geburtstag…“ im Ganztags-Streifen werden weiter gekürzt.

**R2-22 „Kreatin“ und „Vitamin D3“ standen doppelt.** Lösung: Was die Karte „Noch offen für heute“ zeigt, fehlt in der Liste „Heute“ darunter. Was noch nicht dran ist, bleibt in der Liste. Auf dem Bild im Simulator stehen beide nur noch auf der Karte. Beim ersten Versuch hing die Seite (Zeitansicht um die ganze Liste), das ist behoben.

**Wie getestet:** Neu in `BeforeRun3Tests`:
- R2-13: nach 9 Tagen, nach 3 Tagen, ohne frühere Nachricht: genau eine Aufgabe (die älteste), eine Frage am Ende, keines der Wörter „überfällig“, „verpasst“, „seit“, „Tagen“. Knöpfe stimmen, „Auf morgen legen“ legt die Aufgabe auf morgen, ein zweites Mal wird sie nicht genannt. Nicht gefangen: gestern geschrieben; Aufgabe heute fällig, ohne Datum oder erledigt.
- R2-22: Die Karte zeigt die „Muss sein“-Einträge ab ihrer Zeit, vor ihrer Zeit nicht, „Laufen“ nie.
- R2-15: nur mit Bildern geprüft (siehe oben).
- Ganze Testreihe: 433 bestanden, 0 fehlgeschlagen, 8 übersprungen. Mac und iOS-Simulator bauen.
- R2-16 und R2-17 bleiben wie verlangt offen.

## Abschluss: Sätze aus Lauf 1 und 2 noch einmal

**Wie:** Alle Personen-Tests aus Lauf 1 (`PersonaTests`) und Lauf 2 (`PersonaRun2Tests`) liefen zweimal, ohne echtes Gemini: einmal auf dem Stand von Lauf 2 (Commit `ef85b8b`, eigene Arbeitskopie) und einmal auf dem neuen Stand, mit derselben Uhrzeit. Die beiden Protokolle wurden Zeile für Zeile verglichen.

**Schlechter geworden (gefunden und behoben):**
1. Bei offener Karte bekamen Sätze, die nichts mit der Karte zu tun haben, einen seltsamen Hinweis. „ok danke“ ergab „„danke“ verstehe ich hier nicht“, „ich muss noch das buch für ana bestellen“ ergab „„muss“, „buch“, „für“ verstehe ich hier nicht“, ebenso „was hab ich morgen“, „aufgabe steuer nächste woche“ und „zwischen den schichten lernen“. Ursache: der neue Hinweis aus Phase 3. Jetzt: Bei Dank, Fragen, neuen Wünschen und langen Sätzen ohne Zeit- oder Änderungswort kommt wieder der alte Hinweis „Dieser Vorschlag ist noch offen. …“. Wörter nennt DONNA nur, wenn der Satz die Karte ändern will.
2. Karl: „Ja, bitte eintragen.“ ergab „„eintragen“ verstehe ich hier nicht“. Jetzt bestätigt der Satz die Karte, ebenso „bitte eintragen“, „ja trag das ein“, „Ja, das passt.“. Nicht als Ja gelesen: „nicht eintragen“, „ja aber erst um 10“, „eintragen am freitag“.
3. Nadia: „ich schlaf tagsüber von 7 bis 14 uhr“ bei schon gesetzter Schlafzeit 7–14 bot eine Karte „auf 07:00–14:00 ändern? … Bisher: 07:00–14:00“ an. Jetzt: „Deine Schlafzeit ist schon 07:00–14:00 Uhr, jeden Tag. Da muss ich nichts ändern.“
Alle drei sind getestet (`testR2_04_WhatIsNotUnderstoodIsNamed`, `testReplay_…`). Danach ergab der Vergleich keine Verschlechterung mehr.

**Anders, aber nicht schlechter (zur Beobachtung in Lauf 3):**
- „verschieb das lernen auf morgen“ wird jetzt eine Karte statt einer Anfrage an Gemini. Die Karte warnt: „An dem Tag steht „Lernen“ schon um 18:00 Uhr.“ Das stimmt (morgen gibt es schon einen Block), kann aber verwirren.
- Karls Termin heißt „Hausarzt Dr Meier“ (ohne Punkt). Vorher wurde er gar nicht gelesen.
- „kannst du die lernblöcke für bio löschen“ ohne Lernblöcke für Bio fragt jetzt: „Welchen Eintrag meinst du?“ (Knöpfe „Lernen“ und „Klausur Bio“). Vorher wurde die Klausur gelöscht.
- Ein Block, der heute noch läuft, steht jetzt auch im Abendrückblick als offen (vorher fehlte sein Eintrag für heute ganz).

**Besser geworden (Auswahl):** Schrift größer, Datenschutz und Medikamente auf dem Gerät beantwortet (vorher Fehler 400 ohne Netz). Emres Briefing nennt die Miete. „termin am 31.2.“ fragt, statt den Zahnarzt in den März zu legen. „kino doch nicht“ bietet das Kino an. Die Nachtschicht beginnt um 23 Uhr. Lernen behält das Fach. Klausur-Listen behalten „Klausur“. „schlafen 8-15 morgen“ ändert die Schlafzeit, keine Mitteilung mehr in Nadias Schlaf. Offline gibt es einen freundlichen Satz.

**Ganze Testreihe am Ende:** 435 bestanden, 0 fehlgeschlagen, 8 übersprungen (echte Gemini-Tests), keine erwarteten Fehler mehr. Mac und iOS-Simulator bauen.

## Offen

- R2-16 (viele Mitteilungen an vollen Tagen) und R2-17 (Hinweis auf nicht Gespeichertes bei „was war nochmal morgen“), wie verlangt.
- Höfliche Erinnerungen („Können Sie mich bitte morgen um 9 an … erinnern?“) gehen weiter ans Modell.
- Größte Schrift: Platzhalter im Chat sehr groß, lange Titel im Ganztags-Streifen gekürzt.
- Lauf 3 ist nicht gestartet.

