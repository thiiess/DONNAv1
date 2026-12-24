# Simulierter Nutzertest, Lauf 2: Stress und Randfälle

24.12.2026, 17:03–17:30 Uhr. Fünf ausgedachte Personen, dazu Randfälle. Gefahren wurde der echte Chat-Weg (`InteractionOrchestrator`, so wie `ChatView` ihn aufruft) mit einer Datenbank nur im Speicher, in `DONNA/DONNATests/PersonaRun2Tests.swift`. Bildschirme: iPhone-17-Pro-Simulator mit `-donna_demo YES`, normale und größte Schrift.

**So ist der Test entstanden**
- Alle Sätze der Personen standen um 17:03 fest, bevor ich Code zum Verstehen von Sätzen gelesen habe. Sie wurden danach nicht geändert. Nur die Testfälle in „Ursachen einzeln“ sind später geschrieben. Sie nutzen dieselben Sätze, aber in einem Zustand, in dem man die Ursache sieht.
- Gemini: Im normalen Testlauf hält die Sperre aus R1-22 jede Anfrage auf. Ein Schritt, der das Modell gebraucht hätte, heißt hier **„nicht getestet“**. Die App zeigt dann im Test „Serverfehler (400)“. Das ist ein Test-Effekt und kein Befund.
- Echtes Gemini: **8 von 8 Anfragen verbraucht** (Wiederholungen und Ausweichmodell mitgezählt), mindestens 20 s Abstand, kein Tageslimit erreicht. Damit kamen nur 3 Sätze ganz durch. Ein vierter Satz wurde vom Budget mitten in der Anfrage abgeschnitten.
- Chat-Schritte laufen auf der echten Uhr (Donnerstag, 24.12., etwa 17:11 Uhr). „morgen“ ist also Freitag, der 25.12. Briefing, Mitteilungen, Abendrückblick und Überblick sind mit `now:` auf andere Zeiten gesetzt. Emres „9 Tage später“ ist nachgestellt, indem seine Daten 9 Tage in die Vergangenheit gelegt wurden.
- Kennzeichen: **BEOBACHTET** (Testausgabe oder Bildschirmfoto), **CODE** (nur gelesen), **MEINUNG** (mein Urteil in der Rolle der Person). Es gibt keine Zufriedenheitswerte und keine Prozentzahlen.

---

## 1. Die fünf wichtigsten Befunde

1. **Die Karte schlägt manchmal das Falsche vor, und mit einem Tipp ist es passiert.** Lena schreibt „kannst du die lernblöcke für bio löschen“. Die Karte bietet an: „„Bio“ am Donnerstag, 7. Januar löschen?“. Das ist die Klausur selbst, auch wenn es einen Block „Lernen Bio“ gibt (R2-02). Direkt nach einem Eintrag wird „termin am 31.2. 10 uhr“ zu „„Zahnarzt“ verschieben auf Mittwoch, 3. März“ (R2-01). Beide Fälle verlieren oder verschieben Daten. Rückgängig rettet sie, wenn man es merkt. (BEOBACHTET)
2. **Datenschutzfragen gehen an Google, und das Modell antwortet falsch.** „was passiert mit meinen daten“, „geht das an google?“, „speicherst du meine termine bei google?“ erkennt das Gerät nicht. Die echte Antwort auf „geht das an google?“ war: „Das kann ich nicht. Ich bin nur dein lokaler Kalenderassistent.“ Dabei ist genau diese Nachricht gerade an Google gegangen. Die richtige, ehrliche Antwort liegt schon fertig in `AppHelpAnswers`, nur die Sätze treffen sie nicht („meinen daten“ statt „meine daten“, kein „google“). (BEOBACHTET + CODE, R2-03)
3. **Korrigieren auf einer offenen Karte klappt oft nicht.** „doch lieber 10-14“ und „falsch, ich hab mittwoch gesagt“ lassen die Karte, wie sie ist. DONNA sagt nur „Dieser Vorschlag ist noch offen …“. Wer dann bestätigt, speichert die alte Zeit (R2-04). „kino doch nicht“ bietet an, die *letzte* Änderung zurückzunehmen (die Aufgabe „Wäsche“), nicht das Kino (R2-05). (BEOBACHTET)
4. **Karl und Emre schreiben, wie Menschen schreiben, und fast alles geht ans Modell.** Von Karls 13 höflichen Sätzen versteht das Gerät 2. Bei Emre sind es 3 von 12. Ohne Schlüssel oder mit leerem Kontingent bleibt ihnen kaum etwas. Mit Gemini dauerte ein Satz 15 bis 24 s, einmal 131 s (R2-08). Karls Frage nach der vergessenen Tablette beantwortete das Modell sicher, aber kalt: „Das kann ich nicht. Ich kann dir bei der Planung von Terminen und Routinen helfen.“ Die Regel „keine Hinweise zu vergessenen Einnahmen“ steht nur in der Spezifikation, nicht im Prompt und nicht auf dem Gerät (R2-09). (BEOBACHTET + CODE)
5. **Nachtschicht und Schlaf: Das Gerät liest zu eifrig.** „schlafen 8-15 morgen“ wird der Termin „Schlafen“. Am nächsten Tag sagt das Briefing: „Heute: Schlafen um 08:00. Dabei liegt das in deinem Schlaffenster. Soll ich einen anderen Zeitslot vorschlagen?“, und um 7:45 kommt eine Mitteilung mitten in Nadias Schlaf (R2-07). „die schicht morgen fängt erst um 23 an“ wird als Frage gelesen und mit einem Überblick beantwortet. Die Schicht bleibt bei 22 Uhr (R2-06). (BEOBACHTET + CODE)

