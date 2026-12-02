import CruxKit
import SwiftUI
import UIKit

/// Follow a set running on another device nearby: the devices found, then the one followed and what its camera sees.
struct FollowSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let f = model.follower
        NavigationStack {
            List {
                switch f.status {
                case let .following(name):
                    Section {
                        LabeledContent("Following", value: name)
                        if let p = f.picture {
                            RemotePictureView(picture: p)
                                .frame(maxWidth: 220)
                                .frame(maxWidth: .infinity)
                                .listRowBackground(Color.clear)
                        }
                    } footer: {
                        Text("Its sets show here, and Start, Pause and Stop work them from here.")
                    }
                    Section {
                        Button("Stop following", role: .destructive) { model.stopFollowing() }
                    }
                case let .connecting(name):
                    Section {
                        HStack(spacing: 10) {
                            ProgressView()
                            Text("Joining \(name)…")
                        }
                    }
                    Section {
                        Button("Cancel", role: .destructive) { model.stopFollowing() }
                    }
                default:
                    if case let .lost(name) = f.status {
                        Section { Text("Lost \(name).").foregroundStyle(Color(uiColor: .secondaryLabel)) }
                    }
                    if f.status == .update {
                        Section { Text("The other device has another version of Crux. Update both in TestFlight.") }
                    }
                    Section {
                        if f.found.isEmpty {
                            HStack(spacing: 10) {
                                ProgressView()
                                Text("Looking for devices…").foregroundStyle(Color(uiColor: .secondaryLabel))
                            }
                        }
                        ForEach(f.found) { d in
                            Button {
                                model.follow(d)
                            } label: {
                                Label(d.name, systemImage: "iphone")
                                    .foregroundStyle(Color(uiColor: .label))
                            }
                        }
                    } header: {
                        Text("Nearby")
                    } footer: {
                        Text("On the other device, turn on Settings › Let another device follow.")
                    }
                }
            }
            .navigationTitle("Follow")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
        .onAppear { f.look() }
    }
}

/// What the camera of the device followed sees: its picture, the table as marked, your hips and wrist.
struct RemotePictureView: View {
    let picture: RemotePicture

    var body: some View {
        if let image = UIImage(data: picture.jpeg) {
            Image(uiImage: image)
                .resizable()
                .aspectRatio(contentMode: .fit)
                .overlay {
                    Canvas { ctx, size in draw(&ctx, size) }
                }
                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(.white.opacity(0.6), lineWidth: 1))
                .accessibilityElement()
                .accessibilityLabel(picture.hips == nil ? "What the camera sees: nobody" : "What the camera sees: you")
        }
    }

    private func draw(_ ctx: inout GraphicsContext, _ size: CGSize) {
        func pt(_ v: Vec2) -> CGPoint { CGPoint(x: v.x * size.width, y: v.y * size.height) }
        if picture.corners.count == 4 {
            var table = Path()
            table.addLines(picture.corners.map(pt))
            table.closeSubpath()
            ctx.stroke(table, with: .color(Color(hex: 0x4DA8A3)), lineWidth: 1.5)
        }
        guard let h = picture.hips else { return }
        let c = pt(h)
        if let w = picture.wrist {
            let d = pt(w)
            var arm = Path()
            arm.move(to: c)
            arm.addLine(to: d)
            ctx.stroke(arm, with: .color(Theme.youRing), lineWidth: 3)
            ctx.stroke(arm, with: .color(.white), lineWidth: 1.5)
            let dot = Path(ellipseIn: CGRect(x: d.x - 3, y: d.y - 3, width: 6, height: 6))
            ctx.fill(dot, with: .color(.white))
            ctx.stroke(dot, with: .color(Theme.youRing), lineWidth: 1)
        }
        let ring = Path(ellipseIn: CGRect(x: c.x - 5, y: c.y - 5, width: 10, height: 10))
        ctx.stroke(ring, with: .color(Theme.youRing), lineWidth: 4)
        ctx.stroke(ring, with: .color(.white), lineWidth: 2)
    }
}
