import SwiftUI

/// Exact circle-circle intersection geometry for the crescent moon brand mark.
enum LunaCrescentGeometry {
    nonisolated static func crescentPoints(
        side: CGFloat,
        center: CGPoint,
        stepsPerArc: Int = 64
    ) -> [CGPoint] {
        guard side > 0, stepsPerArc >= 8 else { return [] }
        let c1 = center
        let r1 = side * 0.46
        let c2 = CGPoint(x: center.x + side * 0.165, y: center.y - side * 0.095)
        let r2 = side * 0.43

        let dx = c2.x - c1.x
        let dy = c2.y - c1.y
        let d = hypot(dx, dy)
        guard d > abs(r1 - r2), d < r1 + r2 else { return [] }

        let a = (r1 * r1 - r2 * r2 + d * d) / (2.0 * d)
        let h = sqrt(max(0, r1 * r1 - a * a))
        let mx = c1.x + a * (dx / d)
        let my = c1.y + a * (dy / d)
        let rx = -dy * (h / d)
        let ry = dx * (h / d)

        let pTop = CGPoint(x: mx - rx, y: my - ry)
        let pBot = CGPoint(x: mx + rx, y: my + ry)

        let t1Bot = atan2(pBot.y - c1.y, pBot.x - c1.x)
        var t1Top = atan2(pTop.y - c1.y, pTop.x - c1.x)
        if t1Top <= t1Bot {
            t1Top += 2.0 * .pi
        }

        let t2Top = atan2(pTop.y - c2.y, pTop.x - c2.x)
        var t2Bot = atan2(pBot.y - c2.y, pBot.x - c2.x)
        if t2Bot >= t2Top {
            t2Bot -= 2.0 * .pi
        }

        var points: [CGPoint] = []
        points.reserveCapacity(stepsPerArc * 2)

        for i in 0...stepsPerArc {
            let frac = CGFloat(i) / CGFloat(stepsPerArc)
            let ang = t1Bot + (t1Top - t1Bot) * frac
            points.append(CGPoint(x: c1.x + r1 * cos(ang), y: c1.y + r1 * sin(ang)))
        }
        for i in 1..<stepsPerArc {
            let frac = CGFloat(i) / CGFloat(stepsPerArc)
            let ang = t2Top + (t2Bot - t2Top) * frac
            points.append(CGPoint(x: c2.x + r2 * cos(ang), y: c2.y + r2 * sin(ang)))
        }

        return points
    }
}

/// Geometric vector `Shape` constructed from two offset circle arcs with slender pointed horns.
struct LunaCrescentShape: Shape, Sendable {
    var stepsPerArc: Int = 96

    func path(in rect: CGRect) -> Path {
        let side = min(rect.width, rect.height)
        let center = CGPoint(x: rect.midX, y: rect.midY)
        let points = LunaCrescentGeometry.crescentPoints(
            side: side,
            center: center,
            stepsPerArc: stepsPerArc
        )
        guard let first = points.first else { return Path() }

        var path = Path()
        path.move(to: first)
        for pt in points.dropFirst() {
            path.addLine(to: pt)
        }
        path.closeSubpath()
        return path
    }
}

/// Clean single-path vector crescent moon brand mark filled without even-odd cutter artifacts.
struct LunaCrescentMarkView: View {
    nonisolated static let organicTiltDegrees: Double = -17.0
    nonisolated static let moonlightAuraColor = Color(
        red: 212.0 / 255.0,
        green: 182.0 / 255.0,
        blue: 126.0 / 255.0
    )

    var size: CGFloat
    var color: Color
    var sculpted: Bool

    init(size: CGFloat = 28, color: Color = LunaTheme.amber, sculpted: Bool = true) {
        self.size = size
        self.color = color
        self.sculpted = sculpted
    }

    var body: some View {
        let crescent = LunaCrescentShape()

        Group {
            if sculpted {
                crescent
                    .fill(
                        LinearGradient(
                            stops: [
                                .init(color: Color(red: 242.0 / 255.0, green: 228.0 / 255.0, blue: 194.0 / 255.0), location: 0.0),
                                .init(color: Self.moonlightAuraColor, location: 0.50),
                                .init(color: Color(red: 150.0 / 255.0, green: 117.0 / 255.0, blue: 70.0 / 255.0), location: 1.0),
                            ],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        ),
                        style: FillStyle(eoFill: false)
                    )
                    .overlay {
                        crescent
                            .stroke(
                                LinearGradient(
                                    colors: [
                                        LunaTheme.linenPrimary.opacity(0.28),
                                        .clear,
                                    ],
                                    startPoint: .topLeading,
                                    endPoint: UnitPoint(x: 0.85, y: 0.85)
                                ),
                                lineWidth: 0.75
                            )
                            .clipShape(crescent)
                    }
            } else {
                crescent.fill(color, style: FillStyle(eoFill: false))
            }
        }
        .rotationEffect(.degrees(Self.organicTiltDegrees))
        .frame(width: size, height: size)
        .background {
            if sculpted {
                RadialGradient(
                    stops: [
                        .init(color: Self.moonlightAuraColor.opacity(0.20), location: 0.0),
                        .init(color: Self.moonlightAuraColor.opacity(0.11), location: 0.34),
                        .init(color: LunaTheme.champagneDeep.opacity(0.04), location: 0.65),
                        .init(color: .clear, location: 1.0),
                    ],
                    center: .center,
                    startRadius: size * 0.08,
                    endRadius: size * 2.55
                )
                .frame(width: size * 5.6, height: size * 5.6)
                .blur(radius: min(size * 0.65, 28))
                .allowsHitTesting(false)
            }
        }
        .accessibilityHidden(true)
    }
}
