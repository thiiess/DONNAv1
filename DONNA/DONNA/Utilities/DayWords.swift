import Foundation

/// Which days a German sentence names. The device works dates out itself: a model once
/// called Saturday „Freitag, 19. Dezember".
enum DayWords {
    struct Hit: Equatable {
        let day: Date; let isWeekday: Bool; let position: Int
        /// „Dienstag nächste Woche": the week is said, so the day is certain (run 3, R3-02).
        var weekSaid = false
    }

    private static let names: [(String, Int)] = [("montag", 2), ("dienstag", 3), ("mittwoch", 4), ("donnerstag", 5), ("freitag", 6), ("samstag", 7), ("sonnabend", 7), ("sonntag", 1)]
    private static let months = ["januar", "februar", "märz", "april", "mai", "juni", "juli", "august", "september", "oktober", "november", "dezember"]

    /// In the order they appear. „freitags" is a rhythm, not a day.
    static func hits(in text: String, now: Date = Date()) -> [Hit] {
        let cal = Calendar.current
        let today = cal.startOfDay(for: now)
        let t = text.lowercased()
        var found: [Hit] = []
        func add(_ day: Date?, _ range: Range<String.Index>, weekday: Bool = false, weekSaid: Bool = false) {
            guard let day else { return }
            found.append(Hit(day: day, isWeekday: weekday, position: t.distance(from: t.startIndex, to: range.lowerBound), weekSaid: weekSaid))
        }
        func plus(_ n: Int) -> Date? { cal.date(byAdding: .day, value: n, to: today) }
        func dated(_ day: Int, _ month: Int, _ year: Int? = nil) -> Date? { date(day: day, month: month, year: year, now: now) }
        for m in t.matches(of: /\b(heute|übermorgen|morgen)\b/) {
            // „Guten Morgen" greets.
            if t[..<m.range.lowerBound].hasSuffix("guten ") { continue }
            add(plus(["heute": 0, "morgen": 1, "übermorgen": 2][String(m.1)] ?? 0), m.range)
        }
        var withYear: [Range<String.Index>] = []
        for m in t.matches(of: /\b(\d{1,2})\.\s?(\d{1,2})\.(\d{4}|\d{2})\b(?![.:])/) {
            if let d = Int(m.1), let mo = Int(m.2), let y = Int(m.3) { add(dated(d, mo, y < 100 ? 2000 + y : y), m.range); withYear.append(m.range) }
        }
        for m in t.matches(of: /\b(\d{1,2})\.\s?(\d{1,2})\b\.?(?!\d)/) where !withYear.contains(where: { $0.overlaps(m.range) }) {
            if let d = Int(m.1), let mo = Int(m.2) { add(dated(d, mo), m.range) }
        }
        for m in t.matches(of: /\b(\d{1,2})\.?\s*(januar|februar|märz|april|mai|juni|juli|august|september|oktober|november|dezember)\b/) {
            if let d = Int(m.1), let month = months.firstIndex(of: String(m.2)) { add(dated(d, month + 1), m.range) }
        }
        for (name, weekday) in names + shortNames {
            for range in t.ranges(of: name) {
                let before = range.lowerBound == t.startIndex ? nil : t[t.index(before: range.lowerBound)]
                let after = range.upperBound == t.endIndex ? nil : t[range.upperBound]
                guard before?.isLetter != true, after?.isLetter != true, before?.isNumber != true else { continue }
                if name == "so", !isSunday(t, at: range) { continue }
                if let weeks = weeksAhead(t, around: range) {
                    add(self.weekday(weekday, weeksAhead: weeks, now: now), range, weekday: true, weekSaid: true)
                    continue
                }
                let ahead = (weekday - cal.component(.weekday, from: today) + 7) % 7
                add(plus(ahead == 0 ? 7 : ahead), range, weekday: true)
            }
        }
        return found.sorted { $0.position < $1.position }
    }

    /// „dienstag nächste woche", „nächste woche dienstag", „am dienstag in der übernächsten woche":
    /// how many calendar weeks ahead the weekday at `range` lies. nil = no week is said next to it.
    static func weeksAhead(_ t: String, around range: Range<String.Index>) -> Int? {
        let before = t[..<range.lowerBound], after = t[range.upperBound...]
        if let m = after.firstMatch(of: /^\s+(?:in\s+der\s+|der\s+)?(über)?nächste[nr]?\s+woche\b/) { return m.1 == nil ? 1 : 2 }
        if let m = before.firstMatch(of: /(über)?nächste[nr]?\s+woche\s+(?:am\s+|den\s+)?$/) { return m.1 == nil ? 1 : 2 }
        return nil
    }

