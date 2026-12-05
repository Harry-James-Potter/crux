import Foundation

/// Your sets over time, for Progress: the score set by set, this week against the one before, where the points go, your
/// weak spots on the table, and each stroke.
public struct ProgressReport: Equatable, Sendable {
    /// One judged set.
    public struct SetPoint: Equatable, Sendable, Identifiable {
        public var id: UUID
        public var date: Date
        public var score: Double?
        public var goodRate: Double?
        /// How far from the hitting spot, on average (cm), and how quickly you got there (s).
        public var distance: Double?
        public var lockTime: Double?
        public var balls: Int
        public var hiit: Bool
    }

    /// The sets of a stretch of days.
    public struct Window: Equatable, Sendable {
        public var sets = 0
        public var balls = 0
        public var minutes = 0.0
        public var score: Double?
        public var goodRate: Double?
        public var distance: Double?
        public var lockTime: Double?
    }

    /// A target spot, with its balls' average points.
    public struct TargetStat: Equatable, Sendable, Identifiable {
        public var id: String
        public var place: String
        public var points: Double
        public var balls: Int
    }

    /// Where you stood against the hitting spot for one stroke: its last balls, and where on average.
    public struct Spread: Equatable, Sendable, Identifiable {
        public var stroke: String
        /// You − the spot (cm), oldest first, the last `Spread.kept` at most.
        public var offsets: [Vec2]
        /// Over every ball of the stroke with a place.
        public var mean: Vec2
        public var balls: Int
        public var id: String { stroke }

        public static let kept = 200
    }

    /// A stroke ("Forehand", "Pivot forehand", "Backhand"), with its balls' average points.
    public struct StrokeStat: Equatable, Sendable, Identifiable {
        public var name: String
        public var points: Double
        public var balls: Int
        public var id: String { name }
    }

    /// Judged sets, oldest first.
    public var sets: [SetPoint]
    /// Every set from `since` on, judged or not.
    public var period: Window
    /// The last 7 days, today included, and the 7 days before.
    public var thisWeek: Window
    public var lastWeek: Window
    /// The parts of the score, on average over the balls scored.
    public var breakdown: BallScore?
    /// Each target spot played, weakest first.
    public var targets: [TargetStat]
    public var strokes: [StrokeStat]
    /// Where you stood, stroke by stroke (only balls kept with their place).
    public var spreads: [Spread]
    /// Days in a row with a set, up to today (or yesterday, until today's).
    public var streak: Int

