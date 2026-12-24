import Foundation
#if canImport(FoundationModels)
import FoundationModels
#endif

/// One small task for a language model: instructions, the conversation, and the JSON shape
/// the answer must have. Deliberately provider-neutral (B1), so a model can be swapped and
/// compared without touching the features that use it.
struct ModelRequest {
    struct Turn { let isUser: Bool; let text: String }
    let system: String
    let turns: [Turn]
    /// JSON schema (the subset Gemini understands: object, string, integer, boolean, enum, null).
    let schema: [String: Any]

    init(system: String, turns: [Turn], schema: [String: Any]) {
        self.system = system
        self.turns = turns
        self.schema = schema
    }

    init(system: String, user: String, schema: [String: Any]) {
        self.init(system: system, turns: [Turn(isUser: true, text: user)], schema: schema)
    }
}

protocol AssistantModel: Sendable {
    var name: String { get }
    /// The raw answer text, normally a JSON object matching the schema.
    func answer(_ request: ModelRequest) async throws -> String
}

extension AssistantModel {
    func answerObject(_ request: ModelRequest) async throws -> [String: Any] {
        let raw = try await answer(request)
        guard let object = try? JSONSerialization.jsonObject(with: Data(raw.utf8)) as? [String: Any] else {
            throw AssistantError.malformedResponse
        }
        return object
    }
}

/// Which model does which job. The one place to change when a better model comes along;
/// measure first with `ModelEvalTests`.
enum ModelChoice {
    /// Free chat → proposal. Needs the most understanding.
    static let chat: AssistantModel = GeminiModel()
    /// Rewording a reply that ToneFilter flagged.
    static let rewrite: AssistantModel = GeminiModel()
    /// Understanding a change to one entry that the rules in EntryChange could not read.
    static let entryChange: AssistantModel = GeminiModel()
}

// MARK: - Gemini

struct GeminiModel: AssistantModel {
    /// Primary model first, then a fallback when Google's free tier is overloaded or slow.
    /// 12.12.2026: gemini-3.8-flash took 45–70 s per answer (queueing, not thinking);
    /// gemini-3.6-flash answered DONNA's test cases in 3–6 s.
    var models = ["gemini-3.6-flash", "gemini-3.5-flash-lite"]
    static let apiKeyName = "donna_gemini_api_key"

    var name: String { models.first ?? "Gemini" }

    private static let session: URLSession = {
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 30
        config.timeoutIntervalForResource = 60
        return URLSession(configuration: config)
    }()

    func answer(_ request: ModelRequest) async throws -> String {
        try ModelNetworkGate.check()
        guard let apiKey = KeychainHelper.load(key: Self.apiKeyName) else { throw AssistantError.missingAPIKey }
        // The last turn must be the user's: Gemini rejects a trailing model turn (HTTP 400).
        let body: [String: Any] = [
            "system_instruction": ["parts": [["text": request.system]]],
            "contents": request.turns.map { ["role": $0.isUser ? "user" : "model", "parts": [["text": $0.text]]] },
            "generationConfig": ["responseMimeType": "application/json", "responseJsonSchema": request.schema],
        ]
        let data = try await performWithFallback(bodyData: try JSONSerialization.data(withJSONObject: body), apiKey: apiKey)
        return try Self.extractText(from: data)
    }