    /// The weekday (1 = Sunday) in the calendar week `weeksAhead` weeks after this one (weeks start on Monday).
    static func weekday(_ weekday: Int, weeksAhead: Int, now: Date = Date()) -> Date? {
        let cal = Calendar.current
        let today = cal.startOfDay(for: now)
        let fromMonday = (cal.component(.weekday, from: today) + 5) % 7
        let target = (weekday + 5) % 7
        return cal.date(byAdding: .day, value: 7 * weeksAhead - fromMonday + target, to: today)
    }

    /// A day that exists, and only then: Calendar would turn the 31.2. into the 3.3. (run 2, R2-01).
    /// Without a year it is the next such day from today; a 29.2. only in a leap year.
    static func date(day: Int, month: Int, year: Int? = nil, now: Date = Date()) -> Date? {
        let cal = Calendar.current
        let today = cal.startOfDay(for: now)
        func real(_ y: Int) -> Date? {
            guard (1...31).contains(day), (1...12).contains(month),
                  let date = cal.date(from: DateComponents(year: y, month: month, day: day)),
                  cal.component(.day, from: date) == day, cal.component(.month, from: date) == month else { return nil }
            return date
        }
        if let year { return real(year) }
        let thisYear = cal.component(.year, from: now)
        if let date = real(thisYear), date >= today { return date }
        return real(thisYear + 1)
    }

    /// „31.2." or „30. februar" in the text: a day that does not exist when it would fall. nil if every date is real.
    static func impossibleDate(in text: String, now: Date = Date()) -> String? {
        let t = text.lowercased()
        for m in t.matches(of: /\b(\d{1,2})\.\s?(\d{1,2})(?:\.(\d{4}|\d{2})\b|\.)?(?![\d:])/) {
            guard let d = Int(m.1), let mo = Int(m.2), (1...12).contains(mo), (1...31).contains(d) else { continue }
            // „8.30" is a time.
            if m.output.0.last != ".", m.3 == nil, String(m.2).count == 2, mo > 12 || d < 24 && String(m.2).first == "0" { continue }
            let year = m.3.flatMap { Int($0) }.map { $0 < 100 ? 2000 + $0 : $0 }
            if date(day: d, month: mo, year: year, now: now) == nil { return "\(d).\(mo)." + (year.map { "\($0)" } ?? "") }
        }
        for m in t.matches(of: /\b(\d{1,2})\.?\s*(januar|februar|märz|april|mai|juni|juli|august|september|oktober|november|dezember)\b/) {
            if let d = Int(m.1), let month = months.firstIndex(of: String(m.2)), (1...31).contains(d), date(day: d, month: month + 1, now: now) == nil {
                return "\(d). \(String(m.2).prefix(1).uppercased() + String(m.2).dropFirst())"
            }
        }
        return nil
    }

    /// „mi 8:30", „do 19uhr", „fr 15-20": how people type in a hurry (run 1, R1-04).
    private static let shortNames: [(String, Int)] = [("mo", 2), ("di", 3), ("mi", 4), ("do", 5), ("fr", 6), ("sa", 7), ("so", 1)]

    /// „so" is mostly an ordinary word („mach das so", „so um 15 Uhr"). It is Sunday only after
    /// „am", „nächsten" and the like, or right before a date or a time span („so 10-16", „so 27.12.").
    private static func isSunday(_ t: String, at range: Range<String.Index>) -> Bool {
        // „bis so 18 Uhr", „für so 2 Stunden" mean „about": only these words make it a day.
        let before = t[..<range.lowerBound].split(whereSeparator: { !$0.isLetter }).last.map(String.init)
        if let before, ["am", "nächsten", "nächster", "kommenden", "diesen", "dieser", "vom"].contains(before) { return true }
        let rest = t[range.upperBound...].drop { $0 == "." || $0 == " " }
        guard let m = rest.firstMatch(of: /^(\d{1,2}\.\d{1,2}\.?|\d{1,2}(:\d{2})?\s*(-|–|bis)\s*\d{1,2}(:\d{2})?|\d{1,2}:\d{2})/) else { return false }
        // „so 15-20 Minuten" is a guess at a length.
        return rest[m.range.upperBound...].firstMatch(of: /^\s*(min|std|stund|euro|€|leute|mal|%|jahr|tag|woche)/) == nil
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
        if hit?.weekSaid == true { return meant }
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
