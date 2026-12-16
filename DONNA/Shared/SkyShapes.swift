import SwiftUI

/// Constellations, spacecraft and what stands on the hills. Coordinates run from -1 to 1.
enum SkyShapes {
    struct Figure { let points: [(Double, Double)]; let lines: [[Int]] }

    static func figure(_ kind: SkyFind.Kind) -> Figure? {
        switch kind {
        case .bigDipper: Figure(points: [(-0.95, -0.35), (-0.6, -0.42), (-0.3, -0.22), (0.05, -0.05), (0.15, 0.35), (0.75, 0.4), (0.85, -0.05)], lines: [[0, 1, 2, 3, 4, 5, 6, 3]])
        case .littleDipper: Figure(points: [(0.9, -0.7), (0.6, -0.35), (0.3, -0.1), (0, 0.1), (-0.35, 0), (-0.5, 0.4), (-0.1, 0.5)], lines: [[0, 1, 2, 3, 4, 5, 6, 3]])
        case .cassiopeia: Figure(points: [(-0.9, -0.3), (-0.45, 0.35), (0, -0.1), (0.4, 0.4), (0.9, -0.25)], lines: [[0, 1, 2, 3, 4]])
        case .swan: Figure(points: [(0, -0.85), (0, -0.3), (0.05, 0.25), (0.1, 0.85), (-0.45, -0.42), (-0.85, -0.62), (0.42, -0.08), (0.8, 0.12)], lines: [[0, 1, 2, 3], [5, 4, 1, 6, 7]])
        case .lyre: Figure(points: [(0, -0.75), (0.25, -0.5), (-0.12, -0.35), (0.28, 0.45), (-0.06, 0.6)], lines: [[0, 1, 2, 0], [2, 4, 3, 1]])
        case .crown: Figure(points: [(-0.8, -0.3), (-0.65, 0.15), (-0.3, 0.45), (0.1, 0.5), (0.5, 0.3), (0.75, -0.05), (0.8, -0.4)], lines: [[0, 1, 2, 3, 4, 5, 6]])
        case .orion: Figure(points: [(-0.45, -0.6), (0.4, -0.5), (-0.17, 0.07), (0, 0), (0.17, -0.07), (-0.35, 0.72), (0.5, 0.65), (0, -0.92)], lines: [[0, 7, 1, 0], [0, 2, 3, 4, 1], [2, 5, 6, 4]])
        case .eagle: Figure(points: [(0, -0.1), (-0.82, -0.4), (0.75, -0.55), (0.12, 0.35), (0.3, 0.85), (-0.35, -0.2)], lines: [[1, 5, 0, 2], [0, 3, 4]])
        case .lion: Figure(points: [(0.6, 0.5), (0.62, 0.1), (0.4, -0.15), (0.5, -0.5), (0.8, -0.6), (-0.45, -0.1), (-0.92, 0.32), (-0.45, 0.35)], lines: [[0, 1, 2, 3, 4], [2, 5, 6, 7, 0], [5, 7]])
        case .twins: Figure(points: [(-0.2, -0.8), (-0.3, -0.2), (-0.45, 0.4), (-0.6, 0.78), (0.28, -0.7), (0.18, -0.1), (0.12, 0.35), (0.24, 0.78)], lines: [[0, 1, 2, 3], [4, 5, 6, 7], [1, 5]])
        case .bull: Figure(points: [(-0.9, -0.7), (-0.15, 0), (0.12, 0.2), (0.18, -0.02), (-0.75, -0.2), (0.6, 0.45), (0.9, 0.75)], lines: [[0, 1, 2, 3, 4], [2, 5, 6]])
        case .dolphin: Figure(points: [(0, -0.35), (0.38, -0.5), (0.5, -0.1), (0.1, 0.05), (-0.25, 0.7)], lines: [[0, 1, 2, 3, 0], [3, 4]])
        case .scorpion: Figure(points: [(0.65, -0.75), (0.8, -0.42), (0.78, -0.08), (0.35, -0.25), (0.1, 0.1), (0, 0.5), (-0.25, 0.75), (-0.6, 0.7), (-0.78, 0.4), (-0.55, 0.25)], lines: [[0, 1, 2], [1, 3, 4, 5, 6, 7, 8, 9]])
        case .pegasus: Figure(points: [(-0.55, -0.45), (0.3, -0.5), (0.35, 0.35), (-0.5, 0.4), (0.7, 0.6), (0.92, 0.35), (0.75, -0.85)], lines: [[0, 1, 2, 3, 0], [2, 4, 5], [1, 6]])
        default: nil
        }
    }