    /// At most two requests (R2-08): on overload (429/5xx) or a network error such as a timeout
    /// it moves on to the other model at once. After the main model failed that way, the smaller
    /// one goes first for 15 minutes (`GeminiPause`). Other errors are thrown at once, and a
    /// cancelled request is never retried.
    private func performWithFallback(bodyData: Data, apiKey: String) async throws -> Data {
        var lastError: Error = AssistantError.invalidURL
        let attempts = Self.order(models)
        for (index, model) in attempts.enumerated() {
            do {
                GeminiBudget.note()
                return try await Self.perform(model: model, bodyData: bodyData, apiKey: apiKey, timeout: 15)
            } catch let error as AssistantError {
                lastError = error
                if GeminiQuota.isDailyLimit(error) { GeminiQuota.markUsedUp(model) }
                if Self.isRetryable(error), model == models.first { GeminiPause.pause(model) }
                guard index < attempts.count - 1, Self.isRetryable(error), !Swift.Task.isCancelled else { throw error }
                #if DEBUG
                print("[DEBUG] GeminiModel: \(model) failed (\(error)), trying \(attempts[index + 1])")
                #endif
                if attempts[index + 1] == model { try await Swift.Task.sleep(for: .seconds(1)) }
            }
        }
        throw lastError
    }

    /// Which models are asked, in order, at most two. The main model waits while it is paused.
    static func order(_ models: [String], now: Date = Date()) -> [String] {
        let available = models.filter { !GeminiQuota.isUsedUp($0, now: now) }
        var order = available.isEmpty ? Array(models.suffix(1)) : available
        if order.count > 1, GeminiPause.isPaused(order[0], now: now) { order = Array(order.dropFirst()) + [order[0]] }
        return order.count == 1 ? [order[0], order[0]] : Array(order.prefix(2))
    }

    static func isRetryable(_ error: AssistantError) -> Bool {
        switch error {
        case .apiError(let code, _): return [429, 500, 502, 503, 504].contains(code)
        case .networkError:          return true
        default:                     return false
        }
    }

    private static func perform(model: String, bodyData: Data, apiKey: String, timeout: TimeInterval) async throws -> Data {
        guard let url = URL(string: "https://generativelanguage.googleapis.com/v1beta/models/\(model):generateContent") else {
            throw AssistantError.invalidURL
        }
        var request = URLRequest(url: url, timeoutInterval: timeout)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        // Key in a header instead of the URL, so it never shows up in logged URLs.
        request.setValue(apiKey, forHTTPHeaderField: "x-goog-api-key")
        request.httpBody = bodyData

        let data: Data
        let response: URLResponse
        let started = Date()
        do {
            (data, response) = try await session.data(for: request)
        } catch {
            log(model: model, since: started, result: (error as? URLError).map { "URLError \($0.code.rawValue)" } ?? "network error")
            if let code = (error as? URLError)?.code, [.notConnectedToInternet, .networkConnectionLost, .dataNotAllowed, .internationalRoamingOff].contains(code) {
                throw AssistantError.offline
            }
            throw AssistantError.networkError(error.localizedDescription)
        }
        guard let http = response as? HTTPURLResponse else { throw AssistantError.networkError("Keine HTTP-Antwort erhalten.") }
        log(model: model, since: started, result: "HTTP \(http.statusCode)")
        guard http.statusCode == 200 else {
            throw AssistantError.apiError(http.statusCode, String(data: data, encoding: .utf8) ?? "–")
        }
        return data
    }

    /// R1-08: one line per request in DEBUG builds, to measure before changing timeouts.
    /// Model, duration and result only: never the message, the answer or the key.
    static func logLine(model: String, seconds: TimeInterval, result: String) -> String {
        "[DEBUG] Gemini request: model=\(model) duration=\(String(format: "%.1f", seconds))s result=\(result)"
    }

    private static func log(model: String, since started: Date, result: String) {
        #if DEBUG
        print(logLine(model: model, seconds: Date().timeIntervalSince(started), result: result))
        #endif
    }

    private static func extractText(from data: Data) throws -> String {
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let content = (json["candidates"] as? [[String: Any]])?.first?["content"] as? [String: Any],
              let text = (content["parts"] as? [[String: Any]])?.first?["text"] as? String,
              !text.isEmpty else { throw AssistantError.malformedResponse }
        return text
    }
}

