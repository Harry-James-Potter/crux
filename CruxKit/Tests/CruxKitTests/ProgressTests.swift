import XCTest
@testable import CruxKit

final class ProgressTests: XCTestCase {
    func judgement(_ d: Double?, lock: Double?, _ misses: [Miss] = []) -> Judgement {
        Judgement(misses: misses, distance: d, locked: misses.isEmpty, lockTime: lock)
    }

    func testABallsPoints() {
        // Right on the spot, there in time, still: everything.
        XCTAssertEqual(BallScore(judgement(3, lock: 0.3), interval: 1.25, tolerance: 10).total, 100, accuracy: 1e-9)
        // Position: full within 5 cm, nothing from 40 cm, in between in a line.
        XCTAssertEqual(BallScore(judgement(10, lock: 0.3), interval: 1.25, tolerance: 10).position, 60 * 30 / 35, accuracy: 1e-9)
        XCTAssertEqual(BallScore(judgement(45, lock: 0.3, [.tooFar]), interval: 1.25, tolerance: 10).position, 0)
        // Judged by the hitting zone: full on the spot, 70% at the zone's edge, none from three times as far.
        func zoned(_ z: Double) -> Double {
            BallScore(Judgement(misses: [], distance: 30, locked: true, lockTime: 0.3, zone: z), interval: 1.25, tolerance: 10).position
        }
        for (z, points) in [(0.0, 60.0), (0.5, 51), (1, 42), (2, 21), (3, 0), (4, 0)] {
            XCTAssertEqual(zoned(z), points, accuracy: 1e-9)
        }
        // Speed: full in the first 35% of the time between balls, nothing when never there.
        let slow = BallScore(judgement(3, lock: 0.9), interval: 1.25, tolerance: 10)
        XCTAssertEqual(slow.speed, 30 * (1.25 - 0.9) / (0.65 * 1.25), accuracy: 1e-9)
        XCTAssertEqual(BallScore(judgement(3, lock: nil), interval: 1.25, tolerance: 10).speed, 0)
        // Balance.
        XCTAssertEqual(BallScore(judgement(3, lock: 0.3, [.stillMoving]), interval: 1.25, tolerance: 10).balance, 0)
        // Not played: nothing at all.
        for m: Miss in [.notSeen, .noSwing, .wrongSide] {
            XCTAssertEqual(BallScore(judgement(m == .notSeen ? nil : 3, lock: 0.3, [m]), interval: 1.25, tolerance: 10).total, 0)
        }
        // A wider tolerance widens the position's points.
        XCTAssertEqual(BallScore(judgement(10, lock: 0.3), interval: 1.25, tolerance: 20).position, 60)
        XCTAssertEqual(BallScore(judgement(30, lock: 0.3), interval: 1.25, tolerance: 10).weakest, .position)
    }

    func testASetIsScoredBallByBall() throws {
        let r = try XCTUnwrap(SampleHistory.play(settings: DrillSettings(), level: .average, seed: 11, date: Date()))
        let log = try XCTUnwrap(r.log)
        XCTAssertEqual(log.count, r.stats.reps)
        XCTAssertEqual(r.stats.scored, r.stats.reps)
        let score = try XCTUnwrap(r.stats.score)
        XCTAssertEqual(score, log.map(\.score.total).reduce(0, +) / Double(log.count), accuracy: 1e-9)
        XCTAssertTrue((0 ... 100).contains(score))
        let parts = try XCTUnwrap(r.stats.breakdown)
        XCTAssertEqual(parts.total, score, accuracy: 1e-9)
        XCTAssertNotNil(r.averageDistance)
        // Kept as JSON and read back.
        let back = try JSONDecoder().decode(SessionRecord.self, from: JSONEncoder().encode(r))
        XCTAssertEqual(back, r)
    }

    func testMeasuringKeepsNoScore() {
        var m = DrillMachine(settings: DrillSettings(), tracking: true, measuring: true, seed: 3)
        var t = 0.0
        m.start(at: t)
        while m.phase != .finished, t < 60 {
            t += 1.0 / 60
            m.see(Pose(time: t, hips: Vec2(100, 320), wrist: nil))
            _ = m.tick(at: t)
        }
        XCTAssertGreaterThan(m.stats.reps, 0)
        XCTAssertEqual(m.stats.scored, 0)
        XCTAssertTrue(m.log.isEmpty)
    }

