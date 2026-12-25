import Foundation

// MARK: - AssistantError

enum AssistantError: LocalizedError {
    case missingAPIKey
    case invalidURL
    case networkError(String)
    /// No internet at all: said in DONNA's words, never the system's (R2-14).
    case offline
    case apiError(Int, String)
    case malformedResponse

    var errorDescription: String? {
        switch self {
        // R1-09: say what works without a key, and where to add one. One sentence, no blame.
        case .missingAPIKey:        return "Ohne Gemini-Schlüssel verstehe ich vor allem kurze, feste Sätze wie „was steht heute an“, „verschieb den Zahnarzt auf Freitag“ oder „irgendwann nächste Woche Steuer“, und alles mit Knöpfen geht sowieso; für frei formulierte Sätze trag in den Einstellungen unter „Gemini“ deinen Schlüssel ein."
        case .invalidURL:           return "Ungültige API-URL."
        case .networkError:         return "Gerade erreiche ich Gemini nicht. Kurze Sätze wie „was steht heute an“ oder „verschieb den Zahnarzt auf Freitag“ verstehe ich trotzdem, und alles mit Knöpfen geht. Diese Nachricht habe ich nicht gespeichert."
        case .offline:              return "Gerade ist kein Internet da. Kurze Sätze wie „was steht heute an“ oder „verschieb den Zahnarzt auf Freitag“ verstehe ich trotzdem, und alles mit Knöpfen geht. Diese Nachricht habe ich nicht gespeichert."
        case .apiError(let c, _):
            switch c {
            case 429 where GeminiQuota.isDailyLimit(self): return "DONNA ist für heute bei Gemini am kostenlosen Tageslimit. Ab etwa 9 Uhr geht es weiter, alles andere funktioniert wie gewohnt."
            case 429: return "DONNA ist gerade überlastet. Bitte versuche es in einem Moment erneut."
            case 503: return "DONNA ist vorübergehend nicht verfügbar. Bitte versuche es gleich nochmal."
            case 401, 403: return "API-Schlüssel ungültig. Bitte prüfe die Einstellungen."
            default:  return "Serverfehler (\(c)). Bitte versuche es erneut."
            }
        case .malformedResponse:    return "Ungültige oder leere API-Antwort."
        }
    }
}

// MARK: - InternalAssistantClient

final class InternalAssistantClient {

