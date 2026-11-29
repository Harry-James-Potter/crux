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
        let ready = model.readySpots
        VStack(spacing: 12) {
            Picker("TableLayout", selection: $model.settings.layout) {
                ForEach(TableLayout.allCases) { l in
                    Text(l.title).tag(l)
                }
            }
            .pickerStyle(.segmented)

            TableView(scene: TableScene(layout: layout, missing: ready.isEmpty ? [] : Set(layout.slots.map(\.id)).subtracting(ready)),
                      label: "The table from above: \(layout.title), \(ready.count) of \(layout.slots.count) pods ready")
                .frame(maxWidth: .infinity, maxHeight: .infinity)

            HStack(spacing: 10) {
                Menu {
                    Picker("Ball every", selection: $model.settings.interval) {
                        ForEach(DrillSettings.intervals, id: \.self) { v in
                            Text(Words.seconds(v)).tag(v)
                        }
                    }
                } label: {
                    Tile(title: "Ball every", value: Words.seconds(model.settings.interval))
                }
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

            Button(model.demoPlayer ? "Start demo" : "Start drill") { model.startSet() }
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
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    Button("Place pods", systemImage: "circle.grid.3x3") { model.sheet = .pods }
                    Button("Mark the table", systemImage: "camera.viewfinder") { model.sheet = .camera }
                    Button("Measure my stance", systemImage: "figure.stand") { model.startSet(measuring: true) }
                } label: {
                    Image(systemName: "ellipsis")
                }
                .accessibilityLabel("More")
            }
        }
    }

    private var podsColor: Color {
        if model.podsReady { return Theme.good }
        return model.readySpots.isEmpty ? .secondary : .orange
    }

    private var hint: String {
        if model.demoPlayer { return "The demo player moves for you." }
        if !model.tableMarked { return "Lights only. Mark the table to add the tracker." }
        if model.readySpots.isEmpty { return "No pods ready: the set plays on screen." }
        return "Or tap any pod to start."
    }
}
