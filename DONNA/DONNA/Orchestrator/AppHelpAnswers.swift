import Foundation

/// Answers questions about DONNA itself with fixed, verified text instead of Gemini.
///
/// Bloom (CHI '26, Kap. 7.4) lost usability because people asked the chatbot about the
/// app and it invented answers. DONNA answers these questions from this table only.
/// Deliberately narrow: anything that could be a request to change something still
/// goes to Gemini.
enum AppHelpAnswers {

    enum Topic: CaseIterable { case capabilities, undo, privacy, appProblem, medicine, forgetMe, textSize }

    static func detect(_ text: String) -> Topic? {
        let t = text.lowercased()
        // Before the change words: „lösch alles, was du über mich weißt" is a question about data (R2-21).
        if isMedicineQuestion(t) { return .medicine }
        if t.firstMatch(of: /\b(lösch|vergiss|entfern)\w*\b.*\b(alles|alle daten|meine daten)\b.*\b(über mich|von mir|weißt|gespeichert|gemerkt)\b/) != nil
            || t.firstMatch(of: /\bvergiss\b.*\b(alles|mich)\b/) != nil { return .forgetMe }
        if t.firstMatch(of: /\b(schrift|text|buchstaben|schriftgröße|textgröße)\w*\b.*\b(größer|kleiner|groß|klein|lesen|ändern|einstellen)\b/) != nil
            || t.firstMatch(of: /\b(größere|kleinere)\s+(schrift|buchstaben)\b/) != nil { return .textSize }
        // „geht das an google?": about where the data goes, not an appointment at Google (R2-03).
        if t.contains("google") || t.contains("gemini"),
           t.hasSuffix("?") || t.firstMatch(of: /\b(geht|gehen|schickst|sendest|sieht|speicher\w*|bekommt|weiß|landet|landen|teilst|liest)\b/) != nil { return .privacy }
        // „meine Daten" only in a question: „meine daten für die steuer sortieren" is a task.
        if t.firstMatch(of: /\bmeine[n]?\s+daten\b/) != nil, t.hasSuffix("?") || t.firstMatch(of: /\b(was|wo|wer|wie|wohin|passiert|sicher)\b/) != nil { return .privacy }
        let changeWords = ["verschieb", "lösch", "trag", "erstell", "leg ", "anlegen", "ändere", "streich", "absag", "erinner"]
        guard !changeWords.contains(where: { t.contains($0) }) else { return nil }

        let phrases: [(Topic, [String])] = [
            (.capabilities, ["was kannst du", "wobei kannst du", "wobei hilfst du", "was machst du", "wie hilfst du mir", "was kann donna"]),
            (.undo, ["rückgängig", "undo", "aus versehen", "versehentlich"]),
            (.privacy, ["datenschutz", "was siehst du", "was weißt du über mich", "was bekommt google", "was sieht google",
                        "was sieht gemini", "wohin gehen", "wer sieht", "speicherst du", "wo speicherst",
                        "wer liest", "privatsphäre", "in die cloud", "auf einem server"]),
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
            return "Gemini ist der Sprachdienst von Google. Für den Chat bekommt Gemini deine Nachricht und eine anonyme Übersicht der nächsten 12 Stunden: Zeiten, Dauern und Arten, keine Titel, Namen oder Orte. Dazu kommt der letzte Chatverlauf: Was du selbst schreibst und was in meinen Vorschlägen steht, sieht Gemini also. Briefings, Übersichten und der Wochen-Check-in bleiben auf dem Gerät."
        case .appProblem:
            return "Fehler in der App kann ich im Chat weder prüfen noch beheben. Notiere am besten, was du getan hast und was passiert ist, dann lässt es sich gezielt reparieren."
        case .medicine:
            return medicineAnswer
        case .forgetMe:
            return "Im Chat kann ich das nicht löschen, aber du kannst es selbst tun: In den Einstellungen (auf dem iPhone unter „Mehr“) zeigt „Was DONNA weiß“ alles, was ich mir gemerkt habe, dort löschst du einzelne Notizen oder „Beobachtetes löschen“. Unter „Datenschutz“ löschst du mit „Chat-Verlauf löschen“ unseren ganzen Chat. Deine Termine, Aufgaben und Routinen bleiben dabei, wie sie sind."
        case .textSize:
            #if os(iOS)
            return "Die Schriftgröße stellst du auf dem iPhone ein, DONNA folgt ihr: Einstellungen → Bedienungshilfen → Anzeige & Textgröße → Größerer Text. Dort kannst du den Regler weiter nach rechts schieben."
            #else
            return "Auf dem Mac geht das unter Systemeinstellungen → Bedienungshilfen → Anzeige → Textgröße. Alles auf dem Bildschirm vergrößert Systemeinstellungen → Bedienungshilfen → Zoom."
            #endif
        }
    }

    /// Fixed and warm, never advice: DONNA cannot judge medicine, and a model must not try (R2-09).
    static let medicineAnswer = "Das ist eine gute Frage für deine Arztpraxis oder Apotheke. Ich kann das nicht beurteilen und möchte dir nichts Falsches sagen. Wenn es dir nicht gut geht, erreichst du den ärztlichen Bereitschaftsdienst unter 116117, im Notfall die 112."

    /// Forgotten, taken twice, how much, side effects. „Tabletten um 8 und 20 Uhr" and „Tablette genommen" are not such questions.
    static func isMedicineQuestion(_ text: String) -> Bool {
        let t = text.lowercased()
        guard t.firstMatch(of: /\b(tablette\w*|medikament\w*|medizin|pille\w*|kapsel\w*|tropfen|dosis|dosierung|insulin|spritze\w*|antibiotik\w*|ibuprofen|paracetamol|aspirin|blutverdünner\w*|schmerzmittel|arznei\w*)\b/) != nil else { return false }
        let worry = /\b(vergessen|verpasst|ausgelassen|doppelt|zweimal genommen|zwei genommen|zu viel|zuviel|zwei nehmen|nachnehmen|nachholen|wie viel\w*|wieviel\w*|dosis|dosierung|nebenwirkung\w*|wechselwirkung\w*|vertrag\w*|verträglich|absetzen|überdosis|schädlich|gefährlich|darf ich|soll ich|muss ich|kann ich)\b/
        return t.firstMatch(of: worry) != nil
    }
}