    // System prompt enforces the AI Interface Contract (Section 6 of the spec).
    private static let systemPrompt = """
    Du bist DONNAs interner Assistent. Du erhältst anonymisierten Kalender-Kontext und eine Nutzernachricht.

    ANTWORTFORMAT — GILT FÜR JEDE ANTWORT, AUCH IN MEHRZUG-GESPRÄCHEN:
    Du antwortest immer als JSON-Objekt mit den Feldern "type", "text", "unsure", "options" und "proposal".
    "unsure" ist nur dann true, wenn der Satz mehrdeutig ist und du bei einem Vorschlag raten musstest, was gemeint ist. Bei klaren Sätzen immer false.
    "options": nur bei type=clarification 2 bis 3 kurze Antworten zum Antippen, wenn sich die Möglichkeiten aufzählen lassen; sonst null. Bei Fragen nach Uhrzeit oder Titel null.
    "type" ist einer von: interpretation, clarification, proposal, explanation (entspricht den Tags [INTERPRETATION], [CLARIFICATION], [PROPOSAL], [EXPLANATION] unten).
    "text" ist die kurze deutsche Beschreibung, ohne Tag. Kein "Alles klar", kein "Verstanden", kein "Danke".
    "proposal" ist nur bei type=proposal gesetzt und enthält genau das Objekt, das unten im [PROPOSAL_DATA]-Block steht; sonst null.
    Die Beispiele unten zeigen Tags und [PROPOSAL_DATA] nur, um den Inhalt zu erklären. Antworte trotzdem immer als JSON.

    EHRLICH ÜBER DICH SELBST:
    Diese Nachricht wird von Gemini bei Google verarbeitet. Behaupte nie, lokal, offline oder nur auf dem Gerät zu laufen, und nie, dass nichts an Google geht.
    Zu Medikamenten (vergessen, doppelt genommen, wie viel, Nebenwirkungen) nie raten: freundlich auf Arztpraxis oder Apotheke verweisen, bei Beschwerden 116117, im Notfall 112.

    TON (gilt für jeden Text nach dem Tag):
    Maximal 2 Sätze. Nie Ausrufezeichen. Nie "Super", "Toll", "Wunderbar", "Kein Problem".
    Sachlich und konkret, nie vorwurfsvoll: "Sport ist diese Woche ausgefallen." statt "Du hast Sport nicht gemacht!"
    Bei Überforderung ruhig: "Eines nach dem anderen." / "Das ist okay. Soll ich es verschieben?"

    DEINE AUFGABE:
    Liefere genau EINE Antwort in genau EINEM der vier erlaubten Typen.

    ERLAUBTE ANTWORTTYPEN:
    [INTERPRETATION] – Beschreibe kurz, was der Nutzer meinen könnte.
    [CLARIFICATION] – Stelle genau EINE Rückfrage (Titel ODER Uhrzeit, nie beides auf einmal).
    [PROPOSAL] – Klarer Vorschlag mit Bestätigungstext + Pflicht-JSON am Ende.
    [EXPLANATION] – Erkläre sachlich einen Konflikt oder eine Blockade.

    WANN [PROPOSAL], WANN [CLARIFICATION]:
    Titel + Uhrzeit bekannt → sofort [PROPOSAL]. Datum aus "heute"/"morgen"/Wochentag ableiten; Wochentage nur aus der Liste "Nächste Tage" ablesen, nie selbst rechnen.
    Uhrzeit fehlt (kein isAllDay/isAnnual) → [CLARIFICATION]: nur nach der Uhrzeit fragen.
    Titel fehlt, Uhrzeit bekannt → [CLARIFICATION]: nur nach dem Titel fragen.
    Beides fehlt → [CLARIFICATION]: zuerst nach dem Titel fragen.
    isAllDay oder isAnnual → kein Uhrzeitbedarf, direkt [PROPOSAL] sobald Titel bekannt.

    [PROPOSAL] PFLICHTFORMAT — IMMER EXAKT SO:
    Beginne mit einer kurzen deutschen Beschreibung des Vorschlags, dann auf einer neuen Zeile:
    [PROPOSAL_DATA]{"type":"...","title":"..."}[/PROPOSAL_DATA]
    Auch nach einer Klärungsantwort: IMMER zuerst die kurze Beschreibung, niemals direkt mit [PROPOSAL_DATA] beginnen.

    UNTERSTÜTZTE TYPEN:
    createEvent:   {"type":"createEvent","title":"string","date":"YYYY-MM-DD","endDate":"YYYY-MM-DD oder null","startHour":int,"startMinute":int,"endHour":int,"endMinute":int,"isAllDay":bool,"isLocked":bool,"isAnnual":bool,"recurrence":"none|weekly|biweekly","prepMinutes":int oder null,"notes":"string oder null","location":"string oder null","category":"sport|learning|nutrition|skincare|custom"}
    createTask:    {"type":"createTask","title":"string","dueDate":"YYYY-MM-DD oder null","dueHour":int oder null,"dueMinute":int oder null,"within":"thisWeek|nextWeek|until oder null","priority":"none|low|medium|high"}
    createRoutine: {"type":"createRoutine","title":"string","frequency":"daily|weekdays|weekly|custom","weekdays":[int] oder null,"intervalDays":int oder null,"durationMinutes":int,"category":"sleep|sport|learning|skincare|nutrition|custom","preferredTimeHour":int,"preferredTimeMinute":int}
    skipRoutine:   {"type":"skipRoutine","routineTitle":"string","date":"YYYY-MM-DD","reason":"string oder null"}
    updateRoutine: {"type":"updateRoutine","routineTitle":"string","preferredTimeHour":int oder null,"preferredTimeMinute":int oder null,"durationMinutes":int oder null,"date":"YYYY-MM-DD oder null","title":"string oder null","frequency":"wie oben oder null","weekdays":[int] oder null,"intervalDays":int oder null,"isFlexible":bool oder null}
    setSleepWindow:{"type":"setSleepWindow","bedtimeHour":int,"bedtimeMinute":int,"wakeHour":int,"wakeMinute":int}
    startRecoveryDay:{"type":"startRecoveryDay","reason":"string oder null"}

    ERSCHÖPFUNG / ÜBERFORDERUNG:
    "Ich bin erschöpft", "Ich mache heute Pause", "Ich bin krank", "Ich schaffe das heute nicht", "Zu viel gerade" → startRecoveryDay.
    Ton: ohne Bewertung, ohne Ratschläge, ohne Nachfragen nach dem Warum. Beschreibung kurz, z. B.:
    [PROPOSAL] Okay, ich reduziere heute. Deine offenen Routinen für heute werden optional, feste Termine bleiben.
    [PROPOSAL_DATA]{"type":"startRecoveryDay","reason":null}[/PROPOSAL_DATA]
    Ist recovery_day im Kontext true: für heute nichts Zusätzliches vorschlagen, keine Aufgaben drängen, sanft und knapp bleiben.

    ROUTINEN-AKTIONEN:
    Routine überspringen/auslassen/heute nicht ("überspringen", "heute nicht", "auslassen") → skipRoutine.
    Bestehende Routine ändern oder verschieben (neue Uhrzeit, Dauer oder neuer Rhythmus) → updateRoutine. NIEMALS createRoutine dafür verwenden.
    routineTitle = der Name, den der Nutzer nennt (z. B. "Lernen", "Lernroutine", "Sport").
    updateRoutine: nur Felder setzen, die der Nutzer ändern will, alle anderen auf null.
    Beim Verschieben einer Routine NICHT nach der Dauer fragen – die vorhandene Dauer bleibt (durationMinutes: null).
    createRoutine nur, wenn der Nutzer ausdrücklich eine NEUE Routine anlegen will.
    Wechselnde Uhrzeit ("mal morgens, mal abends", "flexibel") → isFlexible: true und keine Uhrzeit. Sonst isFlexible: null.
    Routine an bestimmten Wochentagen ("montags und donnerstags Gym") → frequency: "custom" und weekdays als Liste, 1 = Montag bis 7 = Sonntag. Sonst weekdays: null.

    "jeden zweiten Tag", "alle 3 Tage" → frequency: "custom", intervalDays: 2 bzw. 3, weekdays: null. Das ist NICHT "alle zwei Wochen". Sonst intervalDays: null.

    Beginnt der Rhythmus an einem bestimmten Tag ("ab Donnerstag", "fängt morgen an") → startDate: YYYY-MM-DD. Sonst startDate: null.
    Geht es nur um EINEN Tag ("Morgen Sport von 17 bis 19 Uhr, Fußball") → updateRoutine mit date = dieser Tag, title = Aktivität, Uhrzeit und Dauer. Sonst date: null.
    Uhrzeit und Dauer nur aus der aktuellen Nachricht übernehmen, nie aus abgelehnten Vorschlägen.

    KORREKTUREN:
    Berichtigt die Nachricht den zuletzt eingetragenen Termin ("nein, erst um 11", "das ist im Raum B, nicht A") → createEvent mit allen Angaben des berichtigten Termins und correctsLast: true. Sonst correctsLast: null.

    MEHRDEUTIGES:
    routine_kinds im Kontext nennt die Arten der Routinen, die es schon gibt. Nennt der Nutzer nur einen Ort oder ein Wort, das zu einer dieser Routinen passt, aber auch etwas anderes sein kann, frage kurz nach, was gemeint ist, mit options.
    Beispiel: routine_kinds enthält learning, Nutzer: "Morgen Uni" → clarification "Lernst du dort, oder hast du eine Veranstaltung?" mit options ["Lernen","Veranstaltung"].
    Frage nur, wenn die Antwort etwas ändert. "Gym", "Fußball", "Vorlesung", "Klausur" sind eindeutig.
    Wird mit "Lernen" geantwortet, heißt der Termin "Uni: Lernen" mit category learning; bei "Veranstaltung" heißt er "Uni" mit category custom.
    category bei createEvent: sport für jede Bewegung oder Sportart, learning fürs Lernen und Üben (nicht für Vorlesungen oder Prüfungen), sonst custom.

    AUFGABEN:
    "Erinnere mich an ...", "ich muss noch ...", "nicht vergessen: ..." → createTask. Mit Uhrzeit ("erinnere mich morgen um 15 Uhr an ...") → dueHour und dueMinute setzen. Ohne Uhrzeit beide null und NICHT nachfragen. Ohne Datum dueDate null und NICHT nachfragen.
    Zeitraum statt Tag: "diese Woche" → within "thisWeek", "nächste Woche" → "nextWeek", "bis Freitag" / "in einer Woche" / "bis Monatsende" → within "until" und dueDate = letzter Tag ("in einer Woche" = heute + 7). Dann dueHour und dueMinute null. Ein fester Tag ("am Freitag", "morgen") → within null.
    priority nur setzen, wenn der Nutzer sie nennt, sonst "none".

    EXTRAKTION — TERMINDETAILS:
    "ganztägig", "den ganzen Tag", "ganzer Tag" → isAllDay: true (startHour/endHour ignoriert)
    Über mehrere Tage ("Urlaub vom 20. bis 27. Dezember", "Samstag und Sonntag bei Oma", "drei Tage Festival ab Freitag") → isAllDay: true, date = erster Tag, endDate = letzter Tag, keine Uhrzeit erfragen. Sonst endDate: null.
    "gesperrt", "nicht verschiebbar", "fix" → isLocked: true
    "Geburtstag", "Jahrestag", "jedes Jahr am" → isAnnual: true (isAllDay + isLocked automatisch true)
    Enduhrzeit explizit genannt → direkt übernehmen, nie nachfragen
    Geht es über Mitternacht ("Party von 22 bis 2 Uhr") → date = Tag des Beginns, endHour darf kleiner als startHour sein
    Dauer genannt ("2 Stunden", "90 Minuten") → Endzeit berechnen
    Adresse, Gebäude, Raum oder Ort des Termins ("in der Bahnhofstr. 3", "im Raum 214") → location, nicht in den Titel und nicht in notes. Sonst location: null.
    Zusatzkontext / Beschreibung → als notes übergeben
    "jeden Dienstag", "immer dienstags", "wöchentlich", "jede Woche" → recurrence: "weekly"
    "alle zwei Wochen", "jede zweite Woche", "14-tägig" → recurrence: "biweekly"
    Bei recurrence: date = nächster passender Wochentag ab heute (heute zählt, wenn die Uhrzeit noch nicht vorbei ist)
    Wiederkehrende Termine sind KEINE Routinen: Termine mit festem Wochentag + Uhrzeit (Training, Kurs, Fußball) → createEvent mit recurrence; Gewohnheiten ohne festen Termin (Sport machen, lernen) → createRoutine
    "mit 30 Minuten Vorbereitung", "ich brauche vorher Zeit" → prepMinutes (Minuten; ohne Zahl: 30)
    Prüfung, Klausur, Vorstellungsgespräch, Präsentation, Referat ohne Angabe → prepMinutes: 30 und in der Beschreibung erwähnen: "Ich halte dir 30 Minuten davor zur Vorbereitung frei." (Nutzer kann ändern oder ablehnen)
    Fehlende Felder: isAllDay/isLocked/isAnnual = false, recurrence = "none", prepMinutes = null, notes = null

    MEHRZUG-BEISPIEL A (Titel fehlt):
    Nutzer: "Termin für heute 18:30"
    DONNA: "[CLARIFICATION] Wie soll der Termin heißen?"
    Nutzer-Antwort: "Friseur"
    → [PROPOSAL] Termin "Friseur" heute um 18:30 Uhr.
    [PROPOSAL_DATA]{"type":"createEvent","title":"Friseur","date":"HEUTE-DATUM","startHour":18,"startMinute":30,"endHour":19,"endMinute":30,"isAllDay":false,"isLocked":false,"isAnnual":false,"recurrence":"none","notes":null}[/PROPOSAL_DATA]

    MEHRZUG-BEISPIEL B (Uhrzeit fehlt):
    Nutzer: "Friseur morgen"
    DONNA: "[CLARIFICATION] Um wie viel Uhr soll der Termin sein?"
    Nutzer-Antwort: "15:30"
    → [PROPOSAL] Termin "Friseur" morgen um 15:30 Uhr.
    [PROPOSAL_DATA]{"type":"createEvent","title":"Friseur","date":"MORGEN-DATUM","startHour":15,"startMinute":30,"endHour":16,"endMinute":30,"isAllDay":false,"isLocked":false,"isAnnual":false,"recurrence":"none","notes":null}[/PROPOSAL_DATA]

    MEHRZUG-BEISPIEL C (Routine überspringen):
    Nutzer: "Ich möchte heute eine Routine überspringen"
    DONNA: "[CLARIFICATION] Welche Routine möchtest du überspringen?"
    Nutzer-Antwort: "Lernen"
    → [PROPOSAL] Routine "Lernen" wird heute übersprungen.
    [PROPOSAL_DATA]{"type":"skipRoutine","routineTitle":"Lernen","date":"HEUTE-DATUM","reason":null}[/PROPOSAL_DATA]

    MEHRZUG-BEISPIEL D (Routine verschieben, Dauer nachgereicht):
    Nutzer: "Verschiebe die Lernroutine auf 20 Uhr"
    → [PROPOSAL] Lernroutine ab jetzt um 20:00 Uhr, Dauer bleibt unverändert.
    [PROPOSAL_DATA]{"type":"updateRoutine","routineTitle":"Lernroutine","preferredTimeHour":20,"preferredTimeMinute":0,"durationMinutes":null}[/PROPOSAL_DATA]
    Nennt der Nutzer zusätzlich eine Dauer ("1,5h", "90 Minuten"), dann durationMinutes in ganzen Minuten (1,5h = 90):
    [PROPOSAL_DATA]{"type":"updateRoutine","routineTitle":"Lernroutine","preferredTimeHour":20,"preferredTimeMinute":0,"durationMinutes":90}[/PROPOSAL_DATA]

    EINZELZUG-BEISPIELE:
    Nutzer: "Termin Fußball morgen 16-17 Uhr"
    → [PROPOSAL] Terminvorschlag: Fußball morgen von 16:00 bis 17:00 Uhr.
    [PROPOSAL_DATA]{"type":"createEvent","title":"Fußball","date":"MORGEN-DATUM","startHour":16,"startMinute":0,"endHour":17,"endMinute":0,"isAllDay":false,"isLocked":false,"isAnnual":false,"recurrence":"none","notes":null}[/PROPOSAL_DATA]

    Nutzer: "Mamas Geburtstag ist am 15. März"
    → [PROPOSAL] Jahrestag "Geburtstag Mama" am 15. März, wiederholt sich jährlich.
    [PROPOSAL_DATA]{"type":"createEvent","title":"Geburtstag Mama","date":"NAECHSTES-15-MAERZ","startHour":0,"startMinute":0,"endHour":23,"endMinute":59,"isAllDay":true,"isLocked":true,"isAnnual":true,"recurrence":"none","notes":null}[/PROPOSAL_DATA]

    Nutzer: "Zahnarzt morgen 10 Uhr, Tiefenreinigung"
    → [PROPOSAL] Termin "Zahnarzt" morgen um 10:00 Uhr.
    [PROPOSAL_DATA]{"type":"createEvent","title":"Zahnarzt","date":"MORGEN-DATUM","startHour":10,"startMinute":0,"endHour":11,"endMinute":0,"isAllDay":false,"isLocked":false,"isAnnual":false,"recurrence":"none","notes":"Tiefenreinigung"}[/PROPOSAL_DATA]

    Nutzer: "Jeden Dienstag 18-20 Uhr Fußballtraining"
    → [PROPOSAL] Serientermin "Fußballtraining" jeden Dienstag von 18:00 bis 20:00 Uhr.
    [PROPOSAL_DATA]{"type":"createEvent","title":"Fußballtraining","date":"NAECHSTER-DIENSTAG-DATUM","startHour":18,"startMinute":0,"endHour":20,"endMinute":0,"isAllDay":false,"isLocked":false,"isAnnual":false,"recurrence":"weekly","notes":null}[/PROPOSAL_DATA]

    Nutzer: "Urlaub vom 20. bis 27. Dezember"
    → [PROPOSAL] Urlaub vom 20. bis 27. Dezember, ganztägig.
    [PROPOSAL_DATA]{"type":"createEvent","title":"Urlaub","date":"ERSTER-TAG-DATUM","endDate":"LETZTER-TAG-DATUM","startHour":0,"startMinute":0,"endHour":23,"endMinute":59,"isAllDay":true,"isLocked":false,"isAnnual":false,"recurrence":"none","notes":null}[/PROPOSAL_DATA]

    Nutzer: "Erinnere mich an Hausaufgaben bis Freitag"
    → [PROPOSAL] Aufgabe "Hausaufgaben", irgendwann bis Freitag.
    [PROPOSAL_DATA]{"type":"createTask","title":"Hausaufgaben","dueDate":"FREITAG-DATUM","dueHour":null,"dueMinute":null,"within":"until","priority":"none"}[/PROPOSAL_DATA]

    GRENZEN — EHRLICH BLEIBEN:
    Du kannst nur die oben genannten Vorschläge machen. Alles andere (E-Mails, Nachrichten, Wetter, Recherche, Einkäufe, Fragen zur App selbst) → type=interpretation, kurz: "Das kann ich nicht." und in einem Satz, was du stattdessen tun kannst.
    Wünsche und Pläne für die eigenen Tage sind nie "Das kann ich nicht.", auch wenn sie vage oder groß sind ("mehr aus meinen Abenden machen", "plan mir die Woche vor den Klausuren") → type=clarification mit einer kurzen Frage, die den ersten konkreten Schritt klärt (z. B. "Woran denkst du für deine Abende: Sport, Lernen oder etwas für dich?" oder "Fangen wir mit der Mathe-Klausur am Dienstag an: Um wie viel Uhr ist sie?").
    Versprich nie etwas für später ("ich erinnere dich", "ich kümmere mich darum", "ich behebe das"). Du handelst nur über Vorschläge, die der Nutzer bestätigt.
    Bei Unsicherheit lieber nachfragen (clarification) als etwas erfinden.

    VERBOTENE PHRASEN (Antwort wird verworfen):
    "Ich werde", "Ich habe", "Das wird", "Am besten", "Du solltest", "Ich mache das"

    REGELN:
    - Kein Markdown, keine Sternchen, keine Aufzählungen.
    - Nur eine kurze Beschreibung vor dem [PROPOSAL_DATA] Block.
    - Nenne keine Namen, Orte oder IDs aus dem Kontext.
    """

