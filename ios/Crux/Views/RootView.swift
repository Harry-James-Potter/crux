import CruxKit
import SwiftUI
import UIKit

/// Three tabs: Drill, Activity, Settings. The pods and the camera open as sheets; a set fills the screen.
struct RootView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var model = model
        TabView(selection: $model.tab) {
            NavigationStack { DrillView() }
                .tabItem { Label("Drill", systemImage: "scope") }
                .tag(AppModel.Tab.drill)
            NavigationStack { ActivityView() }
                .tabItem { Label("Activity", systemImage: "chart.bar.xaxis") }
                .tag(AppModel.Tab.activity)
            NavigationStack { SettingsView() }
                .tabItem { Label("Settings", systemImage: "gearshape") }
                .tag(AppModel.Tab.settings)
        }
        .sheet(item: $model.sheet) { sheet in
            switch sheet {
            case .pods: PodsSheet()
            case .camera: CameraSheet()
            case .follow: FollowSheet()
            }
        }
        .fullScreenCover(isPresented: $model.sessionOpen) {
            SessionView()
        }
        .onChange(of: model.settings) { _, _ in model.saveSettings() }
    }
}

/// A status for the toolbar: a coloured dot and a few words (the toolbar gives it its glass).
struct StatusLabel: View {
    let text: String
    let color: Color

    var body: some View {
        HStack(spacing: 6) {
            Circle().fill(color).frame(width: 8, height: 8)
            Text(text).font(.subheadline.weight(.semibold)).lineLimit(1).foregroundStyle(Color(uiColor: .label))
        }
    }
}