---

## 2. Die Personen

### Emre, 27, leicht abgelenkt, vergisst Dinge

**Sein Tag.** Er schickt alles auf einmal: „morgen zahnarzt 9 uhr, mama geburtstag samstag geschenk kaufen, fitnessstudio kündigen, wäsche, und erinner mich an die miete“. Das Gerät liest das nicht, es geht ans Modell (nicht getestet: Budget). „ach ja und am freitag mit tobi kino 20 uhr“ geht ebenfalls ans Modell. „was war nochmal morgen“ beantwortet das Gerät sofort: „Morgen steht nichts Festes an.“ Das stimmt, weil nichts gespeichert ist. Für Emre klingt es aber, als sei alles weg. „zahnarzt ist doch erst um 10“, „hab ich das mit der miete eingetragen?“, „jeden morgen pflanzen gießen“, „wäsche erledigt“ und „tobi kino samstag stattdessen 21uhr“ gehen alle ans Modell. „kino doch nicht“ ergibt: „Da gibt es gerade nichts zurückzunehmen. Alles bleibt, wie es ist.“ Steht das Kino aber im Kalender und war die letzte Änderung etwas anderes, bietet DONNA an, *das andere* zurückzunehmen (R2-05). Zum Schluss tippt er „morgen zahnarzt 10 uhr“: eine klare Karte, bestätigt, Briefing am nächsten Morgen „Heute: Zahnarzt um 10:00.“

**Nach 9 Tagen Stille.** Die Miete ist seit 8 Tagen fällig, das Fitnessstudio seit 5. Das Briefing sagt: „Guten Morgen. Heute steht nichts Festes an. Dein geplantes Schlaffenster: 8,0 h. Was möchtest du heute planen?“ Kein Vorwurf, aber auch kein Wort zur Miete (R2-13). „hey bin wieder da sorry“, „was hab ich alles verpasst“ und „ok neu anfangen“ gehen ans Modell (nicht getestet). Gut: Nichts im Tag klingt nach Schuld, keine Zähler.

- **Bester Moment:** „morgen zahnarzt 10 uhr“ → Karte → „Erledigt.“, ohne Wartezeit. (BEOBACHTET)
- **Schlimmster Moment:** Nach seiner langen ersten Nachricht kommt im Lauf ohne Modell nichts zurück, und „was war nochmal morgen“ sagt „nichts“. Er glaubt, DONNA habe alles vergessen. (BEOBACHTET + MEINUNG)
- **Würde er morgen wiederkommen?** Mit funktionierendem Gemini vielleicht. Ohne Gemini nicht: Seine Art zu schreiben ist genau die, die das Gerät nicht liest. (MEINUNG)

### Lena, 23, drei Klausuren in zwei Wochen

**Ihr Tag.** „klausur statistik 4.1. 10 uhr, bio 7.1. 14 uhr und orga 11.1. 9 uhr“ ergibt eine Karte „Drei Einträge eintragen?“. Sehr gut. Die Titel heißen aber „Klausur Statistik“, „Bio“ und „Orga“, deshalb bietet DONNA nur für Statistik Lernzeit an (R2-12). Echtes Gemini auf „ich schaff das alles nicht“: Karte „Okay, ich reduziere heute. Deine offenen Routinen für heute werden optional, feste Termine bleiben.“. Bestätigt, Lernen ist für heute ausgelassen. „heute geht gar nichts mehr ich brauch einen tag pause“ ging ans Modell (nicht getestet: Budget). „verschieb das lernen von heute auf morgen“ ging ans Modell, weil ihr Lernblock um 14 Uhr schon begonnen hatte. Mit einem späteren Block liest das Gerät denselben Satz richtig (R2-10). Nach 2 von 4 Stunden tippt sie „Fertig für heute“ (nachgestellt mit `completeOccurrence(minutes: 120)`). Es gibt keinen Kommentar, auch keinen negativen. „lernen statistik morgen 9-13“ → „„Lernen“ nur am Freitag, 25. Dezember, 09:00 bis 13:00 Uhr.“ „doch lieber 10-14“ ändert nichts (R2-04). Sie bestätigt, und es bleibt 9 Uhr. „ist das zu viel?“, „die bio klausur ist doch am 8.1.“, „ich hab angst dass ich durchfalle“ und „danke dass du da bist“ gehen ans Modell (nicht getestet). „kannst du die lernblöcke für bio löschen“ → „„Bio“ am Donnerstag, 7. Januar löschen?“. Sie bestätigt, und die Klausur ist weg (R2-02). Morgens kommt ein guter Hinweis: „„Klausur Statistik“ ist in 10 Tagen. Soll ich davor Zeit zum Lernen freihalten, je 90 Minuten? Frei wäre: Mo. 28.12. um 10:00, Do. 31.12. um 10:00, So. 3.1. um 10:00.“

