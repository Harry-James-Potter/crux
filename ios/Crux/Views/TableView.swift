import CruxKit
import SwiftUI

/// What the drawing of the table shows.
struct TableScene: Equatable {
    var layout: TableLayout
    /// What each pod shows (slot id → light); a slot not in it is off.
    var lights: [String: Light] = [:]
    /// The ball in play: its line from where it comes from, where you meet it, and where to stand.
    var shot: Shot?
    /// Where you stand.
    var you: Vec2?
    var camera = true
    /// Placing the pods: the spots with a pod, and the one waiting for its pod.
    var placed: Set<String>?
    var next: String?
    /// Only your half (placing 12 on your side).
    var halfOnly = false
    /// Spots without a pod, drawn as dashed rings.
    var missing: Set<String> = []
    /// Progress: each target spot's points per ball (slot id → 0…100), printed on it in its colour.
    var heat: [String: Double]?
}

/// The table from above, on the floor: the pods, the camera behind the far end, the ball and you.
struct TableView: View {
    let scene: TableScene
    var label = "The table from above"

    var body: some View {
        Canvas { ctx, size in
            draw(&ctx, size: size)
        }
        .accessibilityElement()
        .accessibilityLabel(label)
        .accessibilityAddTraits(.isImage)
    }

    private var box: CGRect {
        scene.halfOnly ? CGRect(x: -20, y: 124, width: 192.5, height: 160) : CGRect(x: -70, y: -50, width: 292.5, height: 440)
    }

