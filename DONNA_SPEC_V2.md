# DONNA — Specification V2.0
### Erweiterungen, UX-Verbesserungen & Produktstrategie

> **Status:** Planung · Basis ist DONNA V1 (nach Session 14 auf GitHub)
> **Voraussetzung:** DONNA_SPEC.md V2.1 vollständig implementiert + auf GitHub gepusht
> **Philosophie:** Gleiche Kernprinzipien wie V1 – Consent-first, deterministisch, transparent
> **Leitfrage für jede neue Funktion:** „Würde jemand der sich schwer mit Organisation tut,
>  dieses Feature verstehen und nutzen – ohne sich überfordert zu fühlen?"

---

## Das Fundament: Für Menschen die sich schwer organisieren

Dies ist kein Zusatz. Es ist das Fundament von dem alle Entscheidungen abgeleitet werden.

**Was diese Menschen brauchen:**
- Maximal 1 Vorschlag gleichzeitig – nie überfordern
- Kleine Schritte statt großer Pläne
- Keine Bewertung, keine Schuldgefühle
- Erinnerungen die einladen, nicht alarmieren
- Erfolge sachlich benennen – keine Gamification

**Was DONNA bewusst NICHT baut (und das ist Stärke, nicht Schwäche):**
- ❌ Gamification: Kein Streak-Counter, keine Badges, keine Punkte. Streaks erzeugen Guilt. Einzige Ausnahme seit 16.12.2026 (Wunsch von Thies): Himmelsfunde, siehe unten. Nichts geht verloren, nichts Fehlendes wird erwähnt.
- ❌ Kollaboration: Keine geteilten Routinen, keine Team-Features. Zerstört Consent-first.
- ❌ Vollautomatische Wochenpläne: Überfordern und werden nie so bestätigt wie schrittweise aufgebaute Strukturen.
- ❌ Bidirektionaler Kalender-Sync (CalDAV): Fremde Datenqualität, komplexe Merge-Konflikte. Stattdessen: read-only Import via EventKit (siehe V2-S6b).

**DONNAs Einzigartigkeit:** Das einzige System das aktiv weniger zeigt als vorhanden ist –
und das ist die richtige Entscheidung für diese Zielgruppe.

---

## V2 Roadmap – Übersicht

| Session | Inhalt | Priorität |
|---|---|---|
| V2-S1 | Code-Cleanup + CommandHandler Stubs | 🔴 Pflicht |
| V2-S2 | Morgenbriefing + Wochenzusammenfassung | 🔴 Pflicht |
| V2-S3 | Erschöpfungs-Modus + Kontextuelles Gedächtnis | 🔴 Pflicht |
| V2-S4 | Vorschlag bearbeiten + Chat-Verbesserungen | 🟡 Hoch |
| V2-S5 | Smarte Mustererkennung + Energie-Profil | 🟡 Hoch |
| V2-S6 | Fehlende Datenmodelle (prepTime, Someday, Dependencies) | 🟡 Hoch |
| V2-S6b | EventKit Integration – Kalender-Import read-only | 🟡 Hoch |
| V2-S7 | DONNA-Tab Redesign + Leere Zustände + Micro-Interactions | 🟡 Hoch |
| V2-S8 | KI-Verbesserungen (Konfidenz, Zeitton, Kumulativer Stress) | 🟢 Mittel |
| V2-S9 | WidgetKit + Siri Shortcuts + Live Activities | 🟢 Mittel |
| V2-S10 | Apple Health Integration (read-only) + Focus Modes | 🟢 Mittel |
| V2-S11 | Ton-Richtlinien V2 + System-Prompt Verbesserungen | 🟢 Mittel |
| V2-S12 | CloudKit Sync (mit paid Developer Account) | 🔵 Später |
| V2-S13 | Testing + Bug-Fixes + GitHub Release V2 | 🔴 Pflicht |

---

## V2-S1: Code-Cleanup

Bevor neue Features gebaut werden, wird der V1-Code bereinigt.

**Aufgaben:**
- Alle `// TODO:` Markierungen reviewen und umsetzen oder dokumentieren
- Unused imports entfernen
- CommandHandler Stubs mit echter SwiftData-Logik befüllen
- SwiftData direkte Writes aus UI-Schichten entfernen → CommandHandler
- Einheitliche Fehlerbehandlung in allen AI-Clients
- Doppelte Logik konsolidieren (ProactiveMonitor vs. PatternExtractor)
- Test-Coverage erhöhen: ConflictDetector, RoutineScheduler, ProfileUpdater

---

## V2-S2: Morgenbriefing + Wochenzusammenfassung

### Morgenbriefing
Push-Benachrichtigung zur konfigurierbaren Zeit (default: 8:00 Uhr).
Beim Öffnen der App: Briefing-Karte ganz oben im DONNA-Tab.

**Inhalt:**
- Anzahl Termine heute + wichtigster Termin
- Offene Routinen für heute
- Schlafqualität letzte Nacht (falls SleepWindow vorhanden)
- Eventuelle Konflikte
- Genau eine Frage oder ein Vorschlag

**Beispiel:**
> *„Guten Morgen. Heute: Arzttermin um 14 Uhr, Lernblock geplant, Sport offen.
> Dein Schlaf war 6,5h. Achtung: Lernblock und Arzttermin überschneiden sich.
> Soll ich den Lernblock verschieben?"*

**Technisch:**
- `ProactiveMonitor` generiert Briefing täglich morgens
- `NotificationScheduler` sendet Push zur konfigurierten Zeit
- Briefing als `ChatMessage(role: .assistant, outputType: .interpretation)` gespeichert
- Kollabierbar nach dem Lesen

### Wochenzusammenfassung
Jeden Sonntagabend (konfigurierbar):

