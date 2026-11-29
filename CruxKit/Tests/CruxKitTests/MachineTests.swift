import XCTest
@testable import CruxKit

final class MachineTests: XCTestCase {
    private func settings(balls: Int, judgeAt: JudgeMoment = .swing, layout: TableLayout = .sixAndSix) -> DrillSettings {
        var s = DrillSettings()
        s.ballsPerSet = balls
        s.judgeAt = judgeAt
        s.layout = layout
        return s
    }

    /// Plays a set at 60 frames a second with a simulated player (or nobody), until it ends.
    private func play(_ machine: inout DrillMachine, player: SimulatedPlayer?, hips: Bool = true, wrist: Bool = true,
                      events: inout [DrillEvent]) {
        var sim = player
        var t = 1000.0
        machine.start(at: t)
        var current = SimulatedPlayer.ready(rightHanded: true)
        var frames = 0
        while machine.phase != .finished, frames < 200_000 {
            t += 1.0 / 60
            frames += 1
            if let s = sim, machine.ball != nil, let bt = machine.ballTime {
                let h = s.hips(at: bt)
                current = h
                machine.see(Pose(time: t, hips: hips ? h : nil, wrist: wrist ? s.wrist(at: bt) : nil))
            }
            let new = machine.tick(at: t)
            events += new
            for e in new {
                if case .ball = e, let b = machine.ball {
                    sim?.plan(b.shot, interval: machine.settings.interval, tolerance: machine.settings.tolerance, from: current)
                }
            }
        }
    }

    func testLightsOnlyWithoutTheCamera() {
        var m = DrillMachine(settings: settings(balls: 8), tracking: false, seed: 1)
        XCTAssertEqual(m.phase, .idle)
        var t = 0.0
        m.start(at: t)
        XCTAssertEqual(m.phase, .countdown(3))
        // Three seconds of countdown, then a ball every 1.25 s.
        var balls = 0
        var targets: [String] = []
        while m.phase != .finished, t < 60 {
            t += 1.0 / 60
            for e in m.tick(at: t) {
                if case .ball = e {
                    balls += 1
                    let b = m.ball!
                    targets.append(b.target.id)
                    XCTAssertEqual(m.lights[b.target.id], .target)
                    XCTAssertEqual(m.lights[b.from!.id], .from)
                    XCTAssertEqual(m.lights.values.filter { $0 != .off }.count, 2)
                    XCTAssertEqual(b.target.half, .near)
                    XCTAssertEqual(b.from?.half, .far)
                }
            }
        }
        XCTAssertEqual(balls, 8)
        XCTAssertEqual(m.balls, 8)
        XCTAssertEqual(m.stats.reps, 0)
        XCTAssertEqual(t, 3 + 8 * 1.25, accuracy: 0.1)
        XCTAssertTrue(m.lights.values.allSatisfy { $0 == .off })
        for (a, b) in zip(targets, targets.dropFirst()) { XCTAssertNotEqual(a, b) }
        XCTAssertEqual(m.record(date: Date())?.balls, 8)
    }

    func testAnAccuratePlayerGetsMostBallsGood() {
        var m = DrillMachine(settings: settings(balls: 40), tracking: true, seed: 42)
        var events: [DrillEvent] = []
        play(&m, player: SimulatedPlayer(level: .accurate, seed: 3), events: &events)
        XCTAssertEqual(m.phase, .finished)
        XCTAssertEqual(m.balls, 40)
        XCTAssertEqual(m.stats.reps, 40)
        XCTAssertEqual(m.stats.count(.noSwing), 0, "every swing was seen")
        XCTAssertEqual(m.stats.count(.notSeen), 0)
        XCTAssertGreaterThan(m.stats.goodRate ?? 0, 0.7)
        XCTAssertEqual(m.recent.count, 10)
        let locks = events.filter { $0 == .locked }.count
        XCTAssertGreaterThanOrEqual(locks, m.stats.good)
        XCTAssertLessThanOrEqual(locks, 40)
        XCTAssertNotNil(m.stats.averageLock)
    }