    /// `since`: only the sets from then on for the sets, the parts, the targets and the strokes (the weeks and the streak
    /// look at every set).
    public init(records: [SessionRecord], since: Date? = nil, now: Date = Date(), calendar: Calendar = .current) {
        // Games stay out (other players' balls, arcade points); a day with one still counts in days in a row.
        let withGames = records
        let records = records.filter { $0.game == nil }
        let inRange = records.filter { r in since.map { r.date >= $0 } ?? true }
        period = ProgressReport.window(inRange)
        let judged = inRange.filter { $0.tracked && $0.stats.reps > 0 }.sorted { $0.date < $1.date }
        sets = judged.map { r in
            SetPoint(id: r.id, date: r.date, score: r.stats.score, goodRate: r.stats.goodRate, distance: r.averageDistance,
                     lockTime: r.stats.averageLock, balls: r.stats.reps, hiit: r.hiit != nil)
        }
        let today = calendar.startOfDay(for: now)
        let weekStart = calendar.date(byAdding: .day, value: -6, to: today) ?? today
        let before = calendar.date(byAdding: .day, value: -13, to: today) ?? today
        thisWeek = ProgressReport.window(records.filter { $0.date >= weekStart && $0.date <= now })
        lastWeek = ProgressReport.window(records.filter { $0.date >= before && $0.date < weekStart })

        var all = SessionStats()
        for r in judged {
            all.scored += r.stats.scored
            all.positionPoints += r.stats.positionPoints
            all.speedPoints += r.stats.speedPoints
            all.balancePoints += r.stats.balancePoints
        }
        breakdown = all.breakdown

        let balls = judged.flatMap { $0.log ?? [] }
        var byTarget: [String: (place: String, points: Double, n: Int)] = [:]
        var byStroke: [String: (points: Double, n: Int)] = [:]
        for b in balls {
            let t = byTarget[b.target] ?? (b.place, 0, 0)
            byTarget[b.target] = (b.place, t.points + b.score.total, t.n + 1)
            let s = byStroke[b.strokeName] ?? (0, 0)
            byStroke[b.strokeName] = (s.points + b.score.total, s.n + 1)
        }
        var targets = byTarget.map { TargetStat(id: $0.key, place: $0.value.place, points: $0.value.points / Double($0.value.n), balls: $0.value.n) }
        // Two spots can share a place (both middle pods are "Deep elbow"): those get their spot's name too.
        let shared = Set(Dictionary(grouping: targets) { "\(TableLayout.of(slot: $0.id)?.rawValue ?? "")|\($0.place)" }
            .values.filter { $0.count > 1 }.flatMap { $0.map(\.id) })
        for i in targets.indices where shared.contains(targets[i].id) {
            if let name = TableLayout.of(slot: targets[i].id)?.slot(targets[i].id)?.name { targets[i].place += ", " + name.lowercased() }
        }
        self.targets = targets.sorted { ($0.points, $0.id) < ($1.points, $1.id) }
        let order = ["Forehand", "Pivot forehand", "Backhand"]
        strokes = byStroke.map { StrokeStat(name: $0.key, points: $0.value.points / Double($0.value.n), balls: $0.value.n) }
            .sorted { (order.firstIndex(of: $0.name) ?? 9) < (order.firstIndex(of: $1.name) ?? 9) }
        var placed: [String: [Vec2]] = [:]
        for b in balls {
            if let o = b.offset { placed[b.strokeName, default: []].append(o) }
        }
        spreads = placed.map { name, all in
            let sum = all.reduce(Vec2.zero, +)
            return Spread(stroke: name, offsets: Array(all.suffix(Spread.kept)), mean: Vec2(sum.x / Double(all.count), sum.y / Double(all.count)),
                          balls: all.count)
        }
        .sorted { (order.firstIndex(of: $0.stroke) ?? 9) < (order.firstIndex(of: $1.stroke) ?? 9) }

        let days = Set(withGames.map { calendar.startOfDay(for: $0.date) })
        var day = days.contains(today) ? today : (calendar.date(byAdding: .day, value: -1, to: today) ?? today)
        var streak = 0
        while days.contains(day) {
            streak += 1
            guard let d = calendar.date(byAdding: .day, value: -1, to: day) else { break }
            day = d
        }
        self.streak = streak
    }

    static func window(_ records: [SessionRecord]) -> Window {
        var w = Window()
        w.sets = records.count
        w.balls = records.reduce(0) { $0 + $1.balls }
        w.minutes = records.reduce(0) { $0 + $1.duration } / 60
        let judged = records.filter { $0.tracked && $0.stats.reps > 0 }
        let reps = judged.reduce(0) { $0 + $1.stats.reps }
        let good = judged.reduce(0) { $0 + $1.stats.good }
        w.goodRate = reps > 0 ? Double(good) / Double(reps) : nil
        let scored = judged.reduce(0) { $0 + $1.stats.scored }
        let points = judged.reduce(0.0) { $0 + $1.stats.points }
        w.score = scored > 0 ? points / Double(scored) : nil
        w.distance = mean(judged.flatMap { ($0.log ?? []).compactMap(\.distance) })
        w.lockTime = mean(judged.flatMap(\.stats.lockTimes))
        return w
    }

    static func mean(_ v: [Double]) -> Double? { v.isEmpty ? nil : v.reduce(0, +) / Double(v.count) }

    /// Each value's average with those before it, `window` at most, skipping the missing ones: a line through the
    /// scores that shows the trend.
    public static func trend(_ values: [Double?], window: Int = 5) -> [Double?] {
        var out: [Double?] = []
        var last: [Double] = []
        for v in values {
            if let v {
                last.append(v)
                if last.count > window { last.removeFirst(last.count - window) }
            }
            out.append(last.isEmpty ? nil : last.reduce(0, +) / Double(last.count))
        }
        return out
    }
}

