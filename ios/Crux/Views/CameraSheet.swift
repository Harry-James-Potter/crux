import CruxKit
import SwiftUI
import UIKit

/// The camera: put the phone behind the far end, then tap the table's four corners on the picture, in order.
struct CameraSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var taps: [Vec2] = []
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
                    preview
                    legend
                    Text("Tripod 2 m behind the far end, about 1.8 m high, the phone upright.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                    Button("Use these corners") {
                        if model.useCorners(taps) { dismiss() } else { invalid = true }
                    }
                    .buttonStyle(ProminentButtonStyle())
                    .disabled(taps.count < 4 || taps == model.marks.corners)
                    HStack(spacing: 10) {
                        Button("Undo") { if !taps.isEmpty { taps.removeLast() } }
                            .buttonStyle(GlassButtonStyle(tint: Theme.accent))
                            .disabled(taps.isEmpty)
                        Button("Start over") { taps = [] }
                            .buttonStyle(GlassButtonStyle(tint: Theme.accent))
                            .disabled(taps.isEmpty)
                    }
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
            taps = model.marks.corners
            model.cameraOn()
        }
        .onDisappear { model.cameraOff() }
        .alert("These corners don't make a table", isPresented: $invalid) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("Tap them in order, going round the table: your end left, your end right, far end right, far end left.")
        }
    }

    private var preview: some View {
        GeometryReader { geo in
            let frame = PictureFrame(picture: model.camera.pictureSize, in: geo.size)
            ZStack(alignment: .topLeading) {
                CameraPreview(session: model.camera.session)
                Canvas { ctx, _ in overlay(&ctx, frame) }
                    .allowsHitTesting(false)
                Chip(text: model.seesYou ? "Tracking you" : "Looking for you", color: model.seesYou ? Theme.good : .orange)
                    .padding(10)
                    .allowsHitTesting(false)
            }
            .contentShape(Rectangle())
            .onTapGesture { p in
                guard taps.count < 4, let q = frame.normalized(p) else { return }
                taps.append(Vec2(q.x, q.y))
            }
        }
        .background(Color.black)
        .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
        .frame(maxHeight: .infinity)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(taps.count < 4
            ? "Camera picture. Tap corner \(taps.count + 1): \(Table.cornerNames[taps.count]), \(Table.cornerPlaces[taps.count].lowercased()) of the table"
            : "Camera picture, table marked")
        .accessibilityAddTraits(.allowsDirectInteraction)
    }

    private func overlay(_ ctx: inout GraphicsContext, _ frame: PictureFrame) {
        let points = taps.map { frame.view(CGPoint(x: $0.x, y: $0.y)) }
        if points.count >= 2 {
            var path = Path()
            path.addLines(points)
            if points.count == 4 {
                path.closeSubpath()
                ctx.fill(path, with: .color(Theme.accentFill.opacity(0.14)))
            }
            ctx.stroke(path, with: .color(Color(hex: 0x4DA8A3)), style: StrokeStyle(lineWidth: 2.5, lineJoin: .round))
        }
        if let body = model.camera.latest {
            let wrist = body.wrist(rightHanded: model.settings.rightHanded)
            if let h = body.hips {
                let c = frame.view(h)
                let ring = Path(ellipseIn: CGRect(x: c.x - 7, y: c.y - 7, width: 14, height: 14))
                ctx.stroke(ring, with: .color(Theme.youRing), lineWidth: 5.5)
                ctx.stroke(ring, with: .color(Theme.color(.tracker)), lineWidth: 3)
                if let w = wrist {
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
        }
        for (i, p) in points.enumerated() {
            let r = CGRect(x: p.x - 14, y: p.y - 14, width: 28, height: 28)
            ctx.fill(Path(ellipseIn: r), with: .color(Theme.accentFill))
            ctx.stroke(Path(ellipseIn: r), with: .color(.white), lineWidth: 2)
            ctx.draw(Text("\(i + 1)").font(.subheadline.bold()).foregroundColor(.white), at: p)
        }
    }

    private var legend: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(taps.count < 4 ? "Tap corner \(taps.count + 1): \(Table.cornerNames[taps.count].lowercased())" : "Table marked")
                .font(.headline)
            if taps.count < 4 {
                // The camera faces you: your left is on the picture's right.
                Text("\(Table.cornerPlaces[taps.count]) of the table in the picture")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            LazyVGrid(columns: [GridItem(.flexible(), alignment: .leading), GridItem(.flexible(), alignment: .leading)], spacing: 10) {
                ForEach(0..<4, id: \.self) { i in
                    HStack(spacing: 10) {
                        Text("\(i + 1)")
                            .font(.footnote.bold())
                            .foregroundStyle(.white)
                            .frame(width: 24, height: 24)
                            .background(i < taps.count ? Theme.accentFill : Color.secondary.opacity(0.5), in: Circle())
                        VStack(alignment: .leading, spacing: 0) {
                            Text(Table.cornerNames[i]).font(.subheadline)
                            Text(Table.cornerPlaces[i]).font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 22, style: .continuous))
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
