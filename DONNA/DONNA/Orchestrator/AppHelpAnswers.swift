import Foundation

/// Answers questions about DONNA itself with fixed, verified text instead of Gemini.
///
/// Bloom (CHI '26, Kap. 7.4) lost usability because people asked the chatbot about the
/// app and it invented answers. DONNA answers these questions from this table only.
/// Deliberately narrow: anything that could be a request to change something still
/// goes to Gemini.
enum AppHelpAnswers {

    enum Topic: CaseIterable { case capabilities, undo, privacy, appProblem }

    static func detect(_ text: String) -> Topic? {
        let t = text.lowercased()
        let changeWords = ["verschieb", "lösch", "trag", "erstell", "leg ", "anlegen", "ändere", "streich", "absag", "erinner"]
        guard !changeWords.contains(where: { t.contains($0) }) else { return nil }

        let phrases: [(Topic, [String])] = [
            (.capabilities, ["was kannst du", "wobei kannst du", "wobei hilfst du", "was machst du", "wie hilfst du mir", "was kann donna"]),
            (.undo, ["rückgängig", "undo", "aus versehen", "versehentlich"]),
            (.privacy, ["datenschutz", "was siehst du", "was weißt du über mich", "was bekommt google", "was sieht google",
                        "was sieht gemini", "meine daten", "wohin gehen", "wer sieht"]),
            (.appProblem, ["funktioniert nicht", "stürzt ab", "abgestürzt", "hängt sich auf", "bug",
                           "lädt nicht", "synchronisiert nicht", "wird nicht angezeigt", "zeigt nichts"]),
        ]
        return phrases.first { _, words in words.contains { t.contains($0) } }?.0
    }

    static func answer(_ topic: Topic) -> String {
        switch topic {
        case .capabilities:
            return "Ich kann Termine, Serientermine, Aufgaben und Routinen anlegen, verschieben, umbenennen, abhaken oder löschen, dein Schlaffenster setzen und einen Erholungstag einlegen. Mit „Check-in“ schauen wir gemeinsam auf deine Woche. Ich ändere nichts ohne deine Bestätigung, und Fragen wie „Was steht heute an?“ beantworte ich direkt aus deinem Kalender."
        case .undo:
            return "Schreib mir einfach „doch nicht“ oder „mach das rückgängig“, dann nenne ich dir die letzte Änderung und frage einmal nach. Nach jeder Änderung erscheint außerdem kurz ein Hinweis mit „Rückgängig“. Auf dem iPhone holt Schütteln ihn zurück, auf dem Mac geht es über das Menü Bearbeiten oder mit ⇧⌘Z."
        case .privacy:
            return "Für den Chat bekommt Gemini deine Nachricht und eine anonyme Übersicht der nächsten 12 Stunden: Zeiten, Dauern und Arten, keine Titel, Namen oder Orte. Dazu kommt der letzte Chatverlauf: Was du selbst schreibst und was in meinen Vorschlägen steht, sieht Gemini also. Briefings, Übersichten und der Wochen-Check-in bleiben auf dem Gerät."
        case .appProblem:
            return "Fehler in der App kann ich im Chat weder prüfen noch beheben. Notiere am besten, was du getan hast und was passiert ist, dann lässt es sich gezielt reparieren."
        }
    }
}