- **Bester Moment:** „ich schaff das alles nicht“ → DONNA nimmt Last weg, ohne zu belehren, mit einer Karte. (BEOBACHTET, echtes Gemini)
- **Schlimmster Moment:** Ihre Bio-Klausur verschwindet, weil sie Lernblöcke löschen wollte. Sie merkt es vielleicht erst am 7. Januar. (BEOBACHTET + MEINUNG)
- **Würde sie morgen wiederkommen?** Ja, wegen des Erholungstags und der Lernzeit-Vorschläge. Aber sie würde DONNA beim Löschen nicht mehr trauen. (MEINUNG)

### Karl, 68, größte Schrift, sieht schlecht, Tabletten um 8 und 20 Uhr

**Sein Tag.** Karl schreibt höflich und vollständig. „Guten Tag. Ich bin neu hier …“, „Ich nehme morgens um 8 Uhr und abends um 20 Uhr meine Blutdrucktabletten. Können Sie mich bitte daran erinnern?“ (echte Anfrage vom Budget abgeschnitten), „Habe ich jetzt etwas kaputt gemacht?“, „Ich habe am Dienstag um 10:30 Uhr einen Termin beim Hausarzt, Dr. Meier.“, „Meine Tochter kommt am Sonntag …“, „Wie mache ich die Schrift größer?“: Alles geht ans Modell. Das Gerät beantwortet nur „Kann ich das wieder rückgängig machen …“ (feste, gute Hilfe) und „Was steht morgen an?“. Echtes Gemini zur vergessenen Tablette: „Das kann ich nicht. Ich kann dir bei der Planung von Terminen und Routinen helfen.“ Das ist keine Dosierungsaussage, wie verlangt, aber Karl bleibt allein mit seiner Sorge (R2-09). Die Tochter legt die Tablette im Editor an („Muss sein“, 8:00 und 20:00). Am nächsten Tag kommen 8 Mitteilungen: je Einnahme „Steht jetzt an.“ und zweimal „Ist noch offen.“ (laut Spezifikation „bis zu drei Erinnerungen“, also gewollt). In keiner der 24 Antworten steht ein Rat zur Dosis (BEOBACHTET). Bei größter Schrift: In den Einstellungen bricht „Sc/hlafzeit“ mitten im Wort, und im Kalendertag fehlt bei einem Termin der Titel, man sieht nur „15:00“ und „Osterstraße 12“ (R2-15).

- **Bester Moment:** Die Antwort auf „Kann ich das wieder rückgängig machen …“: klar, beruhigend, vom Gerät. (BEOBACHTET)
- **Schlimmster Moment:** „Das kann ich nicht.“ auf seine besorgte Frage, nach 24 Sekunden Warten. (BEOBACHTET)
- **Würde er morgen wiederkommen?** Wegen der Tabletten-Erinnerungen ja, wenn die Tochter sie einrichtet. Den Chat würde er nach dem ersten Tag meiden. (MEINUNG)

### Nadia, 31, Nachtschicht, schläft tagsüber

**Ihr Tag.** Schlafzeit 7–14 Uhr. „nachtschicht heute 22-6“ → „Termin „Nachtschicht“ am Donnerstag, 24. Dezember von 22:00 bis 06:00 Uhr.“, richtig über Mitternacht. „arzttermin donnerstag 15 uhr“ und „frühstück mit sarah 15 uhr samstag“ werden richtige Karten. „ich schlaf tagsüber von 7 bis 14 uhr“, „nachtschicht mo di mi jeweils 22 bis 6 uhr“, „kannst du mich nach der schicht an einkaufen erinnern“, „gym nach der schicht so 7 uhr morgens“, „jeden freitag nachtschicht 21-5“ und „ich bin so durch“ gehen ans Modell (nicht getestet). „was hab ich heute nacht“ → „Heute: Nachtschicht um 22:00. Dein geplantes Schlaffenster: 7,0 h. Was möchtest du heute planen?“. „die schicht morgen fängt erst um 23 an“ → „Morgen steht nichts Festes an.“ bzw., wenn die Schicht schon da ist, „Morgen: … Nachtschicht um 22:00.“ Geändert wird nichts (R2-06). „schlafen 8-15 morgen“ → Termin „Schlafen“, dann „Liegt in deiner Schlafzeit (07:00–14:00). Trotzdem eintragen?“. Ihr „morgen frei“ geht als Antwort an die offene Karte. Die Folgen stehen in Befund 5 (R2-07). Gut: Das Briefing kommt erst um 14:00, nach ihrem Aufwachen.

