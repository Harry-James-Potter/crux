import CruxKit
import SwiftUI

/// A game's lives: a heart for each, full for those left.
struct Lives: View {
    let left: Int
    var size: CGFloat = 15

    var body: some View {
        HStack(spacing: size * 0.25) {
            ForEach(0..<GameRules.lives, id: \.self) { i in
                Image(systemName: i < left ? "heart.fill" : "heart")
                    .font(.system(size: size, weight: .semibold))
                    .foregroundStyle(i < left ? Theme.bad : Color.secondary.opacity(0.5))
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Lives.words(left))
    }

    static func words(_ left: Int) -> String { left == 1 ? "1 life left" : "\(left) lives left" }
}

/// A turn's place in the high scores: the high score itself, or how good among the best.
struct HighScoreBadge: View {
    let rank: Int
    var large = false

    var body: some View {
        Text(rank == 1 ? "High score" : "\(Words.place(rank)) best")
            .font((large ? Font.subheadline : Font.caption).weight(.semibold))
            .foregroundStyle(.white)
            .padding(.horizontal, large ? 10 : 8)
            .padding(.vertical, large ? 4 : 3)
            .background(rank == 1 ? Theme.accentFill : Color.secondary, in: Capsule())
            .lineLimit(1)
            .fixedSize()
    }
}

/// A game's results, best first: the place, the name, the level and best run, a place in the high scores, the points.
struct StandingsRows: View {
    let turns: [GameTurn]
    /// Each turn's place in the high scores, in the order played (nil when it isn't in the table).
    var ranks: [Int?] = []
    var large = false

    var body: some View {
        VStack(spacing: large ? 12 : 8) {
            ForEach(GameState.standings(turns), id: \.index) { s in
                HStack(spacing: 12) {
                    Text(Words.place(s.place))
                        .font((large ? Font.title3 : Font.subheadline).weight(.semibold))
                        .foregroundStyle(s.place == 1 ? Theme.accent : Color.secondary)
                        .frame(minWidth: large ? 46 : 36, alignment: .leading)
                    VStack(alignment: .leading, spacing: 2) {
                        // The name, with its place in the high scores beside it, so the line below has the width.
                        HStack(spacing: 8) {
                            Text(s.turn.player).font(large ? Font.title3.weight(.semibold) : Font.headline).lineLimit(1)
                            if let rank = ranks.indices.contains(s.index) ? ranks[s.index] : nil {
                                HighScoreBadge(rank: rank, large: large)
                            }
                        }
                        Text(StandingsRows.detail(s.turn)).font(large ? Font.subheadline : Font.footnote).foregroundStyle(.secondary).lineLimit(1)
                    }
                    Spacer(minLength: 8)
                    Text(Words.number(s.turn.points))
                        .font((large ? Font.title2 : Font.title3).weight(.bold))
                        .monospacedDigit()
                        .lineLimit(1)
                }
                .accessibilityElement(children: .combine)
            }
        }
    }

    /// The level reached and the best run.
    static func detail(_ t: GameTurn) -> String { "Level \(t.level) · \(t.bestCombo) in a row" }
}

/// A game's players in turn order, beside the table: the points of those who played, the one playing with the turn's
/// points so far, the next one between turns, and those to come.
struct PlayersCard: View {
    let game: GameState
    let changing: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            CardTitle("Players", detail: "Turn \(min(game.player + 1, game.players.count)) of \(game.players.count)")
            ForEach(Array(game.players.enumerated()), id: \.offset) { i, name in
                HStack(spacing: 12) {
                    Circle()
                        .fill(i == game.player ? Theme.accent : (i < game.turns.count ? Theme.good : Color.secondary.opacity(0.35)))
                        .frame(width: 10, height: 10)
                    Text(name).font(.title3.weight(i == game.player ? .semibold : .regular)).lineLimit(1)
                    Spacer(minLength: 8)
                    if i < game.turns.count {
                        Text(Words.number(game.turns[i].points)).font(.title3.weight(.semibold)).monospacedDigit()
                    } else if i == game.player {
                        Text(changing ? "Next" : Words.number(game.points))
                            .font(.title3.weight(.semibold))
                            .monospacedDigit()
                            .foregroundStyle(Theme.accent)
                    } else {
                        Text("To play").font(.title3).foregroundStyle(.secondary)
                    }
                }
                .accessibilityElement(children: .combine)
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .floorCard()
    }
}

/// A game's players: names, racket hands, the turn order; up to six.
struct PlayersSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        @Bindable var model = model
        let count = model.settings.players.count
        NavigationStack {
            List {
                Section {
                    ForEach($model.settings.players) { $player in
                        HStack(spacing: 12) {
                            TextField("Name", text: $player.name)
                                .textInputAutocapitalization(.words)
                                .submitLabel(.done)
                                .accessibilityLabel("Name")
                            Picker("Racket hand", selection: $player.rightHanded) {
                                Text("Right").tag(true)
                                Text("Left").tag(false)
                            }
                            .pickerStyle(.segmented)
                            .labelsHidden()
                            .fixedSize()
                        }
                        .deleteDisabled(count <= 1)
                    }
                    .onDelete { offsets in
                        guard model.settings.players.count - offsets.count >= 1 else { return }
                        model.settings.players.remove(atOffsets: offsets)
                    }
                    .onMove { from, to in model.settings.players.move(fromOffsets: from, toOffset: to) }
                    if count < GameRules.maxPlayers {
                        Button("Add player", systemImage: "plus") {
                            model.settings.players.append(GamePlayer(name: "Player \(count + 1)"))
                        }
                        .accessibilityIdentifier("addPlayer")
                    }
                } footer: {
                    Text("Players take turns in this order, one set each, with 3 lives. Up to \(GameRules.maxPlayers).")
                }
            }
            .navigationTitle("Players")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) { EditButton() }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
    }
}

/// The best turns of every game: the place, the name, the points, the level and best run, and when.
struct HighScoresSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let scores = model.highScores
        NavigationStack {
            Group {
                if scores.isEmpty {
                    ContentUnavailableView("No high scores yet", systemImage: "trophy",
                                           description: Text("The best turns of your games show up here."))
                } else {
                    List {
                        ForEach(Array(scores.enumerated()), id: \.element.id) { i, h in
                            HStack(spacing: 12) {
                                Text("\(i + 1)")
                                    .font(.title3.weight(.bold))
                                    .monospacedDigit()
                                    .foregroundStyle(i == 0 ? Theme.accent : Color.secondary)
                                    .frame(minWidth: 28, alignment: .leading)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(h.name).font(.headline).lineLimit(1)
                                    Text("Level \(h.level) · \(h.bestCombo) in a row · " + h.date.formatted(.dateTime.day().month()))
                                        .font(.subheadline)
                                        .foregroundStyle(.secondary)
                                        .lineLimit(1)
                                }
                                Spacer(minLength: 8)
                                Text(Words.number(h.points)).font(.title3.weight(.bold)).monospacedDigit()
                            }
                            .accessibilityElement(children: .combine)
                        }
                    }
                }
            }
            .readableWidth()
            .navigationTitle("High scores")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
    }
}