    static func draw(_ find: SkyFind, _ context: GraphicsContext, at c: CGPoint, radius r: Double, brush: SkyArt.Brush) {
        var random = SeededRandom(seed: UInt64(bitPattern: Int64(find.seed)))
        let turn = random.next() * 0.6 - 0.3
        let time = brush.time
        func p(_ x: Double, _ y: Double) -> CGPoint { CGPoint(x: c.x + x * r, y: c.y + y * r) }
        func dot(_ x: Double, _ y: Double, _ s: Double, _ color: Color) { context.fill(SkyArt.disc(p(x, y), s * r), with: .color(color)) }
        func glow(_ x: Double, _ y: Double, _ s: Double, _ color: Color) { SkyArt.glow(context, p(x, y), s * r, color) }
        func poly(_ points: [(Double, Double)], _ color: Color) {
            var path = Path()
            path.addLines(points.map { p($0.0, $0.1) })
            path.closeSubpath()
            context.fill(path, with: .color(color))
        }
        func box(_ x: Double, _ y: Double, _ w: Double, _ h: Double, _ color: Color, round: Double = 0) {
            context.fill(Path(roundedRect: CGRect(x: c.x + x * r, y: c.y + y * r, width: w * r, height: h * r), cornerRadius: round * r), with: .color(color))
        }
        func line(_ points: [(Double, Double)], _ color: Color, _ width: Double) {
            var path = Path()
            path.addLines(points.map { p($0.0, $0.1) })
            context.stroke(path, with: .color(color), style: StrokeStyle(lineWidth: max(0.5, width * r), lineCap: .round, lineJoin: .round))
        }
        func shimmer(_ i: Int) -> Double { time == 0 ? 1 : 0.75 + 0.25 * sin(time * (0.9 + Double(i % 4) * 0.2) + Double(i) * 1.7) }
        func hex(_ value: String, _ opacity: Double = 1) -> Color { brush.color(value, opacity) }

        if let figure = figure(find.kind) {
            for way in figure.lines { line(way.map { figure.points[$0] }, hex("#9DB8F2", 0.55), 0.028) }
            for (i, point) in figure.points.enumerated() {
                let s = 0.07 + 0.05 * random.next()
                glow(point.0, point.1, s * 4, hex("#A9C6FF", 0.4 * shimmer(i)))
                context.fill(SkyArt.rays(p(point.0, point.1), r * s * 2, points: 4, waist: 0.3), with: .color(hex("#EAF1FF", shimmer(i))))
            }
            return
        }

        switch find.kind {
        case .asteroids:
            for i in 0..<13 {
                let x = -1 + Double(i) / 6 + (random.next() - 0.5) * 0.2, y = x * turn + (random.next() - 0.5) * 0.5, s = 0.05 + 0.11 * random.next()
                poly((0..<7).map { k in
                    let a = Double(k) / 7 * 6.283 + time * 0.1 * (i.isMultiple(of: 2) ? 1 : -1), l = s * (0.75 + 0.5 * random.next())
                    return (x + cos(a) * l, y + sin(a) * l)
                }, hex(i.isMultiple(of: 3) ? "#B59D86" : "#8C8178"))
            }
        case .whiteDwarf:
            glow(0, 0, 1.3, hex("#E6F0FF", 0.5))
            dot(0, 0, 0.3, .white)
            context.stroke(SkyArt.disc(c, r * 0.62), with: .color(hex("#BFD6FF", 0.35)), lineWidth: r * 0.03)
        case .moons, .icePlanet, .lavaPlanet, .oceanPlanet:
            let colors = find.kind == .moons ? ("#E8CFA8", "#5F4630") : find.kind == .icePlanet ? ("#EAF8FF", "#5C8FB0") : find.kind == .lavaPlanet ? ("#5A2A26", "#180A0C") : ("#6FC6F5", "#0C3A7A")
            let s = find.kind == .moons ? 0.5 : 0.75
            glow(0, 0, s * 1.8, hex(find.kind == .lavaPlanet ? "#FF5A2A" : colors.0, 0.3))
            context.fill(SkyArt.disc(c, r * s), with: .radialGradient(Gradient(colors: [hex(colors.0), hex(colors.1)]), center: p(-0.3 * s, -0.4 * s), startRadius: 0, endRadius: r * s * 1.6))
            var inside = context
            inside.clip(to: SkyArt.disc(c, r * s))
            func blob(_ x: Double, _ y: Double, _ w: Double, _ h: Double, _ color: Color) {
                inside.fill(Path(ellipseIn: CGRect(x: c.x + x * r, y: c.y + y * r, width: w * r, height: h * r)), with: .color(color))
            }
            switch find.kind {
            case .lavaPlanet:
                for i in 0..<7 {
                    var crack = Path()
                    var x = -0.75 + random.next() * 0.5, y = -0.6 + Double(i) * 0.2
                    crack.move(to: p(x, y))
                    for _ in 0..<5 { x += 0.12 + random.next() * 0.2; y += (random.next() - 0.5) * 0.3; crack.addLine(to: p(x, y)) }
                    inside.stroke(crack, with: .color(hex(i.isMultiple(of: 2) ? "#FF7A2E" : "#FFC04D", 0.9 * shimmer(i))), lineWidth: r * 0.045)
                }
            case .oceanPlanet:
                blob(-0.5, -0.35, 0.55, 0.3, hex("#7FD08A", 0.9)); blob(0.05, 0.05, 0.5, 0.4, hex("#6CBF7C", 0.9)); blob(-0.35, 0.4, 0.35, 0.16, hex("#7FD08A", 0.8))
                blob(-0.7, -0.05, 0.9, 0.1, .white.opacity(0.55)); blob(-0.1, -0.5, 0.7, 0.09, .white.opacity(0.5)); blob(-0.4, 0.28, 1, 0.08, .white.opacity(0.4))
            case .icePlanet:
                blob(-0.6, -0.8, 1.2, 0.35, .white.opacity(0.85)); blob(-0.5, 0.5, 1, 0.35, .white.opacity(0.7))
                for i in 0..<4 { line([(-0.5 + Double(i) * 0.25, -0.2), (-0.35 + Double(i) * 0.25, 0.25)], hex("#A8D4EC", 0.8), 0.025) }
            default:
                blob(-0.5, -0.1, 1, 0.09, hex("#9A7550", 0.6)); blob(-0.5, 0.14, 1, 0.12, hex("#9A7550", 0.5))
                for (i, orbit) in [0.8, 1.05, 1.3].enumerated() {
                    context.stroke(Path(ellipseIn: CGRect(x: c.x - orbit * r, y: c.y - orbit * 0.32 * r, width: orbit * 2 * r, height: orbit * 0.64 * r)), with: .color(.white.opacity(0.16)), lineWidth: max(0.4, r * 0.015))
                    let a = Double(i) * 2.1 + 0.6 + time * (0.3 - Double(i) * 0.07)
                    dot(cos(a) * orbit, sin(a) * orbit * 0.32, 0.1 - Double(i) * 0.015, hex(["#F2EEE6", "#C8D6E8", "#E0B8A0"][i]))
                }
            }
            inside.fill(SkyArt.disc(c, r * s), with: .linearGradient(Gradient(colors: [.black.opacity(0), .black.opacity(0.5)]), startPoint: p(0, 0), endPoint: p(s, s * 0.8)))
        case .globular:
            glow(0, 0, 1.2, hex("#FFE7BE", 0.45))
            for i in 0..<150 {
                let a = random.next() * 6.283, l = pow(random.next(), 1.9)
                dot(cos(a) * l, sin(a) * l, 0.02 + 0.025 * random.next(), hex(i.isMultiple(of: 4) ? "#FFD08A" : "#FFF6E4", 0.95))
            }
        case .planetaryNebula:
            for (s, tint, o) in [(1.15, "#3EC6C0", 0.35), (0.95, "#5C7BFF", 0.45), (0.7, "#FF7FB0", 0.5)] {
                context.stroke(Path(ellipseIn: CGRect(x: c.x - s * r, y: c.y - s * 0.72 * r, width: s * 2 * r, height: s * 1.44 * r)), with: .color(hex(tint, o)), lineWidth: r * 0.17)
            }
            glow(0, 0, 0.6, hex("#BFEFFF", 0.5)); dot(0, 0, 0.07, .white)
        case .bloodMoon:
            glow(0, 0, 1.5, hex("#E0492B", 0.35))
            context.fill(SkyArt.disc(c, r * 0.8), with: .radialGradient(Gradient(colors: [hex("#F08A5C"), hex("#7A1E16")]), center: p(-0.3, -0.35), startRadius: 0, endRadius: r * 1.35))
            for (x, y, s) in [(-0.25, 0.1, 0.17), (0.2, -0.3, 0.12), (0.28, 0.25, 0.2), (-0.1, 0.5, 0.09)] { dot(x, y, s, .black.opacity(0.18)) }
        case .pulsar:
            let a = turn + 0.5 + time * 0.8
            for side in [0.0, .pi] {
                for (wide, o) in [(0.2, 0.3), (0.09, 0.8)] {
                    let tip = a + side
                    var beam = Path()
                    beam.move(to: c); beam.addLine(to: p(cos(tip - wide) * 1.4, sin(tip - wide) * 1.4)); beam.addLine(to: p(cos(tip + wide) * 1.4, sin(tip + wide) * 1.4)); beam.closeSubpath()
                    context.fill(beam, with: .radialGradient(Gradient(colors: [hex("#8FE3FF", o), hex("#8FE3FF", 0)]), center: c, startRadius: 0, endRadius: r * 1.4))
                }
            }
            glow(0, 0, 0.6, hex("#BDEBFF", 0.8)); dot(0, 0, 0.16, .white)
        case .twinGalaxies:
            for (x, y, s, tint) in [(-0.45, 0.2, 0.75, "#FFD3A6"), (0.5, -0.25, 0.6, "#A9C4FF")] {
                glow(x, y, s, hex(tint, 0.35))
                for i in 0..<90 {
                    let t = Double(i) / 90, a = Double(i % 2) * .pi + t * 6 + time * 0.05
                    dot(x + cos(a) * s * t, y + sin(a) * s * t * 0.55, 0.018 + 0.02 * random.next(), hex(tint, 0.95 - 0.6 * t))
                }
                glow(x, y, s * 0.35, .white.opacity(0.9))
            }
            for i in 0..<26 { let t = Double(i) / 26; dot(-0.45 + t * 0.95, 0.2 - t * 0.45 - sin(t * .pi) * 0.3, 0.02, hex("#E9D8FF", 0.6)) }
        case .eclipse:
            glow(0, 0, 1.7, hex("#FFF2D0", 0.55))
            for i in 0..<20 {
                let a = Double(i) / 20 * 6.283, l = 0.95 + 0.4 * random.next() * (time == 0 ? 1 : shimmer(i))
                line([(cos(a) * 0.6, sin(a) * 0.6), (cos(a) * l, sin(a) * l)], hex("#FFF6E0", 0.28), 0.05)
            }
            dot(0, 0, 0.66, hex("#FFF8EA")); dot(0, 0, 0.62, Color(skyHex: "#05070F"))
            glow(0.45, -0.43, 0.34, .white); dot(0.45, -0.43, 0.07, .white)
        case .greatComet:
            let head = p(-0.75, 0.6)
            for (dx, dy, wide, tint, o) in [(1.75, -1.5, 0.42, "#FFE6BE", 0.5), (2.0, -1.0, 0.16, "#7FB8FF", 0.75), (1.75, -1.5, 0.16, "#FFF4DE", 0.6)] {
                let tip = CGPoint(x: head.x + dx * r, y: head.y + dy * r)
                var tail = Path()
                tail.move(to: CGPoint(x: head.x - wide * 0.4 * r, y: head.y - wide * 0.5 * r)); tail.addLine(to: CGPoint(x: tip.x - wide * r, y: tip.y - wide * 0.6 * r))
                tail.addLine(to: CGPoint(x: tip.x + wide * r, y: tip.y + wide * 0.6 * r)); tail.addLine(to: CGPoint(x: head.x + wide * 0.4 * r, y: head.y + wide * 0.5 * r)); tail.closeSubpath()
                context.fill(tail, with: .linearGradient(Gradient(colors: [hex(tint, o), hex(tint, 0)]), startPoint: head, endPoint: tip))
            }
            SkyArt.glow(context, head, r * 0.8, hex("#E8F6FF", 0.9)); context.fill(SkyArt.disc(head, r * 0.18), with: .color(.white))
        case .quasar:
            for side in [-1.0, 1.0] {
                var jet = Path()
                jet.move(to: p(-0.05, 0)); jet.addLine(to: p(side * 0.35 - 0.12, -1.5 * side)); jet.addLine(to: p(side * 0.35 + 0.12, -1.5 * side)); jet.addLine(to: p(0.05, 0)); jet.closeSubpath()
                context.fill(jet, with: .linearGradient(Gradient(colors: [hex("#A8D8FF", 0.95), hex("#7C5CFF", 0)]), startPoint: c, endPoint: p(side * 0.35, -1.5 * side)))
            }
            glow(0, 0, 1.1, hex("#7C9BFF", 0.45))
            var disk = context
            disk.translateBy(x: c.x, y: c.y); disk.rotate(by: .radians(0.2)); disk.scaleBy(x: 1, y: 0.28)
            for (s, tint) in [(1.1, "#FF6A3C"), (0.85, "#FFB45C"), (0.55, "#FFF0C8")] { SkyArt.glow(disk, .zero, r * s, hex(tint, 0.9)) }
            glow(0, 0, 0.4, .white); dot(0, 0, 0.1, .white)
        case .wormhole:
            glow(0, 0, 1.5, hex("#6A5BFF", 0.35))
            for i in 0..<9 {
                let s = 1.05 - Double(i) * 0.1, a = Double(i) * 0.5 + time * 0.25
                context.stroke(Path { $0.addArc(center: c, radius: s * r, startAngle: .radians(a), endAngle: .radians(a + 4.9), clockwise: false) },
                               with: .color(hex(["#54D6FF", "#8A7BFF", "#F08BE0"][i % 3], 0.35 + Double(i) * 0.06)), style: StrokeStyle(lineWidth: r * 0.06, lineCap: .round))
            }
            glow(0, 0, 0.35, hex("#EAF4FF", 0.95))

        case .satellite, .probe, .telescope, .station:
            let metal = hex("#D5DCE6"), shade = hex("#8C97A8"), panel = hex("#3E66B8"), frame = hex("#9FC0FF", 0.7)
            func wing(_ x: Double, _ y: Double, _ w: Double, _ h: Double) {
                box(x, y, w, h, panel, round: 0.02)
                for i in 1..<4 { line([(x + w * Double(i) / 4, y), (x + w * Double(i) / 4, y + h)], frame, 0.015) }
                line([(x, y + h / 2), (x + w, y + h / 2)], frame, 0.015)
            }
            switch find.kind {
            case .satellite:
                wing(-1.1, -0.2, 0.75, 0.4); wing(0.35, -0.2, 0.75, 0.4); line([(-0.35, 0), (0.35, 0)], shade, 0.06)
                box(-0.22, -0.3, 0.44, 0.6, metal, round: 0.06); box(-0.22, 0.05, 0.44, 0.25, shade, round: 0.06)
                line([(0, -0.3), (0, -0.55)], metal, 0.03); dot(0, -0.6, 0.05, hex("#FF7A6B", shimmer(1)))
            case .probe:
                line([(0, 0), (-1.1, 0.5)], shade, 0.04); line([(0.1, 0.05), (0.95, 0.65)], shade, 0.04); dot(0.95, 0.65, 0.07, metal)
                box(-0.2, 0, 0.4, 0.28, hex("#C9A35A"), round: 0.04)
                context.fill(Path(ellipseIn: CGRect(x: c.x - 0.6 * r, y: c.y - 0.5 * r, width: 1.2 * r, height: 0.55 * r)), with: .color(hex("#F2F5FA")))
                context.fill(Path(ellipseIn: CGRect(x: c.x - 0.45 * r, y: c.y - 0.45 * r, width: 0.9 * r, height: 0.36 * r)), with: .color(hex("#B9C4D4")))
                line([(0, -0.28), (0, -0.7)], metal, 0.03); dot(0, -0.72, 0.05, .white)
            case .telescope:
                poly([(-1.05, 0.35), (1.05, 0.35), (0.8, 0.6), (-0.8, 0.6)], hex("#A79BC4")); poly([(-0.95, 0.26), (0.95, 0.26), (1.05, 0.35), (-1.05, 0.35)], hex("#D6CCE8"))
                line([(0, 0.3), (0, 0)], shade, 0.06)
                for (x, y) in [(0.0, -0.34), (0, -0.66), (0, -0.02), (0.28, -0.5), (0.28, -0.18), (-0.28, -0.5), (-0.28, -0.18)] {
                    poly((0..<6).map { (x + cos(Double($0) * .pi / 3) * 0.175, y + sin(Double($0) * .pi / 3) * 0.175) }, hex("#F3C24F"))
                    poly((0..<6).map { (x - 0.02 + cos(Double($0) * .pi / 3) * 0.11, y - 0.03 + sin(Double($0) * .pi / 3) * 0.11) }, hex("#FFE39A", 0.7))
                }
            default:
                line([(-1.15, 0), (1.15, 0)], metal, 0.06)
                for x in [-1.1, -0.72, 0.5, 0.88] { wing(x, -0.62, 0.24, 0.52); wing(x, 0.1, 0.24, 0.52) }
                box(-0.3, -0.12, 0.6, 0.24, hex("#EEF2F7"), round: 0.1); box(-0.1, -0.42, 0.2, 0.84, metal, round: 0.08)
                for x in [-0.2, 0.0, 0.2] { dot(x, 0, 0.035, hex("#FFD98A")) }
            }
        case .rocket:
            let flame = time == 0 ? 1 : 0.85 + 0.15 * sin(time * 9)
            glow(0, 0.85, 0.7, hex("#FF9A3C", 0.6)); poly([(-0.16, 0.55), (0.16, 0.55), (0, 0.55 + 0.6 * flame)], hex("#FFB347")); poly([(-0.08, 0.55), (0.08, 0.55), (0, 0.55 + 0.35 * flame)], hex("#FFF3C4"))
            poly([(-0.24, 0.15), (-0.5, 0.6), (-0.22, 0.5)], hex("#E0604F")); poly([(0.24, 0.15), (0.5, 0.6), (0.22, 0.5)], hex("#E0604F"))
            var body = Path()
            body.move(to: p(0, -1)); body.addQuadCurve(to: p(0.22, 0.55), control: p(0.42, -0.4)); body.addLine(to: p(-0.22, 0.55)); body.addQuadCurve(to: p(0, -1), control: p(-0.42, -0.4))
            context.fill(body, with: .linearGradient(Gradient(colors: [hex("#FFFFFF"), hex("#A9B4C4")]), startPoint: p(-0.25, 0), endPoint: p(0.3, 0)))
            dot(0, -0.3, 0.14, hex("#5A6B85")); dot(0, -0.3, 0.1, hex("#9FE0FF"))
        case .astronaut:
            let sway = time == 0 ? 0 : sin(time * 0.5) * 0.05
            let suit = hex("#F1F4F8"), fold = hex("#B8C2D0")
            line([(0.4, 0.2), (0.9, 0.5 + sway), (0.75, 0.9), (1.2, 1.1)], hex("#E6C88A", 0.8), 0.035)
            box(-0.36, -0.28, 0.72, 0.62, fold, round: 0.12)
            line([(-0.25, -0.05), (-0.68, -0.3 + sway)], suit, 0.22); line([(0.25, -0.05), (0.66, 0.15 - sway)], suit, 0.22)
            line([(-0.13, 0.4), (-0.25, 0.9 + sway)], suit, 0.24); line([(0.13, 0.4), (0.3, 0.82 - sway)], suit, 0.24)
            box(-0.28, -0.22, 0.56, 0.72, suit, round: 0.16); box(-0.14, 0.06, 0.28, 0.16, hex("#7FA6D8"), round: 0.03)
            dot(0, -0.55, 0.36, suit)
            context.fill(Path(ellipseIn: CGRect(x: c.x - 0.25 * r, y: c.y - 0.74 * r, width: 0.5 * r, height: 0.38 * r)), with: .linearGradient(Gradient(colors: [hex("#FFD27A"), hex("#3B2A52")]), startPoint: p(-0.2, -0.75), endPoint: p(0.2, -0.36)))
        case .balloon:
            let rise = time == 0 ? 0 : sin(time * 0.4) * 0.05
            glow(0, 0.3 + rise, 0.9, hex("#FFB45C", 0.35))
            for (w, tint) in [(0.72, "#D9573F"), (0.44, "#F5C56B"), (0.17, "#D9573F")] {
                var hull = Path()
                hull.move(to: p(0, -0.95 + rise)); hull.addCurve(to: p(0.12 * w / 0.72, 0.42 + rise), control1: p(w * 1.3, -0.95 + rise), control2: p(w * 1.2, 0.02 + rise))
                hull.addLine(to: p(-0.12 * w / 0.72, 0.42 + rise)); hull.addCurve(to: p(0, -0.95 + rise), control1: p(-w * 1.2, 0.02 + rise), control2: p(-w * 1.3, -0.95 + rise))
                context.fill(hull, with: .color(hex(tint)))
            }
            line([(-0.11, 0.42 + rise), (-0.1, 0.66 + rise)], hex("#CDB48A"), 0.02); line([(0.11, 0.42 + rise), (0.1, 0.66 + rise)], hex("#CDB48A"), 0.02)
            box(-0.13, 0.66 + rise, 0.26, 0.2, hex("#8A5E36"), round: 0.04); dot(0, 0.5 + rise, 0.05, hex("#FFE9A8", shimmer(2)))
        case .starWhale:
            let swim = time == 0 ? 0 : sin(time * 0.45) * 0.06
            var whale = Path()
            whale.move(to: p(-1.15, 0.02 + swim)); whale.addCurve(to: p(0.6, -0.1 + swim), control1: p(-1.05, -0.75 + swim), control2: p(0, -0.6 + swim))
            whale.addQuadCurve(to: p(1.15, -0.6 - swim), control: p(0.95, -0.15)); whale.addQuadCurve(to: p(1.35, -0.12 - swim), control: p(1.2, -0.3))
            whale.addQuadCurve(to: p(0.7, 0.16 + swim), control: p(1.05, 0)); whale.addCurve(to: p(-1.15, 0.02 + swim), control1: p(0.2, 0.62 + swim), control2: p(-0.95, 0.62 + swim))
            glow(0, 0, 1.5, hex("#5B7BFF", 0.3))
            context.fill(whale, with: .linearGradient(Gradient(colors: [hex("#6FA0FF", 0.75), hex("#7C4DDB", 0.55)]), startPoint: p(-1, -0.5), endPoint: p(1, 0.5)))
            context.stroke(whale, with: .color(hex("#C9DBFF", 0.9)), lineWidth: max(0.6, r * 0.03))
            poly([(-0.35, 0.28 + swim), (-0.1, 0.75 + swim), (0.05, 0.3 + swim)], hex("#8FB0FF", 0.7))
            var inside = context
            inside.clip(to: whale)
            for i in 0..<34 { inside.fill(SkyArt.disc(p(-1.1 + 2.2 * random.next(), -0.45 + 0.95 * random.next() + swim), r * (0.014 + 0.026 * random.next())), with: .color(.white.opacity(shimmer(i)))) }
            dot(-0.82, -0.02 + swim, 0.045, .white)

        // On the hills: the ground is at y = 1.
        case .tent:
            glow(0, 0.6, 1.2, hex("#FFB45C", 0.4 * shimmer(1)))
            poly([(-0.95, 1), (0, -0.1), (0.95, 1)], hex("#E08A4F")); poly([(0, -0.1), (0.95, 1), (0.35, 1)], hex("#A8552F")); poly([(0, 0.15), (-0.28, 1), (0.28, 1)], hex("#FFE2A0"))
        case .campfire:
            let f = time == 0 ? 0 : sin(time * 6) * 0.08
            glow(0, 0.5, 1.7, hex("#FF8A3C", 0.5 * shimmer(1)))
            poly([(-0.38, 0.85), (-0.2, 0.2), (0 + f, -0.35), (0.22, 0.25), (0.38, 0.85)], hex("#FF7A2E")); poly([(-0.2, 0.85), (0 - f, 0.1), (0.2, 0.85)], hex("#FFD56B"))
            line([(-0.55, 1), (0.5, 0.8)], hex("#8A5A38"), 0.14); line([(0.55, 1), (-0.5, 0.8)], hex("#6F4529"), 0.14)
        case .pines:
            for (x, h, tint) in [(-0.6, 1.2, "#2F6A55"), (0.55, 1.4, "#2A5D4E"), (0, 1.9, "#3B7D62")] {
                box(x - 0.05, 0.8, 0.1, 0.2, hex("#6B4A33"))
                for k in 0..<3 {
                    let top = 0.9 - h * (0.42 + 0.29 * Double(k)), bottom = 0.9 - h * 0.25 * Double(k), w = 0.36 - 0.08 * Double(k)
                    poly([(x, top), (x - w, bottom), (x + w, bottom)], hex(tint))
                }
            }
        case .hut:
            box(0.3, -0.35, 0.16, 0.4, hex("#8C6A58"))
            for i in 0..<3 { let up = time == 0 ? 0 : (time * 0.15).truncatingRemainder(dividingBy: 0.25); dot(0.4 + Double(i) * 0.1, -0.5 - Double(i) * 0.22 - up, 0.08 + Double(i) * 0.03, .white.opacity(0.22 - Double(i) * 0.05)) }
            box(-0.65, 0.25, 1.3, 0.75, hex("#7A5642")); poly([(-0.85, 0.3), (0, -0.4), (0.85, 0.3)], hex("#B3583F"))
            glow(-0.25, 0.6, 0.5, hex("#FFC860", 0.6)); box(-0.4, 0.45, 0.3, 0.28, hex("#FFE09A")); box(0.12, 0.5, 0.26, 0.5, hex("#4A3024"))
        case .fireflies:
            for i in 0..<11 {
                let a = Double(i) * 1.9 + time * 0.3, x = -1 + Double(i) * 0.2 + sin(a) * 0.12, y = 0.1 + random.next() * 0.8 + cos(a) * 0.1
                glow(x, y, 0.22, hex("#D8FF6B", 0.7 * shimmer(i))); dot(x, y, 0.035, hex("#F4FFC4", shimmer(i)))
            }
        case .windmill:
            poly([(-0.07, 1), (-0.03, -0.35), (0.03, -0.35), (0.07, 1)], hex("#DDE3EC"))
            for k in 0..<3 {
                let a = Double(k) * 2.094 + turn + time * 0.7, n = a + .pi / 2
                poly([(cos(n) * 0.05, -0.35 + sin(n) * 0.05), (cos(a) * 0.85, -0.35 + sin(a) * 0.85), (-cos(n) * 0.05, -0.35 - sin(n) * 0.05)], hex("#F5F7FA"))
            }
            dot(0, -0.35, 0.08, hex("#B8C2D0"))
        case .lighthouse:
            let sweep = time == 0 ? 0.0 : sin(time * 0.4) * 0.25
            for side in [0.0, .pi] {
                let a = side - 0.12 + sweep
                var beam = Path()
                beam.move(to: p(0, -0.62)); beam.addLine(to: p(cos(a - 0.13) * 1.9, -0.62 + sin(a - 0.13) * 1.9)); beam.addLine(to: p(cos(a + 0.13) * 1.9, -0.62 + sin(a + 0.13) * 1.9)); beam.closeSubpath()
                context.fill(beam, with: .radialGradient(Gradient(colors: [hex("#FFF0B8", 0.6), hex("#FFF0B8", 0)]), center: p(0, -0.62), startRadius: 0, endRadius: r * 1.9))
            }
            poly([(-0.28, 1), (-0.17, -0.45), (0.17, -0.45), (0.28, 1)], hex("#F4F1EC"))
            poly([(-0.26, 0.75), (-0.235, 0.42), (0.235, 0.42), (0.26, 0.75)], hex("#D0483C")); poly([(-0.21, 0.12), (-0.187, -0.2), (0.187, -0.2), (0.21, 0.12)], hex("#D0483C"))
            box(-0.14, -0.75, 0.28, 0.3, hex("#FFE9A0")); poly([(-0.2, -0.75), (0, -1), (0.2, -0.75)], hex("#8A3A32")); glow(0, -0.6, 0.5, hex("#FFF0B8", 0.8))
        case .fox:
            let fur = hex("#E8834A"), white = hex("#FFF1E2")
            context.fill(Path(ellipseIn: CGRect(x: c.x + 0.1 * r, y: c.y + 0.45 * r, width: 0.95 * r, height: 0.5 * r)), with: .color(hex("#D06F38"))); dot(0.95, 0.68, 0.17, white)
            poly([(-0.42, 1), (-0.3, 0.1), (0.2, 0.1), (0.42, 1)], fur); poly([(-0.2, 1), (-0.05, 0.3), (0.12, 1)], white)
            poly([(-0.5, -0.7), (-0.42, -0.15), (-0.1, -0.35)], fur); poly([(0.4, -0.7), (0.32, -0.15), (0, -0.35)], fur)
            poly([(-0.5, -0.25), (-0.05, -0.45), (0.4, -0.25), (-0.05, 0.28)], fur); poly([(-0.42, -0.12), (-0.05, 0.28), (-0.1, 0)], white); poly([(0.32, -0.12), (-0.05, 0.28), (0, 0)], white)
            dot(-0.23, -0.14, 0.045, hex("#2A1A14")); dot(0.13, -0.14, 0.045, hex("#2A1A14")); dot(-0.05, 0.24, 0.055, hex("#2A1A14"))
        case .observatory:
            box(-0.75, 0.35, 1.5, 0.65, hex("#C9D0DB")); box(-0.75, 0.35, 1.5, 0.1, hex("#8F9AAC"))
            context.fill(Path { $0.addArc(center: p(0, 0.35), radius: 0.68 * r, startAngle: .degrees(180), endAngle: .degrees(0), clockwise: false); $0.closeSubpath() }, with: .color(hex("#EDF1F6")))
            poly([(0.02, 0.35), (0.2, -0.36), (0.46, -0.2), (0.3, 0.35)], hex("#2B3448")); line([(0.2, 0.2), (0.75, -0.75)], hex("#7B8AA3"), 0.14)
            glow(0.75, -0.75, 0.35, hex("#BFE0FF", 0.6)); box(-0.5, 0.6, 0.2, 0.4, hex("#FFE09A")); glow(-0.4, 0.75, 0.4, hex("#FFC860", 0.5))
        default: break
        }
    }
}