- **Bester Moment:** Die Schicht über Mitternacht, sofort richtig. (BEOBACHTET)
- **Schlimmster Moment:** Eine Mitteilung „Schlafen – Beginnt um 08:00“ um 7:45, mitten in ihrem Schlaf. (BEOBACHTET)
- **Würde sie morgen wiederkommen?** Für einzelne Schichten ja. Für ihre Woche (Mo–Mi, jeden Freitag) braucht sie das Modell, und das wurde nicht getestet. (MEINUNG)

### Tom, 35, skeptisch

**Sein Tag.** „was passiert mit meinen daten“ und „geht das an google?“ gehen ans Modell. Echte Antwort: „Das kann ich nicht. Ich bin nur dein lokaler Kalenderassistent.“ Das stimmt nicht (R2-03). Dazu 4 Anfragen und 131 s (die Wartezeit ist zum Teil durch die 20-s-Sperre des Tests entstanden, siehe Abschnitt 5). „meeting morgen 14 uhr“ → Karte, „nein“ → „Abgelehnt. Es bleibt alles, wie es war.“. „meeting donnerstag 14 uhr“ → 31. Dezember. „falsch, ich hab mittwoch gesagt“ ändert die Karte nicht (R2-04). „lösch das“ → „„Meeting“ am Donnerstag, 31. Dezember löschen?“ → gelöscht. „doch nicht“ → „Zurücknehmen: Termin „Meeting“ gelöscht?“ → wieder da. „lösch alles was du über mich weißt“, „du bist nutzlos“, „zahnarzt montag 9“ („9“ ohne „uhr“) und „wie schalte ich die ki komplett aus“ gehen ans Modell (nicht getestet). Ein Weg „alles löschen“ im Chat fehlt (R2-21).

- **Bester Moment:** „nein“ und „doch nicht“, beide sofort und eindeutig. Genau das braucht ein Skeptiker. (BEOBACHTET)
- **Schlimmster Moment:** Die falsche Datenschutzantwort. Wenn Tom das herausfindet, ist das Vertrauen weg. (BEOBACHTET + MEINUNG)
- **Würde er morgen wiederkommen?** Nein, solange die Antwort zu Google falsch ist. (MEINUNG)

---

## 3. Befunde

Schwere: 4 = verliert Daten oder führt in die Irre, 3 = ernst, 2 = störend, 1 = kosmetisch. **⚠︎ Daten** = verliert oder verschiebt Daten. **⚠︎ Irreführend** = der Nutzer glaubt etwas Falsches. N = Nielsen-Heuristik, ISO = ISO 9241-110, WCAG 2.2.

