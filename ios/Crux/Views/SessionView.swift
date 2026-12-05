import CruxKit
import SwiftUI
import UIKit

/// A set, full screen: the ball in play, the table with the pods and you, the counts, Pause and Stop. On an iPad, big
/// enough to read from the table: beside the table, the score, where you stand against the hitting spot, the camera
/// when following, and the last balls with their points (in landscape, the spot and the camera get a column of their
/// own).
struct SessionView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.horizontalSizeClass) private var sizeClass
    @State private var ending = false
    @ScaledMetric(relativeTo: .largeTitle) private var heroSize: CGFloat = 76
    @ScaledMetric(relativeTo: .largeTitle) private var placeSize: CGFloat = 40
    @ScaledMetric(relativeTo: .body) private var rowHeight: CGFloat = 50
    @ScaledMetric(relativeTo: .largeTitle) private var scoreSize: CGFloat = 46

    var body: some View {
        let m = model.shownLive
        let st = model.shownStatus
        Group {
            if sizeClass == .regular {
                wide(m, st)
            } else {
                narrow(m, st)
            }
        }
        .background(Theme.floor.ignoresSafeArea())
        .onAppear { UIApplication.shared.isIdleTimerDisabled = true }
        .onDisappear { UIApplication.shared.isIdleTimerDisabled = false }
        .alert(m.game == nil ? "End this set?" : "End this game?", isPresented: $ending) {
            Button(m.game == nil ? "End set" : "End game", role: .destructive) { model.endSet() }
            Button("Keep playing", role: .cancel) {}
        } message: {
            Text(m.game == nil ? "The balls you played are saved." : "The turns played are saved.")
        }
    }

    // MARK: Layouts

    private func narrow(_ m: LiveSet, _ st: SetStatus) -> some View {
        VStack(spacing: 12) {
            topBar(m, st)
            header(m, large: false)
            table(m, st)
                .overlay(alignment: .topTrailing) {
                    // Following another device: what its camera sees.
                    if let picture {
                        RemotePictureView(picture: picture)
                            .frame(width: 88)
                            .padding(.top, 4)
                    }
                }
            if m.tracking { legend(large: false) }
            counts(m)
            buttons(m)
            tapHint(m, st)
        }
        .padding(.horizontal, 16)
        .padding(.bottom, 8)
    }

    private func wide(_ m: LiveSet, _ st: SetStatus) -> some View {
        VStack(spacing: 16) {
            topBar(m, st)
            GeometryReader { geo in
                if geo.size.width > geo.size.height * 1.15 {
                    let middle = min(340, geo.size.width * 0.26)
                    HStack(alignment: .top, spacing: 20) {
                        tableColumn(m, st)
                        if standing(m) || picture != nil {
                            VStack(spacing: 14) {
                                if standing(m) { standCard(m, picture: false, width: middle) }
                                if let picture {
                                    RemotePictureView(picture: picture)
                                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                                }
                                Spacer(minLength: 0)
                            }
                            .frame(width: middle)
                        }
                        let side = min(420, geo.size.width * 0.31)
                        panel(m, st, stand: false, width: side)
                            .frame(width: side)
                    }
                } else {
                    let width = min(460, max(340, geo.size.width * 0.4))
                    HStack(alignment: .top, spacing: 24) {
                        tableColumn(m, st)
                        panel(m, st, stand: true, width: width)
                            .frame(width: width)
                    }
                }
            }
        }
        .padding(.horizontal, 24)
        .padding(.bottom, 12)
    }

    private func tableColumn(_ m: LiveSet, _ st: SetStatus) -> some View {
        VStack(spacing: 14) {
            header(m, large: true)
            table(m, st)
            if m.tracking { legend(large: true) }
        }
    }

    /// Beside the table: the score, where you stand (and the camera), the last balls, the buttons.
    private func panel(_ m: LiveSet, _ st: SetStatus, stand: Bool, width: CGFloat) -> some View {
        VStack(spacing: 14) {
            if let g = m.game {
                if m.phase == .finished {
                    resultsCard(m, g)
                } else {
                    gameCard(m, g)
                    if g.players.count > 1 { PlayersCard(game: g, changing: m.changing == true) }
                }
            } else {
                scoreCard(m)
            }
            if stand {
                if standing(m) {
                    standCard(m, picture: true, width: width)
                } else if let picture {
                    RemotePictureView(picture: picture)
                        .frame(height: 240)
                        .frame(maxWidth: .infinity)
                }
            }
            if standing(m), let balls = m.recentBalls {
                // As many of the last balls as fit, newest first.
                GeometryReader { geo in
                    ballsCard(Array(balls.suffix(max(1, Int((geo.size.height - 56) / rowHeight))).reversed()))
                }
            } else {
                Spacer(minLength: 0)
            }
            buttons(m)
            tapHint(m, st)
        }
    }

    /// Judging, not measuring: the hitting spot and the points matter.
    private func standing(_ m: LiveSet) -> Bool { m.tracking && !m.measuring }

    private var picture: RemotePicture? { model.following ? model.follower.picture : nil }

    // MARK: Parts

    private func table(_ m: LiveSet, _ st: SetStatus) -> some View {
        TableView(scene: scene(m, st), label: tableLabel(m))
            .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func tapHint(_ m: LiveSet, _ st: SetStatus) -> some View {
        Text((m.isRunning || m.phase == .rest || m.phase == .changeover) && !st.ready.isEmpty ? "Tap any pod to pause." : " ")
            .font(.footnote)
            .foregroundStyle(.secondary)
    }

    private func topBar(_ m: LiveSet, _ st: SetStatus) -> some View {
        HStack(spacing: 8) {
            Chip(text: st.pods, color: st.ready.isEmpty ? .secondary : Theme.good)
            if st.demo {
                Chip(text: "Demo", color: Theme.accent)
            } else if m.tracking {
                Chip(text: st.seesYou ? "Tracking" : "Not seen", color: st.seesYou ? Theme.good : .orange)
            }
            if m.tracking, m.swingSeen == true {
                // Each swing the camera sees, for a moment: you can tell yours are seen.
                Chip(text: "Swing", color: Theme.accent)
                    .transition(.opacity)
            }
            Spacer()
            Button {
                if m.isActive { ending = true } else { model.closeSession() }
            } label: {
                Image(systemName: "xmark")
                    .font(.body.weight(.semibold))
                    .frame(width: 40, height: 40)
                    .glassCapsule()
            }
            .buttonStyle(.plain)
            .accessibilityLabel(m.isActive ? (m.game == nil ? "End set" : "End game") : "Close")
        }
        .padding(.top, 8)
    }

    private func titleFont(_ large: Bool) -> Font { large ? .system(size: placeSize, weight: .bold) : .title.bold() }
    private func bigFont(_ large: Bool) -> Font { large ? .system(size: heroSize, weight: .bold) : .largeTitle.bold() }
    private func lineFont(_ large: Bool) -> Font { large ? .title2 : .body }
    private func smallFont(_ large: Bool) -> Font { large ? .title3.weight(.semibold) : .subheadline.weight(.semibold) }

    private func header(_ m: LiveSet, large: Bool) -> some View {
        HStack(alignment: .top, spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                switch m.phase {
                case let .countdown(left):
                    Text("\(Int(left.rounded(.up)))").font(bigFont(large)).monospacedDigit()
                    Text(readyLine(m))
                        .font(lineFont(large))
                        .foregroundStyle(.secondary)
                case .running:
                    if let b = m.ball {
                        if m.hiit { roundLine(m, large: large) }
                        if let g = m.game { gameLine(g, large: large) }
                        Text(b.shot.place).font(titleFont(large)).lineLimit(1).minimumScaleFactor(0.7)
                        subtitle(m, b, large: large)
                    } else {
                        Text(" ").font(titleFont(large))
                    }
                case .rest:
                    restHeader(m, paused: false, large: large)
                case .changeover:
                    changeHeader(m, paused: false, large: large)
                case .paused:
                    if m.resting {
                        restHeader(m, paused: true, large: large)
                    } else if m.changing == true {
                        changeHeader(m, paused: true, large: large)
                    } else {
                        Text("Paused").font(titleFont(large))
                        Text("Tap a pod or Resume.").font(lineFont(large)).foregroundStyle(.secondary)
                    }
                case .finished:
                    if let g = m.game {
                        Text("Game over").font(titleFont(large))
                        Text(Words.gameResult(g.turns)).font(lineFont(large)).foregroundStyle(.secondary).lineLimit(2)
                    } else {
                        Text(m.measuring ? "Stance measured" : (m.hiit ? "HIIT done" : "Set done")).font(titleFont(large))
                        Text(summary(m)).font(lineFont(large)).foregroundStyle(.secondary)
                    }
                case .idle:
                    Text(" ").font(titleFont(large))
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if large {
                // The iPad: the ball's points, once it's judged (the score is in the panel beside the table).
                if m.isRunning, let s = m.ballScore {
                    VStack(alignment: .trailing, spacing: 0) {
                        // A game: the ball's points times the run.
                        Text(m.game?.lastPoints.map { gain($0) } ?? Words.points(s.total))
                            .font(titleFont(large))
                            .monospacedDigit()
                            .foregroundStyle(m.ball?.judgement?.good == true ? Theme.good : Theme.bad)
                        Text("points").font(.title3).foregroundStyle(.secondary)
                    }
                }
            } else if let g = m.game {
                // The iPhone, a game: the turn's points, big, with the run's multiplier.
                if m.phase != .finished, m.changing != true {
                    VStack(alignment: .trailing, spacing: 0) {
                        Text(g.warming ? "\(g.warmUpLeft)" : Words.number(g.points))
                            .font(.system(size: scoreSize, weight: .bold))
                            .monospacedDigit()
                            .foregroundStyle(g.warming ? Theme.accent : Color.primary)
                            .lineLimit(1)
                        Text(g.warming ? "Warm-up left" : (g.multiplier > 1 ? "Points · ×\(g.multiplier)" : "Points"))
                            .font(.footnote.weight(g.multiplier > 1 ? .semibold : .regular))
                            .foregroundStyle(g.multiplier > 1 ? Theme.accent : Color.secondary)
                            .lineLimit(1)
                    }
                    .fixedSize()
                }
            } else if standing(m) {
                // The iPhone: the score, big, with your best to beat.
                let v = versusBest(m)
                VStack(alignment: .trailing, spacing: 0) {
                    Text(m.stats.score.map(Words.points) ?? "–")
                        .font(.system(size: scoreSize, weight: .bold))
                        .monospacedDigit()
                        .foregroundStyle(m.stats.score == nil ? Color.secondary : Color.primary)
                        .lineLimit(1)
                    Text(v.map { $0.newBest ? "New best" : "Score · best \(Words.points($0.best))" } ?? "Score")
                        .font(.footnote.weight(v?.ahead == true ? .semibold : .regular))
                        .foregroundStyle(v?.ahead == true ? Theme.good : Color.secondary)
                        .lineLimit(1)
                }
                .fixedSize()
            }
        }
        .accessibilityElement(children: .combine)
    }

    /// Your best score before this set, whether this one is ahead of it (from 10 balls), and a new best once it ends
    /// ahead. Nil without a best.
    private func versusBest(_ m: LiveSet) -> (best: Double, ahead: Bool, newBest: Bool)? {
        guard let best = m.best else { return nil }
        let ahead = m.stats.scored >= 10 && (m.stats.score ?? 0) > best
        return (best, ahead, ahead && m.phase == .finished)
    }

    /// A game: whose turn, and the warm-up, or the level and the lives left.
    private func gameLine(_ g: GameState, large: Bool) -> some View {
        HStack(spacing: 8) {
            Text(g.warming ? "\(g.name) · Warm-up" : "\(g.name) · Level \(g.level)").lineLimit(1)
            if !g.warming { Lives(left: g.lives, size: large ? 18 : 13) }
        }
        .font(smallFont(large))
        .foregroundStyle(Theme.accent)
    }

    /// A game, between two turns: the turn just played, the seconds left, and who's next.
    @ViewBuilder
    private func changeHeader(_ m: LiveSet, paused: Bool, large: Bool) -> some View {
        let g = m.game
        Text(turnOverLine(g, paused: paused))
            .font(smallFont(large))
            .foregroundStyle(Theme.accent)
            .lineLimit(1)
            .minimumScaleFactor(0.7)
        Text("\(Int((g?.changeLeft ?? 0).rounded(.up)))").font(bigFont(large)).monospacedDigit()
        Text("Next: \(g?.name ?? "")").font(lineFont(large)).foregroundStyle(.secondary).lineLimit(1)
    }

    /// A ball's points in a game: "+172", or "0" for a miss.
    private func gain(_ n: Int) -> String { n > 0 ? "+" + Words.number(n) : "0" }

    /// The countdown's line: HIIT's rounds, a game's first player.
    private func readyLine(_ m: LiveSet) -> String {
        if m.hiit { return "Get ready · \(Words.plural(m.roundsPlanned, "round")) of \(m.ballsPerRound) balls" }
        guard let g = m.game else { return "Get ready" }
        let who = g.players.count > 1 ? "Get ready, \(g.name)" : "Get ready"
        return g.warming ? who + " · \(Words.plural(g.warmUp, "ball")) of warm-up" : who
    }

    /// A game between two turns: "Turn over · Player 1 · 1,240".
    private func turnOverLine(_ g: GameState?, paused: Bool) -> String {
        var line = paused ? "Turn over · paused" : "Turn over"
        if let last = g?.turns.last { line += " · \(last.player) · \(Words.number(last.points))" }
        return line
    }

    /// HIIT: the round, and the work left in it.
    private func roundLine(_ m: LiveSet, large: Bool) -> some View {
        Text("Round \(m.round) of \(m.roundsPlanned)" + (m.workLeft.map { " · \(Int($0.rounded(.up))) s left" } ?? ""))
            .font(smallFont(large))
            .foregroundStyle(Theme.accent)
            .monospacedDigit()
    }

    /// HIIT, between two rounds: the seconds left, and the round that comes next.
    @ViewBuilder
    private func restHeader(_ m: LiveSet, paused: Bool, large: Bool) -> some View {
        Text(paused ? "Rest · paused" : "Rest").font(smallFont(large)).foregroundStyle(Theme.accent)
        Text(Words.clock(m.restLeft.rounded(.up))).font(bigFont(large)).monospacedDigit()
        Text("Round \(m.round + 1) of \(m.roundsPlanned) next").font(lineFont(large)).foregroundStyle(.secondary)
    }

    @ViewBuilder
    private func subtitle(_ m: LiveSet, _ b: Ball, large: Bool) -> some View {
        if let j = b.judgement {
            if m.measuring {
                Text(b.shot.strokeName + " · noted").font(lineFont(large)).foregroundStyle(.secondary)
            } else {
                // The result, and how far from the hitting spot you stood.
                Text((j.good ? "Good" : j.misses.map(\.title).joined(separator: " · ")) + (j.distance.map { " · " + Words.centimetres($0) } ?? ""))
                    .font(lineFont(large))
                    .foregroundStyle(j.good ? Theme.good : Theme.bad)
                    .fontWeight(.semibold)
            }
        } else {
            Text(b.shot.strokeName + (m.tracking ? " · " + move(m, b) : "")).font(lineFont(large)).foregroundStyle(.secondary)
        }
    }

    /// Which way to go, and how far; in the hitting zone, what to do: swing, or hold it for the beat.
    private func move(_ m: LiveSet, _ b: Ball) -> String {
        guard let p = m.position else { return "not seen" }
        if Judge.inZone(shot: b.shot, position: p, tolerance: m.settings.tolerance, stances: m.settings.stances) {
            return m.settings.judgeAt == .swing ? "now swing" : "hold it"
        }
        let d = b.shot.ideal - p
        let way = abs(d.x) >= abs(d.y) ? (d.x > 0 ? "Move right" : "Move left") : (d.y > 0 ? "Move back" : "Move in")
        return way + " · " + Words.centimetres(d.length)
    }

    private func legend(large: Bool) -> some View {
        HStack(spacing: 16) {
            legendItem("Ball", Theme.color(.target))
            legendItem("You", Theme.color(.tracker))
            HStack(spacing: 6) {
                Circle().strokeBorder(style: StrokeStyle(lineWidth: 1.5, dash: [2, 2])).frame(width: 10, height: 10)
                Text("Hit from")
            }
        }
        .font(large ? Font.subheadline : Font.footnote)
        .foregroundStyle(.secondary)
        .accessibilityHidden(true)
    }

    private func legendItem(_ text: String, _ color: Color) -> some View {
        HStack(spacing: 6) {
            Circle().fill(color).overlay(Circle().strokeBorder(Theme.youRing, lineWidth: 1)).frame(width: 10, height: 10)
            Text(text)
        }
    }

    // MARK: Counts

    /// The iPhone's counts under the table.
    private func counts(_ m: LiveSet) -> some View {
        VStack(spacing: 12) {
            if let g = m.game {
                gameCounts(m, g)
            } else {
                setCounts(m)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 14)
        .floorCard()
    }

    /// A game's counts: the last ball's points, the run, the level, the lives, and what this turn plays for; between
    /// turns and at the end, the results.
    @ViewBuilder
    private func gameCounts(_ m: LiveSet, _ g: GameState) -> some View {
        if m.phase == .finished || m.changing == true {
            VStack(alignment: .leading, spacing: 10) {
                CardTitle(m.phase == .finished ? "Results" : "So far")
                StandingsRows(turns: g.turns, ranks: ranks(m, g))
            }
        } else {
            HStack(alignment: .top) {
                if g.warming {
                    // The warm-up: at the drill's speed, nothing counts yet.
                    count("\(g.warmUpLeft)", "Warm-up", color: Theme.accent)
                    count(Words.seconds(m.settings.interval), "Ball every")
                } else {
                    count(g.lastPoints.map { gain($0) } ?? "–", "Last ball", color: g.lastPoints.map { $0 > 0 ? Theme.good : Theme.bad } ?? .primary)
                    count("×\(g.multiplier)", "\(g.combo) in a row", color: g.multiplier > 1 ? Theme.accent : .primary)
                }
                count("\(g.level)", "Level")
                livesCount(g, large: false)
            }
            Divider()
            goalLine(m, g, large: false)
        }
    }

    private func livesCount(_ g: GameState, large: Bool) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Lives(left: g.lives, size: large ? 24 : 19)
                .padding(.vertical, large ? 8 : 7)
            Text("Lives").font(large ? Font.subheadline : Font.footnote).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    /// What the turn plays for: the best turn of the game, the high score, or a new high score.
    private func goalLine(_ m: LiveSet, _ g: GameState, large: Bool) -> some View {
        let goal = g.goal(table: m.tablePoints ?? [])
        return HStack(spacing: 8) {
            Image(systemName: goal == .best ? "trophy.fill" : "flag.checkered")
            Text(goal?.words ?? "Set the first high score").fontWeight(goal == .best ? .semibold : .regular)
            Spacer(minLength: 0)
            if g.players.count > 1, !large {
                Text("Turn \(g.player + 1) of \(g.players.count)")
            }
        }
        .font(large ? Font.title3 : Font.footnote)
        .foregroundStyle(goal == .best ? Theme.good : Color.secondary)
        .lineLimit(1)
        .accessibilityElement(children: .combine)
    }

    /// Where each turn of the game ranks in the high scores it started with.
    private func ranks(_ m: LiveSet, _ g: GameState) -> [Int?] { HighScores.ranks(g.turns, among: m.tablePoints ?? []) }

    /// A set's counts: the last ball, the good rate, reps, time; HIIT's rounds or the last ten balls.
    @ViewBuilder
    private func setCounts(_ m: LiveSet) -> some View {
        HStack(alignment: .top) {
            if standing(m) {
                // The score is at the top; here, the last ball's points.
                let last = m.recentBalls?.last
                count(last.map { Words.points($0.score.total) } ?? "–", "Last ball",
                      color: last.map { $0.misses.isEmpty ? Theme.good : Theme.bad } ?? .primary)
                count(m.stats.goodRate.map { Words.percent($0) } ?? "–", "Good", color: Theme.good)
                count("\(m.stats.reps)", "Reps")
            } else if m.tracking {
                count("\(m.stats.reps)", "Reps")
                count(m.stats.goodRate.map { Words.percent($0) } ?? "–", "Good", color: Theme.good)
            } else {
                count("\(m.balls)", "Balls")
            }
            count(Words.clock(m.clock), "Time")
        }
        if m.hiit {
            Divider()
            rounds(m, large: false)
        } else if m.tracking {
            Divider()
            lastTen(m)
        }
    }

    private func count(_ value: String, _ title: String, color: Color = .primary, large: Bool = false) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(value)
                .font(large ? Font.largeTitle.weight(.semibold) : Font.title.weight(.semibold))
                .monospacedDigit()
                .foregroundStyle(color)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
            Text(title).font(large ? Font.subheadline : Font.footnote).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    /// HIIT: each round's bar, and this round's good rate.
    private func rounds(_ m: LiveSet, large: Bool) -> some View {
        HStack(spacing: 7) {
            Text("Rounds").padding(.trailing, 4)
            HStack(alignment: .bottom, spacing: 3) {
                ForEach(0..<m.roundsPlanned, id: \.self) { i in
                    RoundBar(stats: i < m.rounds.count ? m.rounds[i] : nil,
                             now: i == m.round - 1 && m.phase != .finished && !m.resting,
                             tracked: m.tracking, perRound: m.ballsPerRound)
                }
            }
            .frame(height: 22, alignment: .bottom)
            Spacer(minLength: 0)
            if m.tracking, let rate = m.rounds.last?.goodRate {
                Text("This round " + Words.percent(rate))
            }
        }
        .font(large ? Font.subheadline : Font.footnote)
        .foregroundStyle(.secondary)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Round \(m.round) of \(m.roundsPlanned)")
    }

    /// The last ten balls: their points as bars (green good, red missed), and the miss that comes up most.
    private func lastTen(_ m: LiveSet) -> some View {
        HStack(spacing: 7) {
            Text("Last 10").padding(.trailing, 4)
            if let balls = m.recentBalls {
                HStack(alignment: .bottom, spacing: 3) {
                    ForEach(Array(balls.enumerated()), id: \.offset) { _, b in
                        PointsBar(points: b.score.total, good: b.misses.isEmpty)
                    }
                }
                .frame(height: 22, alignment: .bottom)
            } else {
                ForEach(Array(m.recent.enumerated()), id: \.offset) { _, j in
                    if j.good {
                        Circle().fill(Theme.good).frame(width: 9, height: 9)
                    } else {
                        Circle().strokeBorder(Theme.bad, lineWidth: 2).frame(width: 9, height: 9)
                    }
                }
            }
            Spacer(minLength: 0)
            if let top = m.stats.topMiss {
                Text(top.title).foregroundStyle(Theme.bad).fontWeight(.semibold)
            }
        }
        .font(.footnote)
        .foregroundStyle(.secondary)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(lastTenLabel(m))
    }

    private func lastTenLabel(_ m: LiveSet) -> String {
        var text = "Last ten: \(m.recent.filter(\.good).count) good"
        if let balls = m.recentBalls, !balls.isEmpty {
            text += ", \(Words.points(balls.map(\.score.total).reduce(0, +) / Double(balls.count))) points on average"
        }
        return text
    }

    /// The iPad's score, big: the set's score with the good rate, reps and time; HIIT's rounds.
    private func scoreCard(_ m: LiveSet) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                if standing(m) {
                    Text(m.stats.score.map(Words.points) ?? "–")
                        .font(.system(size: heroSize, weight: .semibold))
                        .foregroundStyle(m.stats.score == nil ? Color.secondary : Color.primary)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Score").font(.title3).foregroundStyle(.secondary)
                        // Your best to beat.
                        if let v = versusBest(m) {
                            Text(v.newBest ? "New best" : "Best \(Words.points(v.best))")
                                .font(.title3.weight(v.ahead ? .semibold : .regular))
                                .foregroundStyle(v.ahead ? Theme.good : Color.secondary)
                        }
                    }
                } else if m.tracking {
                    Text("\(m.stats.reps)").font(.system(size: heroSize, weight: .semibold))
                    Text("Reps").font(.title3).foregroundStyle(.secondary)
                } else {
                    Text("\(m.balls)").font(.system(size: heroSize, weight: .semibold))
                    Text(m.balls == 1 ? "Ball" : "Balls").font(.title3).foregroundStyle(.secondary)
                }
            }
            .accessibilityElement(children: .combine)
            HStack(alignment: .top) {
                if m.tracking {
                    count(m.stats.goodRate.map { Words.percent($0) } ?? "–", "Good", color: Theme.good, large: true)
                }
                if standing(m) {
                    count("\(m.stats.reps)", "Reps", large: true)
                }
                count(Words.clock(m.clock), "Time", large: true)
            }
            if m.hiit {
                Divider()
                rounds(m, large: true)
            }
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .floorCard()
    }

    /// The iPad, a game: whose turn, the turn's points with the run's multiplier, the last ball, the run, the level, the
    /// lives, and what the turn plays for.
    private func gameCard(_ m: LiveSet, _ g: GameState) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                Text(g.name).font(.title2.weight(.bold)).lineLimit(1)
                Spacer(minLength: 8)
                Text("Level \(g.level)").font(.title3.weight(.semibold)).foregroundStyle(Theme.accent)
            }
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Text(g.warming ? "\(g.warmUpLeft)" : Words.number(g.points))
                    .font(.system(size: heroSize, weight: .semibold))
                    .monospacedDigit()
                    .foregroundStyle(g.warming ? Theme.accent : Color.primary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.5)
                VStack(alignment: .leading, spacing: 2) {
                    if g.warming {
                        // The warm-up: at the drill's speed, nothing counts yet.
                        Text("Warm-up").font(.title3.weight(.semibold)).foregroundStyle(Theme.accent)
                        Text(g.warmUpLeft == 1 ? "ball left" : "balls left").font(.title3).foregroundStyle(.secondary)
                    } else {
                        Text("Points").font(.title3).foregroundStyle(.secondary)
                        if g.multiplier > 1 {
                            Text("×\(g.multiplier)").font(.title3.weight(.bold)).foregroundStyle(Theme.accent)
                        }
                    }
                }
            }
            .accessibilityElement(children: .combine)
            HStack(alignment: .top) {
                count(g.lastPoints.map { gain($0) } ?? "–", "Last ball", color: g.lastPoints.map { $0 > 0 ? Theme.good : Theme.bad } ?? .primary,
                      large: true)
                count("\(g.combo)", "In a row", color: g.multiplier > 1 ? Theme.accent : .primary, large: true)
                livesCount(g, large: true)
            }
            Divider()
            goalLine(m, g, large: true)
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .floorCard()
    }

    /// The iPad, a game over: the results, with the turns that made the high scores.
    private func resultsCard(_ m: LiveSet, _ g: GameState) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            CardTitle("Results")
            StandingsRows(turns: g.turns, ranks: ranks(m, g), large: true)
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .floorCard()
    }

    /// Where you stand against the ball's hitting spot, and how far, with where you stood for the last balls; the
    /// camera beside it when following (portrait). `width`: the card's.
    private func standCard(_ m: LiveSet, picture showPicture: Bool, width: CGFloat) -> some View {
        let offset: Vec2? = m.isRunning ? m.ball.flatMap { b in m.position.map { $0 - b.shot.ideal } } : nil
        let marks = (m.recentBalls ?? []).compactMap { b in b.offset.map { TargetMark(offset: $0, good: b.misses.isEmpty) } }
        let withPicture = showPicture && picture != nil
        let inner = max(120, width - 32)
        // The target and the picture (upright, 9:16) the same height, side by side.
        let side = withPicture ? min(280, (inner - 12) / 1.5625) : min(300, inner)
        return VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                Text("Where you stand").font(.headline)
                Spacer(minLength: 8)
                Text(offset.map { Words.centimetres($0.length) } ?? "–").font(.title.weight(.semibold)).monospacedDigit()
            }
            .accessibilityElement(children: .combine)
            HStack(alignment: .center, spacing: 12) {
                StanceTarget(offset: offset, tolerance: m.settings.tolerance, marks: marks, direction: m.ball?.shot.direction ?? Vec2(0, 1))
                    .frame(width: side, height: side)
                if withPicture, let picture {
                    RemotePictureView(picture: picture)
                        .frame(width: side * 0.5625, height: side)
                }
            }
            .frame(maxWidth: .infinity)
        }
        .padding(16)
        .floorCard()
    }

    /// The last balls, newest first: points, where, and how it went.
    private func ballsCard(_ balls: [BallRecord]) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("Last balls").font(.headline).padding(.bottom, 2)
            ForEach(Array(balls.enumerated()), id: \.offset) { _, b in
                HStack(spacing: 12) {
                    Text(Words.points(b.score.total))
                        .font(.title3.weight(.bold))
                        .monospacedDigit()
                        .foregroundStyle(b.misses.isEmpty ? Theme.good : Theme.bad)
                        .frame(width: 56, height: rowHeight - 12)
                        .background((b.misses.isEmpty ? Theme.good : Theme.bad).opacity(0.14),
                                    in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                    VStack(alignment: .leading, spacing: 1) {
                        Text(b.place).font(.headline).lineLimit(1)
                        Text(ballWords(b)).font(.subheadline).foregroundStyle(b.misses.isEmpty ? Color.secondary : Theme.bad).lineLimit(1)
                    }
                    Spacer(minLength: 0)
                }
                .frame(height: rowHeight)
                .accessibilityElement(children: .combine)
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .floorCard()
    }

    private func ballWords(_ b: BallRecord) -> String {
        (b.misses.isEmpty ? b.strokeName : b.misses.map(\.title).joined(separator: " · "))
            + (b.distance.map { " · " + Words.centimetres($0) } ?? "")
    }

    // MARK: Buttons

    @ViewBuilder
    private func buttons(_ m: LiveSet) -> some View {
        switch m.phase {
        case .running, .rest, .changeover:
            HStack(spacing: 10) {
                Button("Pause") { model.pauseSet() }.buttonStyle(ProminentButtonStyle())
                Button("Stop") { ending = true }.buttonStyle(GlassButtonStyle())
            }
        case .paused:
            HStack(spacing: 10) {
                Button("Resume") { model.resumeSet() }.buttonStyle(ProminentButtonStyle())
                Button("Stop") { ending = true }.buttonStyle(GlassButtonStyle())
            }
        case .countdown:
            Button("Stop") { model.endSet() }.buttonStyle(GlassButtonStyle())
        case .finished, .idle:
            if m.measuring {
                HStack(spacing: 10) {
                    Button("Use this stance") {
                        model.useMeasuredStance()
                        model.closeSession()
                    }
                    .buttonStyle(ProminentButtonStyle())
                    Button("Close") { model.closeSession() }.buttonStyle(GlassButtonStyle())
                }
            } else {
                HStack(spacing: 10) {
                    Button("Done") { model.closeSession() }.buttonStyle(ProminentButtonStyle())
                    Button(m.game == nil ? "Again" : "Play again") { model.startSet() }.buttonStyle(GlassButtonStyle(tint: Theme.accent))
                }
            }
        }
    }

    // MARK: Words and drawing

    private func scene(_ m: LiveSet, _ st: SetStatus) -> TableScene {
        let ready = st.ready
        let all = Set(m.settings.layout.slots.map(\.id))
        return TableScene(layout: m.settings.layout, lights: m.lights, shot: m.isRunning ? m.ball?.shot : nil,
                          you: m.tracking ? m.position : nil, missing: ready.isEmpty ? [] : all.subtracting(ready))
    }

    private func tableLabel(_ m: LiveSet) -> String {
        if m.phase == .rest || m.phase == .changeover {
            let what = m.phase == .rest ? "Rest" : "Turn over"
            return m.lights.values.contains(.cue) ? "\(what), every pod flashes white" : "\(what), the pods are off"
        }
        guard let b = m.ball, m.isRunning else { return "The table from above" }
        return "Ball from \(b.from?.name.lowercased() ?? "the middle") to \(b.target.name.lowercased()): \(b.shot.place.lowercased())"
    }

    private func summary(_ m: LiveSet) -> String {
        if m.measuring {
            let s = m.measured ?? model.settings.stances
            return "Forehand \(Words.centimetres(s.forehand.lateral)) beside, \(Words.centimetres(s.forehand.depth)) behind. "
                + "Backhand \(Words.centimetres(s.backhand.lateral)) beside, \(Words.centimetres(s.backhand.depth)) behind."
        }
        let rounds = m.hiit ? Words.plural(m.rounds.count, "round") + " · " : ""
        guard m.tracking, let rate = m.stats.goodRate else { return rounds + Words.plural(m.balls, "ball") + " in " + Words.clock(m.clock) }
        let score = m.stats.score.map { "Score \(Words.points($0)) · " } ?? ""
        return rounds + score + "\(Words.percent(rate)) good of \(Words.plural(m.stats.reps, "ball"))"
    }
}

