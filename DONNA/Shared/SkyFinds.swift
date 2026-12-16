import SwiftUI

/// Something that stays in the sky: one per week in which enough stars came together.
/// Nothing is ever taken away, and a week without one is not mentioned.
struct SkyFind: Codable, Equatable, Identifiable {
    enum Rarity: Int, Codable, CaseIterable, Comparable {
        case common, rare, epic, legendary
        static func < (a: Self, b: Self) -> Bool { a.rawValue < b.rawValue }
        var title: String { ["Gewöhnlich", "Selten", "Episch", "Legendär"][rawValue] }
        var hex: String { ["#C9D3E0", "#6FB7FF", "#C08BFF", "#FFC85C"][rawValue] }
    }

    enum Kind: String, Codable, CaseIterable {
        case moon, doubleStar, cluster, blueStar, rockPlanet
        case comet, gasGiant, ringPlanet, redGiant
        case galaxy, nebula, meteors
        case blackHole, aurora, supernova
        case bigDipper, littleDipper, cassiopeia, swan, lyre, crown
        case orion, eagle, lion, twins, bull, dolphin, scorpion, pegasus
        case asteroids, whiteDwarf, moons
        case icePlanet, lavaPlanet, oceanPlanet, globular, planetaryNebula, bloodMoon
        case pulsar, twinGalaxies, eclipse, greatComet, quasar, wormhole
        case satellite, probe, rocket, telescope, station, astronaut
        case tent, campfire, pines, hut, fireflies, windmill, lighthouse, fox, observatory
        case balloon, starWhale