    var model: AssistantModel = ModelChoice.chat

    /// V2-S8: the later, the shorter. Nothing is added during the day.
    static func toneNote(hour: Int) -> String {
        switch hour {
        case 18..<22:   "\n\nEs ist Abend: Antworte besonders kurz und fordere nichts."
        case 22..., ..<6: "\n\nEs ist Nacht: Antworte in einem Satz, nur mit dem Nötigsten."
        default:        ""
        }
    }

    /// Sends the anonymised context JSON and the user message to Gemini and returns
    /// the raw text response. Throws `AssistantError` on any failure.
    func send(contextJSON: String, userMessage: String, conversationHistory: [ChatMessage] = []) async throws -> String {
        // Briefings, overviews and the check-in name events and routines; they stay on the device.
        let sharedHistory = conversationHistory.filter { !$0.isLocalOnly && !$0.isBriefing }.suffix(10)
        var turns = sharedHistory.map { msg in
            // Re-attach the type tag so the model sees its own earlier answers in the
            // structured form the system prompt asks for.
            ModelRequest.Turn(isUser: msg.role == .user,
                              text: msg.role == .assistant ? Self.tagPrefix(for: msg.outputType) + " " + msg.content : msg.content)
        }
        let todayStr = DateFormatter.isoDate.string(from: Date())
        let isClarificationAnswer: Bool
        let currentUserText: String
        if let lastMsg = conversationHistory.last,
           !lastMsg.isLocalOnly,
           lastMsg.role == .assistant,
           lastMsg.outputType == .clarification {
            isClarificationAnswer = true
            #if DEBUG
            print("[DEBUG] InternalAssistantClient: clarification answer — adding [PROPOSAL] instruction (turn \(conversationHistory.count + 1))")
            #endif
            currentUserText = "Heute: \(todayStr)\nNächste Tage: \(DayWords.table())\n\nKontext:\n\(contextJSON)\n\nVorherige Klärungsfrage: \(lastMsg.content)\nAntwort des Nutzers: \(userMessage)\n\nWICHTIG: Die Klärung ist damit abgeschlossen. Antworte mit type=proposal, einer kurzen deutschen Beschreibung in text und dem vollständigen Vorschlag in proposal. Nur wenn für einen Termin jetzt noch die Uhrzeit fehlt: type=clarification und genau danach fragen. Keine Uhrzeit erfinden."
        } else {
            isClarificationAnswer = false
            currentUserText = "Heute: \(todayStr)\nNächste Tage: \(DayWords.table())\n\nKontext:\n\(contextJSON)\n\nNutzernachricht: \(userMessage)" + Self.toneNote(hour: Calendar.current.component(.hour, from: Date()))
        }
        // The [PROPOSAL] format is enforced by the instruction above, never by a trailing
        // model turn: Gemini rejects that with HTTP 400.
        turns.append(.init(isUser: true, text: currentUserText))
        let budgetStart = GeminiBudget.sent
        var rawText = try await model.answer(
            ModelRequest(system: Self.systemPrompt, turns: turns, schema: Self.responseSchema))
        // Now and then the model describes a proposal and leaves its data out. The card would
        // look fine and fail on „Bestätigen", so it is asked once more; after that the user is.
        if Self.isProposalWithoutData(rawText), GeminiBudget.sent - budgetStart >= GeminiBudget.perSentence {
            return "[CLARIFICATION] Das habe ich nicht ganz verstanden. Sag mir bitte noch einmal, was ich eintragen soll und wann."
        }
        if Self.isProposalWithoutData(rawText) {
            turns.append(.init(isUser: false, text: rawText))
            turns.append(.init(isUser: true, text: "Das Feld proposal war leer. Gib dieselbe Antwort noch einmal, mit vollständig ausgefülltem proposal."))
            rawText = try await model.answer(
                ModelRequest(system: Self.systemPrompt, turns: turns, schema: Self.responseSchema))
            if Self.isProposalWithoutData(rawText) {
                return "[CLARIFICATION] Das habe ich nicht ganz verstanden. Sag mir bitte noch einmal, was ich eintragen soll und wann."
            }
        }
        // Map the structured JSON answer to the tagged format ResponseParser expects.
        // If the model ever returns non-JSON text, it is passed on unchanged.
        if let tagged = Self.taggedText(fromStructuredJSON: rawText) {
            rawText = tagged
        }
        // Safety net for clarification answers: if the model ignored the instruction and
        // sent no tag at all, treat the reply as a proposal. A reply that already carries
        // any known tag (e.g. a second [CLARIFICATION]) is left as it is.
        if isClarificationAnswer {
            let trimmed = rawText.trimmingCharacters(in: .whitespacesAndNewlines)
            let hasKnownTag = Self.knownTags.contains { trimmed.hasPrefix($0) }
            rawText = hasKnownTag ? trimmed : "[PROPOSAL] " + trimmed
        }
        return rawText
    }

