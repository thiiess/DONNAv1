import Foundation
#if canImport(FoundationModels)
import FoundationModels
#endif

/// B2 tone check (Bloom, Kap. 3.5): before a reply is shown, Apple's on-device model
/// checks it for guilt, pressure or judgement. Only flagged replies are rewritten
/// (by Gemini, see InternalAssistantClient.rewriteGently) — the small model detects
/// reliably but rewrites poorly (test 12.12.2026).
///
/// Fail-open: without Apple Intelligence (e.g. iPhone 15), on error, or after 3 s the
/// reply counts as fine and is shown unchanged.
enum ToneFilter {

    /// The clearest cases without any model, so the iPhone 15 is covered too.
    static func soundsPushy(_ text: String) -> Bool {
        let t = text.lowercased()
        let phrases = ["schon wieder", "du hast nicht", "hast du nicht geschafft", "nicht geschafft", "du solltest", "du musst", "du hättest", "endlich", "wieder vergessen",
                       "nicht gemacht", "reiß dich", "streng dich", "enttäusch", "faul", "immer noch nicht", "versagt"]
        return t.contains("!") || phrases.contains { t.contains($0) }
    }

    static func hasPressure(_ text: String) async -> Bool {
        if soundsPushy(text) { return true }
        #if canImport(FoundationModels)
        guard case .available = SystemLanguageModel.default.availability else { return false }
        let verdict: Bool?? = await withTaskGroup(of: Bool?.self) { group in
            group.addTask { try? await classify(text) }
            group.addTask {
                try? await Swift.Task.sleep(for: .seconds(3))
                return nil
            }
            let first = await group.next()
            group.cancelAll()
            return first
        }
        return (verdict ?? nil) ?? false
        #else
        return false
        #endif
    }

    #if canImport(FoundationModels)
    @Generable
    struct Verdict {
        @Guide(description: "true nur, wenn der Text Schuld zuweist, Druck macht, vorwurfsvoll ist oder das Verhalten der Person bewertet")
        var hasPressure: Bool
    }

    private static func classify(_ text: String) async throws -> Bool {
        let session = LanguageModelSession(instructions: "Du prüfst kurze Antworten einer Kalender-Assistentin nur auf ihren Ton.")
        let response = try await session.respond(to: "Text: \(text)", generating: Verdict.self)
        return response.content.hasPressure
    }
    #endif
}