/// One HIIT round in the counts: its good rate as a bar (or how far it went, without judging); a round to come is a stub.
struct RoundBar: View {
    let stats: RoundStats?
    let now: Bool
    let tracked: Bool
    let perRound: Int

    var body: some View {
        RoundedRectangle(cornerRadius: 2, style: .continuous)
            .fill(stats == nil ? Color.secondary.opacity(0.25) : (now ? Theme.accent : Theme.good))
            .frame(width: 9, height: height)
    }

    private var height: CGFloat {
        guard let s = stats else { return 4 }
        if tracked, let rate = s.goodRate { return 22 * max(0.08, CGFloat(rate)) }
        return 22 * min(1, CGFloat(s.balls) / CGFloat(max(1, perRound)))
    }
}

/// One ball's points as a bar out of 100: green when good, red when missed.
struct PointsBar: View {
    let points: Double
    let good: Bool

    var body: some View {
        RoundedRectangle(cornerRadius: 2, style: .continuous)
            .fill(good ? Theme.good : Theme.bad)
            .frame(width: 9, height: 22 * max(0.12, CGFloat(min(points, 100)) / 100))
    }
}

/// A ball's place against the hitting spot, on the target.
struct TargetMark {
    var offset: Vec2
    /// Good or missed; nil when it doesn't matter (the accent).
    var good: Bool?
}