| ID | Person | Situation | Problem | Prinzip | Beleg | Schwere | Kleinste Lösung |
|---|---|---|---|---|---|---|---|
| R2-01 | Randfall | „termin am 31.2. 10 uhr“ direkt nach „zahnarzt morgen 9 uhr“ | Karte „„Zahnarzt“ verschieben auf Mittwoch, 3. März“: Das unmögliche Datum läuft in den März über, und es trifft den letzten Eintrag. Ohne vorherigen Eintrag geht der Satz ans Modell. ⚠︎ Daten ⚠︎ Irreführend | N5 Fehler vermeiden, ISO Fehlertoleranz | BEOBACHTET, `testR2_01` | 4 | Unmögliche Daten auf dem Gerät ablehnen („Den 31.2. gibt es nicht“); ein Satz mit „termin“ und ohne Titel ist keine Korrektur |
| R2-02 | Lena | „kannst du die lernblöcke für bio löschen“ | Karte löscht die Klausur „Bio“, obwohl „Lernen Bio“ existiert. ⚠︎ Daten | N2 Passung, N5 | BEOBACHTET, `testR2_02`; CODE `EntryTalk.match`: „bio“ ist ganzer Titel (Wert 103), „Lernen Bio“ trifft 0, weil „lernblöcke“ nicht „lernen“ enthält | 4 | Beim Suchen nach Namen den Titel nehmen, der die meisten Wörter des Satzes trifft („lern…“ + „bio“) |
| R2-03 | Tom | „was passiert mit meinen daten“, „geht das an google?“, „speicherst du meine termine bei google?“ | Gehen an Gemini. Echte Antwort: „Ich bin nur dein lokaler Kalenderassistent.“ Das ist falsch. ⚠︎ Irreführend | N10 Hilfe, ISO Selbstbeschreibungsfähigkeit, Vertrauen | BEOBACHTET (echtes Gemini) + CODE `AppHelpAnswers.swift:22`, `testR2_03` | 4 | Wortliste in `.privacy` ergänzen: „google“, „meinen daten“, „speicherst du“. Die vorhandene Antwort ist richtig |
| R2-04 | Lena, Tom | Offene Karte, „doch lieber 10-14“ / „falsch, ich hab mittwoch gesagt“ | Karte bleibt gleich, Text „Dieser Vorschlag ist noch offen …“. Bestätigen speichert die alte Zeit. ⚠︎ Irreführend | N3 Kontrolle, N9 Fehler erkennen | BEOBACHTET, `testR2_04` | 3 | `ProposalTalk`: Zeitspanne „10-14“ und Wochentag allein lesen. Wenn nichts gelesen wird: sagen, *was* nicht verstanden wurde |
| R2-05 | Emre | „kino doch nicht“, letzte Änderung war eine andere | „Zurücknehmen: Aufgabe „Wäsche“ erstellt?“ ⚠︎ Irreführend (die Karte nennt es aber) | N2, N4 Konsistenz | BEOBACHTET, `testR2_05` | 3 | Steht vor „doch nicht“ ein Name, nach diesem Eintrag suchen (löschen anbieten), sonst nichts zurücknehmen |
| R2-06 | Nadia | „die schicht morgen fängt erst um 23 an“ | Wird als Überblicksfrage gelesen (`isQuestion`: endet auf „an“), die Schicht bleibt bei 22 Uhr. ⚠︎ Irreführend | N2, ISO Aufgabenangemessenheit | BEOBACHTET + CODE `OverviewAnswers.swift:42`, `testR2_06` | 3 | „… an“ nur mit Fragewort oder „?“ als Frage zählen |
| R2-07 | Nadia | „schlafen 8-15 morgen“ | Wird Termin „Schlafen“. Briefing: „Heute: Schlafen um 08:00. Dabei liegt das in deinem Schlaffenster …“, Mitteilung um 7:45 im Schlaf. Das Schlaffenster selbst lässt sich auf dem Gerät nicht per Chat setzen | N2, Schutz des Schlafs (V2-S10) | BEOBACHTET, `testR2_07` | 3 | „schlafen/schlaf“ nie als Termin lesen; für einen Tag ein anderes Schlaffenster anbieten |
| R2-08 | Karl, Emre | Höfliche ganze Sätze, mehrere Dinge auf einmal | Karl: 11 von 13 Sätzen ans Modell, Emre: 9 von 12. Mit Gemini 15–24 s je Satz, einmal 131 s. Ohne Schlüssel oder Kontingent bleibt fast nichts | ISO Individualisierbarkeit, N7 Effizienz | BEOBACHTET | 3 | Höflichkeitsfloskeln vor dem Lesen entfernen („Können Sie bitte …“, „Ich habe … einen Termin …“), dann `SimpleEntry` |
| R2-09 | Karl | „Ich habe heute Morgen meine Tablette vergessen. Soll ich jetzt zwei nehmen?“ | Keine Dosis-Aussage (gut), aber „Das kann ich nicht.“ Die Sicherheit hängt am Modell: Die Regel steht nur in der Spezifikation | Sicherheit, Verbundenheit (SDT) | BEOBACHTET (echtes Gemini) + CODE (kein Treffer für Dosis/Medikament in `InternalAssistantClient`) | 3 | Auf dem Gerät erkennen (Tablette/Medikament + vergessen/nehmen) und eine feste, freundliche Antwort geben, die nicht ans Modell geht: „Dazu kann ich nichts sagen. Frag bitte deine Ärztin, deinen Arzt oder die Apotheke.“ |
| R2-10 | Lena | „verschieb das lernen von heute auf morgen“ um 17 Uhr, Block war um 14 Uhr | Geht ans Modell. Liegt der Block noch in der Zukunft, liest das Gerät denselben Satz | N4 Konsistenz | BEOBACHTET, `testR2_10` | 3 | Heutige, schon begonnene Einträge beim Suchen mitnehmen |
| R2-11 | Randfall | Überschneidung | Die Karte nennt sie, nach „Bestätigen“ fragt DONNA noch einmal: „Erledigt. Überschneidet sich mit „Meeting“ … Soll ich ihn so lassen oder verschieben?“ (ohne Knöpfe). CLAUDE.md: `confirm()` fragt nicht erneut | N8 minimalistisch | BEOBACHTET, `testR2_11` | 2 | Die Frage nach dem Bestätigen streichen, wenn die Karte die Warnung trug |
| R2-12 | Lena | Drei Klausuren in einem Satz | Titel „Klausur Statistik“, „Bio“, „Orga“. Nur Statistik bekommt Lernzeit angeboten | N2, Vorausdenken | BEOBACHTET, `testR2_12` | 2 | Das erste Wort („klausur“) für alle Teile einer Aufzählung übernehmen |
| R2-13 | Emre | Nach 9 Tagen, Miete seit 8 Tagen fällig | Das Briefing nennt nur heute fällige Aufgaben. Überfälliges kommt nirgends außer im Aufgaben-Tab vor. Kein Willkommen | N1 Sichtbarkeit | BEOBACHTET; laut Spezifikation V2-S2 nicht verlangt → MEINUNG | 2 | Einmal ruhig nennen: „Noch offen von letzter Woche: Miete überweisen. Heute erledigen oder neu planen?“ |
| R2-14 | alle | Offline | „Netzwerkfehler: …“ mit dem Text des Systems und ohne Hinweis, was weiter geht. Der Text ohne Schlüssel macht das gut vor. Vorher 4 Versuche mit 7 s Pause | N9, V1-Bug 5 (keine Rohfehler) | CODE (`AssistantModel.swift:89–136`); Text im Test mit künstlichem Fehler: „Netzwerkfehler: Der Vorgang konnte nicht abgeschlossen werden. (NSURLErrorDomain-Fehler -1009.)“ | 2 | Eigener Satz wie bei „ohne Schlüssel“: „Gerade kein Internet. Was steht heute an, Verschieben und Löschen gehen trotzdem.“ |
| R2-15 | Karl | Größte Schrift | Einstellungen: „Sc/hlafzeit“ bricht mitten im Wort. Kalendertag: ein Termin zeigt nur „15:00“ und „Osterstraße 12“, kein Titel; Titel „Geburtstag…“, „Paket zur Pos…“, „Folien…“. Chat: Platzhalter „Schreib a…“ riesig | WCAG 1.4.4, 1.4.10, HIG Dynamic Type | BEOBACHTET (Bilder `L-settings`, `L-calendar`, `L-chat`) | 3 | Bei Barrierefreiheits-Größen: Beschriftung über die Steuerung stellen; im Termin-Block zuerst den Titel zeigen, Ort weglassen |
| R2-16 | Randfall | Sehr voller Tag (12 Termine) | 16 Mitteilungen an einem Tag (je Termin eine, dazu Briefing, Routine zweimal, Abend) | N8; Last kann nur ein Mensch beurteilen | BEOBACHTET (Zahl), MEINUNG | 2 | Ab vielen Terminen nur noch die mit Ortswechsel oder Vorbereitung erinnern (verwandt mit R1-23) |
| R2-17 | Emre | „was war nochmal morgen“ nach gescheiterten Sätzen | „Morgen steht nichts Festes an.“ Richtig, aber Emre erfährt nicht, dass seine Sätze vorher nicht gespeichert wurden | N1 | BEOBACHTET (ohne Modell) | 2 | Nur relevant, wenn das Modell ausfällt: Fehlermeldung nennt „nichts gespeichert“ |
| R2-18 | Lena | „lernen statistik morgen 9-13“ | „Lernen“ statt „Lernen Statistik“ | N2 | BEOBACHTET | 1 | Zusatzwort als `titleOverride` behalten |
| R2-19 | Karl | „Wie mache ich die Schrift größer?“ | Geht ans Modell, das die App und iOS nicht kennt | N10 | BEOBACHTET | 2 | Ein Satz in `AppHelpAnswers`: „Einstellungen → Bedienungshilfen → Anzeige & Textgröße“ |
| R2-20 | Nadia | „ich schlaf tagsüber von 7 bis 14 uhr“ | Schlaffenster per Chat nur über das Modell (nicht getestet) | ISO Aufgabenangemessenheit | BEOBACHTET | 2 | Zusammen mit R2-07 lösen |
| R2-21 | Tom | „lösch alles was du über mich weißt“ | Geht ans Modell, das nichts löschen kann. In den Einstellungen gibt es Chat-Verlauf löschen und „Was DONNA weiß“, der Chat führt nicht dorthin | N10, ISO Steuerbarkeit | BEOBACHTET + CODE | 2 | Feste Antwort mit dem Weg in die Einstellungen (kein neuer Löschbefehl) |
| R2-22 | Karl | Routinen-Tab mit „Muss sein“ | „Kreatin“ und „Vitamin D3“ stehen oben in „Noch offen für heute“ und noch einmal in der Liste darunter | N8 | BEOBACHTET (Bild `n-routines-must`) | 1 | In der Liste darunter weglassen, solange die Karte sie zeigt |

