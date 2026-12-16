import Foundation

/// Which days a German sentence names. The device works dates out itself: a model once
/// called Saturday „Freitag, 19. Dezember".
enum DayWords {
    struct Hit: Equatable { let day: Date; let isWeekday: Bool; let position: Int }

    private static let names: [(String, Int)] = [("montag", 2), ("dienstag", 3), ("mittwoch", 4), ("donnerstag", 5), ("freitag", 6), ("samstag", 7), ("sonnabend", 7), ("sonntag", 1)]
    private static let months = ["januar", "februar", "märz", "april", "mai", "juni", "juli", "august", "september", "oktober", "november", "dezember"]

    /// In the order they appear. „freitags" is a rhythm, not a day.
    static func hits(in text: String, now: Date = Date()) -> [Hit] {
        let cal = Calendar.current
        let today = cal.startOfDay(for: now)
        let t = text.lowercased()
        var found: [Hit] = []
        func add(_ day: Date?, _ range: Range<String.Index>, weekday: Bool = false) {
            guard let day else { return }
            found.append(Hit(day: day, isWeekday: weekday, position: t.distance(from: t.startIndex, to: range.lowerBound)))
        }
        func plus(_ n: Int) -> Date? { cal.date(byAdding: .day, value: n, to: today) }
        func dated(_ day: Int, _ month: Int) -> Date? {
            guard (1...31).contains(day), (1...12).contains(month),
                  let date = cal.date(from: DateComponents(year: cal.component(.year, from: now), month: month, day: day)) else { return nil }
            return date < today ? cal.date(byAdding: .year, value: 1, to: date) : date
        }
        for m in t.matches(of: /\b(heute|übermorgen|morgen)\b/) {
            // „Guten Morgen" greets.
            if t[..<m.range.lowerBound].hasSuffix("guten ") { continue }
            add(plus(["heute": 0, "morgen": 1, "übermorgen": 2][String(m.1)] ?? 0), m.range)
        }
        for m in t.matches(of: /\b(\d{1,2})\.\s?(\d{1,2})\b\.?(?!\d)/) { if let d = Int(m.1), let mo = Int(m.2) { add(dated(d, mo), m.range) } }
        for m in t.matches(of: /\b(\d{1,2})\.?\s*(januar|februar|märz|april|mai|juni|juli|august|september|oktober|november|dezember)\b/) {
            if let d = Int(m.1), let month = months.firstIndex(of: String(m.2)) { add(dated(d, month + 1), m.range) }
        }
        for (name, weekday) in names {
            for range in t.ranges(of: name) {
                let before = range.lowerBound == t.startIndex ? nil : t[t.index(before: range.lowerBound)]
                let after = range.upperBound == t.endIndex ? nil : t[range.upperBound]
                guard before?.isLetter != true, after?.isLetter != true else { continue }
                let ahead = (weekday - cal.component(.weekday, from: today) + 7) % 7
                add(plus(ahead == 0 ? 7 : ahead), range, weekday: true)
            }
        }
        return found.sorted { $0.position < $1.position }
    }

    /// Something that happens again and again, or a span: no single day.
    static func isRecurring(_ text: String) -> Bool {
        text.lowercased().firstMatch(of: /\b(jede[nrs]?|alle|immer|künftig|täglich|wöchentlich|regelmäßig|ab jetzt|ab sofort|in zukunft|(mon|diens|donners|frei|sams|sonn)tags|mittwochs)\b/) != nil
    }

    /// The one day a sentence is about; nil if it names none or several.
    static func single(in text: String, now: Date = Date()) -> Date? {
        guard !isRecurring(text) else { return nil }
        let days = Set(hits(in: text, now: now).map(\.day))
        return days.count == 1 ? days.first : nil
    }

    /// „ab Donnerstag", „fängt morgen an": where a rhythm begins.
    static func start(in text: String, now: Date = Date()) -> Date? {
        let t = text.lowercased()
        guard let marker = t.firstMatch(of: /\b(ab|beginn\w*|fäng\w*|fang\w*|anfang\w*|start\w*|los|erstmals|zuerst|erste mal|erstes mal)\b/) else { return nil }
        let position = t.distance(from: t.startIndex, to: marker.range.lowerBound)
        let all = hits(in: text, now: now)
        return (all.first { $0.position > position } ?? all.first)?.day
    }

    /// The date a proposal should have, if the sentence settles it; nil = leave it.
    static func corrected(_ proposed: Date, for text: String, now: Date = Date()) -> Date? {
        let cal = Calendar.current
        guard let meant = single(in: text, now: now), !cal.isDate(meant, inSameDayAs: proposed) else { return nil }
        let hit = hits(in: text, now: now).first
        // „Freitag in einer Woche", „nächsten Freitag", or Friday said on a Friday: the weekday is all that is certain.
        if hit?.isWeekday == true, cal.component(.weekday, from: proposed) == cal.component(.weekday, from: meant),
           proposed >= cal.startOfDay(for: now),
           text.lowercased().firstMatch(of: /woche|nächst/) != nil || cal.isDate(proposed, inSameDayAs: now) { return nil }
        return meant
    }

    /// For the model: „Mittwoch = 2026-12-16; …"
    static func table(now: Date = Date(), days: Int = 14) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "de_DE")
        f.dateFormat = "EEEE = yyyy-MM-dd"
        return (0..<days).compactMap { Calendar.current.date(byAdding: .day, value: $0, to: now) }.map(f.string(from:)).joined(separator: "; ")
    }

    static func label(_ date: Date) -> String {
        date.formatted(Date.FormatStyle(locale: Locale(identifier: "de_DE")).weekday(.wide).day().month(.wide))
    }
}