/// Sets played by the demo player over the last weeks, getting better: for the tests, and the screenshots of Progress.
public enum SampleHistory {
    /// Newest first, as Activity keeps them.
    public static func make(count: Int = 16, now: Date = Date(), seed: UInt64 = 7) -> [SessionRecord] {
        var rng = SplitMix64(seed: seed)
        var out: [SessionRecord] = []
        for i in 0 ..< count {
            let daysAgo = Double(count - 1 - i) * 2.6 + Double(rng.next() % 10) / 20
            let date = now.addingTimeInterval(-daysAgo * 86_400 - 1800)
            var s = DrillSettings()
            s.ballsPerSet = 24
            if i % 4 == 3 {
                s.mode = .hiit
                s.work = 10
                s.rest = 5
                s.rounds = 3
            }
            let level: SimulatedPlayer.Level = i < count / 3 ? .sloppy : (i < 2 * count / 3 ? .average : .accurate)
            if let r = play(settings: s, level: level, seed: rng.next() % 1_000_000, date: date) { out.append(r) }
        }
        return out.reversed()
    }

    /// Two games of two demo players (named for their places), newest first: for the screenshots of each player's
    /// progress.
    public static func games(now: Date = Date(), seed: UInt64 = 11) -> [SessionRecord] {
        var s = DrillSettings()
        s.mode = .game
        s.warmUp = 0
        s.players = [GamePlayer(name: "Player 1"), GamePlayer(name: "Player 2", rightHanded: false)]
        return [(3.3, SimulatedPlayer.Level.average), (0.4, .accurate)].enumerated().compactMap { i, game in
            play(settings: s, level: game.1, seed: seed &+ UInt64(i) * 97, date: now.addingTimeInterval(-game.0 * 86_400))
        }.reversed()
    }

    /// One set by the demo player, judged as the camera would; a game, a demo player for each turn.
    public static func play(settings: DrillSettings, level: SimulatedPlayer.Level, seed: UInt64, date: Date) -> SessionRecord? {
        var m = DrillMachine(settings: settings, tracking: true, seed: seed)
        let hands = m.game ? GamePlayer.named(settings.players).map(\.rightHanded) : [settings.rightHanded]
        var players = hands.enumerated().map { i, right in SimulatedPlayer(level: level, rightHanded: right, seed: seed &+ 1 &+ UInt64(i)) }
        var who = 0
        var at = SimulatedPlayer.ready(rightHanded: hands[0])
        var t = 0.0
        m.start(at: t)
        while m.phase != .finished, t < 900 {
            t += 1.0 / 60
            if m.ball != nil, let bt = m.ballTime {
                at = players[who].hips(at: bt)
                m.see(Pose(time: t, hips: at, wrist: players[who].wrist(at: bt)))
            }
            for e in m.tick(at: t) {
                if case .ball = e, let b = m.ball {
                    // A game's next turn: its demo player walks in.
                    if let p = m.play, p.player != who, players.indices.contains(p.player) {
                        who = p.player
                        at = SimulatedPlayer.ready(rightHanded: hands[who])
                    }
                    players[who].plan(b.shot, interval: m.interval, tolerance: settings.tolerance, from: at)
                }
            }
        }
        return m.record(date: date)
    }
}

extension ProgressReport {
    /// The players of the games kept, the one who played last first.
    public static func players(in records: [SessionRecord]) -> [String] {
        var seen: [String] = []
        for r in records.sorted(by: { $0.date > $1.date }) {
            for t in (r.game?.turns ?? []).reversed() where !seen.contains(t.player) { seen.append(t.player) }
        }
        return seen
    }

    /// A player's game turns, each as a set of its own (its balls, its points), for that player's progress.
    public static func turns(of player: String, in records: [SessionRecord]) -> [SessionRecord] {
        var out: [SessionRecord] = []
        for r in records {
            guard let g = r.game else { continue }
            let log = r.log ?? []
            var start = 0
            for t in g.turns {
                let end = min(log.count, start + max(0, t.balls))
                let balls = start < end ? Array(log[start ..< end]) : []
                start = end
                guard t.player == player else { continue }
                var stats = SessionStats()
                for b in balls {
                    stats.add(Judgement(misses: b.misses, distance: b.distance, locked: b.misses.isEmpty, lockTime: b.lockTime))
                    stats.add(b.score)
                }
                out.append(SessionRecord(date: r.date, duration: Double(t.balls) * r.interval, layout: r.layout, interval: r.interval,
                                         balls: t.balls, tracked: r.tracked, stats: stats, log: balls))
            }
        }
        return out
    }
}