**Beispiel:**
> *„Diese Woche: 4 von 5 Lernblöcken erledigt, Sport 2× gemacht. Schlaf Ø 6,8h – stabil.
> Nächste Woche: Prüfung am Donnerstag – soll ich mehr Lernzeit einplanen?"*

---

## V2-S3: Erschöpfungs-Modus + Kontextuelles Gedächtnis

### Erschöpfungs-Modus

**Trigger-Phrasen (DONNA erkennt automatisch):**
- „Ich bin erschöpft" / „Ich mache heute Pause" / „Ich bin krank"
- „Ich schaffe das heute nicht" / „Zu viel gerade"

**DONNAs Reaktion:**
1. Bestätigt ohne Bewertung: *„Okay, ich reduziere heute."*
2. Markiert alle nicht-fixen Routinen als optional
3. Fragt einmal: *„Soll ich Sport auf morgen verschieben oder lieber streichen?"*
4. Speichert Kontext als `Preference(key: "exhaustion_day", value: date)`

**Langzeit-Erkennung nach 3+ Erschöpfungs-Tagen in 2 Wochen:**
> *„Ich habe bemerkt dass du öfter erschöpft bist. Soll ich generell weniger planen?"*

**Technisch:**
- Neuer `ContextMode`: `.recovery`
- `InteractionOrchestrator` erkennt Erschöpfungs-Intent via Gemini
- `ProactiveMonitor` zählt Erschöpfungs-Tage

### Kontext-Sensitives Gedächtnis

**Problem heute:** Wenn DONNA eine Frage gestellt hat und der Nutzer nicht antwortet,
geht die Frage verloren. Das ist schlechte Sekretärin.

**Fix:**
- Nach 24 Stunden: gleiche Frage nochmal, leicht umformuliert
- Danach: nie wieder
- Wichtige Aussagen werden als `Preference` mit Kontext gespeichert
- Zeitgebundene Kontexte haben Ablaufdatum: „Prüfung am 15. Mai" → DONNA erinnert vorher

---

## V2-S4: Vorschlag bearbeiten + Chat-Verbesserungen

### Vorschlag bearbeiten

```
┌─────────────────────────────────┐
│ 💪 VORSCHLAG                    │
│ Sport: Donnerstag, 18:00 Uhr   │
│ Grund: Ruhetag nach Fußball    │
├──────────┬──────────┬───────────┤
│ ✓ Ja    │ ✎ Ändern │ ✗ Nein   │
└──────────┴──────────┴───────────┘
```

„Ändern" öffnet minimalen Inline-Editor: Zeit anpassen, Tag verschieben, dann bestätigen.

### Chat-Verbesserungen

**Stop-Button:**
- Während DONNA antwortet: „Stopp"-Button sichtbar
- Bricht API-Call ab via `URLSession.cancel()`

**Letzte Nachricht bearbeiten:**
- Lang drücken auf eigene Nachricht → „Bearbeiten"
- Sendet neu, löscht alte Antwort

**Antwort regenerieren:**
- Lang drücken auf DONNAs Antwort → „Neu generieren"

**Spracheingabe:**
- Mikrofon-Button rechts neben Textfeld
- Lokale Transkription via `SFSpeechRecognizer` (kein Cloud-Upload)
- Live-Transkription direkt im Eingabefeld

---

## V2-S5: Smarte Mustererkennung + Energie-Profil

### Routine-Erkennung aus Verhalten
- 3× dienstags Fußball eingetragen → DONNA fragt: *„Soll ich Fußball als Dienstags-Routine anlegen?"*
- 4× abends zwischen 20–21h gelernt → *„Soll ich einen festen Lernblock anlegen?"*

### Sport-Intelligenz
- Fußball → Ausdauer + Beine → Mittwoch Ruhetag vorschlagen
- Konfigurierbare Sport-Typen und Intensitäten
- Automatische Muskelgruppen-Zuordnung aus Titel-Keywords

### Persönliches Energie-Profil
DONNA lernt wann der Nutzer tatsächlich Aufgaben erledigt (Uhrzeit + Wochentag)
und schlägt Aufgaben zu den produktivsten Zeiten vor.

**Beispiel nach 4 Wochen:**
> *„Du erledigst Aufgaben am häufigsten montags zwischen 10 und 12 Uhr.
> Soll ich wichtige Aufgaben bevorzugt dort planen?"*

---

## V2-S6: Fehlende Datenmodelle

### Vorbereitungszeit für Termine
```swift
// CalendarEvent Erweiterung
var prepTimeMinutes: Int? // optional
```
DONNA fragt beim Anlegen wichtiger Termine:
> *„Brauchst du davor Zeit zur Vorbereitung? Ich kann 30 Minuten freihalten."*

### Someday-Stapel
Aufgaben ohne Datum landen im Someday-Modus.
DONNA fragt einmal pro Woche: *„Du hast 3 Dinge im Wartestapel. Ist eins davon jetzt dran?"*

```swift
// Task Erweiterung
var isSomeday: Bool = false
```

### Aufgaben-Abhängigkeiten (eine Ebene tief)
```swift
// Task Erweiterung
var blockedByTaskId: UUID? // optional
```
DONNA sagt: *„Hausarbeit ist noch blockiert – Literaturrecherche fehlt noch."*

### Intelligente Terminserie-Erinnerung
CalendarEvent bekommt kein volles Recurrence-Modell (zu komplex).
Aber: DONNA merkt sich einmalige Termine und fragt nach ~11 Monaten:
> *„Du warst letztes Jahr im März beim Zahnarzt. Soll ich dir helfen, einen Termin zu finden?"*

### Wiederkehrende Termine (einfach)
CalendarEvent bekommt optionale Recurrence:
- `.weekly(weekday:)` — z.B. jeden Dienstag
- `.biweekly(weekday:)` — alle zwei Wochen
Kein RRFC-5545-Modell. Nur diese zwei Fälle.
DONNA fragt nach 3× gleichem Wochentag: 
„Du trägst Fußball jede Woche dienstags ein. 
Soll ich das als Serientermin anlegen?"

