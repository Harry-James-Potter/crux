import CruxKit
import SwiftUI
import UIKit

/// Four tabs: Drill, Progress, Activity, Settings. The pods and the camera open as sheets; a set fills the screen.
struct RootView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var model = model
        TabView(selection: $model.tab) {
            NavigationStack { DrillView() }
                .tabItem { Label("Drill", systemImage: "scope") }
                .tag(AppModel.Tab.drill)
            NavigationStack { DashboardView() }
                .tabItem { Label("Progress", systemImage: "chart.line.uptrend.xyaxis") }
                .tag(AppModel.Tab.progress)
            NavigationStack { ActivityView() }
                .tabItem { Label("Activity", systemImage: "list.bullet") }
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
            case .players: PlayersSheet()
            case .highScores: HighScoresSheet()
            }
        }
        .fullScreenCover(isPresented: $model.sessionOpen) {
            SessionView()
        }
        .onChange(of: model.settings) { _, _ in model.saveSettings() }
        .onChange(of: model.settings.layout) { _, _ in model.layoutChanged() }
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

/// The drill page: the layout, the table, the drill's main settings, and Start. On an iPad, the table on the left and
/// the settings beside it, with the last 7 days.
struct DrillView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.horizontalSizeClass) private var sizeClass

    var body: some View {
        Group {
            if sizeClass == .regular {
                wide
            } else {
                narrow
            }
        }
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

    private var narrow: some View {
        VStack(spacing: 12) {
            pickers
            table
            HStack(spacing: model.settings.mode == .set ? 10 : 8) {
                tiles
            }
            start
        }
        .padding(.horizontal, 16)
        .padding(.bottom, 8)
    }

    private var wide: some View {
        HStack(alignment: .top, spacing: 28) {
            table
            VStack(alignment: .leading, spacing: 14) {
                pickers
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
                    tiles
                }
                if !model.sessions.isEmpty {
                    Button { model.tab = .progress } label: {
                        WeekCard(report: ProgressReport(records: model.sessions, since: Date().addingTimeInterval(-7 * 86_400)))
                    }
                    .buttonStyle(.plain)
                    .accessibilityHint("Opens Progress")
                }
                Spacer(minLength: 0)
                start
            }
            .frame(width: 380)
        }
        .padding(.horizontal, 24)
        .padding(.vertical, 12)
    }

    @ViewBuilder private var pickers: some View {
        @Bindable var model = model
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
    }

    private var table: some View {
        let layout = model.settings.layout
        let ready = model.shownStatus.ready
        return TableView(scene: TableScene(layout: layout, missing: ready.isEmpty ? [] : Set(layout.slots.map(\.id)).subtracting(ready)),
                         label: "The table from above: \(layout.title), \(ready.count) of \(layout.slots.count) pods ready")
            .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    @ViewBuilder private var tiles: some View {
        @Bindable var model = model
        Menu {
            Picker("Ball every", selection: $model.settings.interval) {
                ForEach(DrillSettings.intervals, id: \.self) { v in
                    Text(Words.seconds(v)).tag(v)
                }
            }
        } label: {
            Tile(title: "Ball every", value: Words.seconds(model.settings.interval))
        }
        switch model.settings.mode {
        case .hiit: hiitTiles
        case .game: gameTiles
        case .set: setTiles
        }
    }

    @ViewBuilder private var start: some View {
        Button(startTitle) { model.startSet() }
            .buttonStyle(ProminentButtonStyle())
            .disabled(model.settings.mode == .game && !canStartGame)
            .accessibilityIdentifier("start")
        Text(hint)
            .font(.footnote)
            .foregroundStyle(.secondary)
            .multilineTextAlignment(.center)
            .lineLimit(2)
            .frame(maxWidth: .infinity)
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

    /// A game: its warm-up, its players, and the high score.
    @ViewBuilder private var gameTiles: some View {
        @Bindable var model = model
        let players = GamePlayer.named(model.settings.players)
        Menu {
            Picker("Warm-up", selection: $model.settings.warmUp) {
                ForEach(DrillSettings.warmUps, id: \.self) { n in
                    Text(n == 0 ? "Off" : Words.plural(n, "ball")).tag(n)
                }
            }
        } label: {
            // The value alone: four tiles share an iPhone's width.
            Tile(title: "Warm-up", value: model.settings.warmUp == 0 ? "Off" : "\(model.settings.warmUp)")
        }
        Button { model.sheet = .players } label: {
            Tile(title: "Players", value: "\(players.count)")
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("players")
        Button { model.sheet = .highScores } label: {
            // "Best": four tiles share an iPhone's width.
            Tile(title: "Best", value: model.highScores.first.map { Words.number($0.points) } ?? "–")
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("highScores")
    }

    /// A game needs judging: the camera with the table marked, or the demo player.
    private var canStartGame: Bool {
        if model.following {
            let s = model.shownStatus
            return s.demo || s.tableMarked
        }
        return model.canPlayGame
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
        if model.settings.mode == .game { return "Start game" }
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
        // Each layout keeps its own spots for the pods: one without any lights nothing.
        if model.placement.placed(st.layout) == 0, !model.placement.pods.isEmpty {
            return "No pods placed for \(st.layout.title) yet: place them in Pods."
        }
        if st.mode == .hiit {
            return "\(st.rounds) rounds of \(st.ballsPerRound) balls with \(Int(st.rest)) s rest: \(Words.clock(st.hiitLength)) in all."
        }
        if st.mode == .game {
            if !canStartGame { return "A game needs the camera to judge the balls: mark the table first." }
            let n = st.players.count
            let warm = st.warmUp > 0 ? "\(st.warmUp) warm-up balls, then " : ""
            if n == 1 { return warm + "3 lives, faster every 5 good balls." }
            return "\(n) players take turns: " + warm + "3 lives each, faster every 5 good balls."
        }
        if model.demoPlayer { return "The demo player moves for you." }
        if !model.tableMarked { return "Lights only. Mark the table to add the tracker." }
        if model.readySpots.isEmpty { return "No pods ready: the set plays on screen." }
        // How a ball is judged (Settings › Judge at).
        return st.judgeAt == .swing ? "Get green, then swing: each ball is judged at your swing." : "Get green by the beat: each ball is judged then."
    }
}
