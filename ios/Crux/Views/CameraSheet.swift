import CruxKit
import SwiftUI
import UIKit

/// The camera: with the phone behind the far end, Crux finds the table on a frame of the picture, as the Notes app finds
/// a page, and you drag any corner onto the table's own to adjust it. The order doesn't matter: the camera faces you, so
/// the shape tells which end and which side each corner is (`Table.assign`).
struct CameraSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    /// The frame the corners are set on (the live picture when nil), and the corners on it (0…1, in any order).
    @State private var still: CGImage?
    @State private var corners: [Vec2] = []
    /// Whether the table was found on the frame (nil: not looked for, the saved corners to adjust).
    @State private var found: Bool?
    @State private var finding = false
    @State private var noFrame = false
    /// The corner being dragged, and where the finger holds it from its centre.
    @State private var dragging: Int?
    @State private var grab: CGSize = .zero
    @State private var invalid = false

    var body: some View {
        NavigationStack {
            VStack(spacing: 12) {
                switch model.camera.access {
                case .denied:
                    blocked("The camera isn't allowed", "Crux needs it to see where you stand.", settings: true)
                case .unavailable:
                    blocked("No camera", "This device has no camera Crux can use.", settings: false)
                case .unknown, .granted:
                    picture
                    Text(status)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                        .frame(maxWidth: .infinity)
                    actions
                    Text("Tripod 2 m behind the far end, about 1.8 m high, the phone upright.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                }
            }
            .padding(16)
            .background(Color(uiColor: .systemGroupedBackground))
            .navigationTitle("Camera")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") { dismiss() }.fontWeight(.semibold)
                }
            }
        }
        .onAppear {
            model.cameraOn()
            corners = model.marks.corners
            // A first time: look for the table once the camera has started.
            if corners.isEmpty { find(after: 0.8) }
        }
        .onDisappear { model.cameraOff() }
        .alert("These corners don't make a table", isPresented: $invalid) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("Drag the four corners onto the table's corners.")
        }
    }

    private var status: String {
        if finding { return "Looking for the table…" }
        if noFrame { return "The camera isn't ready yet. Try again." }
        if still != nil {
            switch found {
            case true?: return "Found the table. Drag a corner to adjust it."
            case false?: return "Drag the four corners onto the table's corners."
            case nil: return "Drag a corner to adjust it."
            }
        }
        return corners.isEmpty ? "Point the camera at the table, then find it." : "Table marked."
    }

    @ViewBuilder
    private var actions: some View {
        if still != nil {
            HStack(spacing: 10) {
                Button("Find again") { find() }
                    .buttonStyle(GlassButtonStyle(tint: Theme.accent))
                    .disabled(finding)
                Button("Use these corners") {
                    if model.useCorners(corners) {
                        still = nil
                        dismiss()
                    } else {
                        invalid = true
                    }
                }
                .buttonStyle(ProminentButtonStyle())
                .disabled(finding || corners.count < 4)
                .accessibilityIdentifier("useCorners")
            }
        } else if !corners.isEmpty {
            HStack(spacing: 10) {
                Button("Adjust corners") { adjust() }
                    .buttonStyle(GlassButtonStyle(tint: Theme.accent))
                    .disabled(finding)
                Button("Find again") { find() }
                    .buttonStyle(GlassButtonStyle(tint: Theme.accent))
                    .disabled(finding)
            }
        } else {
            Button("Find the table") { find() }
                .buttonStyle(ProminentButtonStyle())
                .disabled(finding)
        }
    }

    /// Looks for the table on the next frame; the camera may take a moment to start, so a few tries.
    private func find(after delay: Double = 0, tries: Int = 4) {
        finding = true
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) {
            model.findTable { image, quad, ok in
                if image == nil, tries > 1 {
                    find(after: 0.7, tries: tries - 1)
                    return
                }
                finding = false
                guard let image else {
                    noFrame = true
                    return
                }
                noFrame = false
                still = image
                corners = quad
                found = ok
            }
        }
    }

    /// The saved corners on a frame, to drag.
    private func adjust() {
        model.frameForCorners { image in
            guard let image else {
                noFrame = true
                return
            }
            noFrame = false
            still = image
            found = nil
            if corners.count != 4 { corners = TableFinder.guess }
        }
    }

    // MARK: The picture

    private var picture: some View {
        GeometryReader { geo in
            let size = still.map { CGSize(width: $0.width, height: $0.height) } ?? model.camera.pictureSize
            let frame = PictureFrame(picture: size, in: geo.size)
            ZStack(alignment: .topLeading) {
                if let still {
                    Image(decorative: still, scale: 1)
                        .resizable()
                        .aspectRatio(contentMode: .fit)
                        .frame(width: geo.size.width, height: geo.size.height)
                } else {
                    CameraPreview(session: model.camera.session)
                }
                Canvas { ctx, _ in overlay(&ctx, frame) }
                    .allowsHitTesting(false)
                if let still {
                    ForEach(corners.indices, id: \.self) { i in handle(i, frame) }
                    if let i = dragging, corners.indices.contains(i) {
                        loupe(still, frame, at: corners[i], in: geo.size)
                    }
                } else {
                    Chip(text: model.seesYou ? "Tracking you" : "Looking for you", color: model.seesYou ? Theme.good : .orange)
                        .padding(10)
                        .allowsHitTesting(false)
                }
                if finding {
                    ProgressView()
                        .controlSize(.large)
                        .tint(.white)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
            .coordinateSpace(.named("picture"))
        }
        .background(Color.black)
        .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
        .frame(maxHeight: .infinity)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(still == nil ? "Camera picture" : "Camera picture with the table's corners")
    }

    /// A corner to drag: a ring the finger can hold from around it.
    private func handle(_ i: Int, _ frame: PictureFrame) -> some View {
        let p = frame.view(CGPoint(x: corners[i].x, y: corners[i].y))
        return Circle()
            .fill(Theme.accentFill.opacity(dragging == i ? 0.1 : 0.35))
            .overlay(Circle().stroke(Color.white, lineWidth: 2.5))
            .frame(width: 30, height: 30)
            .frame(width: 60, height: 60)
            .contentShape(Circle())
            .position(p)
            .gesture(
                DragGesture(minimumDistance: 0, coordinateSpace: .named("picture"))
                    .onChanged { v in
                        if dragging != i {
                            dragging = i
                            grab = CGSize(width: p.x - v.startLocation.x, height: p.y - v.startLocation.y)
                        }
                        let r = frame.rect
                        let to = CGPoint(x: min(max(v.location.x + grab.width, r.minX), r.maxX),
                                         y: min(max(v.location.y + grab.height, r.minY), r.maxY))
                        if let q = frame.normalized(to) { corners[i] = Vec2(q.x, q.y) }
                    }
                    .onEnded { _ in dragging = nil }
            )
            .accessibilityElement()
            .accessibilityLabel(cornerName(i))
            .accessibilityHint("Drag onto the table's corner.")
    }

    private func cornerName(_ i: Int) -> String {
        guard let named = Table.assign(corners), let k = named.firstIndex(of: corners[i]) else { return "Table corner" }
        return Table.cornerNames[k] + " corner"
    }

    /// What's under the finger, three times larger, above it (below it near the top), with a cross on the corner.
    private func loupe(_ image: CGImage, _ frame: PictureFrame, at q: Vec2, in bounds: CGSize) -> some View {
        let zoom: CGFloat = 3, side: CGFloat = 116
        let w = frame.rect.width * zoom, h = frame.rect.height * zoom
        let p = frame.view(CGPoint(x: q.x, y: q.y))
        let centre = CGPoint(x: min(max(p.x, side / 2 + 6), bounds.width - side / 2 - 6),
                             y: p.y > side + 30 ? p.y - side / 2 - 40 : p.y + side / 2 + 40)
        return Image(decorative: image, scale: 1)
            .resizable()
            .frame(width: w, height: h)
            .offset(x: w / 2 - CGFloat(q.x) * w, y: h / 2 - CGFloat(q.y) * h)
            .frame(width: side, height: side)
            .clipShape(Circle())
            .overlay {
                ZStack {
                    Rectangle().fill(Color.white).frame(width: 1.5, height: 26)
                    Rectangle().fill(Color.white).frame(width: 26, height: 1.5)
                    Circle().stroke(Theme.accentFill, lineWidth: 2).frame(width: 12, height: 12)
                }
            }
            .overlay(Circle().stroke(Color.white, lineWidth: 3))
            .shadow(color: .black.opacity(0.35), radius: 6)
            .position(centre)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }

    /// The table's outline and its ends, as the shape tells them; you, on the live picture.
    private func overlay(_ ctx: inout GraphicsContext, _ frame: PictureFrame) {
        func view(_ v: Vec2) -> CGPoint { frame.view(CGPoint(x: v.x, y: v.y)) }
        if corners.count == 4 {
            var path = Path()
            if let named = Table.assign(corners) {
                path.addLines(named.map(view))
                path.closeSubpath()
                ctx.fill(path, with: .color(Theme.accentFill.opacity(0.16)))
                ctx.stroke(path, with: .color(Color(hex: 0x4DA8A3)), style: StrokeStyle(lineWidth: 2.5, lineJoin: .round))
                label(&ctx, "Your end", at: view(named[0].lerp(to: named[1], 0.5)), above: true)
                label(&ctx, "Far end", at: view(named[2].lerp(to: named[3], 0.5)), above: false)
            } else {
                // Not a table's shape (two corners crossed): the outline as it is, in orange.
                path.addLines(corners.map(view))
                path.closeSubpath()
                ctx.stroke(path, with: .color(.orange), style: StrokeStyle(lineWidth: 2.5, lineJoin: .round))
            }
        }
        guard still == nil, let body = model.camera.latest, let h = body.hips else { return }
        let c = frame.view(h)
        let ring = Path(ellipseIn: CGRect(x: c.x - 7, y: c.y - 7, width: 14, height: 14))
        ctx.stroke(ring, with: .color(Theme.youRing), lineWidth: 5.5)
        ctx.stroke(ring, with: .color(Theme.color(.tracker)), lineWidth: 3)
        if let w = body.wrist(rightHanded: model.settings.rightHanded) {
            let d = frame.view(w)
            var arm = Path()
            arm.move(to: c)
            arm.addLine(to: d)
            ctx.stroke(arm, with: .color(Theme.youRing), lineWidth: 3.5)
            ctx.stroke(arm, with: .color(Theme.color(.tracker).opacity(0.9)), lineWidth: 1.5)
            let dot = Path(ellipseIn: CGRect(x: d.x - 4.5, y: d.y - 4.5, width: 9, height: 9))
            ctx.fill(dot, with: .color(Theme.color(.tracker)))
            ctx.stroke(dot, with: .color(Theme.youRing), lineWidth: 1.5)
        }
    }

    /// A small dark label beside one end of the table.
    private func label(_ ctx: inout GraphicsContext, _ text: String, at p: CGPoint, above: Bool) {
        let t = ctx.resolve(Text(text).font(.caption.weight(.semibold)).foregroundColor(.white))
        let size = t.measure(in: CGSize(width: 200, height: 40))
        let centre = CGPoint(x: p.x, y: p.y + (above ? -1 : 1) * (size.height / 2 + 12))
        let box = CGRect(x: centre.x - size.width / 2 - 8, y: centre.y - size.height / 2 - 3, width: size.width + 16, height: size.height + 6)
        ctx.fill(Path(roundedRect: box, cornerRadius: box.height / 2), with: .color(.black.opacity(0.6)))
        ctx.draw(t, at: centre)
    }

    private func blocked(_ title: String, _ text: String, settings: Bool) -> some View {
        VStack(spacing: 10) {
            Spacer()
            Image(systemName: "camera").font(.largeTitle).foregroundStyle(.secondary)
            Text(title).font(.headline)
            Text(text).foregroundStyle(.secondary).multilineTextAlignment(.center)
            if settings {
                Button("Open Settings") {
                    if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
                }
                .buttonStyle(ProminentButtonStyle())
            }
            Spacer()
        }
    }
}