/// After a timeout or overload the main model sits out for 15 minutes; the smaller one goes first.
/// In memory only: a new start of the app tries the main model again.
enum GeminiPause {
    static let length: TimeInterval = 15 * 60
    private static let lock = NSLock()
    nonisolated(unsafe) private static var until: [String: Date] = [:]

    static func pause(_ model: String, now: Date = Date()) { lock.withLock { until[model] = now.addingTimeInterval(length) } }
    static func isPaused(_ model: String, now: Date = Date()) -> Bool { lock.withLock { (until[model] ?? .distantPast) > now } }
    static func clear() { lock.withLock { until = [:] } }
}

/// Requests that actually left for Gemini, so one sentence never spends more than two.
enum GeminiBudget {
    static let perSentence = 2
    private static let lock = NSLock()
    nonisolated(unsafe) private static var count = 0
    static func note() { lock.withLock { count += 1 } }
    static var sent: Int { lock.withLock { count } }
}

/// The free tier allows the better model only about 20 requests a day. Once Google says so,
/// DONNA goes straight to the next model until the quota starts again (midnight in California).
enum GeminiQuota {
    private static func key(_ model: String) -> String { "gemini_quota_used_" + model }

    private static func day(_ date: Date) -> String {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "America/Los_Angeles") ?? .gmt
        let c = cal.dateComponents([.year, .month, .day], from: date)
        return "\(c.year ?? 0)-\(c.month ?? 0)-\(c.day ?? 0)"
    }

    static func isDailyLimit(_ error: AssistantError) -> Bool {
        if case .apiError(429, let body) = error { return body.contains("per day") || body.contains("PerDay") }
        return false
    }
    static func markUsedUp(_ model: String, now: Date = Date(), defaults: UserDefaults = .standard) { defaults.set(day(now), forKey: key(model)) }
    static func isUsedUp(_ model: String, now: Date = Date(), defaults: UserDefaults = .standard) -> Bool { defaults.string(forKey: key(model)) == day(now) }
}

// MARK: - Apple on-device

#if canImport(FoundationModels)
/// Runs on the Mac with Apple Intelligence; the iPhone 15 does not have it.
struct AppleModel: AssistantModel {
    let name = "Apple on-device"

    static var isAvailable: Bool {
        if case .available = SystemLanguageModel.default.availability { return true }
        return false
    }

    func answer(_ request: ModelRequest) async throws -> String {
        guard Self.isAvailable else { throw AssistantError.networkError("Apple Intelligence ist hier nicht verfügbar.") }
        let schema = try GenerationSchema(root: Self.convert(request.schema, name: "Antwort"), dependencies: [])
        let session = LanguageModelSession(instructions: request.system)
        // This API has no separate history parameter; earlier turns go into the prompt.
        let prompt = request.turns.count == 1 ? request.turns[0].text
            : request.turns.map { ($0.isUser ? "Nutzer: " : "DONNA: ") + $0.text }.joined(separator: "\n")
        return try await session.respond(to: prompt, schema: schema).content.jsonString
    }

    private static func convert(_ schema: [String: Any], name: String) -> DynamicGenerationSchema {
        if let values = schema["enum"] as? [String] { return DynamicGenerationSchema(name: name, anyOf: values) }
        let types = (schema["type"] as? [String]) ?? [(schema["type"] as? String) ?? "string"]
        switch types.first { $0 != "null" } {
        case "object":
            let properties = schema["properties"] as? [String: [String: Any]] ?? [:]
            return DynamicGenerationSchema(name: name, properties: properties.sorted { $0.key < $1.key }.map { key, value in
                DynamicGenerationSchema.Property(
                    name: key, description: value["description"] as? String, schema: convert(value, name: name + "_" + key),
                    isOptional: (value["type"] as? [String])?.contains("null") ?? false)
            })
        case "integer": return DynamicGenerationSchema(type: Int.self)
        case "boolean": return DynamicGenerationSchema(type: Bool.self)
        default:        return DynamicGenerationSchema(type: String.self)
        }
    }
}
#endif