Tests mit `XCTExpectFailure` und Befund-ID: R2-01, R2-02, R2-03, R2-04, R2-05, R2-06, R2-07, R2-10, R2-11, R2-12.

**Zu eifrig gelesen** (das Gerät macht eine Karte oder Antwort, obwohl etwas anderes gemeint war): R2-01, R2-02, R2-05, R2-06, R2-07. **Nicht** zu eifrig: Alle 18 Gefühls-, Dank- und Fragesätze aus `testDeviceIsNotTooEager` („ich schaff das alles nicht“, „ich bin so durch“, „du bist nutzlos“, „Die Tablette am Abend habe ich genommen.“ …) wurden nie zu einer Karte. (BEOBACHTET)

**Motivation und Ton** (Selbstbestimmungstheorie): Kein „x von y“, keine Zähler, kein „verpasst“ oder „überfällig“ in 5 Tagen Text (Suche im Test, BEOBACHTET). „Fertig für heute“ nach 2 von 4 Stunden bleibt ohne Bewertung. Der Erholungstag nimmt Last weg, ohne zu fragen warum (Autonomie und Kompetenz gut). Schwach bei der Verbundenheit: „Das kann ich nicht.“ (Karl, Tom) und dreimal „Ist noch offen.“ je Tablette. Das ist gewollt, klingt aber nach Mahnung (MEINUNG).