        var rarity: Rarity {
            switch self {
            case .moon, .doubleStar, .cluster, .blueStar, .rockPlanet, .bigDipper, .littleDipper, .cassiopeia, .swan, .lyre, .crown,
                 .asteroids, .whiteDwarf, .moons, .satellite, .tent, .campfire, .pines, .hut, .fireflies: .common
            case .comet, .gasGiant, .ringPlanet, .redGiant, .orion, .eagle, .lion, .twins, .bull, .dolphin, .icePlanet, .lavaPlanet, .oceanPlanet,
                 .globular, .planetaryNebula, .bloodMoon, .probe, .rocket, .windmill, .lighthouse, .fox, .balloon: .rare
            case .galaxy, .nebula, .meteors, .scorpion, .pegasus, .pulsar, .twinGalaxies, .eclipse, .greatComet, .telescope, .station, .observatory: .epic
            case .blackHole, .aurora, .supernova, .quasar, .wormhole, .astronaut, .starWhale: .legendary
            }
        }
        var title: String {
            switch self {
            case .moon: "Kleiner Mond"
            case .doubleStar: "Doppelstern"
            case .cluster: "Sternhaufen"
            case .blueStar: "Blauer Stern"
            case .rockPlanet: "Gesteinsplanet"
            case .comet: "Komet"
            case .gasGiant: "Gasriese"
            case .ringPlanet: "Ringplanet"
            case .redGiant: "Roter Riese"
            case .galaxy: "Spiralgalaxie"
            case .nebula: "Sternennebel"
            case .meteors: "Sternschnuppen"
            case .blackHole: "Schwarzes Loch"
            case .aurora: "Polarlicht"
            case .supernova: "Supernova"
            case .bigDipper: "Großer Wagen"
            case .littleDipper: "Kleiner Wagen"
            case .cassiopeia: "Kassiopeia"
            case .swan: "Schwan"
            case .lyre: "Leier"
            case .crown: "Nördliche Krone"
            case .orion: "Orion"
            case .eagle: "Adler"
            case .lion: "Löwe"
            case .twins: "Zwillinge"
            case .bull: "Stier"
            case .dolphin: "Delfin"
            case .scorpion: "Skorpion"
            case .pegasus: "Pegasus"
            case .asteroids: "Asteroiden"
            case .whiteDwarf: "Weißer Zwerg"
            case .moons: "Planet mit Monden"
            case .icePlanet: "Eisplanet"
            case .lavaPlanet: "Lavaplanet"
            case .oceanPlanet: "Wasserwelt"
            case .globular: "Kugelsternhaufen"
            case .planetaryNebula: "Planetarischer Nebel"
            case .bloodMoon: "Roter Mond"
            case .pulsar: "Pulsar"
            case .twinGalaxies: "Zwei Galaxien"
            case .eclipse: "Sonnenfinsternis"
            case .greatComet: "Großer Komet"
            case .quasar: "Quasar"
            case .wormhole: "Wurmloch"
            case .satellite: "Satellit"
            case .probe: "Raumsonde"
            case .rocket: "Rakete"
            case .telescope: "Weltraumteleskop"
            case .station: "Raumstation"
            case .astronaut: "Astronautin"
            case .tent: "Zelt"
            case .campfire: "Lagerfeuer"
            case .pines: "Tannen"
            case .hut: "Hütte"
            case .fireflies: "Glühwürmchen"
            case .windmill: "Windrad"
            case .lighthouse: "Leuchtturm"
            case .fox: "Fuchs"
            case .observatory: "Sternwarte"
            case .balloon: "Heißluftballon"
            case .starWhale: "Sternenwal"
            }
        }
        var fact: String {
            switch self {
            case .moon: "Seine Krater stammen von Einschlägen, die Milliarden Jahre her sein können."
            case .doubleStar: "Zwei Sterne, die umeinander kreisen. Im All ist das nichts Ungewöhnliches."
            case .cluster: "Sterne, die aus derselben Wolke entstanden sind."
            case .blueStar: "Blaue Sterne sind heißer als gelbe und rote."
            case .rockPlanet: "Fester Boden, wie bei Erde und Mars."
            case .comet: "Ein Brocken aus Eis und Staub. Sein Schweif zeigt von der Sonne weg."
            case .gasGiant: "Seine Streifen sind Wolkenbänder, wie beim Jupiter."
            case .ringPlanet: "Ringe wie die des Saturn bestehen vor allem aus Eis."
            case .redGiant: "So kann ein Stern aussehen, der sich am Ende seines Lebens aufbläht."
            case .galaxy: "Milliarden Sterne in einem Wirbel, ähnlich wie unsere Milchstraße."
            case .nebula: "Gas und Staub, aus denen neue Sterne entstehen können."
            case .meteors: "Meist kleine Staubkörner, die in der Atmosphäre verglühen."
            case .blackHole: "Aus seinem Inneren kommt nicht einmal Licht heraus."
            case .aurora: "Teilchen von der Sonne bringen die obere Luft zum Leuchten."
            case .supernova: "Eine Sternexplosion, die kurz heller sein kann als eine ganze Galaxie."
            case .bigDipper: "Sieben helle Sterne, ein Teil des Sternbilds Großer Bär."
            case .littleDipper: "An seiner Deichsel sitzt der Polarstern, der fast genau im Norden steht."
            case .cassiopeia: "Das Himmels-W. In Deutschland ist es in jeder klaren Nacht zu sehen."
            case .swan: "Er fliegt im Sommer die Milchstraße entlang."
            case .lyre: "Zu ihr gehört Wega, einer der hellsten Sterne am Sommerhimmel."
            case .crown: "Ein kleiner Halbkreis aus Sternen, am besten im Frühling und Sommer zu sehen."
            case .orion: "Seine drei Gürtelsterne sind das Zeichen des Winterhimmels."
            case .eagle: "Sein hellster Stern Altair ist knapp 17 Lichtjahre entfernt."
            case .lion: "Ein Frühlingssternbild. Sein hellster Stern heißt Regulus."
            case .twins: "Castor und Pollux, zwei helle Sterne nebeneinander."
            case .bull: "Sein rotes Auge ist der Riesenstern Aldebaran."
            case .dolphin: "Klein und leicht zu übersehen, am Sommerhimmel neben dem Adler."
            case .scorpion: "In Deutschland steht er im Sommer tief am Südhorizont und ist nie ganz zu sehen."
            case .pegasus: "Vier Sterne bilden das große Herbstviereck. Einer davon gehört heute zu Andromeda."
            case .asteroids: "Gesteinsbrocken, die bei der Entstehung der Planeten übrig blieben."
            case .whiteDwarf: "Der heiße Rest eines Sterns, etwa so groß wie die Erde."
            case .moons: "Jupiter und Saturn haben jeweils Dutzende davon."
            case .icePlanet: "Weit weg von seinem Stern ist es so kalt, dass fast alles gefriert."
            case .lavaPlanet: "Manche Planeten kreisen so nah um ihren Stern, dass Gestein schmelzen kann."
            case .oceanPlanet: "Wie die Erde: Auf ihr bedeckt Wasser mehr als zwei Drittel der Oberfläche."
            case .globular: "Hunderttausende sehr alte Sterne, dicht beieinander."
            case .planetaryNebula: "Die abgestoßene Hülle eines sterbenden Sterns. Mit Planeten hat er nichts zu tun."
            case .bloodMoon: "Bei einer Mondfinsternis färbt Licht aus der Erdatmosphäre den Mond rot."
            case .pulsar: "Ein Sternrest, der sich dreht und dabei wie ein Leuchtturm blinkt."
            case .twinGalaxies: "Wenn Galaxien sich treffen, stoßen ihre Sterne fast nie zusammen."
            case .eclipse: "Der Mond verdeckt die Sonne, und ihre äußere Hülle wird sichtbar."
            case .greatComet: "Kometen haben oft zwei Schweife: einen aus Staub und einen aus Gas."
            case .quasar: "Das helle Zentrum einer Galaxie, angetrieben von einem Schwarzen Loch."
            case .wormhole: "Eine Abkürzung durch den Raum. Bisher gibt es sie nur in der Theorie."
            case .satellite: "Manche sieht man abends als wandernden Lichtpunkt."
            case .probe: "Voyager 1 ist weiter von der Erde entfernt als alles andere, was Menschen gebaut haben."
            case .rocket: "Um in eine Umlaufbahn zu kommen, muss sie fast 8 Kilometer pro Sekunde schnell werden."
            case .telescope: "Außerhalb der Atmosphäre ist der Blick ins All viel klarer."
            case .station: "Die ISS umrundet die Erde etwa alle 90 Minuten."
            case .astronaut: "In der Umlaufbahn sieht man etwa 16 Sonnenaufgänge am Tag."
            case .tent: "Ein guter Platz, um nach oben zu schauen."
            case .campfire: "Nach dem Blick ins Feuer brauchen die Augen eine Weile, bis sie wieder viele Sterne sehen."
            case .pines: "Sie stehen einfach da. Manchmal reicht das."
            case .hut: "Weit weg von der Stadt sieht man am meisten Sterne."
            case .fireflies: "Sie leuchten fast ohne Wärme zu verlieren."
            case .windmill: "Nachts dreht es sich weiter."
            case .lighthouse: "Jeder hat sein eigenes Blinkmuster, damit man ihn erkennt."
            case .fox: "Er ist meist in der Dämmerung und nachts unterwegs."
            case .observatory: "Ihre Kuppel dreht sich mit dem Teleskop über den Himmel."
            case .balloon: "Er steigt, weil warme Luft leichter ist als kalte."
            case .starWhale: "Den gibt es nur hier."
            }
        }
        /// Spread over the whole sky, behind everything else.
        var isBackdrop: Bool { self == .aurora || self == .nebula }
        /// Where it stands on the hills, 0…1 from the left; nil = in the sky.
        var ground: Double? {
            switch self {
            case .lighthouse: 0.06
            case .pines: 0.17
            case .fox: 0.28
            case .tent: 0.38
            case .campfire: 0.47
            case .hut: 0.58
            case .fireflies: 0.68
            case .observatory: 0.79
            case .windmill: 0.92
            default: nil
            }
        }
    }