---

## V2-S6b: EventKit Integration – Kalender-Import

### Prinzip: Import statt Sync

Der Unterschied ist entscheidend:

- **Sync** (was wir nicht bauen): Bidirektionale Verbindung, automatische Änderungen in beide Richtungen, komplexe Merge-Konflikte. DONNA verliert die Kontrolle über ihre Daten.
- **Import via EventKit** (was wir bauen): DONNA liest deinen bestehenden Kalender read-only. Sie plant drum herum, ändert aber nichts. DONNA bleibt die einzige Wahrheitsquelle für ihre eigenen Daten.

### Unterstützte Kalender (automatisch via EventKit)
- Apple Calendar
- Google Calendar (wenn im iPhone/Mac hinterlegt)
- Outlook / Exchange (wenn im System hinterlegt)
- Jeden anderen Kalender der im iOS/macOS Kalender-App sichtbar ist

### Funktionsweise

**Beim ersten Start (nach Onboarding):**
> *„Darf ich deinen bestehenden Kalender einlesen? Ich schaue mir nur an was du schon geplant hast und plane drum herum. Ich ändere dort nichts."*

Nutzer wählt: Ja (welche Kalender?) / Nein / Später

**Im Kalender-View:**
- Externe Termine erscheinen grau/gedimmt – klar als „extern" markiert
- DONNA-eigene Termine erscheinen normal farbig
- Externe Termine können nicht bearbeitet werden – nur angesehen

**Für DONNAs Planung:**
- `ConflictDetector` berücksichtigt externe Termine als nicht-verschiebbar
- DONNA schlägt keine Zeiten vor die mit externen Terminen kollidieren
- Externe Termine erscheinen im Morgenbriefing

**Synchronisation:**
- EventKit-Daten werden beim App-Start und bei Bedarf neu eingelesen
- Kein Hintergrund-Sync – nur wenn App aktiv ist
- Nutzer kann Zugriff jederzeit in Settings widerrufen

### Technisch
```swift
// Neues Modell für externe Termine (read-only, nicht in SwiftData gespeichert)
struct ExternalCalendarEvent {
    let title: String
    let startTime: Date
    let endTime: Date
    let calendarName: String
    let isAllDay: Bool
    // Kein id der mit SwiftData kollidiert
    let externalIdentifier: String
}

// EventKitManager – neuer Service
final class EventKitManager {
    func requestAccess() async -> Bool
    func fetchEvents(from: Date, to: Date) -> [ExternalCalendarEvent]
    func revokeAccess()
}
```

- `EventKitManager` liefert Events temporär in den `ConflictDetector`
- Keine SwiftData-Persistenz für externe Events (sie leben im EKStore)
- Datenschutz-Erklärung in Settings: „Deine Kalender-Daten verlassen niemals das Gerät"

### Was explizit NICHT gebaut wird
- ❌ Schreiben zurück in den System-Kalender
- ❌ Automatischer bidirektionaler Sync
- ❌ Import von Kontakten oder anderen Daten
- ❌ Zugriff auf Kalender-Inhalte die der Nutzer nicht explizit freigegeben hat

---

### Neue Tab-Struktur
```
┌─────────────────────────────┐
│  HEUTE                      │  ← Morgenbriefing-Karte (kollabierbar)
├─────────────────────────────┤
│  OFFEN                      │  ← Max. 1 Vorschlag gleichzeitig
│  [Vorschlag-Karte]          │
├─────────────────────────────┤
│  CHAT                       │  ← Freies Gespräch
└─────────────────────────────┘
```

### Eins-nach-dem-anderen-Prinzip
Jeder Tab zeigt eine primäre Aktion:
- Kalender: nächster Termin prominent
- Tasks: dringendste offene Aufgabe
- Routinen: nächste fällige Routine

### Micro-Interactions

**Aufgabe erledigen:**
- Keine Checkbox – zu klinisch
- Wischen → satte ruhige Haptik (`.heavy`) → Karte fällt sanft weg
- Kein Jubelmoment, kein Konfetti – entspricht DONNAs Tonalität

**Vorschlag-Timing:**
- Erscheint erst nach 3 Sekunden Inaktivität
- Nicht als Modal sondern als persistente Karte
- Tap anywhere dismisses mit leiser Haptik

**Leer-Zustand → erster Inhalt:**
- Leerer Zustand faded sanft weg
- Neue Karte erscheint mit `.spring()` von unten

### Leere Zustände als Einladung
| Bereich | Text |
|---|---|
| Leerer Kalender | *„Kein Termin heute. Schreib mir was du planst."* |
| Keine Aufgaben | *„Alles erledigt – oder noch nichts geplant? Ich helfe dir."* |
| Keine Routinen | *„Routinen helfen langfristig. Soll ich dir ein paar vorschlagen?"* |
| Leerer Chat | *„Hallo. Was beschäftigt dich heute?"* |

### Nacht-Modus
Nach 22 Uhr (oder innerhalb des SleepWindows):
- Interface wechselt zu noch ruhigeren Farben + gedämpftem Dimming
- DONNA sagt einmal: *„Es ist spät. Du kannst mir auch morgen früh sagen, was du planst."*
- Danach nie wieder – nur das gedämmte Interface bleibt

---

## V2-S8: KI-Verbesserungen

### Konfidenz-Tracking für Vorschläge
- 3 Ablehnungen desselben Vorschlags-Typs → DONNA hört auf
- DONNA fragt einmal: *„Ich habe bemerkt dass du Lernblock-Vorschläge immer ablehnst. Soll ich aufhören?"*

### Intent-Konfidenz als Routing-Signal
- Konfidenz < 0.7 → erst Rückfrage, kein direkter Vorschlag
- Verhindert falsche Vorschläge bei mehrdeutiger Sprache