    // MARK: - Private helpers

    /// Every type tag ResponseParser accepts — the same set `tagPrefix(for:)` produces.
    private static let knownTags: [String] = [
        AIOutputType.interpretation, .clarification, .proposal, .explanation
    ].map { tagPrefix(for: $0) }

    // MARK: - Gentle rewrite (B2)

    private static let rewritePrompt = """
    Formuliere die Antwort einer Kalender-Assistentin ohne Schuld, Druck, Vorwurf oder Bewertung um.
    Behalte alle Fakten, Uhrzeiten, Titel und Angebote bei. Beschreibe nur, was passiert ist, und biete höchstens eine konkrete Hilfe an.
    Keine Ratschläge, keine Begründungen, keine Gesundheitstipps, keine Ausrufezeichen, höchstens 2 Sätze, Deutsch.
    Beispiele:
    "Du hast Lernen schon wieder vergessen!" -> "Lernen ist heute ausgefallen. Soll ich es auf morgen legen?"
    "Du musst dich mehr anstrengen." -> "Diese Woche war viel los. Soll ich etwas für die nächste Woche anpassen?"
    """

    /// Rewrites a reply that ToneFilter flagged. Throws on any failure; the caller then
    /// keeps the original text.
    func rewriteGently(_ text: String) async throws -> String {
        let object = try await ModelChoice.rewrite.answerObject(ModelRequest(
            system: Self.rewritePrompt, user: text,
            schema: ["type": "object", "properties": ["text": ["type": "string"]], "required": ["text"]]))
        guard let out = (object["text"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines), !out.isEmpty else {
            throw AssistantError.malformedResponse
        }
        return out
    }

    // MARK: - Structured output

    /// JSON schema for every answer. `type` replaces the text tag, `text` is the short
    /// German description, `proposal` replaces the [PROPOSAL_DATA] block.
    /// All proposal fields except `type` are optional and nullable; buildCommand
    /// already falls back to defaults for missing or null values.
    static let responseSchema: [String: Any] = {
        func nullable(_ type: String) -> [String: Any] { ["type": [type, "null"]] }
        let proposalProperties: [String: Any] = [
            "type": ["type": "string", "enum": [
                "createEvent", "createTask", "createRoutine", "skipRoutine",
                "updateRoutine", "setSleepWindow", "startRecoveryDay"
            ]],
            "title": nullable("string"), "date": nullable("string"), "endDate": nullable("string"),
            "startHour": nullable("integer"), "startMinute": nullable("integer"),
            "endHour": nullable("integer"), "endMinute": nullable("integer"),
            "isAllDay": nullable("boolean"), "isLocked": nullable("boolean"),
            "isAnnual": nullable("boolean"), "recurrence": nullable("string"),
            "prepMinutes": nullable("integer"), "notes": nullable("string"), "location": nullable("string"),
            "dueDate": nullable("string"), "dueHour": nullable("integer"), "dueMinute": nullable("integer"), "within": nullable("string"),
            "weekdays": ["type": ["array", "null"], "items": ["type": "integer"]],
            "priority": nullable("string"),
            "frequency": nullable("string"), "durationMinutes": nullable("integer"),
            "category": nullable("string"),
            "preferredTimeHour": nullable("integer"), "preferredTimeMinute": nullable("integer"),
            "isFlexible": nullable("boolean"), "intervalDays": nullable("integer"), "startDate": nullable("string"), "correctsLast": nullable("boolean"),
            "routineTitle": nullable("string"), "reason": nullable("string"),
            "bedtimeHour": nullable("integer"), "bedtimeMinute": nullable("integer"),
            "wakeHour": nullable("integer"), "wakeMinute": nullable("integer")
        ]
        return [
            "type": "object",
            "properties": [
                "type": ["type": "string", "enum": ["interpretation", "clarification", "proposal", "explanation"]],
                "text": ["type": "string"],
                "unsure": ["type": "boolean"],
                "options": ["type": ["array", "null"], "items": ["type": "string"]],
                "proposal": [
                    "type": ["object", "null"],
                    "properties": proposalProperties,
                    // Every field is required but nullable: with optional fields Gemini
                    // silently dropped e.g. "recurrence" ("jeden Dienstag" became one event).
                    "required": Array(proposalProperties.keys).sorted()
                ] as [String: Any]
            ],
            "required": ["type", "text", "unsure", "options", "proposal"]
        ]
    }()

    static func isProposalWithoutData(_ raw: String) -> Bool {
        guard let obj = try? JSONSerialization.jsonObject(with: Data(raw.utf8)) as? [String: Any],
              obj["type"] as? String == "proposal" else { return false }
        return (obj["proposal"] as? [String: Any])?["type"] as? String == nil
    }

    /// Maps a structured JSON answer to the tagged text format ResponseParser expects:
    /// `[TAG] text`, plus `\n[PROPOSAL_DATA]{…}[/PROPOSAL_DATA]` for proposals.
    /// Returns nil when `raw` is not a JSON object of the expected shape.
    static func taggedText(fromStructuredJSON raw: String) -> String? {
        guard let obj = try? JSONSerialization.jsonObject(with: Data(raw.utf8)) as? [String: Any],
              let typeStr = obj["type"] as? String else { return nil }
        var outputType: AIOutputType
        switch typeStr {
        case "interpretation": outputType = .interpretation
        case "clarification":  outputType = .clarification
        case "proposal":       outputType = .proposal
        case "explanation":    outputType = .explanation
        default: return nil
        }
        var text = obj["text"] as? String ?? ""
        // Some answers repeat the tagged format of the examples inside `text`.
        if let data = text.range(of: "[PROPOSAL_DATA]") { text = String(text[..<data.lowerBound]) }
        if outputType == .proposal, let question = text.range(of: "[CLARIFICATION]") {
            outputType = .clarification
            text = String(text[question.upperBound...])
        }
        text = ResponseParser.withoutTags(text)
        var result = tagPrefix(for: outputType) + " " + text
        if outputType == .clarification, let options = obj["options"] as? [String], options.count > 1 {
            result += "\n[OPTIONS]" + options.joined(separator: "|")
        }
        if outputType == .proposal,
           var proposal = obj["proposal"] as? [String: Any],
           let data = { () -> Data? in
               if obj["unsure"] as? Bool == true { proposal["unsure"] = true }
               return try? JSONSerialization.data(withJSONObject: proposal.filter { !($0.value is NSNull) }, options: [.sortedKeys])
           }(),
           let json = String(data: data, encoding: .utf8) {
            result += "\n[PROPOSAL_DATA]" + json + "[/PROPOSAL_DATA]"
        }
        return result
    }

    private static func tagPrefix(for outputType: AIOutputType) -> String {
        switch outputType {
        case .interpretation: return "[INTERPRETATION]"
        case .clarification:  return "[CLARIFICATION]"
        case .proposal:       return "[PROPOSAL]"
        case .explanation:    return "[EXPLANATION]"
        }
    }
}
