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

            for star in sky.distant {
                context.fill(dot(point(star), max(0.5, unit * 0.0045 * (0.6 + star.size))),
                             with: .color(.white.opacity(0.25 + 0.35 * star.size)))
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
                if !monochrome {
                    let glow = radius * 5
                    context.fill(dot(center, glow), with: .radialGradient(
                        Gradient(colors: [warm.opacity(0.45), warm.opacity(0)]), center: center, startRadius: 0, endRadius: glow))
                }
                context.fill(Self.sparkle(center, radius: radius * 2.1), with: .color(warm))
                context.fill(dot(center, radius * 0.8), with: .color(.white))
            }

            if showsLandscape {
                for (base, height, seed, opacity) in [(0.84, 0.07, 0.4, 0.55), (0.91, 0.05, 2.1, 1.0)] {
                    var hill = Path()
                    hill.move(to: CGPoint(x: 0, y: size.height))
                    for step in 0...40 {
                        let t = Double(step) / 40
                        let wave = sin(t * 5.2 + seed) * 0.6 + sin(t * 9.1 + seed * 2) * 0.4
                        hill.addLine(to: CGPoint(x: t * size.width, y: (base - wave * height) * size.height))
                    }
                    hill.addLine(to: CGPoint(x: size.width, y: size.height))
                    hill.closeSubpath()
                    context.fill(hill, with: .color((monochrome ? Color.white.opacity(0.18) : Color(skyHex: "#05070C")).opacity(opacity)))
                }
            }
        }
        .accessibilityElement()
        .accessibilityLabel(sky.accessibilityText)
    }

    private static func sparkle(_ c: CGPoint, radius r: Double) -> Path {
        var path = Path()
        for i in 0..<8 {
            let angle = Double(i) * .pi / 4
            let length = i.isMultiple(of: 2) ? r : r * 0.28
            let p = CGPoint(x: c.x + cos(angle) * length, y: c.y + sin(angle) * length)
            if i == 0 { path.move(to: p) } else { path.addLine(to: p) }
        }
        path.closeSubpath()
        return path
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
