import SwiftUI

/// The opening, as in the prototype: on the night sky, Crux's four stars come out, the lines between them and the
/// table's edge draw in, a pod lights up on the table, then the wordmark. Tap to skip; with reduced motion, the finished
/// picture for a moment. `holds`: stays until tapped (the UI tests' screenshot).
struct LaunchView: View {
    var holds = false
    let done: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var start = Date()
    @State private var still = false

    static let night = Color(hex: 0x040508)
    static let night2 = Color(hex: 0x14151D)

    var body: some View {
        GeometryReader { geo in
            let side = min(geo.size.width * 0.58, 300)
            TimelineView(.animation(minimumInterval: nil, paused: still)) { context in
                let t = still || reduceMotion ? 10 : context.date.timeIntervalSince(start)
                VStack(spacing: 26) {
                    Canvas { ctx, size in LaunchView.draw(in: &ctx, size: size, at: t) }
                        .frame(width: side, height: side)
                    Wordmark(size: 22)
                        .foregroundStyle(Color(hex: 0xE8EBF2))
                        .opacity(LaunchView.fade(t, from: 1.2, over: 0.6))
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .background(LinearGradient(colors: [LaunchView.night, LaunchView.night2], startPoint: .top, endPoint: .bottom))
        .ignoresSafeArea()
        .contentShape(Rectangle())
        .onTapGesture { done() }
        .accessibilityElement()
        .accessibilityLabel("Crux")
        .accessibilityAddTraits(.isButton)
        .accessibilityHint("Opens the app")
        .accessibilityIdentifier("launch")
        .task {
            // The drawing is complete at 1.9 s; the app opens at 2.3 s (0.7 s with reduced motion).
            if !reduceMotion { try? await Task.sleep(nanoseconds: 1_900_000_000) }
            still = true
            guard !holds else { return }
            try? await Task.sleep(nanoseconds: reduceMotion ? 700_000_000 : 400_000_000)
            done()
        }
    }

    /// 0 before `from`, then up to 1 over `over` seconds.
    static func fade(_ t: Double, from: Double, over: Double) -> Double { min(max((t - from) / over, 0), 1) }

    /// The picture at `t` seconds, on a 100 × 100 grid scaled to the canvas.
    static func draw(in ctx: inout GraphicsContext, size: CGSize, at t: Double) {
        let k = size.width / 100
        func p(_ x: Double, _ y: Double) -> CGPoint { CGPoint(x: x * k, y: y * k) }
        func disc(_ c: CGPoint, _ r: Double) -> Path { Path(ellipseIn: CGRect(x: c.x - r * k, y: c.y - r * k, width: 2 * r * k, height: 2 * r * k)) }

        // The table's edge and the lines between the stars draw in from 0.55 s.
        let x = fade(t, from: 0.55, over: 0.7)
        let drawn = 1 - pow(1 - x, 4)
        let lines: [(CGPoint, CGPoint, Double, Double)] = [
            (p(12, 78), p(88, 78), 0.26, 1.1),
            (p(49.03, 25.58), p(52.74, 64.74), 0.42, 0.7),
            (p(35.19, 42.29), p(62.39, 36.03), 0.42, 0.7),
        ]
        if drawn > 0 {
            for (a, b, alpha, width) in lines {
                var line = Path()
                line.move(to: a)
                line.addLine(to: CGPoint(x: a.x + (b.x - a.x) * drawn, y: a.y + (b.y - a.y) * drawn))
                ctx.stroke(line, with: .color(.white.opacity(alpha)), style: StrokeStyle(lineWidth: width * k, lineCap: .round))
            }
        }

        // Crux's four stars, one after another.
        let stars: [(Double, Double, Double, UInt32)] = [(48.6, 21.1, 2.1, 0xFFD9BF), (30.8, 43.3, 2.4, 0xEEF3FF), (65.8, 35.25, 1.6, 0xFFFFFF),
                                                         (59.1, 49.4, 1.1, 0xFFFFFF)]
        for (i, s) in stars.enumerated() {
            let a = fade(t, from: 0.1 + Double(i) * 0.12, over: 0.35)
            if a > 0 { ctx.fill(disc(p(s.0, s.1), s.2), with: .color(Color(hex: s.3).opacity(a))) }
        }

        // A pod lights up on the table.
        let pod = fade(t, from: 1, over: 0.5)
        if pod > 0 {
            let teal = Color(hex: 0x00A89F), c = p(53.5, 72.7)
            ctx.fill(disc(c, 18), with: .radialGradient(Gradient(colors: [teal.opacity(0.75 * pod), teal.opacity(0)]), center: c, startRadius: 0,
                                                        endRadius: 18 * k))
            ctx.fill(disc(c, 5.2), with: .color(teal.opacity(pod)))
            ctx.fill(disc(p(52.2, 71.2), 1.7), with: .color(.white.opacity(0.8 * pod)))
        }
    }
}
