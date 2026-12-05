import XCTest
@testable import CruxKit

final class GameTests: XCTestCase {
    private func settings(_ players: [GamePlayer], interval: Double = 1.25, warmUp: Int = 10) -> DrillSettings {
        var s = DrillSettings()
        s.mode = .game
        s.players = players
        s.interval = interval
        s.warmUp = warmUp
        return s
    }

    /// Plays a game to its end, a demo player for each turn; `check` sees each event as it comes.
    @discardableResult
    private func play(_ m: inout DrillMachine, level: SimulatedPlayer.Level = .average, limit: Double = 1200,
                      check: (DrillMachine, DrillEvent) -> Void = { _, _ in }) -> [DrillEvent] {
        var sims = m.settings.players.enumerated().map { i, p in SimulatedPlayer(level: level, rightHanded: p.rightHanded, seed: UInt64(40 + i)) }
        var who = 0
        var at = SimulatedPlayer.ready(rightHanded: m.settings.players[0].rightHanded)
        var t = 0.0
        var events: [DrillEvent] = []
        m.start(at: t)
        while m.phase != .finished, t < limit {
            t += 1.0 / 60
            if m.ball != nil, let bt = m.ballTime {
                at = sims[who].hips(at: bt)
                m.see(Pose(time: t, hips: at, wrist: sims[who].wrist(at: bt)))
            }
            for e in m.tick(at: t) {
                events.append(e)
                check(m, e)
                if case .ball = e, let b = m.ball {
                    let now = m.play?.player ?? 0
                    if now != who {
                        // The next player walks in from the ready position.
                        who = now
                        at = SimulatedPlayer.ready(rightHanded: m.settings.players[who].rightHanded)
                    }
                    sims[who].plan(b.shot, interval: m.interval, tolerance: m.settings.tolerance, from: at)
                }
            }
        }
        return events
    }

    func testTheRules() {
        XCTAssertEqual([0, 1, 2, 3, 5, 6, 9, 10, 30].map { GameRules.multiplier(combo: $0) }, [1, 1, 1, 2, 2, 3, 3, 4, 4])
        XCTAssertEqual([0, 4, 5, 9, 10, 23].map { GameRules.level(good: $0) }, [1, 1, 2, 2, 3, 5])
        XCTAssertEqual(GameRules.interval(start: 1.5, level: 1), 1.5, accuracy: 1e-12)
        XCTAssertEqual(GameRules.interval(start: 1.5, level: 2), 1.35, accuracy: 1e-12)
        XCTAssertEqual(GameRules.interval(start: 1.5, level: 3), 1.215, accuracy: 1e-12)
        XCTAssertEqual(GameRules.interval(start: 1.5, level: 20), GameRules.fastest, accuracy: 1e-12)
        // A game started faster than the fastest keeps its speed.
        XCTAssertEqual(GameRules.interval(start: 0.6, level: 9), 0.6, accuracy: 1e-12)
    }