/// Where you stand against the hitting spot, from above with the table ahead: rings at half the tolerance (every point
/// for where you stand), the tolerance (on the spot), twice it, and four times it (no points from there). You are the
/// white dot (or where you stood on average); balls are small dots, green when good and red when missed, or the accent.
struct StanceTarget: View {
    let offset: Vec2?
    let tolerance: Double
    var marks: [TargetMark] = []
    /// Older marks fade (the last balls of a set).
    var fades = true
    /// "Table" above the rings.
    var showsTable = true
    var label: String? = nil
    /// The ball's way across the table: the hitting zone lies along it (straight down the table when not given).
    var direction = Vec2(0, 1)

    var body: some View {
        Canvas { ctx, size in
            let margin: CGFloat = showsTable ? 18 : 4
            let r = min(size.width, size.height) / 2 - margin
            guard r > 10 else { return }
            let c = CGPoint(x: size.width / 2, y: size.height / 2 + (showsTable ? 8 : 0))
            let t = max(tolerance, 1)
            // Out to just past the hitting zone's far side.
            let zone = HittingZone(tolerance: t)
            let reach = zone.back + t
            let k = r / reach
            func ring(_ cm: Double) -> Path {
                Path(ellipseIn: CGRect(x: c.x - cm * k, y: c.y - cm * k, width: 2 * cm * k, height: 2 * cm * k))
            }
            /// A place on the target, kept inside the outer ring when further away.
            func place(_ o: Vec2, inset: CGFloat) -> CGPoint {
                var p = CGPoint(x: o.x * k, y: o.y * k)
                let len = hypot(p.x, p.y)
                if len > r - inset { p = CGPoint(x: p.x / len * (r - inset), y: p.y / len * (r - inset)) }
                return CGPoint(x: c.x + p.x, y: c.y + p.y)
            }
            // The hitting zone, along the ball's path: anywhere in it, your stroke crosses the ball's way.
            let u = direction.length > 0 ? direction.normalized : Vec2(0, 1)
            let across = Vec2(u.y, -u.x)
            func at(_ a: Double, _ d: Double) -> CGPoint {
                let p = across * a + u * d
                return CGPoint(x: c.x + p.x * k, y: c.y + p.y * k)
            }
            var area = Path()
            area.addLines([at(-zone.across, -zone.nearer), at(zone.across, -zone.nearer), at(zone.across, zone.back),
                           at(-zone.across, zone.back)])
            area.closeSubpath()
            let on = offset.map { o in
                zone.ratio(Stance(lateral: o.x * across.x + o.y * across.y, depth: o.x * u.x + o.y * u.y)) <= 1
            } ?? false
            ctx.fill(ring(reach), with: .color(Theme.floor))
            ctx.fill(area, with: .color(Theme.good.opacity(on ? 0.4 : 0.15)))
            for cm in [reach, reach / 2] {
                ctx.stroke(ring(cm), with: .color(Color.secondary.opacity(0.45)), lineWidth: 1.5)
            }
            ctx.stroke(area, with: .color(Theme.good), style: StrokeStyle(lineWidth: 2, lineJoin: .round))
            // The hitting spot itself.
            ctx.stroke(ring(t / 2), with: .color(Theme.good.opacity(0.8)), style: StrokeStyle(lineWidth: 1, dash: [3, 3]))
            var cross = Path()
            cross.move(to: CGPoint(x: c.x - r, y: c.y))
            cross.addLine(to: CGPoint(x: c.x + r, y: c.y))
            cross.move(to: CGPoint(x: c.x, y: c.y - r))
            cross.addLine(to: CGPoint(x: c.x, y: c.y + r))
            ctx.stroke(cross, with: .color(Color.secondary.opacity(0.3)), lineWidth: 1)
            if showsTable {
                ctx.draw(Text("Table").font(.caption.weight(.semibold)).foregroundColor(.secondary), at: CGPoint(x: c.x, y: c.y - r - 10))
            }
            let dot = max(2.5, min(5, r / 16))
            for (i, m) in marks.enumerated() {
                let q = place(m.offset, inset: dot)
                let color = m.good.map { $0 ? Theme.good : Theme.bad } ?? Theme.accent
                let alpha = fades ? 0.3 + 0.6 * Double(i + 1) / Double(marks.count) : (m.good == nil ? 0.4 : 0.7)
                ctx.fill(Path(ellipseIn: CGRect(x: q.x - dot, y: q.y - dot, width: 2 * dot, height: 2 * dot)), with: .color(color.opacity(alpha)))
            }
            guard let o = offset else { return }
            let you = max(6, min(11, r / 9))
            let q = place(o, inset: you)
            let disc = CGRect(x: q.x - you, y: q.y - you, width: 2 * you, height: 2 * you)
            ctx.fill(Path(ellipseIn: disc), with: .color(.white))
            ctx.stroke(Path(ellipseIn: disc), with: .color(Theme.youRing), lineWidth: you > 8 ? 3 : 2)
        }
        .accessibilityElement()
        .accessibilityLabel(label ?? (offset.map { "You are \(Words.centimetres($0.length)) from the hitting spot" } ?? "Where you stand: no ball, or not seen"))
    }
}