    /// „2026-W51", with „-2" for a second one in the same week.
    var week: String
    var kind: Kind
    var seed: Int
    /// How much of the light it took; nil = found before there was one.
    var cost: Double? = nil
    var found: Date? = nil
    var id: String { week }

    // MARK: Finding

    /// In percent, common first. The same for everyone: how much someone plans must not matter.
    static let chances: [Double] = [58, 28, 11, 3]

    /// `roll` and `pick` are 0..<1. Every fourth find is at least rare, every twelfth at
    /// least epic. Nothing comes twice as long as anything is missing: if a level is
    /// complete, the next one up is used, then the ones below.
    static func draw(week: String, owned: [SkyFind], roll: Double, pick: Double, seed: Int, now: Date = Date()) -> SkyFind {
        var rarity = Rarity.legendary
        var left = roll * 100
        for (index, chance) in chances.enumerated() {
            if left < chance { rarity = Rarity(rawValue: index) ?? .common; break }
            left -= chance
        }
        let number = owned.count + 1
        if number.isMultiple(of: 12) { rarity = max(rarity, .epic) } else if number.isMultiple(of: 4) { rarity = max(rarity, .rare) }
        let have = Set(owned.map(\.kind))
        let levels = Rarity.allCases.filter { $0 >= rarity } + Rarity.allCases.filter { $0 < rarity }.reversed()
        let pool = levels.lazy.map { level in Kind.allCases.filter { $0.rarity == level && !have.contains($0) } }.first { !$0.isEmpty }
            ?? Kind.allCases.filter { $0.rarity == rarity }
        return SkyFind(week: week, kind: pool[min(pool.count - 1, Int(pick * Double(pool.count)))], seed: seed, cost: 1, found: now)
    }

    // MARK: Place in the sky