    func testATwoPlayerGame() throws {
        let players = [GamePlayer(name: "Player 1"), GamePlayer(name: "Player 2", rightHanded: false)]
        var m = DrillMachine(settings: settings(players), tracking: true, seed: 3)
        XCTAssertTrue(m.game)
        var lefty = 0, cues = 0, levels = 0
        let events = play(&m) { m, e in
            switch e {
            case .ball:
                // The level's speed; the player's own racket hand.
                let p = m.play!
                XCTAssertEqual(m.interval, GameRules.interval(start: 1.25, level: p.level), accuracy: 1e-9)
                if p.player == 1, let b = m.ball {
                    let from = b.from?.position ?? m.settings.layout.origin
                    XCTAssertEqual(b.shot, Shot(from: from, to: b.target.position, onSideLine: b.target.onSideLine, rightHanded: false,
                                                pivot: m.settings.pivot, stances: m.settings.stances))
                    lefty += 1
                }
            case .levelUp:
                levels += 1
            case let .turnOver(i):
                if i == 0 {
                    XCTAssertEqual(m.phase, .changeover)
                    XCTAssertEqual(m.play?.player, 1)
                    XCTAssertEqual(m.play?.lives, GameRules.lives)
                    XCTAssertTrue(m.lights.values.allSatisfy { $0 == .off })
                }
            case .cue:
                // The changeover's last three seconds: every pod flashes white.
                XCTAssertEqual(m.phase, .changeover)
                XCTAssertTrue(m.lights.values.allSatisfy { $0 == .cue })
                cues += 1
            default:
                break
            }
        }
        XCTAssertEqual(m.phase, .finished)
        let p = try XCTUnwrap(m.play)
        XCTAssertEqual(p.turns.map(\.player), ["Player 1", "Player 2"])
        XCTAssertEqual(events.filter { if case .turnOver = $0 { return true } else { return false } }.count, 2)
        XCTAssertEqual(cues, 3)
        XCTAssertGreaterThan(lefty, 0)
        XCTAssertEqual(levels, p.turns.reduce(0) { $0 + $1.level - 1 })
        // The demo players get runs and levels.
        XCTAssertGreaterThanOrEqual(p.turns.map(\.bestCombo).max() ?? 0, 3)
        XCTAssertGreaterThan(levels, 0)
        // Each turn started with its ten warm-up balls, which aren't kept with the turn.
        XCTAssertEqual(events.filter { $0 == .warmUpDone }.count, 2)
        XCTAssertEqual(m.balls, m.log.count + 2 * 10)
        // Each turn again from its balls: three misses end it, and good balls score their points times the run.
        var start = 0
        for turn in p.turns {
            let balls = Array(m.log[start ..< start + turn.balls])
            start += turn.balls
            if turn.balls < GameRules.maxBalls { XCTAssertEqual(balls.filter { !$0.misses.isEmpty }.count, GameRules.lives) }
            var combo = 0, best = 0, points = 0, good = 0
            for b in balls {
                if b.misses.isEmpty {
                    combo += 1
                    best = max(best, combo)
                    good += 1
                    points += Int((b.score.total * Double(GameRules.multiplier(combo: combo))).rounded())
                } else {
                    combo = 0
                }
            }
            XCTAssertEqual(turn.points, points)
            XCTAssertEqual(turn.good, good)
            XCTAssertEqual(turn.bestCombo, best)
            XCTAssertEqual(turn.level, GameRules.level(good: good))
        }
        XCTAssertEqual(start, m.log.count)
        // Kept with its set.
        let r = try XCTUnwrap(m.record(date: Date()))
        XCTAssertEqual(r.game?.turns, p.turns)
        XCTAssertEqual(r.game?.startInterval, 1.25)
        let back = try JSONDecoder().decode(SessionRecord.self, from: JSONEncoder().encode(r))
        XCTAssertEqual(back, r)
    }

    func testStoppingDuringATurnKeepsIt() throws {
        var m = DrillMachine(settings: settings([GamePlayer(name: "Player 1"), GamePlayer(name: "Player 2")], warmUp: 0), tracking: true, seed: 9)
        var sim = SimulatedPlayer(level: .accurate, seed: 10)
        var at = SimulatedPlayer.ready(rightHanded: true)
        var t = 0.0
        m.start(at: t)
        while m.balls < 4, m.phase != .finished, t < 60 {
            t += 1.0 / 60
            if m.ball != nil, let bt = m.ballTime {
                at = sim.hips(at: bt)
                m.see(Pose(time: t, hips: at, wrist: sim.wrist(at: bt)))
            }
            for e in m.tick(at: t) {
                if case .ball = e, let b = m.ball { sim.plan(b.shot, interval: m.interval, tolerance: 10, from: at) }
            }
        }
        m.stop(at: t)
        let turns = try XCTUnwrap(m.record(date: Date())?.game?.turns)
        XCTAssertEqual(turns.count, 1)
        XCTAssertEqual(turns.first?.balls, m.balls)
        XCTAssertEqual(turns.first?.player, "Player 1")
    }

