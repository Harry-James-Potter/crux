import XCTest
@testable import CruxKit

final class RemoteTests: XCTestCase {
    /// A set halfway through, with the demo player: a ball in play, judgements, lights.
    func playedSet(hiit: Bool = false) -> DrillMachine {
        var s = DrillSettings()
        if hiit {
            s.mode = .hiit
            s.work = 5
            s.rest = 10
            s.rounds = 2
        }
        var m = DrillMachine(settings: s, tracking: true, seed: 5)
        var player = SimulatedPlayer(level: .average, seed: 8)
        var at = SimulatedPlayer.ready(rightHanded: true)
        var t = 0.0
        m.start(at: t)
        for _ in 0 ..< 60 * 10 {
            t += 1.0 / 60
            if m.ball != nil, let bt = m.ballTime {
                at = player.hips(at: bt)
                m.see(Pose(time: t, hips: at, wrist: player.wrist(at: bt)))
            }
            for e in m.tick(at: t) {
                if case .ball = e, let b = m.ball { player.plan(b.shot, interval: s.interval, tolerance: s.tolerance, from: at) }
            }
        }
        return m
    }

    func roundTrip(_ message: RemoteMessage) throws -> RemoteMessage? {
        var reader = RemoteWire.Reader()
        return try reader.push(RemoteWire.frame(message)).first
    }

    func testTheLiveSetIsWhatTheMachineShows() throws {
        let m = playedSet()
        let live = LiveSet(m)
        XCTAssertEqual(live.phase, .running)
        XCTAssertEqual(live.balls, m.balls)
        XCTAssertGreaterThan(live.balls, 3)
        XCTAssertEqual(live.stats, m.stats)
        XCTAssertEqual(live.lights, m.lights)
        XCTAssertEqual(live.position, m.position)
        XCTAssertEqual(live.ball, m.ball)
        XCTAssertTrue(live.isRunning && live.isActive)
        XCTAssertNil(live.measured)

        let state = RemoteState(sessionOpen: true, live: live, pods: "12 pods", ready: ["n1", "n2"], demo: true, seesYou: false,
                                tableMarked: true)
        XCTAssertEqual(try roundTrip(.state(state)), .state(state))
    }

    func testARestGoesAcrossToo() throws {
        let m = playedSet(hiit: true)
        XCTAssertEqual(m.phase, .rest)
        let live = LiveSet(m)
        XCTAssertTrue(live.resting && live.isActive)
        XCTAssertEqual(live.round, 1)
        XCTAssertEqual(live.restLeft, m.restLeft, accuracy: 1e-12)
        let back = try roundTrip(.state(RemoteState(sessionOpen: true, live: live, pods: "", ready: [], demo: false,
                                                    seesYou: true, tableMarked: true)))
        guard case let .state(state)? = back else { return XCTFail("No state came back") }
        XCTAssertEqual(state.live, live)
    }

    func testCommandsAndPicturesGoAcross() throws {
        var s = DrillSettings()
        s.interval = 1.5
        s.mode = .hiit
        for c: RemoteCommand in [.start(s), .measure(s), .pause, .resume, .stop, .again, .close, .useStance, .pictures(true)] {
            XCTAssertEqual(try roundTrip(.command(c)), .command(c))
        }
        let picture = RemotePicture(jpeg: Data((0 ..< 300).map { UInt8($0 % 256) }), hips: Vec2(0.5, 0.6), wrist: nil,
                                    corners: [Vec2(0.3, 0.5), Vec2(0.7, 0.5), Vec2(0.9, 0.6), Vec2(0.1, 0.6)])
        XCTAssertEqual(try roundTrip(.picture(picture)), .picture(picture))
        XCTAssertEqual(try roundTrip(.hello(RemoteHello(device: "iPad"))), .hello(RemoteHello(device: "iPad", version: 1)))
    }

    func testMessagesArriveInPiecesOfAnySize() throws {
        let messages: [RemoteMessage] = [.hello(RemoteHello(device: "iPhone")), .command(.pause),
                                         .state(RemoteState(sessionOpen: false, live: LiveSet(playedSet()), pods: "6 pods",
                                                            ready: [], demo: false, seesYou: true, tableMarked: false)),
                                         .command(.resume)]
        var bytes = Data()
        for m in messages { bytes.append(try RemoteWire.frame(m)) }
        // One byte at a time…
        var reader = RemoteWire.Reader()
        var got: [RemoteMessage] = []
        for b in bytes { got += try reader.push(Data([b])) }
        XCTAssertEqual(got, messages)
        // …or all at once.
        var all = RemoteWire.Reader()
        XCTAssertEqual(try all.push(bytes), messages)
    }

    func testTheDrillGoesAcrossNotThePlayer() {
        var mine = DrillSettings()
        mine.stances.forehand.depth = 33
        mine.playerHeight = 190
        mine.swingSpeed = 250
        mine.lockSound = false
        var theirs = DrillSettings()
        theirs.layout = .twelve
        theirs.mode = .hiit
        theirs.interval = 1.5
        theirs.rounds = 4
        theirs.pivot = false
        theirs.tolerance = 15
        let s = mine.withDrill(from: theirs)
        XCTAssertEqual(s.layout, .twelve)
        XCTAssertEqual(s.mode, .hiit)
        XCTAssertEqual(s.interval, 1.5)
        XCTAssertEqual(s.rounds, 4)
        XCTAssertFalse(s.pivot)
        XCTAssertEqual(s.tolerance, 15)
        XCTAssertEqual(s.stances.forehand.depth, 33)
        XCTAssertEqual(s.playerHeight, 190)
        XCTAssertEqual(s.swingSpeed, 250)
        XCTAssertFalse(s.lockSound)
    }

    func testWhatCannotBeReadIsSkippedAndTooLongStops() throws {
        var bytes = Data([0, 0, 0, 5])
        bytes.append(Data("{bad}".utf8))
        bytes.append(try RemoteWire.frame(.command(.stop)))
        var reader = RemoteWire.Reader()
        XCTAssertEqual(try reader.push(bytes), [.command(.stop)])
        XCTAssertEqual(reader.skipped, 1)

        var huge = RemoteWire.Reader()
        XCTAssertThrowsError(try huge.push(Data([0x7F, 0xFF, 0xFF, 0xFF]))) { error in
            XCTAssertEqual(error as? RemoteWire.Failure, .tooLong(0x7FFF_FFFF))
        }
    }
}