    func testSetsSavedBeforeTheScoreStillOpen() throws {
        let old = #"{"reps":3,"good":1,"misses":{"late":2},"lockTimes":[0.5,1]}"#
        let s = try JSONDecoder().decode(SessionStats.self, from: Data(old.utf8))
        XCTAssertEqual(s.reps, 3)
        XCTAssertEqual(s.count(.late), 2)
        XCTAssertNil(s.score)
        XCTAssertNil(s.breakdown)
        let record = #"{"id":"6F1C2B9A-1111-4222-8333-944455556666","date":0,"duration":60,"layout":"six","interval":1.25,"#
            + #""balls":3,"tracked":true,"stats":\#(old)}"#
        let r = try JSONDecoder().decode(SessionRecord.self, from: Data(record.utf8))
        XCTAssertNil(r.log)
        XCTAssertNil(r.averageDistance)
    }

    func testASetThatCantBeReadLeavesTheOthers() throws {
        let sets = SampleHistory.make(count: 3, now: Date(timeIntervalSince1970: 1_800_000_000))
        let good = String(decoding: try JSONEncoder().encode(sets), as: UTF8.self)
        XCTAssertTrue(good.hasPrefix("[") && good.hasSuffix("]"))
        let broken = "[" + #"{"id":"not a set"},"# + String(good.dropFirst().dropLast()) + #",{"reps":"three"}]"#
        let data = Data(broken.utf8)
        XCTAssertThrowsError(try JSONDecoder().decode([SessionRecord].self, from: data))
        XCTAssertEqual(SessionRecord.list(from: data), sets)
        XCTAssertEqual(SessionRecord.list(from: Data("nonsense".utf8)), [])
    }

    func testTheSetScreenShowsEachBallsPoints() throws {
        var m = DrillMachine(settings: DrillSettings(), tracking: true, seed: 5)
        var player = SimulatedPlayer(level: .accurate, rightHanded: true, seed: 6)
        var at = SimulatedPlayer.ready(rightHanded: true)
        var t = 0.0
        var judged = 0, shown = 0
        m.start(at: t)
        while judged < 4, t < 60 {
            t += 1.0 / 60
            if m.ball != nil, let bt = m.ballTime {
                at = player.hips(at: bt)
                m.see(Pose(time: t, hips: at, wrist: player.wrist(at: bt)))
            }
            for e in m.tick(at: t) {
                if case .ball = e, let b = m.ball { player.plan(b.shot, interval: 1.25, tolerance: 10, from: at) }
                if case .judged = e {
                    judged += 1
                    let live = LiveSet(m)
                    XCTAssertEqual(live.recentBalls?.count, judged)
                    if m.ball?.judgement != nil {
                        shown += 1
                        XCTAssertEqual(live.ballScore, live.recentBalls?.last?.score)
                        XCTAssertEqual(live.recentBalls?.last?.target, m.ball?.target.id)
                    } else {
                        // Judged as the next ball came: that one has no points yet.
                        XCTAssertNil(live.ballScore)
                    }
                }
            }
        }
        XCTAssertEqual(judged, 4)
        XCTAssertGreaterThan(shown, 0)
        // The next ball, not judged yet: no points.
        while m.ball == nil || m.ball?.judgement != nil, t < 70 {
            t += 1.0 / 60
            _ = m.tick(at: t)
        }
        XCTAssertNil(LiveSet(m).ballScore)
        let back = try JSONDecoder().decode(LiveSet.self, from: JSONEncoder().encode(LiveSet(m)))
        XCTAssertEqual(back, LiveSet(m))
    }

