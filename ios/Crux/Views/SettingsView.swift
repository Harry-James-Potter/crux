import CruxKit
import SwiftUI
import UIKit

struct SettingsView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var model = model
        Form {
            Section {
                Picker("Ball every", selection: $model.settings.interval) {
                    ForEach(DrillSettings.intervals, id: \.self) { v in Text(Words.seconds(v)).tag(v) }
                }
                Picker("Racket hand", selection: $model.settings.rightHanded) {
                    Text("Right").tag(true)
                    Text("Left").tag(false)
                }
                Picker("Your height", selection: $model.settings.playerHeight) {
                    ForEach(DrillSettings.playerHeights, id: \.self) { h in Text("\(Int(h)) cm").tag(h) }
                }
                Toggle("Pivot on backhand", isOn: $model.settings.pivot)
                Picker("Tolerance", selection: $model.settings.tolerance) {
                    ForEach(DrillSettings.tolerances, id: \.self) { v in Text(Words.centimetres(v)).tag(v) }
                }
                Picker("Judge at", selection: $model.settings.judgeAt) {
                    ForEach(JudgeMoment.allCases, id: \.self) { m in Text(m.title).tag(m) }
                }
                Picker("Mode", selection: $model.settings.mode) {
                    ForEach(DrillMode.allCases, id: \.self) { m in Text(m.title).tag(m) }
                }
                Picker("Set", selection: $model.settings.ballsPerSet) {
                    ForEach(DrillSettings.setLengths, id: \.self) { n in Text(Words.setLength(n)).tag(n) }
                }
            } header: {
                Text("Drill")
            } footer: {
                let zone = HittingZone(tolerance: model.settings.tolerance)
                Text("A ball is good when your stroke crosses its path: across it, \(Int(zone.across)) cm either way from your reach; along it, from \(Int(zone.nearer)) cm nearer to \(Int(zone.back)) cm further back. Tolerance sets how wide.")
            }

            Section {
                Picker("Work", selection: $model.settings.work) {
                    ForEach(DrillSettings.works, id: \.self) { v in Text("\(Int(v)) s").tag(v) }
                }
                Picker("Rest", selection: $model.settings.rest) {
                    ForEach(DrillSettings.rests, id: \.self) { v in Text("\(Int(v)) s").tag(v) }
                }
                Picker("Rounds", selection: $model.settings.rounds) {
                    ForEach(DrillSettings.roundCounts, id: \.self) { n in Text("\(n)").tag(n) }
                }
            } header: {
                Text("HIIT")
            } footer: {
                Text("Each round is as many balls as fit in the work time (\(model.settings.ballsPerRound) at \(Words.seconds(model.settings.interval))). In the last three seconds of a rest, every pod flashes white.")
            }

            Section {
                Toggle("Lock sound", isOn: $model.settings.lockSound)
                Toggle("HIIT and game sounds", isOn: $model.settings.hiitSounds)
            } header: {
                Text("Feedback")
            } footer: {
                Text("HIIT's rounds and rests; a game's new levels and lost lives.")
            }

            Section {
                Button { model.sheet = .pods } label: {
                    row("Pods", model.readySpots.isEmpty ? "None ready" : "\(model.readySpots.count) ready")
                }
                Button { model.sheet = .camera } label: {
                    row("Camera", model.tableMarked ? "Table marked" : "Not set")
                }
                Menu {
                    Button("Measure my stance") {
                        model.tab = .drill
                        model.startSet(measuring: true)
                    }
                    Button("Use the standard stance") { model.resetStance() }
                } label: {
                    row("Stance", model.settings.stances == .standard ? "Standard" : "Measured")
                }
                Toggle("Demo player", isOn: Binding(get: { model.demoPlayer }, set: { model.setDemo($0) }))
            } header: {
                Text("Setup")
            } footer: {
                Text("The demo player moves on screen instead of you: no camera needed.")
            }

            Section {
                Toggle("Let another device follow", isOn: Binding(get: { model.allowFollowers }, set: { model.setAllowFollowers($0) }))
                if !model.host.followers.isEmpty {
                    LabeledContent("Following now", value: model.host.followers.joined(separator: ", "))
                }
                Button(model.following ? "Following \(model.follower.device)" : "Follow another device") { model.sheet = .follow }
            } header: {
                Text("Remote")
            } footer: {
                Text("Your iPad or another iPhone with Crux sees this device's sets live, with its camera, and starts, pauses and stops them.")
            }

            Section("Appearance") {
                Picker("Appearance", selection: Binding(get: { model.appearance }, set: { model.setAppearance($0) })) {
                    ForEach(Appearance.allCases) { a in Text(a.title).tag(a) }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
            }

            Section {
                VStack(spacing: 6) {
                    Wordmark(size: 15).foregroundStyle(.secondary)
                    Text("Version \(version)").font(.footnote).foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity)
                .listRowBackground(Color.clear)
            } footer: {
                Text("BlazePod is a trademark of its owner. Crux is a personal project, not made or endorsed by BlazePod.")
                    .frame(maxWidth: .infinity, alignment: .center)
                    .multilineTextAlignment(.center)
            }
        }
        .readableWidth()
        .navigationTitle("Settings")
    }

    private func row(_ title: String, _ value: String) -> some View {
        // Explicit colours: in a form, a button's label would take the tint.
        HStack {
            Text(title).foregroundStyle(Color(uiColor: .label))
            Spacer()
            Text(value).foregroundStyle(Color(uiColor: .secondaryLabel))
            Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(Color(uiColor: .tertiaryLabel))
        }
    }

    private var version: String {
        let v = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0"
        let b = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "1"
        return "\(v) (\(b))"
    }
}

