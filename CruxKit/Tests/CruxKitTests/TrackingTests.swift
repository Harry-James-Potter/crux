import XCTest
@testable import CruxKit

final class TrackingTests: XCTestCase {
    func testTrackerFollowsYouAndHoldsOn() {
        var t = Tracker()
        let spots: [Vec2?] = [Vec2(0, 300), Vec2(50, 300), nil, Vec2(100, 300)]
        XCTAssertEqual(t.update(position: Vec2(4, 300), spots: spots, target: nil), 0)
        // Past halfway, but not by enough to switch (6 cm).
        XCTAssertEqual(t.update(position: Vec2(27, 300), spots: spots, target: nil), 0)
        XCTAssertEqual(t.update(position: Vec2(28, 300), spots: spots, target: nil), 0)
        XCTAssertEqual(t.update(position: Vec2(30, 300), spots: spots, target: nil), 1)
        // A slot without a pod is never lit.
        XCTAssertEqual(t.update(position: Vec2(75, 300), spots: spots, target: nil), 1)
        XCTAssertEqual(t.update(position: Vec2(90, 300), spots: spots, target: nil), 3)
        t.reset()
        // The target wins a near tie.
        XCTAssertEqual(t.update(position: Vec2(28, 300), spots: spots, target: 0), 0)
        XCTAssertNil(t.update(position: Vec2(28, 300), spots: [nil, nil], target: 0))
    }

    private let shot = Shot(from: Vec2(64, 4.5), to: Vec2(148, 205), onSideLine: true, rightHanded: true, pivot: true,
                            stances: .standard)!

    private func judge(_ p: Vec2?, speed: Double = 0, swung: Bool = true, require: Bool = true) -> Judgement {
        Judge.judge(shot: shot, position: p, speed: speed, tolerance: 10, swung: swung, requireSwing: require,
                    stances: .standard, lockTime: 0.5)
    }

    /// A place for this ball: so far across its path (on the side of the stroke) and along it, from where it's met.
    private func at(_ lateral: Double, _ depth: Double) -> Vec2 {
        let u = shot.direction
        return shot.contact + Vec2(u.y, -u.x) * (shot.side * lateral) + u * depth
    }

    func testJudging() {
        let ideal = shot.ideal
        XCTAssertEqual(at(45, 15).distance(to: ideal), 0, accuracy: 1e-9)
        let good = judge(ideal + Vec2(3, -4))
        XCTAssertTrue(good.good)
        XCTAssertTrue(good.locked)
        XCTAssertEqual(good.distance ?? 0, 5, accuracy: 1e-9)
        XCTAssertEqual(good.lockTime, 0.5)
        XCTAssertLessThan(good.zone ?? 9, 0.5)
        // Your stroke crosses the ball's path: anywhere in the hitting zone counts, along the path most of all (15 cm
        // either way across it, from 20 cm nearer to 50 cm further back, at the 10 cm tolerance).
        for p in [at(45 + 14, 15), at(45 - 14, 15), at(45, 15 - 19), at(45, 15 + 49), at(45 + 10, 15 + 40)] {
            XCTAssertTrue(judge(p).good, "\(shot.stance(of: p))")
        }
        XCTAssertEqual(judge(at(45, 15)).zone ?? -1, 0, accuracy: 1e-9)
        XCTAssertEqual(judge(at(45 + 15, 15)).zone ?? -1, 1, accuracy: 1e-9)
        XCTAssertEqual(judge(at(45, 15 - 20)).zone ?? -1, 1, accuracy: 1e-9)
        XCTAssertEqual(judge(at(45, 15 + 50)).zone ?? -1, 1, accuracy: 1e-9)
        // Forehand, right-handed: you stand to the left of the ball. To its right is the wrong side.
        XCTAssertEqual(judge(shot.contact + Vec2(10, 15)).misses, [.wrongSide])
        // Out of the zone: the side it's furthest out on.
        XCTAssertEqual(judge(at(45 - 20, 15)).misses, [.tooClose])
        XCTAssertEqual(judge(at(45 + 20, 15)).misses, [.tooFar])
        XCTAssertEqual(judge(at(45, 15 - 25)).misses, [.late])
        XCTAssertEqual(judge(at(45, 15 + 60)).misses, [.tooFarBack])
        XCTAssertEqual(judge(at(45 + 20, 15 + 60)).misses, [.tooFar])
        // Settled before the swing: a little sway is fine, running isn't.
        XCTAssertTrue(judge(ideal, speed: 90).good)
        XCTAssertEqual(judge(ideal, speed: 120).misses, [.stillMoving])
        XCTAssertEqual(judge(ideal, swung: false).misses, [.noSwing])
        XCTAssertTrue(judge(ideal, swung: false, require: false).good)
        XCTAssertEqual(judge(nil).misses, [.notSeen])
        XCTAssertTrue(Judge.inZone(shot: shot, position: at(45, 60), tolerance: 10, stances: .standard))
        XCTAssertFalse(Judge.inZone(shot: shot, position: at(45, 70), tolerance: 10, stances: .standard))
        XCTAssertFalse(Judge.inZone(shot: shot, position: shot.contact + Vec2(10, 15), tolerance: 10, stances: .standard))
        // A wider tolerance, a wider zone.
        XCTAssertEqual(HittingZone(tolerance: 20), HittingZone(across: 30, nearer: 40, back: 100))
    }

    func testMotionTrack() throws {
        var m = MotionTrack(smoothing: 1)
        for i in 0...30 { m.add(Vec2(Double(i) * 2, 300), at: Double(i) / 60) }
        let p = try XCTUnwrap(m.position(at: 0.5))
        XCTAssertEqual(p.x, 60, accuracy: 1e-9)
        XCTAssertEqual(m.speed(at: 0.5), 120, accuracy: 1)
        XCTAssertNil(m.position(at: 2))
        // A gap starts again.
        m.add(Vec2(0, 0), at: 2)
        XCTAssertEqual(m.samples.count, 1)
        XCTAssertEqual(m.speed(at: 2), 0)
    }

    func testSwings() {
        var d = SwingDetector(threshold: 220)
        var found: [Double] = []
        var x = 0.0
        for i in 0..<120 {
            let t = Double(i) / 60
            // Slow drift, then a quick swing around t = 1 s.
            x += (t > 0.9 && t < 1.1) ? 8 : 0.5
            if let s = d.add(Vec2(x, 300), at: t) { found.append(s) }
        }
        XCTAssertEqual(found.count, 1)
        XCTAssertEqual(found.first ?? 0, 1.0, accuracy: 0.15)

        // Too slow to be a swing.
        var slow = SwingDetector(threshold: 220)
        var y = 0.0
        for i in 0..<120 {
            y += 2
            XCTAssertNil(slow.add(Vec2(y, 300), at: Double(i) / 60))
        }
    }
}