    static let perSky = 7
    private static let places: [(Double, Double)] = [(0.15, 0.15), (0.63, 0.21), (0.40, 0.11), (0.10, 0.70), (0.56, 0.73), (0.90, 0.69), (0.32, 0.23)]

    /// In the order they were found, so each keeps its place. Once all places are taken,
    /// the rarer one is shown, then the newer one.
    static func placed(_ finds: [SkyFind]) -> [(find: SkyFind, x: Double, y: Double)] {
        var result: [Int: SkyFind] = [:]
        for (index, find) in finds.filter({ !$0.kind.isBackdrop && $0.kind.ground == nil }).enumerated() {
            let place = index % places.count
            if let there = result[place], there.kind.rarity > find.kind.rarity { continue }
            result[place] = find
        }
        return result.sorted { $0.key < $1.key }.map { ($0.value, places[$0.key].0, places[$0.key].1) }
    }

    /// Seven fit into one sky; the rest fills further ones. Newest sky first. What stands on
    /// the hills is in all of them, backdrops take turns.
    static func skies(_ finds: [SkyFind]) -> [[SkyFind]] {
        let ground = finds.filter { $0.kind.ground != nil }, back = finds.filter { $0.kind.isBackdrop }
        let sky = finds.filter { $0.kind.ground == nil && !$0.kind.isBackdrop }
        // Counted from the end, so the newest sky is always full; each find keeps its place.
        let count = max(1, (sky.count + perSky - 1) / perSky, back.count)
        return (0..<count).map { page in
            let end = max(0, sky.count - page * perSky)
            let part = (max(0, end - perSky)..<end).sorted { $0 % perSky < $1 % perSky }.map { sky[$0] }
            return part + ground + (back.isEmpty ? [] : [back[(back.count * count - 1 - page) % back.count]])
        }
    }
}

// MARK: - Drawing

/// Stars and finds, drawn with code only: the same picture in the app and in the widget.
enum SkyArt {
    struct Brush {
        var accent: Color
        var monochrome = false
        /// Seconds; 0 = still picture.
        var time: Double = 0
        func color(_ hex: String, _ opacity: Double = 1) -> Color { (monochrome ? .white : Color(skyHex: hex)).opacity(monochrome ? opacity * 0.6 : opacity) }
    }

    static func disc(_ c: CGPoint, _ r: Double) -> Path { Path(ellipseIn: CGRect(x: c.x - r, y: c.y - r, width: r * 2, height: r * 2)) }

    static func glow(_ context: GraphicsContext, _ c: CGPoint, _ r: Double, _ color: Color) {
        context.fill(disc(c, r), with: .radialGradient(Gradient(colors: [color, color.opacity(0)]), center: c, startRadius: 0, endRadius: r))
    }

    /// `points` long rays with short ones in between.
    static func rays(_ c: CGPoint, _ r: Double, points: Int, waist: Double, turn: Double = 0) -> Path {
        var path = Path()
        for i in 0..<(points * 2) {
            let angle = turn + Double(i) * .pi / Double(points) - .pi / 2
            let length = i.isMultiple(of: 2) ? r : r * waist
            let p = CGPoint(x: c.x + cos(angle) * length, y: c.y + sin(angle) * length)
            if i == 0 { path.move(to: p) } else { path.addLine(to: p) }
        }
        path.closeSubpath()
        return path
    }

    /// One completed routine. Shape, colour and turn come from the seed, so no two nights
    /// look alike and each star keeps its look.
    static func star(_ context: GraphicsContext, at c: CGPoint, radius: Double, seed: UInt64, brush: Brush) {
        var random = SeededRandom(seed: seed &* 31 &+ 7)
        let shape = random.next(), tint = random.next(), phase = random.next()
        let color: Color = tint < 0.4 ? (brush.monochrome ? .white : brush.accent)
            : brush.color(tint < 0.58 ? "#FFE3A8" : tint < 0.74 ? "#A9CBFF" : tint < 0.88 ? "#FFB7A0" : "#D9C2FF")
        let shimmer = brush.time == 0 ? 1 : 0.82 + 0.18 * sin(brush.time * (0.8 + phase) + phase * 6.28)
        let r = radius * (0.92 + 0.08 * shimmer)
        if !brush.monochrome { glow(context, c, r * 5, color.opacity(0.45 * shimmer)) }
        switch shape {
        case ..<0.36:
            context.fill(rays(c, r * 2.1, points: 4, waist: 0.28), with: .color(color))
        case ..<0.54:
            context.fill(rays(c, r * 1.9, points: 6, waist: 0.4, turn: phase), with: .color(color))
        case ..<0.70:
            // Long cross with a small turned one behind it.
            context.fill(rays(c, r * 1.5, points: 4, waist: 0.25, turn: .pi / 4), with: .color(color.opacity(0.6)))
            context.fill(rays(c, r * 2.7, points: 4, waist: 0.13), with: .color(color))
        case ..<0.84:
            context.fill(disc(c, r * 1.25), with: .color(color))
            context.stroke(disc(c, r * 2.1), with: .color(color.opacity(0.45)), lineWidth: max(0.5, r * 0.18))
        default:
            // Two close together.
            let d = CGPoint(x: c.x + r * 1.7, y: c.y - r * 1.1)
            context.fill(rays(c, r * 1.8, points: 4, waist: 0.3), with: .color(color))
            context.fill(rays(d, r * 1.05, points: 4, waist: 0.3), with: .color(color.opacity(0.85)))
            context.fill(disc(d, r * 0.35), with: .color(.white))
        }
        context.fill(disc(c, r * 0.75), with: .color(.white.opacity(0.95)))
    }