/// The sets played, newest first; share them as a spreadsheet.
struct ActivityView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        Group {
            if model.sessions.isEmpty {
                ContentUnavailableView("No sets yet", systemImage: "list.bullet", description: Text("Sets you play show up here."))
            } else {
                List {
                    ForEach(model.sessions) { s in
                        NavigationLink {
                            SessionDetail(record: s)
                        } label: {
                            SessionRow(record: s)
                        }
                    }
                    .onDelete { offsets in
                        model.deleteSessions(Set(offsets.map { model.sessions[$0].id }))
                    }
                }
            }
        }
        .readableWidth()
        .navigationTitle("Activity")
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                if !model.sessions.isEmpty {
                    ShareLink(item: SessionRecord.csv(model.sessions), preview: SharePreview("Crux sets")) {
                        Image(systemName: "square.and.arrow.up")
                    }
                    .accessibilityLabel("Share as a spreadsheet")
                }
            }
        }
    }
}

/// A set in Activity: when, what, and its score (or its good rate, for sets saved before the score).
struct SessionRow: View {
    let record: SessionRecord

    var body: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                Text(record.date, format: .dateTime.weekday(.abbreviated).day().month().hour().minute())
                    .font(.headline)
                Text(details).font(.subheadline).foregroundStyle(.secondary)
            }
            Spacer(minLength: 8)
            if let best = record.game.flatMap({ GameState.standings($0.turns).first }) {
                // A game: the best turn's points, and whose.
                VStack(alignment: .trailing, spacing: 0) {
                    Text(Words.number(best.turn.points)).font(.title2.weight(.semibold)).monospacedDigit()
                    Text(best.turn.player).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                }
            } else if record.tracked, let score = record.stats.score {
                VStack(alignment: .trailing, spacing: 0) {
                    Text(Words.points(score)).font(.title2.weight(.semibold))
                    Text("Score").font(.caption).foregroundStyle(.secondary)
                }
            } else if record.tracked, let rate = record.stats.goodRate {
                Text(Words.percent(rate)).font(.headline).foregroundStyle(Theme.good).monospacedDigit()
            }
        }
        .padding(.vertical, 2)
        .accessibilityElement(children: .combine)
    }

    private var details: String {
        var parts: [String]
        if let g = record.game {
            return ["Game", Words.plural(g.turns.count, "player"), record.layout.title, Words.clock(record.duration)].joined(separator: " · ")
        }
        if let h = record.hiit {
            parts = ["HIIT", "\(h.rounds.count) × \(h.perRound) balls", record.layout.title, Words.clock(record.duration)]
        } else {
            parts = [record.layout.title, Words.plural(record.balls, "ball"), Words.clock(record.duration)]
        }
        if !record.tracked {
            parts.append("lights only")
        } else if record.stats.score != nil, let rate = record.stats.goodRate {
            parts.append(Words.percent(rate) + " good")
        }
        return parts.joined(separator: " · ")
    }
}

struct SessionDetail: View {
    let record: SessionRecord
    @Environment(AppModel.self) private var model

