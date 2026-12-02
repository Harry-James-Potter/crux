import XCTest
@testable import CruxKit

final class SettingsTests: XCTestCase {
    func testSettingsRoundTripAndOlderFiles() throws {
        var s = DrillSettings()
        s.layout = .twelve
        s.interval = 1.5
        s.rightHanded = false
        s.stances.forehand = Stance(lateral: 50, depth: 20)
        let data = try JSONEncoder().encode(s)
        XCTAssertEqual(try JSONDecoder().decode(DrillSettings.self, from: data), s)

        // Saved before most settings existed: the rest takes its default.
        let old = try JSONDecoder().decode(DrillSettings.self, from: Data(#"{"layout":"twelve","interval":0.2}"#.utf8))
        XCTAssertEqual(old.layout, .twelve)
        XCTAssertEqual(old.interval, 0.6)
        XCTAssertEqual(old.tolerance, 10)
        XCTAssertEqual(old.stances, .standard)
        XCTAssertEqual(old.judgeAt, .swing)
        let empty = try JSONDecoder().decode(DrillSettings.self, from: Data("{}".utf8))
        XCTAssertEqual(empty, DrillSettings())
        XCTAssertEqual(old.mode, .set)
        XCTAssertEqual(old.rounds, 8)
    }

    func testHIITSettings() throws {
        var s = DrillSettings()
        XCTAssertEqual(s.ballsPerRound, 24)
        XCTAssertEqual(s.hiitLength, 8 * 24 * 1.25 + 7 * 15, accuracy: 1e-9)
        s.interval = 1.5
        s.work = 20
        XCTAssertEqual(s.ballsPerRound, 13)
        s.mode = .hiit
        let back = try JSONDecoder().decode(DrillSettings.self, from: JSONEncoder().encode(s))
        XCTAssertEqual(back, s)
        let wild = try JSONDecoder().decode(DrillSettings.self, from: Data(#"{"work":1,"rounds":0,"rest":-3}"#.utf8))
        XCTAssertEqual(wild.work, 5)
        XCTAssertEqual(wild.rounds, 1)
        XCTAssertEqual(wild.rest, 0)
    }

    func testWords() {
        XCTAssertEqual(Words.seconds(1.25), "1.25 s")
        XCTAssertEqual(Words.seconds(1.5), "1.5 s")
        XCTAssertEqual(Words.seconds(2), "2 s")
        XCTAssertEqual(Words.clock(192.7), "3:12")
        XCTAssertEqual(Words.clock(5), "0:05")
        XCTAssertEqual(Words.percent(0.792), "79%")
        XCTAssertEqual(Words.centimetres(23.6), "24 cm")
        XCTAssertEqual(Words.plural(1, "ball"), "1 ball")
        XCTAssertEqual(Words.setLength(0), "No limit")
        XCTAssertEqual(Words.setLength(30), "30 balls")
    }

    func testPlanner() {
        var p = Planner(seed: 11)
        var last: String?
        var targets = Set<String>()
        var froms = Set<String>()
        for _ in 0..<300 {
            let pick = p.next(layout: .sixAndSix, available: nil)!
            XCTAssertNotEqual(pick.target.id, last)
            last = pick.target.id
            targets.insert(pick.target.id)
            froms.insert(pick.from!.id)
        }
        XCTAssertEqual(targets.count, 6)
        XCTAssertEqual(froms.count, 6)

        var twelve = Planner(seed: 1)
        let pick = twelve.next(layout: .twelve, available: nil)!
        XCTAssertNil(pick.from)
        XCTAssertNil(twelve.next(layout: .twelve, available: []))
        // A single spot: it has to repeat.
        XCTAssertEqual(twelve.next(layout: .twelve, available: ["twelve.near.3"])?.target.id, "twelve.near.3")
        XCTAssertEqual(twelve.next(layout: .twelve, available: ["twelve.near.3"])?.target.id, "twelve.near.3")
    }

    func testStanceCalibrator() throws {
        let shot = try XCTUnwrap(Shot(from: Vec2(64, 4.5), to: Vec2(148, 205), onSideLine: true, rightHanded: true, pivot: true,
                                      stances: .standard))
        var c = StanceCalibrator()
        // Where you stood, as a stance: beside the ball and behind it, along its path.
        func at(_ lat: Double, _ dep: Double) -> Vec2 {
            let u = shot.direction
            return Vec2(shot.contact.x + shot.side * lat * u.y + dep * u.x, shot.contact.y - shot.side * lat * u.x + dep * u.y)
        }
        for (lat, dep) in [(40.0, 20.0), (50, 10), (44, 18), (60, 25), (42, 16)] {
            c.add(position: at(lat, dep), shot: shot)
        }
        // Not a stance: on the other side of the ball.
        c.add(position: at(-40, 10), shot: shot)
        XCTAssertEqual(c.count(.forehand), 5)
        XCTAssertEqual(c.count(.backhand), 0)
        let r = c.result(base: .standard)
        XCTAssertEqual(r.forehand.lateral, 44, accuracy: 1e-9)
        XCTAssertEqual(r.forehand.depth, 18, accuracy: 1e-9)
        XCTAssertEqual(r.backhand, Stances.standard.backhand)
    }

    func testStatsAndSpreadsheet() {
        var s = SessionStats()
        s.add(Judgement(misses: [], distance: 3, locked: true, lockTime: 0.6))
        s.add(Judgement(misses: [.late, .stillMoving], distance: 14, locked: false, lockTime: nil))
        s.add(Judgement(misses: [.late], distance: 12, locked: false, lockTime: 0.9))
        XCTAssertEqual(s.reps, 3)
        XCTAssertEqual(s.good, 1)
        XCTAssertEqual(s.goodRate ?? 0, 1.0 / 3, accuracy: 1e-9)
        XCTAssertEqual(s.averageLock ?? 0, 0.75, accuracy: 1e-9)
        XCTAssertEqual(s.topMiss, .late)
        XCTAssertEqual(s.count(.stillMoving), 1)

        let r = SessionRecord(date: Date(timeIntervalSince1970: 0), duration: 61.4, layout: .sixAndSix, interval: 1.25, balls: 3,
                              tracked: true, stats: s)
        let csv = SessionRecord.csv([r, r])
        let lines = csv.split(separator: "\n")
        XCTAssertEqual(lines.count, 3)
        XCTAssertTrue(lines[0].hasPrefix("date,mode,layout,interval_s"))
        XCTAssertEqual(lines[0].split(separator: ",", omittingEmptySubsequences: false).count,
                       lines[1].split(separator: ",", omittingEmptySubsequences: false).count)
        XCTAssertTrue(lines[1].hasPrefix("1970-01-01T00:00:00Z,set,six,1.25,3,3,1,33.3,0.75,late,"))
        XCTAssertTrue(lines[1].hasSuffix(",61,,,,,"))

        let json = try? JSONEncoder().encode(r)
        XCTAssertEqual(json.flatMap { try? JSONDecoder().decode(SessionRecord.self, from: $0) }, r)

        var h = r
        h.hiit = HIITRecord(work: 30, rest: 15, perRound: 24, roundsPlanned: 8, rounds: [RoundStats(reps: 24, good: 20, balls: 24)])
        let hline = SessionRecord.csv([h]).split(separator: "\n")[1]
        XCTAssertTrue(hline.hasPrefix("1970-01-01T00:00:00Z,hiit,six,"))
        XCTAssertTrue(hline.hasSuffix(",1,61,,,,,"))
        XCTAssertEqual(h.hiit?.rounds.first?.goodRate ?? 0, 20.0 / 24, accuracy: 1e-9)
        // Saved before HIIT: no rounds.
        XCTAssertNil(try JSONDecoder().decode(SessionRecord.self, from: JSONEncoder().encode(r)).hiit)
    }

    func testPodColours() {
        XCTAssertTrue(Light.off.podColor.isOff)
        XCTAssertEqual(Light.miss.podColor, PodColor(255, 0, 0))
        // Four colours in play: the ball's line (both pods), you, good, missed.
        XCTAssertEqual(Light.from.podColor, Light.target.podColor)
        XCTAssertEqual(Light.tracker.podColor, PodColor(255, 255, 255))
        XCTAssertEqual(Light.locked.podColor, Light.good.podColor)
        XCTAssertEqual(Set([Light.target, .tracker, .good, .miss].map(\.podColor)).count, 4)
        XCTAssertEqual(Set(Light.allCases.map(\.podColor)).count, 5)
    }

    func testYourHeightPlacesYourHips() throws {
        var s = DrillSettings()
        XCTAssertEqual(s.playerHeight, 175)
        XCTAssertEqual(s.hipsAboveTable, 175 * 0.52 - 10 - 76, accuracy: 1e-9)
        s.playerHeight = 190
        XCTAssertGreaterThan(s.hipsAboveTable, 10)
        let back = try JSONDecoder().decode(DrillSettings.self, from: JSONEncoder().encode(s))
        XCTAssertEqual(back.playerHeight, 190)
        let wild = try JSONDecoder().decode(DrillSettings.self, from: Data(#"{"playerHeight":20}"#.utf8))
        XCTAssertEqual(wild.playerHeight, 100)
    }
}