    /// A sphere lit from the upper left.
    private static func sphere(_ context: GraphicsContext, _ c: CGPoint, _ r: Double, _ light: String, _ dark: String, _ brush: Brush) {
        context.fill(disc(c, r), with: .radialGradient(Gradient(colors: [brush.color(light), brush.color(dark, brush.monochrome ? 0.35 : 1)]),
                                                       center: CGPoint(x: c.x - r * 0.4, y: c.y - r * 0.45), startRadius: 0, endRadius: r * 1.7))
    }

    /// `r` is about half the width of the find; backdrops use the whole `size`.
    static func find(_ find: SkyFind, _ context: GraphicsContext, at c: CGPoint, radius r: Double, size: CGSize, brush: Brush) {
        var random = SeededRandom(seed: UInt64(bitPattern: Int64(find.seed)))
        let variant = random.next(), turn = random.next() * 0.8 - 0.4
        let time = brush.time
        func around(_ angle: Double, _ length: Double) -> CGPoint { CGPoint(x: c.x + cos(angle) * length, y: c.y + sin(angle) * length) }

        switch find.kind {
        case .moon:
            glow(context, c, r * 1.7, brush.color("#DDE4EE", 0.18))
            sphere(context, c, r * 0.8, "#EEF1F5", "#78828F", brush)
            for (x, y, s) in [(-0.25, 0.1, 0.17), (0.2, -0.3, 0.12), (0.28, 0.25, 0.2), (-0.1, 0.48, 0.09), (-0.4, -0.25, 0.08)] {
                let p = CGPoint(x: c.x + x * r, y: c.y + y * r)
                context.fill(disc(p, s * r), with: .color(.black.opacity(0.16)))
                context.stroke(disc(p, s * r), with: .color(.white.opacity(0.18)), lineWidth: max(0.4, r * 0.02))
            }
        case .doubleStar:
            let spin = time * 0.35 + turn
            for (angle, tint, scale) in [(spin, "#FFC36B", 0.55), (spin + .pi, "#8FC2FF", 0.4)] {
                let p = CGPoint(x: c.x + cos(angle) * r * 0.5, y: c.y + sin(angle) * r * 0.3)
                glow(context, p, r * scale * 1.7, brush.color(tint, 0.6))
                context.fill(rays(p, r * scale, points: 4, waist: 0.24), with: .color(brush.color(tint)))
                context.fill(disc(p, r * scale * 0.3), with: .color(.white))
            }
        case .cluster:
            glow(context, c, r * 1.2, brush.color("#9CC3FF", 0.28))
            for i in 0..<22 {
                let p = around(random.next() * 6.28, r * pow(random.next(), 0.8))
                let s = r * (0.04 + 0.08 * random.next())
                let shimmer = time == 0 ? 1 : 0.7 + 0.3 * sin(time * 1.3 + Double(i))
                context.fill(i < 5 ? rays(p, s * 2.6, points: 4, waist: 0.25) : disc(p, s), with: .color(brush.color(i.isMultiple(of: 3) ? "#FFE9C4" : "#D6E6FF", shimmer)))
            }
        case .blueStar:
            let pulse = time == 0 ? 1 : 1 + 0.06 * sin(time * 1.1)
            glow(context, c, r * 1.6 * pulse, brush.color("#4C93FF", 0.6))
            context.fill(rays(c, r * 0.75, points: 4, waist: 0.2, turn: .pi / 4), with: .color(brush.color("#7FB4FF", 0.7)))
            context.fill(rays(c, r * 1.2 * pulse, points: 4, waist: 0.12), with: .color(brush.color("#BFDAFF")))
            context.fill(disc(c, r * 0.26), with: .color(.white))
        case .rockPlanet, .gasGiant, .ringPlanet:
            let palettes: [(String, String, String)] = find.kind == .rockPlanet
                ? [("#F0A070", "#6B2A1B", "#8A3D28"), ("#9FD6C4", "#1F4A55", "#35766F"), ("#D8C3A0", "#57432F", "#7C6446")]
                : find.kind == .gasGiant ? [("#F6D9B0", "#8A4B2C", "#B8703F"), ("#BFE3FF", "#23477F", "#5B92CF"), ("#E9C8FF", "#4A2A77", "#9163C4")]
                : [("#F7E2B4", "#7E5A2E", "#C79B58"), ("#BDE8E0", "#1F5C66", "#55A39C"), ("#FFC4CF", "#6D2A49", "#C0688A")]
            let p = palettes[min(2, Int(variant * 3))]
            let body = find.kind == .ringPlanet ? r * 0.58 : r * 0.82
            glow(context, c, body * 1.7, brush.color(p.0, 0.22))
            var tilted = context
            tilted.translateBy(x: c.x, y: c.y)
            tilted.rotate(by: .radians(turn - 0.15))
            let zero = CGPoint.zero
            func ring(front: Bool) {
                var half = tilted
                half.clip(to: Path(CGRect(x: -r * 2, y: front ? 0 : -r * 2, width: r * 4, height: r * 2)))
                for (scale, width, opacity) in [(1.12, 0.13, 0.9), (0.9, 0.08, 0.55)] {
                    half.stroke(Path(ellipseIn: CGRect(x: -r * scale, y: -r * scale * 0.28, width: r * scale * 2, height: r * scale * 0.56)),
                                with: .color(brush.color(p.0, opacity)), lineWidth: r * width)
                }
            }
            if find.kind == .ringPlanet { ring(front: false) }
            sphere(tilted, zero, body, p.0, p.1, brush)
            var inside = tilted
            inside.clip(to: disc(zero, body))
            if find.kind == .rockPlanet {
                for _ in 0..<5 {
                    let a = random.next() * 6.28, l = random.next() * body * 0.8
                    inside.fill(Path(ellipseIn: CGRect(x: cos(a) * l - body * 0.3, y: sin(a) * l - body * 0.12, width: body * (0.3 + 0.4 * random.next()), height: body * (0.14 + 0.16 * random.next()))),
                                with: .color(brush.color(p.2, 0.55)))
                }
            } else {
                for (y, h) in [(-0.62, 0.14), (-0.3, 0.2), (0.08, 0.12), (0.36, 0.24)] {
                    inside.fill(Path(CGRect(x: -body, y: y * body, width: body * 2, height: h * body)), with: .color(brush.color(p.2, 0.5)))
                }
                if find.kind == .gasGiant {
                    inside.fill(Path(ellipseIn: CGRect(x: body * 0.1, y: body * 0.3, width: body * 0.5, height: body * 0.26)), with: .color(brush.color(p.0, 0.75)))
                }
            }
            // Night side
            inside.fill(disc(zero, body), with: .linearGradient(Gradient(colors: [.black.opacity(0), .black.opacity(0.6)]),
                                                                startPoint: CGPoint(x: -body * 0.1, y: -body * 0.1), endPoint: CGPoint(x: body * 0.95, y: body * 0.8)))
            if find.kind == .ringPlanet { ring(front: true) }
        case .comet:
            let drift = time == 0 ? 0 : sin(time * 0.25) * r * 0.12
            let head = CGPoint(x: c.x - r * 0.65 + drift, y: c.y + r * 0.45 - drift * 0.6)
            for (spread, length, opacity, tint) in [(0.34, 2.3, 0.35, "#8FC7FF"), (0.16, 2.7, 0.7, "#E4F2FF")] {
                let tip = CGPoint(x: head.x + r * length * 0.83, y: head.y - r * length * 0.56)
                var tail = Path()
                tail.move(to: CGPoint(x: head.x - r * spread * 0.56, y: head.y - r * spread * 0.83))
                tail.addQuadCurve(to: tip, control: CGPoint(x: head.x + r * 0.8, y: head.y - r * 0.95))
                tail.addQuadCurve(to: CGPoint(x: head.x + r * spread * 0.56, y: head.y + r * spread * 0.83), control: CGPoint(x: head.x + r * 1.15, y: head.y - r * 0.4))
                tail.closeSubpath()
                context.fill(tail, with: .linearGradient(Gradient(colors: [brush.color(tint, opacity), brush.color(tint, 0)]), startPoint: head, endPoint: tip))
            }
            glow(context, head, r * 0.75, brush.color("#BFE3FF", 0.8))
            context.fill(disc(head, r * 0.2), with: .color(.white))
        case .redGiant:
            let pulse = time == 0 ? 1 : 1 + 0.05 * sin(time * 0.7)
            glow(context, c, r * 1.9 * pulse, brush.color("#FF5A36", 0.55))
            sphere(context, c, r * 0.72 * pulse, "#FFD09A", "#C22E17", brush)
            context.stroke(disc(c, r * 0.76 * pulse), with: .color(brush.color("#FF9A66", 0.5)), lineWidth: r * 0.06)
        case .galaxy:
            var flat = context
            flat.translateBy(x: c.x, y: c.y)
            flat.rotate(by: .radians(turn - 0.35))
            flat.scaleBy(x: 1, y: 0.5)
            glow(flat, .zero, r * 1.5, brush.color("#7D8BFF", 0.35))
            for i in 0..<220 {
                let t = Double(i) / 220
                let arm = Double(i % 2) * .pi
                let angle = arm + t * 7.2 + (random.next() - 0.5) * 0.7 + time * 0.05
                let length = r * (0.1 + 1.25 * t) + (random.next() - 0.5) * r * 0.14
                flat.fill(disc(CGPoint(x: cos(angle) * length, y: sin(angle) * length), r * (0.022 + 0.03 * random.next())),
                          with: .color(brush.color(i.isMultiple(of: 5) ? "#FFC7E6" : i.isMultiple(of: 3) ? "#A9C4FF" : "#F2EEFF", 0.95 - 0.6 * t)))
            }
            glow(flat, .zero, r * 0.6, brush.color("#FFE9C9", 0.95))
        case .nebula:
            let hues = variant < 0.5 ? ["#E0559B", "#6A5BFF", "#39B8D9"] : ["#2FBF9B", "#3E7BFF", "#B05BFF"]
            let unit = min(size.width, size.height)
            for i in 0..<7 {
                let breathe = time == 0 ? 0 : sin(time * 0.2 + Double(i)) * 0.012
                let p = CGPoint(x: c.x + (random.next() - 0.5) * unit * 0.55, y: c.y + (random.next() - 0.5) * unit * 0.3)
                glow(context, p, unit * (0.17 + 0.15 * random.next() + breathe), brush.color(hues[i % 3], brush.monochrome ? 0.12 : 0.26))
            }
            for _ in 0..<16 {
                let p = CGPoint(x: c.x + (random.next() - 0.5) * unit * 0.6, y: c.y + (random.next() - 0.5) * unit * 0.34)
                context.fill(disc(p, max(0.5, unit * 0.004)), with: .color(.white.opacity(0.7)))
            }
        case .meteors:
            for i in 0..<4 {
                let start = CGPoint(x: c.x - r * 0.2 + Double(i % 2) * r * 0.9 + random.next() * r * 0.3, y: c.y - r * 0.9 + Double(i) * r * 0.5)
                // Moving pictures: one after another, with pauses.
                let cycle = time == 0 ? 0.6 : (time * 0.35 + Double(i) * 0.27).truncatingRemainder(dividingBy: 1)
                let seen = time == 0 ? 1 : max(0, 1 - abs(cycle - 0.3) / 0.3)
                let shift = time == 0 ? 0 : (cycle - 0.3) * r * 1.6
                let head = CGPoint(x: start.x - r * 0.5 - shift, y: start.y + r * 0.33 + shift * 0.66)
                let end = CGPoint(x: head.x + r * 1.05, y: head.y - r * 0.69)
                var line = Path()
                line.move(to: head)
                line.addLine(to: end)
                context.stroke(line, with: .linearGradient(Gradient(colors: [brush.color("#FFF3D6", seen), brush.color("#FFF3D6", 0)]), startPoint: head, endPoint: end),
                               style: StrokeStyle(lineWidth: r * 0.09, lineCap: .round))
                glow(context, head, r * 0.24, .white.opacity(0.8 * seen))
            }
        case .blackHole:
            glow(context, c, r * 1.9, brush.color("#FF9A3C", 0.32))
            var flat = context
            flat.translateBy(x: c.x, y: c.y)
            flat.rotate(by: .radians(turn * 0.6 - 0.2))
            func ring(front: Bool) {
                var half = flat
                half.clip(to: Path(CGRect(x: -r * 3, y: front ? 0 : -r * 3, width: r * 6, height: r * 3)))
                for (scale, width, hex) in [(1.35, 0.1, "#E0561E"), (1.15, 0.14, "#FFA33D"), (0.95, 0.1, "#FFF0C9")] {
                    half.stroke(Path(ellipseIn: CGRect(x: -r * scale, y: -r * scale * 0.2, width: r * scale * 2, height: r * scale * 0.4)),
                                with: .color(brush.color(hex, 0.92)), lineWidth: r * width)
                }
            }
            ring(front: false)
            flat.stroke(disc(.zero, r * 0.62), with: .color(brush.color("#FFC573")), lineWidth: r * 0.12)
            flat.fill(disc(.zero, r * 0.57), with: .color(.black))
            ring(front: true)
        case .aurora:
            let hues = variant < 0.6 ? ["#46F0A8", "#34C7D9", "#9A6BFF"] : ["#FF6FB5", "#A06BFF", "#46D9F0"]
            for layer in 0..<3 {
                let base = size.height * (0.46 + 0.07 * Double(layer)), tall = size.height * (0.34 - 0.05 * Double(layer))
                func edge(_ t: Double) -> Double {
                    base + sin(t * 5.5 + Double(layer) * 1.7 + variant * 6 + time * 0.22) * size.height * 0.05 + sin(t * 12 + Double(layer) + time * 0.15) * size.height * 0.014
                }
                let steps = 70
                for i in 0..<steps {
                    let t = (Double(i) + 0.5) / Double(steps)
                    let light = 0.5 + 0.5 * sin(t * 23 + Double(layer) * 2.3 + time * 0.5) * sin(t * 7 + variant * 5)
                    let bottom = edge(t), top = bottom - tall * (0.65 + 0.35 * light)
                    let strip = CGRect(x: Double(i) / Double(steps) * size.width, y: top, width: size.width / Double(steps) + 0.6, height: bottom - top)
                    let strength = (brush.monochrome ? 0.2 : 0.3) * (0.35 + 0.65 * light) * sin(t * .pi)
                    context.fill(Path(strip), with: .linearGradient(Gradient(stops: [
                        .init(color: brush.color(hues[2], 0), location: 0), .init(color: brush.color(hues[2], strength * 0.6), location: 0.35),
                        .init(color: brush.color(hues[layer % 2], strength), location: 0.85), .init(color: brush.color(hues[layer % 2], 0), location: 1),
                    ]), startPoint: CGPoint(x: 0, y: top), endPoint: CGPoint(x: 0, y: bottom)))
                }
            }
        case .supernova:
            let pulse = time == 0 ? 1 : 1 + 0.05 * sin(time * 0.9)
            glow(context, c, r * 2.1 * pulse, brush.color("#7C5CFF", 0.4))
            glow(context, c, r * 1.4 * pulse, brush.color("#FF7A4D", 0.5))
            for i in 0..<26 {
                let angle = Double(i) / 26 * 6.283 + random.next() * 0.15
                let from = around(angle, r * 0.3), to = around(angle, r * (0.8 + 0.5 * random.next()) * pulse)
                var line = Path()
                line.move(to: from)
                line.addLine(to: to)
                context.stroke(line, with: .linearGradient(Gradient(colors: [brush.color("#FFF1C2", 0.9), brush.color(i.isMultiple(of: 2) ? "#FF6A8B" : "#8FB4FF", 0)]), startPoint: from, endPoint: to),
                               style: StrokeStyle(lineWidth: r * 0.06, lineCap: .round))
            }
            context.stroke(disc(c, r * 0.95 * pulse), with: .color(brush.color("#FFB27A", 0.4)), lineWidth: r * 0.07)
            context.fill(rays(c, r * 0.8, points: 4, waist: 0.2), with: .color(brush.color("#FFF6DF")))
            context.fill(disc(c, r * 0.22), with: .color(.white))
        default:
            SkyShapes.draw(find, context, at: c, radius: r, brush: brush)
        }
    }
}

/// One find on its own, as large as the space it gets.
struct SkyFindView: View {
    let find: SkyFind
    var accent: Color = .white
    var time: Double = 0

    var body: some View {
        Canvas { context, size in
            let unit = min(size.width, size.height)
            SkyArt.find(find, context, at: CGPoint(x: size.width / 2, y: size.height / 2), radius: unit * 0.27, size: size, brush: .init(accent: accent, time: time))
        }
        .accessibilityElement()
        .accessibilityLabel(find.kind.title)
    }
}