/// The drill page: the layout, the table, the drill's main settings, and Start.
struct DrillView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var model = model
        let layout = model.settings.layout
        let ready = model.shownStatus.ready
        VStack(spacing: 12) {
            Picker("Layout", selection: $model.settings.layout) {
                ForEach(TableLayout.allCases) { l in
                    Text(l.title).tag(l)
                }
            }
            .pickerStyle(.segmented)

            Picker("Mode", selection: $model.settings.mode) {
                ForEach(DrillMode.allCases, id: \.self) { m in
                    Text(m.title).tag(m)
                }
            }
            .pickerStyle(.segmented)

            TableView(scene: TableScene(layout: layout, missing: ready.isEmpty ? [] : Set(layout.slots.map(\.id)).subtracting(ready)),
                      label: "The table from above: \(layout.title), \(ready.count) of \(layout.slots.count) pods ready")
                .frame(maxWidth: .infinity, maxHeight: .infinity)

            HStack(spacing: model.settings.mode == .hiit ? 8 : 10) {
                Menu {
                    Picker("Ball every", selection: $model.settings.interval) {
                        ForEach(DrillSettings.intervals, id: \.self) { v in
                            Text(Words.seconds(v)).tag(v)
                        }
                    }
                } label: {
                    Tile(title: "Ball every", value: Words.seconds(model.settings.interval))
                }
                if model.settings.mode == .hiit {
                    hiitTiles
                } else {
                    setTiles
                }
            }

            Button(startTitle) { model.startSet() }
                .buttonStyle(ProminentButtonStyle())
                .accessibilityIdentifier("start")
            Text(hint)
                .font(.footnote)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .lineLimit(2)
        }
        .padding(.horizontal, 16)
        .padding(.bottom, 8)
        .background(Theme.floor.ignoresSafeArea())
        .navigationTitle("Drill")
        .toolbar {
            if model.following {
                // The set runs on the other device, with its pods and camera.
                ToolbarItem(placement: .topBarLeading) {
                    Button { model.sheet = .follow } label: {
                        StatusLabel(text: "Following \(model.follower.device)", color: Theme.good)
                    }
                    .accessibilityLabel("Following \(model.follower.device). Open Follow.")
                }
            } else {
                ToolbarItem(placement: .topBarLeading) {
                    Button { model.sheet = .pods } label: {
                        StatusLabel(text: model.podsText, color: podsColor)
                    }
                    .accessibilityLabel("\(model.readySpots.count) pods ready. Open Pods.")
                }
                ToolbarItem(placement: .topBarLeading) {
                    Button { model.sheet = .camera } label: {
                        StatusLabel(text: "Camera", color: model.tableMarked ? Theme.good : .secondary)
                    }
                    .accessibilityLabel(model.tableMarked ? "Camera ready. Open Camera." : "Camera not set up. Open Camera.")
                }
            }
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    if !model.following {
                        Button("Place pods", systemImage: "circle.grid.3x3") { model.sheet = .pods }
                        Button("Mark the table", systemImage: "camera.viewfinder") { model.sheet = .camera }
                    }
                    Button("Measure my stance", systemImage: "figure.stand") { model.startSet(measuring: true) }
                    Button(model.following ? "Following" : "Follow another device", systemImage: "ipad.and.iphone") {
                        model.sheet = .follow
                    }
                } label: {
                    Image(systemName: "ellipsis")
                }
                .accessibilityLabel("More")
            }
        }
    }

    @ViewBuilder private var setTiles: some View {
        @Bindable var model = model
        Menu {
            Picker("Pivot", selection: $model.settings.pivot) {
                Text("On").tag(true)
                Text("Off").tag(false)
            }
        } label: {
            Tile(title: "Pivot", value: model.settings.pivot ? "On" : "Off")
        }
        Menu {
            Picker("Racket hand", selection: $model.settings.rightHanded) {
                Text("Right").tag(true)
                Text("Left").tag(false)
            }
        } label: {
            Tile(title: "Racket hand", value: model.settings.rightHanded ? "Right" : "Left")
        }
    }

    @ViewBuilder private var hiitTiles: some View {
        @Bindable var model = model
        let st = model.settings
        Menu {
            Picker("Work", selection: $model.settings.work) {
                ForEach(DrillSettings.works, id: \.self) { v in
                    Text("\(Int(v)) s · \(Words.plural(max(1, Int((v / st.interval).rounded())), "ball"))").tag(v)
                }
            }
        } label: {
            Tile(title: "Work", value: "\(Int(st.work)) s")
        }
        Menu {
            Picker("Rest", selection: $model.settings.rest) {
                ForEach(DrillSettings.rests, id: \.self) { v in
                    Text("\(Int(v)) s").tag(v)
                }
            }
        } label: {
            Tile(title: "Rest", value: "\(Int(st.rest)) s")
        }
        Menu {
            Picker("Rounds", selection: $model.settings.rounds) {
                ForEach(DrillSettings.roundCounts, id: \.self) { n in
                    Text(Words.plural(n, "round")).tag(n)
                }
            }
        } label: {
            Tile(title: "Rounds", value: "\(st.rounds)")
        }
    }

    private var startTitle: String {
        if model.settings.mode == .hiit { return "Start HIIT" }
        return model.shownStatus.demo ? "Start demo" : "Start drill"
    }

    private var podsColor: Color {
        if model.podsReady { return Theme.good }
        return model.readySpots.isEmpty ? .secondary : .orange
    }

    private var hint: String {
        let st = model.settings
        if model.following {
            let s = model.shownStatus
            return "The set runs on the \(model.follower.device): \(s.ready.isEmpty ? "no pods" : s.pods), "
                + (s.demo ? "demo player." : s.tableMarked ? "camera ready." : "lights only.")
        }
        if st.mode == .hiit {
            return "\(st.rounds) rounds of \(st.ballsPerRound) balls with \(Int(st.rest)) s rest: \(Words.clock(st.hiitLength)) in all."
        }
        if model.demoPlayer { return "The demo player moves for you." }
        if !model.tableMarked { return "Lights only. Mark the table to add the tracker." }
        if model.readySpots.isEmpty { return "No pods ready: the set plays on screen." }
        return "Or tap any pod to start."
    }
}