    func testTheWarmUpDoesNotCount() throws {
        var m = DrillMachine(settings: settings([GamePlayer(name: "Player 1"), GamePlayer(name: "Player 2")]), tracking: true, seed: 5)
        var events: [DrillEvent] = []
        var livesInWarmUp: Set<Int> = []
        var t = 0.0
        m.start(at: t)
        XCTAssertEqual(m.play?.warmUpLeft, 10)
        while m.phase != .finished, t < 300 {
            t += 1.0 / 60
            for e in m.tick(at: t) {
                events.append(e)
                if case .judged = e, let g = m.play, g.warming {
                    livesInWarmUp.insert(g.lives)
                    // No points for a warm-up ball, even after the first turn.
                    XCTAssertNil(LiveSet(m).ballScore)
                }
            }
        }
        // Nobody plays, so every ball is missed: the ten balls of each warm-up cost nothing, then three misses end the turn.
        let p = try XCTUnwrap(m.play)
        XCTAssertEqual(m.phase, .finished)
        XCTAssertEqual(livesInWarmUp, [GameRules.lives])
        XCTAssertEqual(p.turns.map(\.balls), [3, 3])
        XCTAssertEqual(p.turns.map(\.points), [0, 0])
        XCTAssertEqual(m.balls, 2 * (10 + 3))
        XCTAssertEqual(m.log.count, 6)
        XCTAssertEqual(m.stats.reps, 6)
        XCTAssertEqual(events.filter { $0 == .warmUpDone }.count, 2)
        XCTAssertEqual(events.filter { if case .lifeLost = $0 { return true } else { return false } }.count, 6)
    }

    func testAGameNeedsTheCamera() {
        var m = DrillMachine(settings: settings([GamePlayer(name: "Player 1")]), tracking: false)
        m.start(at: 0)
        XCTAssertFalse(m.game)
        XCTAssertNil(m.play)
    }

    func testPlacesAndHighScores() {
        let turns = [GameTurn(player: "Player 1", points: 900, balls: 20, good: 17, bestCombo: 9, level: 4),
                     GameTurn(player: "Player 2", points: 1200, balls: 25, good: 22, bestCombo: 12, level: 5),
                     GameTurn(player: "Player 3", points: 900, balls: 18, good: 15, bestCombo: 7, level: 4)]
        let standings = GameState.standings(turns)
        XCTAssertEqual(standings.map(\.place), [1, 2, 2])
        XCTAssertEqual(standings.map(\.turn.player), ["Player 2", "Player 1", "Player 3"])
        XCTAssertEqual(standings.map(\.index), [1, 0, 2])

        let now = Date(timeIntervalSince1970: 1_800_000_000)
        func game(_ points: [Int], daysAgo: Double) -> SessionRecord {
            let turns = points.enumerated().map { GameTurn(player: "Player \($0.offset + 1)", points: $0.element, balls: 10, good: 8, bestCombo: 4, level: 2) }
            return SessionRecord(date: now.addingTimeInterval(-daysAgo * 86_400), duration: 60, layout: .sixAndSix, interval: 1.25, balls: 10,
                                 tracked: true, stats: SessionStats(), game: GameRecord(turns: turns, startInterval: 1.25))
        }
        let old = game([700, 300], daysAgo: 3), recent = game([700, 1500, 0], daysAgo: 1)
        let set = SessionRecord(date: now, duration: 60, layout: .sixAndSix, interval: 1.25, balls: 10, tracked: true, stats: SessionStats())
        let top = HighScores.top([recent, set, old])
        // Most points first, the earlier first on equal points; no turn that scored nothing, no plain set.
        XCTAssertEqual(top.map(\.points), [1500, 700, 700, 300])
        XCTAssertEqual(top[1].recordID, old.id)
        XCTAssertEqual(top[0].name, "Player 2")
        XCTAssertEqual(Set(top.map(\.id)).count, top.count)
        XCTAssertEqual(HighScores.top([recent, old], count: 2).map(\.points), [1500, 700])
        // A new game's turns against the table it started with: after equal points, and its own earlier turns first.
        XCTAssertEqual(HighScores.rank(of: 1600, among: [1500, 700, 700, 300]), 1)
        XCTAssertEqual(HighScores.rank(of: 700, among: [1500, 700, 700, 300]), 4)
        XCTAssertNil(HighScores.rank(of: 0, among: []))
        XCTAssertNil(HighScores.rank(of: 100, among: [900, 800, 700], count: 3))
        let new = [GameTurn(player: "Player 1", points: 800, balls: 9, good: 7, bestCombo: 5, level: 2),
                   GameTurn(player: "Player 2", points: 800, balls: 9, good: 7, bestCombo: 5, level: 2),
                   GameTurn(player: "Player 3", points: 50, balls: 3, good: 1, bestCombo: 1, level: 1)]
        XCTAssertEqual(HighScores.ranks(new, among: [1500, 700, 700, 300], count: 4), [2, 3, nil])
        // A later turn that beats an earlier one takes its place: the places once the game is over.
        let beaten = [GameTurn(player: "Player 1", points: 700, balls: 9, good: 7, bestCombo: 5, level: 2),
                      GameTurn(player: "Player 2", points: 900, balls: 9, good: 7, bestCombo: 5, level: 2)]
        XCTAssertEqual(HighScores.ranks(beaten, among: []), [2, 1])
        XCTAssertEqual(HighScores.ranks(beaten, among: [800]), [3, 1])
    }

