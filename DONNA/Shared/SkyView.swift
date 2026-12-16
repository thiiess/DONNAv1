import SwiftUI

/// The week as a night sky: one star per completed routine, joined to a constellation.
/// No numbers, no gaps marked — what did not happen is simply not drawn.
struct SkyView: View {
    let sky: Sky
    let accent: Color
    /// Lock screen and tinted widgets: only light and opacity, no own colours.
    var monochrome = false
    /// Small round or flat formats leave out the landscape.
    var showsLandscape = true
    /// Seconds for shimmer and drift; 0 = still picture (widgets).
    var time: Double = 0

    var body: some View {
        Canvas { context, size in
            let unit = min(size.width, size.height)
            let warm = monochrome ? Color.white : accent
            func point(_ s: Sky.Star) -> CGPoint {
                // Without moon and hills the constellation may use the full height.
                let y = showsLandscape || s.day == nil ? s.y : 0.14 + (s.y - Sky.weekTop) / Sky.weekHeight * 0.72
                return CGPoint(x: s.x * size.width, y: y * size.height)
            }
            func dot(_ center: CGPoint, _ radius: Double) -> Path {
                Path(ellipseIn: CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2))
            }

            let brush = SkyArt.Brush(accent: accent, monochrome: monochrome, time: time)

            if showsLandscape, sky.milkyWay > 0, !monochrome {
                // A diagonal band of soft light, stronger the more was done over time.
                for i in 0..<14 {
                    let t = Double(i) / 13
                    var random = SeededRandom(seed: UInt64(i) + 900)
                    let c = CGPoint(x: size.width * (0.02 + 0.96 * t), y: size.height * (0.62 - 0.46 * t + 0.05 * (random.next() - 0.5)))
                    SkyArt.glow(context, c, unit * (0.15 + 0.08 * random.next()), Color(skyHex: i.isMultiple(of: 3) ? "#C9B8FF" : "#9DB4E8").opacity((0.04 + 0.10 * sky.milkyWay)))
                }
            }
            if showsLandscape {
                var pale = context
                pale.opacity = 0.7
                for find in sky.finds where find.kind.isBackdrop {
                    SkyArt.find(find, pale, at: CGPoint(x: size.width * 0.5, y: size.height * 0.42), radius: unit * 0.1, size: size, brush: brush)
                }
            }

            for star in sky.distant {
                let hue = star.seed % 7
                let tint = monochrome ? Color.white : hue == 0 ? Color(skyHex: "#FFD9A8") : hue == 3 ? Color(skyHex: "#AECBFF") : .white
                let shimmer = time == 0 ? 1 : 0.75 + 0.25 * sin(time * (0.4 + Double(star.seed % 5) * 0.15) + Double(star.seed))
                let radius = max(0.5, unit * 0.0045 * (0.6 + star.size))
                context.fill(star.seed % 11 == 5 ? SkyArt.rays(point(star), radius * 2.6, points: 4, waist: 0.25) : dot(point(star), radius),
                             with: .color(tint.opacity((0.25 + 0.35 * star.size) * shimmer)))
            }
            if showsLandscape {
                // A little quieter than the stars of the week.
                var quiet = context
                quiet.opacity = 0.85
                for find in sky.finds {
                    guard let place = find.place, place == .left || place == .middle || place == .right else { continue }
                    SkyArt.find(find, quiet, at: CGPoint(x: place.point.x * size.width, y: place.point.y * size.height),
                                radius: unit * (0.05 + 0.008 * Double(find.kind.rarity.rawValue)), size: size, brush: brush)
                }
            }

            if showsLandscape {
                // Crescent: a disc with a second one cut out.
                let r = unit * 0.07
                let c = CGPoint(x: size.width * 0.86, y: size.height * 0.15)
                var moon = context
                moon.clip(to: dot(CGPoint(x: c.x - r * 0.5, y: c.y - r * 0.25), r * 0.95), options: .inverse)
                moon.fill(dot(c, r), with: .color(.white.opacity(0.85)))
            }

            let anchors = sky.week.filter(\.isAnchor).sorted { ($0.day ?? 0) < ($1.day ?? 0) }
            if anchors.count > 1 {
                var line = Path()
                line.addLines(anchors.map(point))
                context.stroke(line, with: .color(warm.opacity(0.45)),
                               style: StrokeStyle(lineWidth: max(0.75, unit * 0.006), lineCap: .round, lineJoin: .round))
            }

            for star in sky.week {
                let center = point(star)
                let radius = unit * 0.021 * star.size * (showsLandscape ? 1 : 1.9)
                if star.isReturn {
                    let end = CGPoint(x: center.x + radius * 8, y: center.y - radius * 5.5)
                    context.stroke(Path { $0.move(to: center); $0.addLine(to: end) },
                                   with: .linearGradient(Gradient(colors: [.white.opacity(0.85), .white.opacity(0)]), startPoint: center, endPoint: end),
                                   style: StrokeStyle(lineWidth: radius * 0.9, lineCap: .round))
                }
                SkyArt.star(context, at: center, radius: radius, seed: star.seed, brush: brush)
            }

            if showsLandscape {
                if sky.light > 0.01 {
                    // Like a sunrise: the next find grows behind the hills.
                    let c = CGPoint(x: size.width * 0.5, y: size.height * 0.86)
                    let breathe = time == 0 ? 1 : 1 + 0.03 * sin(time * 0.6)
                    SkyArt.glow(context, c, unit * (0.12 + 0.42 * sky.light) * breathe, warm.opacity(0.15 + 0.5 * sky.light))
                    SkyArt.glow(context, c, unit * (0.06 + 0.2 * sky.light) * breathe, Color.white.opacity(0.1 + 0.5 * sky.light))
                }
                func wave(_ t: Double, _ seed: Double) -> Double { sin(t * 5.2 + seed) * 0.6 + sin(t * 9.1 + seed * 2) * 0.4 }
                for (base, height, seed, opacity) in [(0.84, 0.07, 0.4, 0.55), (0.91, 0.05, 2.1, 1.0)] {
                    var hill = Path()
                    hill.move(to: CGPoint(x: 0, y: size.height))
                    for step in 0...40 {
                        let t = Double(step) / 40
                        hill.addLine(to: CGPoint(x: t * size.width, y: (base - wave(t, seed) * height) * size.height))
                    }
                    hill.addLine(to: CGPoint(x: size.width, y: size.height))
                    hill.closeSubpath()
                    context.fill(hill, with: .color((monochrome ? Color.white.opacity(0.18) : Color(skyHex: "#05070C")).opacity(opacity)))
                }
                for find in sky.finds {
                    guard let x = find.kind.ground else { continue }
                    let r = unit * 0.05
                    let y = (0.91 - wave(x, 2.1) * 0.05) * size.height
                    SkyArt.find(find, context, at: CGPoint(x: x * size.width, y: y - r * 0.9), radius: r, size: size, brush: brush)
                }
            }
        }
        .accessibilityElement()
        .accessibilityLabel(sky.accessibilityText)
    }

}

/// Night above, a last bit of light in the theme colour at the horizon.
struct SkyBackground: View {
    let accent: Color
    let background: Color

    var body: some View {
        ZStack {
            LinearGradient(colors: [Color(skyHex: "#070A16"), Color(skyHex: "#10152A"), background], startPoint: .top, endPoint: .bottom)
            LinearGradient(stops: [.init(color: accent.opacity(0), location: 0.45), .init(color: accent.opacity(0.38), location: 0.92)],
                           startPoint: .top, endPoint: .bottom)
        }
    }
}

extension Color {
    /// Own name: the app target already has `Color(hex:)`, the widget target does not.
    init(skyHex: String) {
        let value = UInt64(skyHex.trimmingCharacters(in: CharacterSet(charactersIn: "#")), radix: 16) ?? 0
        self.init(red: Double((value >> 16) & 0xFF) / 255, green: Double((value >> 8) & 0xFF) / 255, blue: Double(value & 0xFF) / 255)
    }
}