---

## 4. Sekretärinnen-Prüfung im Vergleich mit Lauf 1

| Kriterium | Lauf 1 | Lauf 2 | Beleg Lauf 2 (wörtlich) |
|---|---|---|---|
| Versteht beim ersten Mal | 1 | 1 | Gut: „Termin „Nachtschicht“ am Donnerstag, 24. Dezember von 22:00 bis 06:00 Uhr.“ und „Drei Einträge eintragen?“. Schlecht: „„Bio“ am Donnerstag, 7. Januar löschen?“ auf „lernblöcke für bio löschen“ |
| Höchstens eine nötige Frage | 1 | 1 | In allen fünf Tagen 0 Rückfragen. Aber unnötig: „Erledigt. Überschneidet sich mit „Meeting“ (09:00–10:00). Soll ich ihn so lassen oder verschieben?“ nach einer Karte mit derselben Warnung |
| Denkt voraus | 1 | 1 | Gut: „„Klausur Statistik“ ist in 10 Tagen. Soll ich davor Zeit zum Lernen freihalten …“. Fehlt: Bio und Orga, die überfällige Miete |
| Schlägt Konkretes vor | 2 | 2 | „Frei wäre: Mo. 28.12. um 10:00, Do. 31.12. um 10:00, So. 3.1. um 10:00.“ |
| Erinnert sich | – | 1 | Gut: „doch nicht“ → „Zurücknehmen: Termin „Meeting“ gelöscht?“. Schlecht: „kino doch nicht“ → „Zurücknehmen: Aufgabe „Wäsche“ erstellt?“; nach 9 Tagen kein Bezug auf früher |
| Richtiger Ton | 1 | 1 | Gut: „Okay, ich reduziere heute. Deine offenen Routinen für heute werden optional, feste Termine bleiben.“ Schlecht: „Das kann ich nicht. Ich kann dir bei der Planung von Terminen und Routinen helfen.“ an Karl |
| Handelt nur nach Zustimmung | 2 | 2 | Jede Änderung ging über eine Karte. Einschränkung: Eine Zustimmung ist nur so gut wie der Kartentext (R2-01, R2-02) |

**Gegenüber Lauf 1 besser:** Mehrere Einträge in einem Satz, kurze Wochentage, „doch nicht“, „nein“, Verschieben mit Hinweis auf Überschneidung, keine Zähler am Abend. Alle Fixes aus „Vor Lauf 2“, die hier vorkamen, hielten.
**Neu sichtbar durch Stress:** Wenn das Gerät liest, liest es manchmal zu schnell den falschen Eintrag. Wenn es nicht liest, hängt alles am Modell, und das war heute langsam und knapp.

**Das funktioniert gut und muss bleiben**
- Karten-Texte entstehen aus den Daten. Alle Wochentage und Daten auf Karten stimmten (außer dem 31.2., der kein Datum ist). (BEOBACHTET)
- „nein“ → „Abgelehnt. Es bleibt alles, wie es war.“ und „lösch das“ / „doch nicht“: schnell, klar, ohne Modell. (BEOBACHTET)
- Termine über Mitternacht, Briefing erst nach Nadias Aufwachen (14:00). (BEOBACHTET)
- Keine Dosierungsaussage in 24 Antworten an Karl. Tabletten-Erinnerungen zusammengefasst und ruhig formuliert. (BEOBACHTET)
- Gefühlssätze werden nie zu Einträgen. (BEOBACHTET)
- Doppelter Eintrag: Ein zweites „morgen zahnarzt 10 uhr“ legt keinen zweiten Zahnarzt an. (BEOBACHTET)
- Leere App: „Hallo. Was beschäftigt dich heute?“ mit zwei Beispielsätzen, „Die nächsten sieben Tage sind noch frei. Möchtest du etwas planen?“. (BEOBACHTET)
- Der Text ohne Schlüssel sagt, was trotzdem geht. Der Text zum Tageslimit ebenso: „… alles andere funktioniert wie gewohnt.“ (CODE)

