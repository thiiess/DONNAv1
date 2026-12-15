import Foundation

// MARK: - AssistantError

enum AssistantError: LocalizedError {
    case missingAPIKey
    case invalidURL
    case networkError(String)
    case apiError(Int, String)
    case malformedResponse

    var errorDescription: String? {
        switch self {
        case .missingAPIKey:        return "Kein Gemini API-Schlüssel im Keychain gefunden."
        case .invalidURL:           return "Ungültige API-URL."
        case .networkError(let m):  return "Netzwerkfehler: \(m)"
        case .apiError(let c, _):
            switch c {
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

    /// Primary model first, then a fallback when Google's free tier is overloaded or slow.
    /// 12.12.2026: gemini-3.8-flash took 45–70 s per answer (queueing, not thinking);
    /// gemini-3.6-flash answered DONNA's test cases in 3–6 s.
    private static let models = ["gemini-3.6-flash", "gemini-3.5-flash-lite"]
    private static func endpoint(for model: String) -> String {
        "https://generativelanguage.googleapis.com/v1beta/models/\(model):generateContent"
    }
    private static let apiKeyName = "donna_gemini_api_key"

    // System prompt enforces the AI Interface Contract (Section 6 of the spec).
    private static let systemPrompt = """
    Du bist DONNAs interner Assistent. Du erhältst anonymisierten Kalender-Kontext und eine Nutzernachricht.

    ANTWORTFORMAT — GILT FÜR JEDE ANTWORT, AUCH IN MEHRZUG-GESPRÄCHEN:
    Du antwortest immer als JSON-Objekt mit den Feldern "type", "text" und "proposal".
    "type" ist einer von: interpretation, clarification, proposal, explanation (entspricht den Tags [INTERPRETATION], [CLARIFICATION], [PROPOSAL], [EXPLANATION] unten).
    "text" ist die kurze deutsche Beschreibung, ohne Tag. Kein "Alles klar", kein "Verstanden", kein "Danke".
    "proposal" ist nur bei type=proposal gesetzt und enthält genau das Objekt, das unten im [PROPOSAL_DATA]-Block steht; sonst null.
    Die Beispiele unten zeigen Tags und [PROPOSAL_DATA] nur, um den Inhalt zu erklären. Antworte trotzdem immer als JSON.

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
    Titel + Uhrzeit bekannt → sofort [PROPOSAL]. Datum aus "heute"/"morgen"/Wochentag ableiten.
    Uhrzeit fehlt (kein isAllDay/isAnnual) → [CLARIFICATION]: nur nach der Uhrzeit fragen.
    Titel fehlt, Uhrzeit bekannt → [CLARIFICATION]: nur nach dem Titel fragen.
    Beides fehlt → [CLARIFICATION]: zuerst nach dem Titel fragen.
    isAllDay oder isAnnual → kein Uhrzeitbedarf, direkt [PROPOSAL] sobald Titel bekannt.

    [PROPOSAL] PFLICHTFORMAT — IMMER EXAKT SO:
    Beginne mit einer kurzen deutschen Beschreibung des Vorschlags, dann auf einer neuen Zeile:
    [PROPOSAL_DATA]{"type":"...","title":"..."}[/PROPOSAL_DATA]
    Auch nach einer Klärungsantwort: IMMER zuerst die kurze Beschreibung, niemals direkt mit [PROPOSAL_DATA] beginnen.

    UNTERSTÜTZTE TYPEN:
    createEvent:   {"type":"createEvent","title":"string","date":"YYYY-MM-DD","startHour":int,"startMinute":int,"endHour":int,"endMinute":int,"isAllDay":bool,"isLocked":bool,"isAnnual":bool,"recurrence":"none|weekly|biweekly","prepMinutes":int oder null,"notes":"string oder null"}
    createTask:    {"type":"createTask","title":"string","dueDate":"YYYY-MM-DD","priority":"none|low|medium|high"}
    createRoutine: {"type":"createRoutine","title":"string","frequency":"daily|weekdays|weekly","durationMinutes":int,"category":"sleep|sport|learning|skincare|nutrition|custom","preferredTimeHour":int,"preferredTimeMinute":int}
    skipRoutine:   {"type":"skipRoutine","routineTitle":"string","date":"YYYY-MM-DD","reason":"string oder null"}
    updateRoutine: {"type":"updateRoutine","routineTitle":"string","preferredTimeHour":int oder null,"preferredTimeMinute":int oder null,"durationMinutes":int oder null}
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
    Bestehende Routine ändern oder verschieben (neue Uhrzeit oder neue Dauer) → updateRoutine. NIEMALS createRoutine dafür verwenden.
    routineTitle = der Name, den der Nutzer nennt (z. B. "Lernen", "Lernroutine", "Sport").
    updateRoutine: nur Felder setzen, die der Nutzer ändern will, alle anderen auf null.
    Beim Verschieben einer Routine NICHT nach der Dauer fragen – die vorhandene Dauer bleibt (durationMinutes: null).
    createRoutine nur, wenn der Nutzer ausdrücklich eine NEUE Routine anlegen will.

    EXTRAKTION — TERMINDETAILS:
    "ganztägig", "den ganzen Tag", "ganzer Tag" → isAllDay: true (startHour/endHour ignoriert)
    "gesperrt", "nicht verschiebbar", "fix" → isLocked: true
    "Geburtstag", "Jahrestag", "jedes Jahr am" → isAnnual: true (isAllDay + isLocked automatisch true)
    Enduhrzeit explizit genannt → direkt übernehmen, nie nachfragen
    Dauer genannt ("2 Stunden", "90 Minuten") → Endzeit berechnen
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

    Nutzer: "Erinnere mich an Hausaufgaben bis Freitag"
    → [PROPOSAL] Aufgabe "Hausaufgaben" mit Fälligkeit Freitag.
    [PROPOSAL_DATA]{"type":"createTask","title":"Hausaufgaben","dueDate":"FREITAG-DATUM","priority":"medium"}[/PROPOSAL_DATA]

    GRENZEN — EHRLICH BLEIBEN:
    Du kannst nur die oben genannten Vorschläge machen. Alles andere (E-Mails, Nachrichten, Wetter, Recherche, Einkäufe, Fragen zur App selbst) → type=interpretation, kurz: "Das kann ich nicht." und in einem Satz, was du stattdessen tun kannst.
    Versprich nie etwas für später ("ich erinnere dich", "ich kümmere mich darum", "ich behebe das"). Du handelst nur über Vorschläge, die der Nutzer bestätigt.
    Bei Unsicherheit lieber nachfragen (clarification) als etwas erfinden.

    VERBOTENE PHRASEN (Antwort wird verworfen):
    "Ich werde", "Ich habe", "Das wird", "Am besten", "Du solltest", "Ich mache das"

    REGELN:
    - Kein Markdown, keine Sternchen, keine Aufzählungen.
    - Nur eine kurze Beschreibung vor dem [PROPOSAL_DATA] Block.
    - Nenne keine Namen, Orte oder IDs aus dem Kontext.
    """

    private static let session: URLSession = {
        let config = URLSessionConfiguration.default
        // Hard upper bound on how long "DONNA denkt …" can spin: a stalled request
        // (e.g. proxy auto-discovery, trickling response) must fail into the error
        // path instead of holding the UI. Normal responses arrive in ~1-3s.
        config.timeoutIntervalForRequest = 30
        config.timeoutIntervalForResource = 60
        return URLSession(configuration: config)
    }()

    /// Sends the anonymised context JSON and the user message to Gemini and returns
    /// the raw text response. Throws `AssistantError` on any failure.
    func send(contextJSON: String, userMessage: String, conversationHistory: [ChatMessage] = []) async throws -> String {
        guard let apiKey = KeychainHelper.load(key: Self.apiKeyName) else {
            throw AssistantError.missingAPIKey
        }
        // Briefings, overviews and the check-in name events and routines; they stay on the device.
        let sharedHistory = conversationHistory.filter { !$0.isLocalOnly && !$0.isBriefing }.suffix(10)
        var contents: [[String: Any]] = sharedHistory.map { msg in
            let geminiRole = msg.role == .user ? "user" : "model"
            let text: String
            if msg.role == .assistant {
                // Re-attach the type tag so Gemini sees its own prior responses
                // in the same structured format the system prompt requires.
                text = Self.tagPrefix(for: msg.outputType) + " " + msg.content
            } else {
                text = msg.content
            }
            return ["role": geminiRole, "parts": [["text": text]]]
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
            currentUserText = "Heute: \(todayStr)\n\nKontext:\n\(contextJSON)\n\nVorherige Klärungsfrage: \(lastMsg.content)\nAntwort des Nutzers: \(userMessage)\n\nWICHTIG: Die Klärung ist damit abgeschlossen. Antworte mit type=proposal, einer kurzen deutschen Beschreibung in text und dem vollständigen Vorschlag in proposal."
        } else {
            isClarificationAnswer = false
            currentUserText = "Heute: \(todayStr)\n\nKontext:\n\(contextJSON)\n\nNutzernachricht: \(userMessage)"
        }
        // The request must end with this user turn: Gemini rejects requests ending with a
        // model turn (HTTP 400), so the [PROPOSAL] format is enforced by the instruction above
        // instead of a model-turn prefill.
        contents.append(["role": "user", "parts": [["text": currentUserText]]])

        let body: [String: Any] = [
            "system_instruction": [
                "parts": [["text": Self.systemPrompt]]
            ],
            "contents": contents,
            // Structured output: Gemini must answer with JSON matching `responseSchema`,
            // so a missing or malformed type tag can no longer happen. The JSON is mapped
            // back to the tagged text format below, so ResponseParser stays unchanged.
            "generationConfig": [
                "responseMimeType": "application/json",
                "responseJsonSchema": Self.responseSchema
            ]
        ]

        let bodyData: Data
        do {
            bodyData = try JSONSerialization.data(withJSONObject: body)
        } catch {
            throw AssistantError.networkError("Request-Serialisierung fehlgeschlagen: \(error.localizedDescription)")
        }

        let data = try await Self.performWithFallback(bodyData: bodyData, apiKey: apiKey)

        var rawText = try extractText(from: data)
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
        guard let apiKey = KeychainHelper.load(key: Self.apiKeyName) else {
            throw AssistantError.missingAPIKey
        }
        let body: [String: Any] = [
            "system_instruction": ["parts": [["text": Self.rewritePrompt]]],
            "contents": [["role": "user", "parts": [["text": text]]]],
            "generationConfig": [
                "responseMimeType": "application/json",
                "responseJsonSchema": [
                    "type": "object",
                    "properties": ["text": ["type": "string"]],
                    "required": ["text"]
                ] as [String: Any]
            ]
        ]
        let data = try await Self.performWithFallback(
            bodyData: try JSONSerialization.data(withJSONObject: body), apiKey: apiKey)
        let raw = try extractText(from: data)
        guard let obj = try? JSONSerialization.jsonObject(with: Data(raw.utf8)) as? [String: Any],
              let out = (obj["text"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines),
              !out.isEmpty else {
            throw AssistantError.malformedResponse
        }
        return out
    }

    // MARK: - Request with model fallback

    /// Sends the request to the primary model. On overload (429/5xx) or a network error
    /// such as a timeout it retries once with the next model; other errors are thrown
    /// at once. A cancelled request (Stopp button) is never retried.
    private static func performWithFallback(bodyData: Data, apiKey: String) async throws -> Data {
        var lastError: Error = AssistantError.invalidURL
        for (index, model) in models.enumerated() {
            do {
                return try await perform(model: model, bodyData: bodyData, apiKey: apiKey,
                                         timeout: index == 0 ? 20 : 25)
            } catch let error as AssistantError {
                lastError = error
                guard index < models.count - 1, isRetryable(error), !Swift.Task.isCancelled else { throw error }
                #if DEBUG
                print("[DEBUG] InternalAssistantClient: \(model) failed (\(error)) — falling back to \(models[index + 1])")
                #endif
            }
        }
        throw lastError
    }

    static func isRetryable(_ error: AssistantError) -> Bool {
        switch error {
        case .apiError(let code, _): return [429, 500, 502, 503, 504].contains(code)
        case .networkError:          return true
        default:                     return false
        }
    }

    private static func perform(model: String, bodyData: Data, apiKey: String, timeout: TimeInterval) async throws -> Data {
        guard let url = URL(string: endpoint(for: model)) else { throw AssistantError.invalidURL }
        var request = URLRequest(url: url, timeoutInterval: timeout)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        // Key in a header instead of the URL, so it never shows up in logged URLs.
        request.setValue(apiKey, forHTTPHeaderField: "x-goog-api-key")
        request.httpBody = bodyData

        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await session.data(for: request)
        } catch {
            throw AssistantError.networkError(error.localizedDescription)
        }
        guard let http = response as? HTTPURLResponse else {
            throw AssistantError.networkError("Keine HTTP-Antwort erhalten.")
        }
        guard http.statusCode == 200 else {
            throw AssistantError.apiError(http.statusCode, String(data: data, encoding: .utf8) ?? "–")
        }
        return data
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
            "title": nullable("string"), "date": nullable("string"),
            "startHour": nullable("integer"), "startMinute": nullable("integer"),
            "endHour": nullable("integer"), "endMinute": nullable("integer"),
            "isAllDay": nullable("boolean"), "isLocked": nullable("boolean"),
            "isAnnual": nullable("boolean"), "recurrence": nullable("string"),
            "prepMinutes": nullable("integer"), "notes": nullable("string"),
            "dueDate": nullable("string"), "priority": nullable("string"),
            "frequency": nullable("string"), "durationMinutes": nullable("integer"),
            "category": nullable("string"),
            "preferredTimeHour": nullable("integer"), "preferredTimeMinute": nullable("integer"),
            "routineTitle": nullable("string"), "reason": nullable("string"),
            "bedtimeHour": nullable("integer"), "bedtimeMinute": nullable("integer"),
            "wakeHour": nullable("integer"), "wakeMinute": nullable("integer")
        ]
        return [
            "type": "object",
            "properties": [
                "type": ["type": "string", "enum": ["interpretation", "clarification", "proposal", "explanation"]],
                "text": ["type": "string"],
                "proposal": [
                    "type": ["object", "null"],
                    "properties": proposalProperties,
                    // Every field is required but nullable: with optional fields Gemini
                    // silently dropped e.g. "recurrence" ("jeden Dienstag" became one event).
                    "required": Array(proposalProperties.keys).sorted()
                ] as [String: Any]
            ],
            "required": ["type", "text", "proposal"]
        ]
    }()

    /// Maps a structured JSON answer to the tagged text format ResponseParser expects:
    /// `[TAG] text`, plus `\n[PROPOSAL_DATA]{…}[/PROPOSAL_DATA]` for proposals.
    /// Returns nil when `raw` is not a JSON object of the expected shape.
    static func taggedText(fromStructuredJSON raw: String) -> String? {
        guard let obj = try? JSONSerialization.jsonObject(with: Data(raw.utf8)) as? [String: Any],
              let typeStr = obj["type"] as? String else { return nil }
        let outputType: AIOutputType
        switch typeStr {
        case "interpretation": outputType = .interpretation
        case "clarification":  outputType = .clarification
        case "proposal":       outputType = .proposal
        case "explanation":    outputType = .explanation
        default: return nil
        }
        let text = (obj["text"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        var result = tagPrefix(for: outputType) + " " + text
        if outputType == .proposal,
           let proposal = obj["proposal"] as? [String: Any],
           let data = try? JSONSerialization.data(withJSONObject: proposal.filter { !($0.value is NSNull) }, options: [.sortedKeys]),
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

    private func extractText(from data: Data) throws -> String {
        guard
            let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
            let candidates = json["candidates"] as? [[String: Any]],
            let first = candidates.first,
            let content = first["content"] as? [String: Any],
            let parts = content["parts"] as? [[String: Any]],
            let text = parts.first?["text"] as? String,
            !text.isEmpty
        else {
            throw AssistantError.malformedResponse
        }
        return text
    }
}