    var body: some View {
        List {
            if let g = record.game {
                Section("Results") {
                    StandingsRows(turns: g.turns, ranks: ranks(g))
                        .padding(.vertical, 4)
                }
            } else if record.tracked, let score = record.stats.score, let b = record.stats.breakdown {
                Section {
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text(Words.points(score)).font(.system(size: 48, weight: .semibold))
                        Text("Score").foregroundStyle(.secondary)
                        Spacer(minLength: 8)
                        if let rate = record.stats.goodRate {
                            Text(Words.percent(rate) + " good").foregroundStyle(.secondary)
                        }
                    }
                    .accessibilityElement(children: .combine)
                    ForEach(BallScore.Part.allCases, id: \.self) { part in
                        MeterRow(title: part.title, value: b[part], max: part.max, figure: "\(Words.points(b[part])) of \(Int(part.max))")
                            .padding(.vertical, 2)
                    }
                    let placed = (record.log ?? []).compactMap { ball in ball.offset.map { TargetMark(offset: $0, good: ball.misses.isEmpty) } }
                    if !placed.isEmpty {
                        let mean = placed.reduce(Vec2.zero) { $0 + $1.offset } / Double(placed.count)
                        VStack(spacing: 6) {
                            StanceTarget(offset: mean, tolerance: model.settings.tolerance, marks: placed, fades: false,
                                         label: "Where you stood for each ball: on average \(Words.offset(mean)) from the hitting spot")
                                .frame(width: 240, height: 240)
                            Text("Where you stood. On average: " + Words.offset(mean).lowercased())
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                                .multilineTextAlignment(.center)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 4)
                    }
                    if let d = record.averageDistance {
                        LabeledContent("From the spot", value: Words.centimetres(d))
                    }
                }
            }
            Section {
                if let h = record.hiit {
                    LabeledContent("Mode", value: "HIIT · \(Int(h.work)) s work, \(Int(h.rest)) s rest")
                }
                if record.game != nil {
                    LabeledContent("Mode", value: "Game")
                }
                LabeledContent("Layout", value: record.layout.title)
                LabeledContent("Ball every", value: Words.seconds(record.interval))
                LabeledContent("Balls", value: "\(record.balls)")
                LabeledContent("Time", value: Words.clock(record.duration))
            }
            if let h = record.hiit, !h.rounds.isEmpty {
                Section("Rounds") {
                    ForEach(Array(h.rounds.enumerated()), id: \.offset) { i, r in
                        HStack(spacing: 12) {
                            Text("Round \(i + 1)").frame(width: 84, alignment: .leading)
                            ProgressView(value: r.goodRate ?? Double(r.balls) / Double(max(1, h.perRound)))
                                .tint(Theme.good)
                            Text(r.goodRate.map { "\(r.good) of \(r.reps) · \(Words.percent($0))" } ?? Words.plural(r.balls, "ball"))
                                .foregroundStyle(.secondary)
                                .monospacedDigit()
                        }
                        .accessibilityElement(children: .combine)
                    }
                }
            }
            if record.tracked {
                Section("Judged") {
                    LabeledContent("Good", value: "\(record.stats.good) of \(record.stats.reps)")
                    if let rate = record.stats.goodRate { LabeledContent("Good rate", value: Words.percent(rate)) }
                    if let lock = record.stats.averageLock { LabeledContent("Time to lock", value: Words.seconds(lock)) }
                }
                let misses = Miss.allCases.filter { record.stats.count($0) > 0 }
                if !misses.isEmpty {
                    Section("Misses") {
                        ForEach(misses, id: \.self) { m in
                            LabeledContent(m.title, value: "\(record.stats.count(m))")
                        }
                    }
                }
            }
            if let log = record.log, !log.isEmpty {
                if let g = record.game {
                    // A game: each turn's balls under its player.
                    ForEach(Array(turnBalls(g, log).enumerated()), id: \.offset) { _, part in
                        Section("\(part.turn.player) · \(Words.number(part.turn.points)) points") {
                            ForEach(Array(part.balls.enumerated()), id: \.offset) { i, ball in
                                BallRow(number: i + 1, ball: ball)
                            }
                        }
                    }
                } else {
                    Section("Balls") {
                        ForEach(Array(log.enumerated()), id: \.offset) { i, ball in
                            BallRow(number: i + 1, ball: ball)
                        }
                    }
                }
            }
        }
        .readableWidth()
        .navigationTitle(Text(record.date, format: .dateTime.day().month().hour().minute()))
        .navigationBarTitleDisplayMode(.inline)
    }

    /// The places this game's turns hold in the high scores now.
    private func ranks(_ g: GameRecord) -> [Int?] {
        let top = model.highScores
        return g.turns.indices.map { i in
            let id = "\(record.id.uuidString)-\(i)"
            return top.firstIndex { $0.id == id }.map { $0 + 1 }
        }
    }

    /// A game's balls, turn by turn.
    private struct TurnBalls {
        let turn: GameTurn
        let balls: [BallRecord]
    }

    private func turnBalls(_ g: GameRecord, _ log: [BallRecord]) -> [TurnBalls] {
        var start = 0
        var parts: [TurnBalls] = []
        for t in g.turns {
            let end = min(log.count, start + max(0, t.balls))
            parts.append(TurnBalls(turn: t, balls: start < end ? Array(log[start ..< end]) : []))
            start = end
        }
        return parts
    }
}

/// One ball of a set: its number, where it went, how it went, and its points.
struct BallRow: View {
    let number: Int
    let ball: BallRecord

    var body: some View {
        HStack(spacing: 12) {
            Text("\(number)").font(.subheadline).foregroundStyle(.secondary).monospacedDigit().frame(minWidth: 24, alignment: .leading)
            VStack(alignment: .leading, spacing: 2) {
                Text(ball.place)
                Text(words).font(.subheadline).foregroundStyle(ball.misses.isEmpty ? Color.secondary : Theme.bad)
            }
            Spacer(minLength: 8)
            Text(Words.points(ball.score.total)).font(.headline).monospacedDigit()
        }
        .accessibilityElement(children: .combine)
    }

    private var words: String {
        (ball.misses.isEmpty ? ball.strokeName : ball.misses.map(\.title).joined(separator: " · "))
            + (ball.distance.map { " · " + Words.centimetres($0) } ?? "")
    }
}