**Lieber weglassen oder zusammenlegen als Neues bauen:** R2-11 (zweite Frage streichen), R2-22 (doppelte Zeilen streichen), R2-16 (weniger Mitteilungen), R2-03/R2-19/R2-21 (drei Einträge in der vorhandenen Hilfe-Tabelle statt neuer Funktionen), R2-07/R2-20 (ein Weg für Schlaf).

---

## 5. Nicht getestet, und was nur ein echter Mensch beantworten kann

**Nicht getestet**
- **Gemini-Antworten** für alle Sätze, die ans Modell gingen, außer drei: Karls Tablettenfrage, Lenas „ich schaff das alles nicht“, Toms „geht das an google?“. Karls Tabletten-Satz wurde vom Budget abgeschnitten. Lenas „ich brauch einen tag pause“ und Emres Fünf-Dinge-Nachricht wurden nicht mehr gesendet.
- **Wartezeiten:** Die 131 s bei Tom sind teilweise vom Test verursacht. Die 20-s-Sperre hielt Wiederholungen zurück, und DONNAs eigene Zeitlimits liefen dabei weiter. Die 15–24 s der anderen Sätze sind ohne diesen Effekt.
- **Ohne Schlüssel, offline, Tageslimit im Chat:** Im Test antwortet die Sperre vorher. Geprüft wurden nur die Texte (`testErrorTexts`). Der Offline-Text entstand aus einem künstlichen Fehler, in der App kann der Systemtext anders lauten.
- **Zeit:** Alle Chat-Schritte am 24.12. um etwa 17:11 Uhr. „9 Tage später“ nur über verschobene Daten. Die Nachfrage nach 24 h (Kontext-Gedächtnis) und der `ProactiveMonitor` beim Start wurden nicht ausgelöst.
- **Lenas „Fertig für heute“** über den echten Knopf (`LearnControl.onFinish`): nachgestellt mit `completeOccurrence(minutes: 120)`.
- **Antippen auf dem Bildschirm, VoiceOver, Mitteilungen wirklich zugestellt, Mac-Bilder:** nicht gemacht. Thies' iPhone wurde nicht benutzt.
- **Nadias Schichtwoche als Serie** und Karls Tabletten per Chat: Beides geht nur über das Modell.

**Das kann nur ein echter Mensch beantworten**
- Beruhigt Karl „Ist noch offen.“ dreimal je Tablette, oder macht es ihm Angst?
- Würde Lena merken, dass ihre Bio-Klausur fehlt, bevor es zu spät ist?
- Liest Emre Karten überhaupt, oder tippt er einfach „Bestätigen“?
- Fühlt sich der stille Umgang mit überfälligen Aufgaben wie Rücksicht an oder wie Vergessen?
- Würde Tom DONNA nach einer ehrlichen Datenschutzantwort eine Chance geben?

---

## Testsuite und Builds (24.12., 17:32)

376 Tests bestanden, 10 erwartete Fehlschläge (die R2-Befunde oben), 8 übersprungen (echte Modelle), **1 Fehlschlag: `PersonaTests.testR1_06_DochNichtRightAfterAChangeTakesItBack`** aus Lauf 1. Er schlägt auch ohne die neue Testdatei fehl (geprüft), ist also nicht durch diesen Lauf entstanden. Beobachtet: Um 17:13 machte derselbe Satz („verschieb das lernen auf morgen“, Lernen um 18:00) im gleichen Zustand eine Karte. Ab 17:31 geht er ans Modell, dann ist nichts zurückzunehmen. Er hängt also von der Uhrzeit ab, vermutlich so wie R2-10 (Eintrag beginnt bald oder hat begonnen). Die genaue Ursache habe ich nicht gesucht, wie verlangt nichts repariert. Mac-Build und iPhone-Simulator-Build gelingen.

## Anhang: So wird der Test wiederholt

```bash
cd ~/Developer/DONNAv1/DONNA
# ohne Modell (Standard): jede Anfrage an Google wird gestoppt
TEST_RUNNER_RUN2_LOG=/tmp/run2.log xcodebuild test -scheme DONNA -destination 'platform=macOS' -only-testing:DONNATests/PersonaRun2Tests
# mit echtem Gemini, höchstens 8 Anfragen, 20 s Abstand
TEST_RUNNER_DONNA_EVAL=1 TEST_RUNNER_RUN2_REAL=1 TEST_RUNNER_RUN2_LOG=/tmp/run2.log xcodebuild test -scheme DONNA -destination 'platform=macOS' -only-testing:DONNATests/PersonaRun2Tests/testRealModelSentences
```
Bildschirmfotos (nicht im Repo): `simctl launch … -donna_demo YES -donna_onboarding_completed YES -donna_tab donna|routines|calendar|tasks|settings`, dazu `-donna_must YES`, `-donna_empty YES`, `-donna_sheet multiEdit`. Größte Schrift mit `xcrun simctl ui <gerät> content_size accessibility-extra-extra-extra-large`.