### Zeitbasiertes Prompt-Engineering
System-Prompt passt sich der Tageszeit an:
- Morgens (6–10h): strukturierend, aktiver Ton
- Mittags (10–18h): neutral, sachlich
- Abends (18–22h): kürzer, weniger fordernd
- Nachts (22–6h): minimal, nur Dringendes

### Kumulativer Stress als Regel
Neue `ScienceEngine`-Regel: Wenn >3 Abende pro Woche belegt:
> *„Diese Woche ist dein Abend 4× verplant. Soll ich Donnerstag freihalten?"*

---

## V2-S9: WidgetKit + Siri Shortcuts + Live Activities

### WidgetKit (höchster ROI, sofort)
- Klein (2×2): nächster Termin/Routine ODER aktiver DONNA-Vorschlag
- Tap → öffnet direkt Chat
- Mittel (2×4): Tagesübersicht mit Briefing-Zusammenfassung

### Siri Shortcuts (pragmatisch)
Vordefinierte Shortcuts die der Nutzer hinzufügen kann:
- „Hey Siri, sag DONNA ich bin erschöpft" → Recovery-Modus
- „Hey Siri, was hat DONNA heute geplant" → Briefing vorlesen
- Implementierung via `AppIntents` Framework

### Live Activities (Dynamic Island)
- Termin in <30 Minuten: Countdown + Terminname in Dynamic Island
- Verschwindet automatisch nach dem Termin
- Kein Nutzereingriff nötig

---

## V2-S10: Apple Health + Focus Modes

### Apple Health (nur lesen)
- Schlafdaten aus Health lesen (mit Nutzer-Erlaubnis)
- Abgleich mit SleepWindow: Hat der Nutzer wirklich geschlafen wann geplant?
- Präzisere Schlafanalyse ohne manuelle Eingabe
- **Niemals zurückschreiben** – kein Scope-Creep

### Focus Modes Integration
- DONNA weiß wenn Nutzer in „Nicht stören – Schlafen" ist
- Morgenbriefing-Push wird auf das Ende des Focus Modes verschoben
- `UNNotificationTrigger` mit Wake-Time aus SleepWindow koordiniert

---

## V2-S11: Ton-Richtlinien V2

### Prinzipien
- Maximal 2 Sätze pro Antwort
- Nie Ausrufezeichen
- Nie „Super!", „Toll!", „Wunderbar!"
- Bei Ausfällen: sachlich, nie vorwurfsvoll
- Immer konkret, nie vage

### Beispiele

| ❌ So nicht | ✅ So |
|---|---|
| „Du hast Sport nicht gemacht!" | „Sport ist diese Woche ausgefallen." |
| „Super, 3 Aufgaben erledigt!" | „3 Aufgaben heute erledigt." |
| „Du solltest mehr schlafen!" | „Dein Schlaf war diese Woche unter 6h." |
| „Kein Problem, ich erledige das!" | „Vorschlag: Termin auf Donnerstag verschieben." |

### Für die Zielgruppe spezifisch
- *„Kein Stress. Was schaffst du heute realistisch?"*
- *„Eines nach dem anderen."*
- *„Das ist okay. Soll ich es verschieben?"*

---

## V2-S12: CloudKit Sync

Voraussetzung: bezahlter Apple Developer Account (99€/Jahr)

- SwiftData `ModelConfiguration(cloudKitDatabase: .automatic)`
- Sync zwischen iPhone und Mac über privaten iCloud-Container
- Kein eigener Server
- Offline-first bleibt garantiert

---

## Geplante V3-Features

*Dieser Abschnitt wächst mit echter Nutzungserfahrung aus V2.*

### Apple Watch (V3-S1–S2)
Nicht als Task-Liste. Drei klar definierte Rollen:
1. Haptic-Alerts für Routinen zur richtigen Zeit
2. Ein einziger „Erledigt"-Button wenn Routine fällig
3. „Pause heute"-Complication → aktiviert Recovery-Modus mit einem Tap

### Sprachmemo als Eingabe (V3-S3)
- 20-Sekunden-Memo aufnehmen
- DONNA transkribiert lokal via `SFSpeechRecognizer`
- Extrahiert strukturiert: Termin? Aufgabe? Notiz?
- Kein Cloud-Upload des Audios

### Jahresrückblick (V3-S4)
Am 31. Dezember generiert DONNA einen kurzen persönlichen Brief:
> *„2025: Du hast Sport 67× gemacht. Dein Schlaf war im Herbst am besten.
> Du hast 3 große Projekte abgeschlossen."*
- Drei Sätze, DONNAs Tonalität
- Als PDF exportierbar
- Das einzige Feature das Nutzer emotional berührt und das kein Konkurrent macht

### Kontextmodus „Reise" (V3-S5)
- Erkennt automatisch wenn Nutzer mehrere Tage von zuhause weg ist
- Routinen werden pausiert (nicht gestrichen)
- Schlafschutz gilt für Reisezeitzone
- Kein manuelles Konfigurieren

### Offline-KI via On-Device-Model (V3-S6)
- Optionale lokale Inference für Nutzer ohne Gemini-Key
- Apple Intelligence / Core ML für einfache Intent-Erkennung
- Kein Feature-Parity mit Gemini – nur Grundfunktionen

### Offen für weitere Ideen
- Siri Deep Integration
- Weitere Sprachen
- Exportfunktionen (Wochenbericht als PDF)
- Weitere wissenschaftliche Grundlagen (Ernährung, Meditation)
- Kalender-Import als read-only Ansicht (nicht Sync)

---

## Entscheidungsmatrix für neue Feature-Ideen

Bevor ein neues Feature in eine Spec aufgenommen wird, muss es diese Fragen bestehen:

| Frage | Erwartete Antwort |
|---|---|
| Würde jemand der sich schlecht organisiert dieses Feature verstehen? | Ja |
| Erfordert es explizite Nutzer-Bestätigung? | Ja |
| Fügt es mehr als es wegnimmt? | Ja |
| Ist es ohne dieses Feature unmöglich etwas Wichtiges zu tun? | Ja |
| Führt es zu Gamification, Druck oder Schuldgefühlen? | Nein |
| Erhöht es die Komplexität ohne klaren Nutzen? | Nein |

---

---

## Bekannter Stand: Bugs & offene Nacharbeiten

> Wird laufend aktualisiert, sortiert nach dem Sprint, zu dem der Punkt inhaltlich gehört —
> nicht danach, wann er gefunden wurde.

### V2-S1 (Code-Cleanup)
- [x] `ProactiveMonitor.createProposalIfNew` routet jetzt über CommandHandler (Session 08.07.)
- [x] `InteractionOrchestrator.persistSystemMessage` routet über `.postAssistantMessage` (25.11.)
- [x] `ProfileUpdater.proposeIfNeeded` routet über `.postAssistantMessage`; 30-Tage-Cooldown startet nur, wenn die Frage wirklich im Chat gelandet ist (25.11.)
- [x] `try?` + unconditional `.success` — behoben (25.11.) für **alle** Handler: zentrales `persist()` meldet `.failure` und macht `rollback()`
- [x] `seenKeys` jetzt `[key: firstSeen]` mit echter 7-Tage-Rückhaltung (`proactive_seen_keys_v2`), Alt-Array wird beim ersten Lauf migriert (25.11.). Folge: ungelöste Konflikte/Routinen tauchen nach 7 Tagen erneut auf — gewollt.
- [x] `ContentView` hält `@Query` über alle ChatMessages nur für den Badge-Count — behoben, Badge-Query in `SidebarUnreadBadge`/`UnreadTabBadge` ausgelagert, NavigationSplitView rendert nicht mehr bei jeder Nachricht neu

### V2-S2 (Morgenbriefing)
- [x] Forgotten-Routine-Vorschläge konsolidiert (neueste + Zähler), inkl. Sibling-Skip bei Bestätigung (Session 13.07.)
- [x] Fenster wächst unbegrenzt mit dem Chat-Verlauf statt sich zu begrenzen — behoben, `.frame()`-Constraints in `DONNAApp.swift`/`ContentView.swift`/`ChatView.swift` ergänzt und `fixedSize` aus `BriefingCardView` entfernt (blähte die NavigationSplitView auf ideal height auf)
- [ ] Möglicherweise doppeltes Briefing nach Debug-Reset — Code-Analyse 25.11.: Debug-Reset löscht nur die Tagessperre, die alte Briefing-Nachricht bleibt → nach Neustart existieren 2 Briefing-Messages. Sichtbar ist trotzdem nur eine: `BriefingCardView` zeigt nur die neueste, `ChatView` filtert `isBriefing` aus dem Feed. Ein sichtbares Doppel wären also sehr wahrscheinlich Vorschlag-Bubbles. Einmal visuell bestätigen, dann schließen.

### V2-S3 (Erschöpfungs-Modus + Kontext-Gedächtnis)
- [x] `CommandHandler.init` nutzt jetzt `DONNAUndoManager.shared` — Undo-Stack überlebt zwischen Commands, Snapshot-Arbeit ist entblockt (25.11.)

### V2-S4 (Vorschlag bearbeiten + Chat-Verbesserungen)
- [x] `[THOUGHT]`/`[CLARIFICATION]`-Tag-Parsing-Bug — behoben (14.07.). Root Cause: Der `[PROPOSAL]`-Prefill nach Klärungsantworten zwang Gemini in ein Proposal, aber für Routine-Überspringen/-Ändern gab es keinen Schema-Typ — Gemini lieferte erfundene Typen oder einen nackten `[PROPOSAL_DATA]`-Block ohne Beschreibung → `emptyContent`. Fix: neue Typen `skipRoutine`/`updateRoutine` im System-Prompt + `buildCommand`-Mapping (inkl. Fuzzy-Routine-Auflösung „Lernroutine"→„Lernen"), Parser akzeptiert Proposals ohne Beschreibungstext (Fallback-Zeile statt Fehler).
- [x] Dauer-Eingabe im Komma-Format ("1,5h") führt zu Hang/Crash — behoben (14.07.). Root Cause: gleiche Ursache wie oben — „Verschiebe die Lernroutine" wurde mangels `updateRoutine`-Typ als `createRoutine` (Duplikat!) beantwortet; „1,5h" selbst wird korrekt zu 90 Minuten. Der „endlose" Spinner war der unbegrenzte Netzwerk-Wait (bis 120s) — URLSession-Timeouts jetzt 30s/60s, jeder Fehler landet als Chat-Nachricht. Beide Flows end-to-end verifiziert (Skip + Verschieben mit 1,5h via Chat).

### V2-S6 (Fehlende Datenmodelle)
- [x] Datum bei „+" wählt nicht den aktuell angezeigten Kalendertag vor — behoben
- [x] Keine Warnung bei überschneidenden Terminen (weder manuell noch über DONNA-Chat) — behoben, ConflictDetector wird jetzt bei Erstellung/Änderung konsultiert
- [x] Alte Routine-Occurrences bleiben im Kalender stehen, wenn die Routine-Zeit geändert wird — behoben (14.07.): `handleUpdateRoutine` verschiebt jetzt alle noch offenen (`scheduled`) Occurrences auf die neue Uhrzeit; manuell verschobene (`rescheduled`) bleiben unangetastet. Frequenz-Änderungen kaskadieren weiterhin nicht.
- [x] Sich überschneidende Kalendereinträge — behoben (25.11.): `DayTimelineLayout` legt überlappende Termine **und** Routinen nebeneinander in Spalten; ganztägige/jährliche Termine stehen in einer Leiste über dem Raster statt das ganze Raster zu überdecken. In der App geprüft.
- [x] `RoutineOccurrence`s mit `routine == nil` — werden seit 25.11. bei jedem Start per `.purgeOrphanedOccurrences` gelöscht