    func testProgressOverTheWeeks() throws {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let history = SampleHistory.make(count: 15, now: now)
        XCTAssertEqual(history.count, 15)
        XCTAssertGreaterThan(history.first!.date, history.last!.date)
        let report = ProgressReport(records: history, now: now)
        XCTAssertEqual(report.sets.count, 15)
        XCTAssertLessThan(report.sets.first!.date, report.sets.last!.date)
        // The player got better: the last sets score more than the first.
        let scores = report.sets.compactMap(\.score)
        let first = scores.prefix(5).reduce(0, +) / 5, last = scores.suffix(5).reduce(0, +) / 5
        XCTAssertGreaterThan(last, first)
        // Weakest first; every target played has balls; the strokes in their order.
        XCTAssertFalse(report.targets.isEmpty)
        XCTAssertEqual(report.targets.map(\.points), report.targets.map(\.points).sorted())
        XCTAssertEqual(report.targets.reduce(0) { $0 + $1.balls }, history.reduce(0) { $0 + ($1.log?.count ?? 0) })
        // Each spot of a layout has words of its own, the two middle pods both "Deep elbow" included.
        for spots in Dictionary(grouping: report.targets, by: { TableLayout.of(slot: $0.id) }).values {
            XCTAssertEqual(Set(spots.map(\.place)).count, spots.count, spots.map(\.place).joined(separator: ", "))
        }
        let order = ["Forehand", "Pivot forehand", "Backhand"]
        XCTAssertFalse(report.strokes.isEmpty)
        XCTAssertEqual(report.strokes.map(\.name), order.filter { n in report.strokes.contains { $0.name == n } })
        let parts = try XCTUnwrap(report.breakdown)
        XCTAssertLessThanOrEqual(parts.position, 60)
        // Where you stood, stroke by stroke: as many places as balls seen, the mean of them all.
        XCTAssertEqual(report.spreads.map(\.stroke), report.strokes.map(\.name))
        for spread in report.spreads {
            let all = history.reversed().flatMap { $0.log ?? [] }.filter { $0.strokeName == spread.stroke }.compactMap(\.offset)
            XCTAssertEqual(spread.balls, all.count)
            XCTAssertEqual(spread.offsets, Array(all.suffix(ProgressReport.Spread.kept)))
            XCTAssertEqual(spread.mean.x, all.map(\.x).reduce(0, +) / Double(all.count), accuracy: 1e-9)
            XCTAssertLessThan(spread.mean.length, 25)
        }
        // This week and the one before.
        XCTAssertGreaterThan(report.thisWeek.sets, 0)
        XCTAssertGreaterThan(report.lastWeek.sets, 0)
        XCTAssertNotNil(report.thisWeek.score)
        XCTAssertEqual(report.period.sets, 15)
        XCTAssertEqual(report.period.balls, history.reduce(0) { $0 + $1.balls })
        XCTAssertNotNil(report.period.distance)
        XCTAssertNotNil(report.period.lockTime)
        // Only the last fortnight.
        let recent = ProgressReport(records: history, since: now.addingTimeInterval(-14 * 86_400), now: now)
        XCTAssertLessThan(recent.sets.count, report.sets.count)
        XCTAssertEqual(recent.period.sets, history.filter { $0.date >= now.addingTimeInterval(-14 * 86_400) }.count)
    }

    func testDaysInARow() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Paris")!
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        func set(_ daysAgo: Int) -> SessionRecord {
            SessionRecord(date: now.addingTimeInterval(-Double(daysAgo) * 86_400), duration: 60, layout: .sixAndSix, interval: 1.25,
                          balls: 10, tracked: false, stats: SessionStats())
        }
        XCTAssertEqual(ProgressReport(records: [set(0), set(1), set(2), set(4)], now: now, calendar: calendar).streak, 3)
        XCTAssertEqual(ProgressReport(records: [set(1), set(2)], now: now, calendar: calendar).streak, 2)
        XCTAssertEqual(ProgressReport(records: [set(3)], now: now, calendar: calendar).streak, 0)
        XCTAssertEqual(ProgressReport(records: [], now: now, calendar: calendar).streak, 0)
    }

    func testWhereYouStoodInWords() {
        XCTAssertEqual(Words.offset(Vec2(-2.4, 3.2)), "3 cm behind, 2 cm left")
        XCTAssertEqual(Words.offset(Vec2(5, -1)), "1 cm in front, 5 cm right")
        XCTAssertEqual(Words.offset(Vec2(0.3, -0.2)), "On the spot")
        XCTAssertEqual(Words.offset(Vec2(0, 7)), "7 cm behind")
    }

    func testEachBallKeepsWhereYouStood() throws {
        let r = try XCTUnwrap(SampleHistory.play(settings: DrillSettings(), level: .average, seed: 21, date: Date()))
        let log = try XCTUnwrap(r.log)
        for b in log {
            if let o = b.offset, let d = b.distance {
                XCTAssertEqual(o.length, d, accuracy: 1e-9)
            } else {
                XCTAssertTrue(b.misses.contains(.notSeen))
            }
        }
        XCTAssertTrue(log.contains { $0.offset != nil })
    }

    func testTheTrendLine() {
        let t = ProgressReport.trend([50, nil, 70, 90, 30], window: 3)
        XCTAssertEqual(t.count, 5)
        XCTAssertEqual(t[0], 50)
        XCTAssertEqual(t[1], 50)
        XCTAssertEqual(t[2], 60)
        XCTAssertEqual(t[3]!, 70, accuracy: 1e-9)
        XCTAssertEqual(t[4]!, 190.0 / 3, accuracy: 1e-9)
        XCTAssertEqual(ProgressReport.trend([nil, nil]), [nil, nil])
    }
}