    func testASloppyPlayerMissesMore() {
        var accurate = DrillMachine(settings: settings(balls: 40), tracking: true, seed: 5)
        var sloppy = DrillMachine(settings: settings(balls: 40), tracking: true, seed: 5)
        var events: [DrillEvent] = []
        play(&accurate, player: SimulatedPlayer(level: .accurate, seed: 9), events: &events)
        play(&sloppy, player: SimulatedPlayer(level: .sloppy, seed: 9), events: &events)
        XCTAssertLessThan(sloppy.stats.good, accurate.stats.good)
        XCTAssertNotNil(sloppy.stats.topMiss)
    }

    func testNobodySeen() {
        var m = DrillMachine(settings: settings(balls: 5), tracking: true, seed: 2)
        var events: [DrillEvent] = []
        play(&m, player: nil, events: &events)
        XCTAssertEqual(m.stats.reps, 5)
        XCTAssertEqual(m.stats.count(.notSeen), 5)
        XCTAssertEqual(m.stats.good, 0)
    }

    func testWithoutAWristEveryBallIsANoSwing() {
        var m = DrillMachine(settings: settings(balls: 6), tracking: true, seed: 2)
        var events: [DrillEvent] = []
        play(&m, player: SimulatedPlayer(level: .accurate, seed: 1), wrist: false, events: &events)
        XCTAssertEqual(m.stats.count(.noSwing), 6)
    }

    func testOnTheBeatNoSwingIsNeeded() {
        var m = DrillMachine(settings: settings(balls: 20, judgeAt: .beat), tracking: true, seed: 8)
        var events: [DrillEvent] = []
        play(&m, player: SimulatedPlayer(level: .accurate, seed: 4), wrist: false, events: &events)
        XCTAssertEqual(m.stats.reps, 20)
        XCTAssertEqual(m.stats.count(.noSwing), 0)
        XCTAssertGreaterThan(m.stats.goodRate ?? 0, 0.6)
    }

    func testTwelveOnMySide() {
        var m = DrillMachine(settings: settings(balls: 20, layout: .twelve), tracking: true, seed: 3)
        var events: [DrillEvent] = []
        play(&m, player: SimulatedPlayer(level: .accurate, seed: 2), events: &events)
        XCTAssertEqual(m.stats.reps, 20)
        XCTAssertGreaterThan(m.stats.goodRate ?? 0, 0.6)
    }

    func testOnlySpotsWithAPodAreUsed() {
        let near: Set<String> = ["six.near.0", "six.near.5"]
        var m = DrillMachine(settings: settings(balls: 12), tracking: false, available: near.union(["six.far.2"]), seed: 4)
        var t = 0.0
        m.start(at: t)
        var seen = Set<String>()
        while m.phase != .finished, t < 60 {
            t += 1.0 / 60
            for e in m.tick(at: t) {
                if case .ball = e, let b = m.ball {
                    seen.insert(b.target.id)
                    XCTAssertEqual(b.from?.id, "six.far.2")
                }
            }
        }
        XCTAssertEqual(seen, near)
    }

    func testPauseStopsTheClock() {
        var m = DrillMachine(settings: settings(balls: 0), tracking: false, seed: 1)
        var t = 0.0
        m.start(at: t)
        while t < 5 {
            t += 0.05
            _ = m.tick(at: t)
        }
        let clock = m.clock
        let number = m.ball?.number
        m.pause(at: t)
        XCTAssertEqual(m.phase, .paused)
        XCTAssertTrue(m.lights.values.allSatisfy { $0 == .off })
        while t < 20 {
            t += 0.05
            _ = m.tick(at: t)
        }
        XCTAssertEqual(m.clock, clock, accuracy: 1e-9)
        XCTAssertEqual(m.ball?.number, number)
        m.resume(at: t)
        t += 0.05
        _ = m.tick(at: t)
        XCTAssertEqual(m.clock, clock + 0.05, accuracy: 1e-9)
        XCTAssertEqual(m.lights.values.filter { $0 != .off }.count, 2)
        XCTAssertEqual(m.stop(at: t), [.finished])
        XCTAssertEqual(m.phase, .finished)
        XCTAssertEqual(m.stop(at: t), [])
    }