    private func draw(_ ctx: inout GraphicsContext, size: CGSize) {
        let b = box
        let k = min(size.width / b.width, size.height / b.height)
        let ox = (size.width - b.width * k) / 2 - b.minX * k
        let oy = (size.height - b.height * k) / 2 - b.minY * k
        func pt(_ x: Double, _ y: Double) -> CGPoint { CGPoint(x: ox + x * k, y: oy + y * k) }
        func circle(_ c: Vec2, _ r: Double) -> Path {
            Path(ellipseIn: CGRect(x: ox + (c.x - r) * k, y: oy + (c.y - r) * k, width: 2 * r * k, height: 2 * r * k))
        }
        func line(_ a: Vec2, _ c: Vec2) -> Path {
            var p = Path()
            p.move(to: pt(a.x, a.y))
            p.addLine(to: pt(c.x, c.y))
            return p
        }

        let w = Table.width, l = Table.length
        let top = scene.halfOnly ? Table.net : 0
        if scene.camera && !scene.halfOnly {
            var wedge = Path()
            wedge.move(to: pt(w / 2, -30))
            wedge.addLine(to: pt(-60, b.maxY))
            wedge.addLine(to: pt(w + 60, b.maxY))
            wedge.closeSubpath()
            ctx.fill(wedge, with: .color(Color.primary.opacity(0.035)))
            let phone = CGRect(x: ox + (w / 2 - 14) * k, y: oy - 46 * k, width: 28 * k, height: 18 * k)
            ctx.fill(Path(roundedRect: phone, cornerRadius: 4.5 * k), with: .color(Color.secondary))
            ctx.fill(circle(Vec2(w / 2, -37), 5), with: .color(Theme.floor))
            ctx.draw(Text("Camera").font(.caption).foregroundColor(.secondary), at: pt(w / 2 + 20, -37), anchor: .leading)
        }

        // The table: black, white lines, the net.
        let tableRect = CGRect(x: ox, y: oy + top * k, width: w * k, height: (l - top) * k)
        ctx.fill(Path(tableRect), with: .color(Theme.table))
        var edges = Path()
        if scene.halfOnly {
            edges.move(to: pt(1, top))
            edges.addLine(to: pt(1, l - 1))
            edges.addLine(to: pt(w - 1, l - 1))
            edges.addLine(to: pt(w - 1, top))
        } else {
            edges.addRect(CGRect(x: ox + 1 * k, y: oy + 1 * k, width: (w - 2) * k, height: (l - 2) * k))
        }
        ctx.stroke(edges, with: .color(.white.opacity(0.85)), lineWidth: max(1, 2 * k))
        ctx.stroke(line(Vec2(w / 2, top + 1), Vec2(w / 2, l - 2)), with: .color(.white.opacity(0.5)), lineWidth: max(0.5, 0.7 * k))
        var net = Path()
        net.move(to: pt(-15.25, Table.net))
        net.addLine(to: pt(w + 15.25, Table.net))
        ctx.stroke(net, with: .color(Theme.net), style: StrokeStyle(lineWidth: max(1.5, 2.6 * k), lineCap: .round))

        // The ball: its flight over the table, then on to where you meet it.
        if let s = scene.shot {
            let dash = StrokeStyle(lineWidth: max(1, 1.5 * k), dash: [5 * k, 4 * k])
            ctx.stroke(line(s.from, s.bounce), with: .color(.white.opacity(0.8)), style: dash)
            ctx.stroke(line(s.bounce, s.contact), with: .color(Color.secondary), style: dash)
            ctx.stroke(circle(s.contact, 4), with: .color(Color.secondary), lineWidth: max(1, 1.5 * k))
        }

        // The pods.
        for slot in scene.layout.slots where !(scene.halfOnly && slot.half == .far) {
            let c = slot.position
            if let heat = scene.heat {
                if let v = heat[slot.id] {
                    ctx.fill(circle(c, 9.5), with: .color(Theme.heat(v)))
                    ctx.stroke(circle(c, 9.5), with: .color(.white.opacity(0.9)), lineWidth: max(1, 1.2 * k))
                    ctx.draw(Text(Words.points(v)).font(.system(size: max(9, 8 * k), weight: .semibold)).foregroundColor(Theme.onPod),
                             at: pt(c.x, c.y))
                } else {
                    ctx.fill(circle(c, 5.2), with: .color(Theme.podOff))
                    ctx.stroke(circle(c, 5.2), with: .color(.white.opacity(0.6)), lineWidth: max(0.8, 1.2 * k))
                }
                continue
            }
            if let placed = scene.placed {
                if placed.contains(slot.id) {
                    ctx.fill(circle(c, 5.4), with: .color(Theme.color(.placed)))
                } else if slot.id == scene.next {
                    ctx.fill(circle(c, 12), with: .color(Theme.accentFill.opacity(0.45)))
                    ctx.stroke(circle(c, 6.4), with: .color(.white), lineWidth: max(1.5, 2.4 * k))
                } else {
                    ctx.stroke(circle(c, 5), with: .color(.white.opacity(0.75)),
                               style: StrokeStyle(lineWidth: max(1, 1.2 * k), dash: [2.4 * k, 2 * k]))
                }
                continue
            }
            let light = scene.lights[slot.id] ?? .off
            if light == .off, scene.missing.contains(slot.id) {
                ctx.stroke(circle(c, 5), with: .color(.white.opacity(0.6)),
                           style: StrokeStyle(lineWidth: max(1, 1.2 * k), dash: [2.4 * k, 2 * k]))
            } else if light == .off {
                ctx.fill(circle(c, 5.2), with: .color(Theme.podOff))
                ctx.stroke(circle(c, 5.2), with: .color(.white.opacity(0.6)), lineWidth: max(0.8, 1.2 * k))
            } else {
                let color = Theme.color(light)
                ctx.fill(circle(c, 13), with: .color(color.opacity(0.32)))
                ctx.fill(circle(c, 5.6), with: .color(color))
                ctx.stroke(circle(c, 5.6), with: .color(.white), lineWidth: max(0.8, 1.2 * k))
            }
        }

        // Where to stand, and where you are.
        if let s = scene.shot {
            ctx.stroke(circle(s.ideal, 10), with: .color(.primary),
                       style: StrokeStyle(lineWidth: max(1, 1.6 * k), dash: [3 * k, 3 * k]))
        }
        if let you = scene.you {
            ctx.fill(circle(you, 7.5), with: .color(Theme.color(.tracker)))
            ctx.stroke(circle(you, 7.5), with: .color(Theme.youRing), lineWidth: max(1.5, 2.5 * k))
        } else if scene.shot == nil && !scene.halfOnly && scene.placed == nil {
            let spot = SimulatedPlayer.ready(rightHanded: true)
            ctx.stroke(circle(spot, 9), with: .color(.primary), lineWidth: max(1, 2 * k))
            ctx.fill(circle(spot, 3.2), with: .color(.primary))
            ctx.draw(Text("You").font(.caption).foregroundColor(.secondary), at: pt(spot.x + 15, spot.y), anchor: .leading)
        }
    }
}
