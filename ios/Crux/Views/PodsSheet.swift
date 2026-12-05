import CruxKit
import SwiftUI
import UIKit

/// The pods: find and connect them, then tap each one in place to give it its spot.
struct PodsSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        @Bindable var model = model
        let layout = model.settings.layout
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    Picker("Layout", selection: $model.settings.layout) {
                        ForEach(TableLayout.allCases) { l in
                            Text(l.title).tag(l)
                        }
                    }
                    .pickerStyle(.segmented)
                    .disabled(model.placing != nil)

                    bluetoothNotice

                    VStack(alignment: .leading, spacing: 2) {
                        Text(model.placing != nil ? "Tap the pod on the ringed spot" : "Pods on the table")
                            .font(.title3.bold())
                        Text(placedLine(layout))
                            .foregroundStyle(.secondary)
                    }

                    VStack(spacing: 4) {
                        TableView(scene: scene(layout), label: "Spots: \(model.placement.placed(layout)) of \(layout.slots.count) with a pod, seen from your end")
                            .frame(height: layout == .twelve ? 230 : 330)
                        // The spots' left and right are yours: stand at your end to place them.
                        Text("Seen from your end of the table")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                    .padding(.vertical, 8)
                    .frame(maxWidth: .infinity)
                    .background(Theme.floor, in: RoundedRectangle(cornerRadius: 22, style: .continuous))

                    if model.placing == nil {
                        Button(model.someNotPlaced ? "Place pods" : "Place again") {
                            model.startPlacing(layout, over: !model.someNotPlaced)
                        }
                        .buttonStyle(ProminentButtonStyle())
                        .disabled(model.pods.ready.isEmpty)
                    } else {
                        HStack(spacing: 10) {
                            Button("Start over") { model.startPlacing(layout, over: true) }
                                .buttonStyle(GlassButtonStyle(tint: Theme.accent))
                            Button("Stop placing") { model.stopPlacing() }
                                .buttonStyle(GlassButtonStyle(tint: Theme.accent))
                        }
                    }

                    Text(model.pods.pods.isEmpty ? "Looking for pods…" : "\(model.pods.pods.count) found · tap one to light it")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 16)
                    if !model.pods.pods.isEmpty {
                        VStack(spacing: 0) {
                            let list = model.pods.pods.sorted { ($0.isReady ? 0 : 1, $0.shortName) < ($1.isReady ? 0 : 1, $1.shortName) }
                            ForEach(list) { pod in
                                PodRow(pod: pod, spot: model.placement.slot(of: pod.key, in: layout)?.name)
                                if pod.id != list.last?.id { Divider().padding(.leading, 40) }
                            }
                        }
                        .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 22, style: .continuous))
                    }
                }
                .padding(16)
            }
            .background(Color(uiColor: .systemGroupedBackground))
            .navigationTitle("Pods")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") { dismiss() }.fontWeight(.semibold)
                }
            }
        }
        .onAppear { model.pods.searching = true }
        .onDisappear {
            model.pods.searching = false
            model.stopPlacing()
        }
    }

    /// How many spots have a pod, and the spot to tap next while placing.
    private func placedLine(_ layout: TableLayout) -> String {
        let line = "\(model.placement.placed(layout)) of \(layout.slots.count) placed"
        guard model.placing != nil, let next = model.placingNext.flatMap({ layout.slot($0) }) else { return line }
        return line + " · next: \(next.name)"
    }

    private func scene(_ layout: TableLayout) -> TableScene {
        TableScene(layout: layout, camera: false, placed: Set(model.placement.ready(layout, connected: nil)), next: model.placingNext,
                   halfOnly: layout == .twelve)
    }

    @ViewBuilder
    private var bluetoothNotice: some View {
        switch model.pods.power {
        case .off:
            notice("Bluetooth is off", "Turn it on in Control Centre.")
        case .unauthorized:
            VStack(alignment: .leading, spacing: 8) {
                notice("Bluetooth isn't allowed", "Crux needs it to light the pods.")
                Button("Open Settings") {
                    if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
                }
            }
        case .unsupported:
            notice("No Bluetooth", "This device can't connect to the pods.")
        case .unknown, .on:
            EmptyView()
        }
    }

    private func notice(_ title: String, _ text: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.headline)
            Text(text).font(.subheadline).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
    }
}

/// A pod in the list: its state, its name and its spot. A tap lights it; hold for more.
struct PodRow: View {
    @Environment(AppModel.self) private var model
    let pod: Pod
    let spot: String?

    var body: some View {
        Button {
            if pod.isReady { model.pods.identify(pod.key) } else { model.pods.connect(pod) }
        } label: {
            HStack(spacing: 12) {
                Circle().fill(dot).frame(width: 10, height: 10)
                VStack(alignment: .leading, spacing: 1) {
                    Text(pod.shortName).font(.body)
                    if pod.name != "Pod", !pod.name.isEmpty {
                        Text(pod.name).font(.caption).foregroundStyle(.secondary)
                    }
                }
                Spacer()
                Text(status).font(.subheadline).foregroundStyle(.secondary)
            }
            .padding(.horizontal, 16)
            .frame(minHeight: 50)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .contextMenu {
            if pod.isReady {
                Button("Light it", systemImage: "lightbulb") { model.pods.identify(pod.key) }
                Button("Disconnect", systemImage: "xmark.circle") { model.pods.disconnect(pod) }
            } else {
                Button("Connect", systemImage: "antenna.radiowaves.left.and.right") { model.pods.connect(pod) }
            }
            if spot != nil {
                Button("Forget its spot", systemImage: "trash", role: .destructive) { model.forget(pod) }
            }
        }
        .accessibilityLabel("\(pod.shortName), \(status)")
        .accessibilityHint(pod.isReady ? "Lights it" : "Connects it")
    }

    private var dot: Color {
        switch pod.state {
        case .ready: return Theme.good
        case .connecting, .unlocking: return .orange
        case .failed: return Theme.bad
        case .found: return .secondary
        }
    }

    private var status: String {
        switch pod.state {
        case .ready: return spot ?? "Not placed"
        case .connecting, .unlocking: return "Connecting…"
        case .failed: return "Couldn't connect"
        case .found: return "Tap to connect"
        }
    }
}