    func testHIIT() {
        var s = settings(balls: 30)
        s.mode = .hiit
        s.work = 10
        s.rest = 5
        s.rounds = 3
        var m = DrillMachine(settings: s, tracking: true, seed: 9)
        XCTAssertTrue(m.hiit)
        XCTAssertEqual(m.ballsPerRound, 8)
        var player = SimulatedPlayer(level: .accurate, seed: 4)
        var current = SimulatedPlayer.ready(rightHanded: true)
        var events: [DrillEvent] = []
        var flashes = 0
        var sawRest = false
        var t = 0.0
        m.start(at: t)
        while m.phase != .finished, t < 120 {
            t += 1.0 / 60
            if m.ball != nil, let bt = m.ballTime {
                current = player.hips(at: bt)
                m.see(Pose(time: t, hips: current, wrist: player.wrist(at: bt)))
            }
            let new = m.tick(at: t)
            events += new
            for e in new {
                if case .ball = e, let b = m.ball { player.plan(b.shot, interval: s.interval, tolerance: s.tolerance, from: current) }
            }
            if m.phase == .rest {
                sawRest = true
                XCTAssertNil(m.ball)
                XCTAssertTrue(m.resting)
                if m.lights.values.allSatisfy({ $0 == .cue }) { flashes += 1 } else { XCTAssertTrue(m.lights.values.allSatisfy { $0 == .off }) }
            }
        }
        XCTAssertTrue(sawRest)
        XCTAssertEqual(m.balls, 24)
        XCTAssertEqual(m.stats.reps, 24)
        XCTAssertEqual(m.rounds.map(\.balls), [8, 8, 8])
        XCTAssertEqual(m.rounds.map(\.reps), [8, 8, 8])
        XCTAssertEqual(m.rounds.map(\.good).reduce(0, +), m.stats.good)
        XCTAssertEqual(events.filter { if case .work = $0 { return true } else { return false } }, [.work(1), .work(2), .work(3)])
        XCTAssertEqual(events.filter { if case .rest = $0 { return true } else { return false } }, [.rest(1), .rest(2)])
        XCTAssertEqual(events.filter { $0 == .cue }.count, 6)
        XCTAssertGreaterThan(flashes, 60)
        XCTAssertEqual(m.clock, 3 * 10 + 2 * 5, accuracy: 0.6)
        let r = m.record(date: Date())
        XCTAssertEqual(r?.hiit?.rounds.count, 3)
        XCTAssertEqual(r?.hiit?.perRound, 8)
    }

    func testPauseInARest() {
        var s = settings(balls: 30)
        s.mode = .hiit
        s.work = 5
        s.rest = 10
        s.rounds = 2
        var m = DrillMachine(settings: s, tracking: false, seed: 2)
        var t = 0.0
        m.start(at: t)
        while m.phase != .rest, t < 30 {
            t += 1.0 / 60
            _ = m.tick(at: t)
        }
        XCTAssertEqual(m.phase, .rest)
        XCTAssertEqual(m.round, 1)
        for _ in 0..<60 { t += 1.0 / 60; _ = m.tick(at: t) }
        let left = m.restLeft
        m.pause(at: t)
        XCTAssertTrue(m.resting)
        for _ in 0..<120 { t += 1.0 / 60; _ = m.tick(at: t) }
        XCTAssertEqual(m.restLeft, left, accuracy: 1e-9)
        m.resume(at: t)
        XCTAssertEqual(m.phase, .rest)
        while m.phase == .rest, t < 60 { t += 1.0 / 60; _ = m.tick(at: t) }
        XCTAssertEqual(m.phase, .running)
        XCTAssertEqual(m.round, 2)
        XCTAssertNotNil(m.workLeft)
    }

    func testMeasuringYourStance() {
        var s = settings(balls: 30)
        s.pivot = false
        var m = DrillMachine(settings: s, tracking: true, measuring: true, seed: 6)
        var events: [DrillEvent] = []
        play(&m, player: SimulatedPlayer(level: .accurate, seed: 6), events: &events)
        XCTAssertGreaterThan(m.calibrator.count(.forehand) + m.calibrator.count(.backhand), 20)
        let measured = m.calibrator.result(base: .standard)
        if m.calibrator.count(.forehand) >= StanceCalibrator.needed {
            XCTAssertEqual(measured.forehand.lateral, 45, accuracy: 6)
            XCTAssertEqual(measured.forehand.depth, 15, accuracy: 6)
        }
    }
}