    func testGoalsAndWords() {
        var g = GameState(players: ["Player 1", "Player 2", "Player 3"])
        // The first turn of the first game plays for nothing; with a high score, for it.
        XCTAssertNil(g.goal(table: []))
        XCTAssertEqual(g.goal(table: [2310, 900]), .beat(name: nil, points: 2310))
        g.turns = [GameTurn(player: "Player 1", points: 900, balls: 20, good: 17, bestCombo: 9, level: 4)]
        g.player = 1
        // The lower first: the game's best turn, then the high score, then the best ever.
        g.points = 500
        XCTAssertEqual(g.goal(table: [2310]), .beat(name: "Player 1", points: 900))
        g.points = 900
        XCTAssertEqual(g.goal(table: [2310]), .beat(name: "Player 1", points: 900))
        g.points = 1000
        XCTAssertEqual(g.goal(table: [2310]), .beat(name: nil, points: 2310))
        XCTAssertEqual(g.goal(table: [2310])?.words, "To beat: high score · 2,310")
        g.points = 2400
        XCTAssertEqual(g.goal(table: [2310]), .best)
        XCTAssertEqual(g.goal(table: []), .best)
        XCTAssertEqual(g.goal(table: [600]), .best)
        XCTAssertEqual(GameGoal.beat(name: "Player 1", points: 1240).words, "To beat: Player 1 · 1,240")
        XCTAssertEqual(GameGoal.best.words, "New high score")

        XCTAssertEqual([0, 7, 999, 1000, 1240, 12345, 1234567, -1500].map(Words.number),
                       ["0", "7", "999", "1,000", "1,240", "12,345", "1,234,567", "-1,500"])
        XCTAssertEqual([1, 2, 3, 4, 11, 12, 13, 21, 22, 103, 111].map(Words.place),
                       ["1st", "2nd", "3rd", "4th", "11th", "12th", "13th", "21st", "22nd", "103rd", "111th"])
        func turn(_ name: String, _ points: Int) -> GameTurn { GameTurn(player: name, points: points, balls: 10, good: 8, bestCombo: 4, level: 2) }
        XCTAssertEqual(Words.gameResult([]), "No turn played")
        XCTAssertEqual(Words.gameResult([turn("Player 1", 1240)]), "1,240 points · level 2")
        XCTAssertEqual(Words.gameResult([turn("Red", 900), turn("Blue", 1500)]), "Blue wins with 1,500 points")
        XCTAssertEqual(Words.gameResult([turn("Red", 900), turn("Blue", 900), turn("Gold", 900)]), "Red, Blue and Gold tie on 900")

        // Names: trimmed, a blank one named for its place; one player at least, six at most.
        let named = GamePlayer.named([GamePlayer(name: "  Red "), GamePlayer(name: " ", rightHanded: false)])
        XCTAssertEqual(named.map(\.name), ["Red", "Player 2"])
        XCTAssertEqual(named.map(\.rightHanded), [true, false])
        XCTAssertEqual(GamePlayer.named([]), [.first])
        XCTAssertEqual(GamePlayer.named((1...8).map { GamePlayer(name: "P\($0)") }).count, GameRules.maxPlayers)
    }