### Neu umgesetzt (25.11., live in der App getestet)
- [x] V2-S2 Wochenrückblick (Sonntag, Einstellungen-Schalter + Uhrzeit, Debug-Button)
- [x] V2-S3 Undo: jede Daten-Aktion einstufig rückgängig — Hinweis unten („Termin gelöscht · Rückgängig", 8 s) und dauerhaft über Bearbeiten → „Rückgängig: …" (⇧⌘Z) bis zur nächsten Aktion
- [x] V2-S4 „Ändern" auf Vorschlagskarten: Titel, Tag, Uhrzeiten, Dauer inline anpassen, danach weiterhin explizit bestätigen
- [x] V2-S6 Wiederkehrende Termine (wöchentlich / alle 2 Wochen) per Chat und „+"-Sheet; Löschen: „Nur diesen" oder „Diesen und alle folgenden"
- [x] Ungelesen-Zähler zählte hoch, während der Chat offen war — behoben
- [x] Verwaiste Routine-Occurrences werden beim Start gelöscht

- [x] Design-Durchgang: wählbare Farbthemen (6), eigene Optik (Serifen-Überschriften, „Donna."-Schriftzug, getönte Flächen, Sprechblasen-Formen, eigenes Eingabefeld), Einstellungen als gruppierte Karten, deutsche Beschriftungen, iPhone-Tabs mit DONNA zuerst
- [x] V2-S3 Erschöpfungs-Modus (Erholungstag per Chat, Langzeit-Hinweis) — bewusst ohne `ContextMode .recovery`, weil das den Lebensphasen-Modus überschreiben würde
- [x] V2-S6 Someday-Stapel („Irgendwann" + wöchentliche Nachfrage)
- [x] V2-S4 Stopp-Knopf (Esc) bricht die laufende Gemini-Anfrage ab
- [x] V2-S5 Muster: gleicher Termin an 3 verschiedenen Wochen, gleicher Wochentag + Uhrzeit → einmalige Frage nach Serientermin
- [x] V2-S7 Spät-Hinweis nach 22 Uhr (einmalig)
- [x] 16.12.2026: V2-S4 Spracheingabe (nur auf dem Gerät), letzte Nachricht bearbeiten, neu antworten
- [x] 16.12.2026: V2-S5/S8 Regeln zu Erholung, Schlafzeit, Lernpausen, vollen Tagen und Abenden wirklich angeschlossen, Ablehnungen werden gezählt, produktive Zeit aus erledigten Aufgaben
- [x] 16.12.2026: V2-S6 Aufgaben warten auf andere Aufgaben, Erinnerung an jährliche Termine nach elf Monaten; V2-S6b andere Kalender nur lesend
- [x] 16.12.2026: V2-S7 ruhigere Farben ab 22 Uhr, Haptik beim Abhaken; V2-S8 kürzere Antworten am Abend; V2-S9 Siri-Kurzbefehle
- [ ] Offen, vermutlich erst mit bezahltem Account: CloudKit (V2-S12), Apple Health (V2-S10)
- [x] V2-S3 Kontext-Gedächtnis: unbeantwortete Rückfrage wird nach 24 h einmal nachgefragt, danach nie wieder (noch nicht live getestet — braucht eine 24 h alte Frage)
- [x] V2-S6 Vorbereitungszeit: per Chat („mit 30 Minuten Vorbereitung", bei Prüfung/Vorstellungsgespräch/Präsentation schlägt DONNA 30 Min von selbst vor), in beiden Termin-Sheets und im „Ändern"-Editor; gestrichelter Block im Tageskalender
- [x] „Was steht heute / diese Woche an?" wird lokal auf dem Gerät beantwortet (vorher „nicht unterstützt"; Gemini sieht bewusst nur ein anonymes 12-Stunden-Fenster)
- [x] V2-S7 Leere Zustände als Einladung (Kalender heute, Aufgaben, Routinen, Chat)
- [x] Monatsansicht: Tag antippen öffnet ihn; Wochentage folgen der Regionseinstellung (vorher bei Wochenbeginn Montag verschoben)

### Spec-Analyse 25.11. — Logikfehler
- [x] Schlafschutz galt nur für die Nacht, in der das Schlaffenster angelegt wurde (absolute Daten) — jetzt tägliches Muster, das neueste Fenster gilt für jede Nacht
- [x] Routinen endeten nach 30 Tagen (Occurrences nur beim Anlegen erzeugt) — `.extendRoutineOccurrences` beim App-Start hält 30 Tage vorrätig
- [x] Proaktive Konflikt-Hinweise fluteten den Chat (ganztägige Termine überschnitten sich mit allem, Serien je Instanz) — nur noch zeitgebundene Termine der nächsten 7 Tage, eine Nachricht pro Durchlauf
- [x] Streak-Zähler in der Routinenliste widersprach dem Fundament — entfernt
- [x] Keine einzige Erinnerung wurde je geplant — behoben: `NotificationScheduler.rescheduleAll` gleicht nach jeder Daten-Aktion, nach Undo und beim Start ab (Aufgaben 30 Min, Routinen 15 Min, Termine 15 Min bzw. zu Beginn der Vorbereitung; nächste 7 Tage, max. 50). Noch nicht auf einem Gerät mit echter Benachrichtigung beobachtet
- [x] (behoben 16.12.2026, Knöpfe direkt an der Nachricht) Proaktive Vorschläge sind reiner Text ohne Knöpfe — „nachholen / überspringen / neu planen" muss getippt werden, Gemini kennt die Routine dabei nicht
- [x] „Maximal 1 Vorschlag gleichzeitig": ProactiveMonitor postet pro Durchlauf höchstens einen Vorschlag und keinen, solange ein früherer ungelesen ist; Reihenfolge = Priorität (Konflikte, Schlaf, vergessene Routinen, Erholung, Wartestapel). Serien-Hinweis und Spät-Hinweis sind Einmal-Hinweise und laufen außerhalb dieses Budgets
- [x] V2-S11-Tonregeln (max. 2 Sätze, keine Ausrufezeichen, keine Floskeln, sachlich statt vorwurfsvoll) stehen jetzt im System-Prompt
- [ ] Spec-Lücke V2-S10: Health-Schlafdaten gibt es nur auf dem iPhone — der Mac sieht sie erst mit CloudKit-Sync (V2-S12). Vor dem Bau prüfen, ob HealthKit mit dem kostenlosen Developer-Account nutzbar ist
- [x] (behoben, 162 Tests am 16.12.2026) Kein Test-Target — V2-S1 „Test-Coverage erhöhen" offen; `ScienceEngineTests.swift` wird nicht gebaut
- [ ] Spec-Widerspruch: Morgenbriefing soll „Schlafqualität letzte Nacht" nennen — messbar erst mit Apple Health (V2-S10)
- [ ] In keiner Spec: Datensicherung/Export (ohne CloudKit nur lokal), Verhalten ohne Gemini-Schlüssel/offline, Barrierefreiheit (VoiceOver, Dynamic Type)

### Design-Feedback Thies 25.11. — Auftrag für die nächste Session
- [x] **Farbschema nicht konsequent:** Teile der App folgen dem Thema nicht. Auf dem iPhone weiße Ränder links/rechts im Routinen-Tab (Hintergrund nicht randlos), Navigationstitel kaum lesbar. Ursache vermutlich: Asset-Farben (`TextPrimary` usw.) und System-Komponenten (List, NavigationBar, TabBar) nicht an `DONNATheme` gebunden → einmal systematisch alle Flächen durchgehen, iPhone zuerst
- [x] **Leerzustand im Kalender raus:** „Kein Termin heute. Schreib mir, was du planst." gehört nicht groß in den Kalender — ein leerer Kalender ist einfach leer. Leerzustände nur dort, wo sie wirklich helfen
- [x] **Tab-Struktur neu denken:** DONNA ist das Verbindungsstück, nicht ein Tab unter vielen.
  - Vorschlag: Kalender · Aufgaben · **DONNA (Mitte, hervorgehoben)** · Routinen · Mehr
  - DONNA zusätzlich **kontextbezogen** aufrufbar: in Termin-, Aufgaben- und Routinen-Details ein „DONNA fragen"-Einstieg, der den Chat mit genau diesem Objekt als Kontext öffnet (z. B. „verschieb das auf morgen")
  - Mac-Seitenleiste analog: DONNA oben/prominent, nicht zwischen den Listen
- [x] Zuerst im iPhone-Simulator prüfen (Simulator läuft inzwischen), dann Mac

### Abgleich Spec und Bloom-Konzept gegen den Code (16.12.2026)
Umgesetzt am 16.12.2026:
- [x] V1 §12: „lieber 30 Minuten später", „eine Stunde länger", „ja", „nein" als Antwort auf einen offenen Vorschlag
- [x] V2-S3: Lernzeit vor Prüfungen, Aufgabe vor Vorstellungsgespräch und Präsentation; Erholungstag bietet morgen an
- [x] V2-S5: wiederholte Lernzeiten → Routine; eigene Sportarten; bester Wochentag
- [x] V2-S6b: Kalenderfrage im Onboarding; Überschneidung auf der Vorschlagskarte mit freier Zeit
- [x] V2-S7: Hinweise erst nach einem ruhigen Moment, Karten-Animationen
- [x] V2-S8: unsichere Deutungen werden als Frage gestellt (statt Zahlenwert: Modelle schätzen Prozentwerte schlecht)
- [x] V2-S9: Widget „Was ansteht", Countdown auf Sperrbildschirm und Dynamic Island
- [x] V2-S10 ohne Health: Briefing nie vor der Aufwachzeit
- [x] Bloom B1: Testsammlung mit 24 Sätzen. B2: deutliche Vorwürfe werden auch auf dem iPhone erkannt. B5: „Merk dir, dass …"

Rückmeldung vom ersten Alpha-Abend (16.12.2026):
- [x] Routinen werden im Chat eingerichtet statt mit geratenen Uhrzeiten angelegt
- [x] Wechselnde Uhrzeiten: DONNA fragt am Vortag und schlägt freie Zeiten vor
- [x] Morgenbriefing folgt der Aufstehzeit
- [x] Farbwechsel ohne Sprung an den Anfang

Bewusst nicht gebaut:
- Bloom B1 Zerlegung des Prompts in mehrere Aufrufe, B5 automatische Gesprächs-Zusammenfassungen, B6 frei formulierte Mitteilungen: Gemini erlaubt gratis nur etwa 20 Anfragen am Tag, und bei B5/B6 müssten Titel an Gemini gehen. Das Modell auf dem Gerät wurde für B6 getestet und wiederholte sich.

Offen:
- [ ] V2-S10 Apple Health und Fokus-Modi, V2-S12 CloudKit (bezahlter Account)
- [ ] V2-S13: Alpha auf echten Geräten. Dazu Mikrofon, Kalenderfreigabe, Siri, VoiceOver, Haptik, Widgets

### Zweite Alpha-Rückmeldung (16.12.2026, umgesetzt)
- Eingabefeld wächst nach unten (bis 6 Zeilen), Return sendet
- Bestehende Routine ändern statt verdoppeln, „jeden 2. Tag", Rhythmus auf der Karte änderbar, Hinweis bei doppelten Routinen
- Termine wie „Gym" oder „Fußball" können für den Tag als „Sport" zählen; bei „morgen Uni" Rückfrage Lernen oder Veranstaltung
- Absturz beim Antippen einer Mitteilung und bei „Ändern" → „Abbrechen" auf der Vorschlagskarte behoben
- Offene Frage zu einer Routine (Uhrzeit oder „Wie lief es?") steht oben im Chat und im Tab „Routinen"

### Dritte Alpha-Rückmeldung (16.12.2026, umgesetzt)
- Falsches Datum („Freitag, 19."), Korrektur legte zweiten Termin an, „[CLARIFICATION]" im Text
- „Morgen Fußball" änderte alle Sport-Tage; „jeden 2. Tag" ab einem bestimmten Tag; Ablehnen wird bestätigt

### Orte und Routinen-Check (16.12.2026, umgesetzt)
- Adresse an Terminen mit Vorschlägen, öffnen in Apple Karten oder Google Maps, auch per Chat
- Nachfrage nach einer Routine standardmäßig an, Karte bis zum Ende des nächsten Tages

### Abendrückblick und Woche (16.12.2026, umgesetzt)
- Nachfrage nach jeder Routine mit Uhrzeit, abends ein Stern pro erledigter Routine und der Rest zum Abhaken
- „Was kam dazwischen?" fließt in Wochenrückblick und Check-in ein; beides standardmäßig an

### Lernpausen, Hinweise am Ort und Himmelsfunde (16.12.2026, umgesetzt)
- Lernblöcke ab 60 Minuten: Pause und Weiter in der App, in der Mitteilung und auf dem Sperrbildschirm; 90 Minuten zählen ab der letzten Pause
- Hinweise stehen im Kalender, bei den Aufgaben oder Routinen statt im Chat, mit Zahl am Tab und Lampe am Eintrag
- Widget „Was ansteht" durchgehend deutsch, mit Namen des nächsten Eintrags
- Sterne in verschiedenen Formen und Farben, Milchstraße wächst mit der Gesamtzahl
- Dauerhafte Funde (gewöhnlich, selten, episch, legendär), „Dein Himmel" im Tab Routinen

### Motivationsstrategie (16.12.2026, umgesetzt)
Leitidee: DONNA belohnt Anfangen, Dranbleiben und Wiederkommen, nicht Perfektion. Grundlage: Garten und Umplanen aus Bloom, Reservetage (Sharif & Shu), Aussetzer schaden kaum (Lally).
- Angefangen zählt ganz: „Fertig für heute", „Kürzer gemacht"; die echte Dauer wird gemerkt, nie bewertet
- Wochenziel je Routine mit Puffer (1–2 alle, 3–5 eins weniger, 6–7 zwei weniger), jede Routine zählt gleich viel, Erholungstage zählen nicht
- Das Licht hinter den Hügeln wächst mit dem Durchschnitt und wird bei 100 % zum Fund. Es sinkt nie und verfällt nie
- 61 Funde, nichts doppelt, solange etwas fehlt; Chancen unabhängig von der Menge
- „Heute nur klein (10 Min)"; der erste Stern nach einer Pause ist eine Sternschnuppe, ohne Kommentar
- Der Plan passt sich an, immer als Frage: kürzer planen, etwas mehr nach drei Wochen, leichter nach zwei schweren Wochen
- Rückblick zeigt nur, was da ist („Sport 2-mal, zusammen 3 Stunden"), nie „x von y"

### Funde anordnen (16.12.2026, umgesetzt)
- Der Wochenhimmel gehört den Sternen der Routinen: höchstens drei Funde darüber, zwei auf den Hügeln, ein Hintergrund; kleines Widget je einer
- Nach dem Abholen Vorschau mit Regler, der die Woche mit Sternen füllt. Der Nutzer wählt Platz oder „Nur in die Sammlung", jederzeit änderbar
- Sammlung nach Themen (Sternkarte, Planeten und Monde, Tiefes All, Raumfahrt, Auf der Erde), immer sichtbar; Fehlendes als verschwommene Silhouette ohne Namen

### Drei Arten von Routinen (16.12.2026, umgesetzt)
- „Aufbauen" wie bisher. „Muss sein" (Vitamine, Zähne, Haustier): erledigt oder nicht, bis zu drei Erinnerungen, gleiche Uhrzeit in einer Mitteilung, verfällt am Tagesende. „Wenn fällig" (Pflanzen, Bettwäsche): bleibt offen, das nächste Mal zählt ab dem letzten Mal
- Mehrere Uhrzeiten am selben Tag; die Art wird nach dem Namen vorgeschlagen, bei alten Routinen einmal gefragt
- Licht: alles aus „Muss sein" zählt zusammen wie eine Routine, „Wenn fällig" gibt nur Sterne
- Kalender: „Muss sein" und Aufgaben mit Uhrzeit stehen an ihrer Zeit. Überblick abends und morgens nennt Sport und Lernen wie Termine, „Muss sein" nur morgens, Pflege und Ernährung nie
- Kein Ersatz für eine Medikamenten-App: keine Dosierungen, keine Hinweise zu vergessenen Einnahmen

### V2-S7 (DONNA-Tab Redesign)
- [x] Bearbeiten-Sheet / Routine-Detail blockiert den Tab-Wechsel — behoben über `.id(selectedTab)` auf der NavigationSplitView (14.07.); ein offenes Sheet ist auf macOS bewusst modal
- [x] Onboarding-Farbschema-Bug — behoben (25.11.): `DS.Colors.accent` zeigte auf das alte blaue `AccentColor`-Asset aus V1; jetzt Alias auf `warmAccent`, Asset ebenfalls auf #C4783C/#E8A06A

---

*Ende der Spezifikation · Version 2.0*
*Aufbauend auf DONNA V1 · Raum für V3 bewusst offen gelassen*