    func testEachPlayerHasProgress() throws {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let games = SampleHistory.games(now: now)
        XCTAssertEqual(games.count, 2)
        XCTAssertGreaterThan(games[0].date, games[1].date)
        let records = games + SampleHistory.make(count: 4, now: now)
        // The one who played last first.
        XCTAssertEqual(ProgressReport.players(in: records), ["Player 2", "Player 1"])
        XCTAssertEqual(ProgressReport.players(in: SampleHistory.make(count: 4, now: now)), [])
        // Each turn as a set of its own, with its balls and their points.
        let mine = ProgressReport.turns(of: "Player 1", in: records)
        XCTAssertEqual(mine.count, 2)
        for (turn, game) in zip(mine, games) {
            let t = try XCTUnwrap(game.game?.turns.first)
            XCTAssertEqual(t.player, "Player 1")
            XCTAssertEqual(turn.balls, t.balls)
            XCTAssertEqual(turn.log?.count, t.balls)
            XCTAssertEqual(turn.stats.reps, t.balls)
            XCTAssertEqual(turn.stats.good, t.good)
            XCTAssertEqual(turn.date, game.date)
            XCTAssertNil(turn.game)
            let scores = turn.log?.map(\.score.total) ?? []
            XCTAssertEqual(turn.stats.score ?? -1, scores.reduce(0, +) / Double(max(scores.count, 1)), accuracy: 1e-9)
        }
        XCTAssertEqual(ProgressReport.turns(of: "Player 2", in: records).count, 2)
        XCTAssertEqual(ProgressReport.turns(of: "Nobody", in: records).count, 0)
        // Their progress.
        let report = ProgressReport(records: mine, now: now)
        XCTAssertEqual(report.sets.count, 2)
    }

    func testProgressLeavesGamesOut() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let history = SampleHistory.make(count: 4, now: now)
        var stats = SessionStats()
        stats.add(Judgement(misses: [], distance: 3, locked: true, lockTime: 0.4))
        stats.add(BallScore(position: 60, speed: 30, balance: 10))
        let game = SessionRecord(date: now, duration: 60, layout: .sixAndSix, interval: 1.25, balls: 1, tracked: true, stats: stats,
                                 game: GameRecord(turns: [GameTurn(player: "Player 1", points: 100, balls: 1, good: 1, bestCombo: 1, level: 1)],
                                                  startInterval: 1.25))
        let without = ProgressReport(records: history, now: now)
        let with = ProgressReport(records: [game] + history, now: now)
        XCTAssertEqual(with.sets, without.sets)
        XCTAssertEqual(with.thisWeek, without.thisWeek)
        // A day with a game still counts in days in a row.
        XCTAssertGreaterThanOrEqual(with.streak, 1)
    }

    func testSettingsAndTheLiveGame() throws {
        let old = try JSONDecoder().decode(DrillSettings.self, from: Data(#"{"mode":"hiit","interval":1.5}"#.utf8))
        XCTAssertEqual(old.players.map(\.name), ["Player 1"])
        XCTAssertEqual(old.warmUp, 10)
        XCTAssertEqual(try JSONDecoder().decode(DrillSettings.self, from: Data(#"{"warmUp":99}"#.utf8)).warmUp, 30)
        XCTAssertEqual(try JSONDecoder().decode(DrillSettings.self, from: Data(#"{"warmUp":-5}"#.utf8)).warmUp, 0)
        let s = settings([GamePlayer(name: "Player 1"), GamePlayer(name: "Player 2", rightHanded: false)])
        let back = try JSONDecoder().decode(DrillSettings.self, from: JSONEncoder().encode(s))
        XCTAssertEqual(back.players, s.players)
        XCTAssertEqual(back.mode, .game)
        XCTAssertEqual(DrillSettings().withDrill(from: s).players, s.players)
        var short = s
        short.warmUp = 20
        XCTAssertEqual(DrillSettings().withDrill(from: short).warmUp, 20)
        XCTAssertEqual(try JSONDecoder().decode(DrillSettings.self, from: JSONEncoder().encode(short)).warmUp, 20)
        // The set screen's copy, as it goes over the network.
        var m = DrillMachine(settings: s, tracking: true, seed: 2)
        m.start(at: 0)
        let live = LiveSet(m)
        XCTAssertEqual(live.game?.players, ["Player 1", "Player 2"])
        XCTAssertEqual(live.changing, false)
        XCTAssertTrue(live.isActive)
        XCTAssertEqual(try JSONDecoder().decode(LiveSet.self, from: JSONEncoder().encode(live)), live)
    }
}
