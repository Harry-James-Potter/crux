import XCTest
@testable import CruxKit

final class TableTests: XCTestCase {
    func testLayouts() {
        XCTAssertEqual(TableLayout.sixAndSix.slots.count, 12)
        XCTAssertEqual(TableLayout.sixAndSix.farSlots.count, 6)
        XCTAssertEqual(TableLayout.sixAndSix.nearSlots.count, 6)
        XCTAssertEqual(TableLayout.twelve.slots.count, 12)
        XCTAssertTrue(TableLayout.twelve.farSlots.isEmpty)
        XCTAssertEqual(Set(TableLayout.sixAndSix.slots.map(\.id)).count, 12)
        XCTAssertEqual(Set(TableLayout.twelve.slots.map(\.id)).count, 12)

        let near = TableLayout.sixAndSix.nearSlots
        XCTAssertEqual(near.map(\.position.x), [12.7, 64, 88.5, 139.8, 4.5, 148])
        XCTAssertEqual(near.map(\.position.y), [269.5, 269.5, 269.5, 269.5, 205, 205])
        XCTAssertEqual(near.filter(\.onSideLine).map(\.name), ["Left side", "Right side"])
        XCTAssertEqual(TableLayout.sixAndSix.farSlots.map(\.position.y), [4.5, 4.5, 4.5, 4.5, 69, 69])

        let twelve = TableLayout.twelve.slots
        XCTAssertEqual(twelve.prefix(6).map(\.position.x), [12.7, 38.1, 63.5, 89, 114.4, 139.8])
        XCTAssertEqual(twelve[6].position, Vec2(4.5, 205))
        XCTAssertEqual(twelve[11].position, Vec2(148, 205))
        XCTAssertEqual(twelve.map(\.name).last, "Middle 6")
        XCTAssertEqual(TableLayout.twelve.origin, Vec2(76.25, -40))
    }

    func testSlotsKnowTheirLayout() {
        XCTAssertEqual(TableLayout.of(slot: "six.near.3"), .sixAndSix)
        XCTAssertEqual(TableLayout.of(slot: "twelve.near.11"), .twelve)
        XCTAssertNil(TableLayout.of(slot: "sixty.near.1"))
        XCTAssertEqual(TableLayout.sixAndSix.slot("six.far.4")?.name, "Far left side")
    }

    func testPlacingPods() {
        var p = Placement()
        p.place("A", at: "six.near.0")
        p.place("B", at: "six.near.1")
        p.place("A", at: "twelve.near.5")
        XCTAssertEqual(p.pod(at: "six.near.0"), "A")
        XCTAssertEqual(p.slot(of: "A", in: .twelve)?.id, "twelve.near.5")
        // A pod moves within a layout, and takes the spot from the pod that had it.
        p.place("A", at: "six.near.1")
        XCTAssertNil(p.pod(at: "six.near.0"))
        XCTAssertEqual(p.pod(at: "six.near.1"), "A")
        XCTAssertNil(p.slot(of: "B", in: .sixAndSix))
        XCTAssertEqual(p.placed(.sixAndSix), 1)
        XCTAssertEqual(p.firstFree(.sixAndSix)?.id, "six.far.0")
        XCTAssertEqual(p.ready(.sixAndSix, connected: ["A"]), ["six.near.1"])
        XCTAssertEqual(p.ready(.sixAndSix, connected: []), [])
        p.clear(.sixAndSix)
        XCTAssertEqual(p.placed(.sixAndSix), 0)
        XCTAssertEqual(p.placed(.twelve), 1)
        p.remove("A")
        XCTAssertEqual(p.placed(.twelve), 0)
    }

    func testPodsThatStayPutKeepLightingInTheOtherLayout() {
        // 6 + 6's near half and 12's end line and middle share six places.
        let twins = TableLayout.sixAndSix.slots.map { TableLayout.twelve.twin(of: $0)?.id }
        XCTAssertEqual(twins, [nil, nil, nil, nil, nil, nil,
                               "twelve.near.0", "twelve.near.2", "twelve.near.3", "twelve.near.5", "twelve.near.6", "twelve.near.11"])
        var p = Placement()
        for (i, s) in TableLayout.sixAndSix.slots.enumerated() { p.place("P\(i)", at: s.id) }
        // Moving to 12 on my side: the near half's pods have their spots there at once, the far half's are to place.
        XCTAssertEqual(p.carry(to: .twelve), 6)
        XCTAssertEqual(p.placed(.twelve), 6)
        XCTAssertEqual(p.pod(at: "twelve.near.0"), "P6")
        XCTAssertEqual(p.pod(at: "twelve.near.2"), "P7")
        XCTAssertEqual(p.pod(at: "twelve.near.6"), "P10")
        XCTAssertEqual(p.firstFree(.twelve)?.id, "twelve.near.1")
        XCTAssertEqual(p.placed(.sixAndSix), 12)
        XCTAssertEqual(p.carry(to: .twelve), 0)
        // A spot already given, and a pod that has a spot, are left alone.
        var q = Placement()
        q.place("A", at: "six.near.0")
        q.place("B", at: "six.near.1")
        q.place("X", at: "twelve.near.0")
        q.place("B", at: "twelve.near.9")
        XCTAssertEqual(q.carry(to: .twelve), 0)
        XCTAssertEqual(q.pod(at: "twelve.near.0"), "X")
        XCTAssertEqual(q.slot(of: "B", in: .twelve)?.id, "twelve.near.9")
        // And back: 12's pods on the shared places have them in 6 + 6.
        var r = Placement()
        r.place("E", at: "twelve.near.5")
        r.place("M", at: "twelve.near.11")
        r.place("N", at: "twelve.near.8")
        XCTAssertEqual(r.carry(to: .sixAndSix), 2)
        XCTAssertEqual(r.pod(at: "six.near.3"), "E")
        XCTAssertEqual(r.pod(at: "six.near.5"), "M")
    }
}

final class ShotTests: XCTestCase {
    func testZonesFollowTheRacketHand() {
        let near = TableLayout.sixAndSix.nearSlots
        let right = near.map { Shot.zone(of: $0.position, onSideLine: $0.onSideLine, rightHanded: true) }
        XCTAssertEqual(right, [.backhand, .elbow, .elbow, .forehand, .wideBackhand, .wideForehand])
        let left = near.map { Shot.zone(of: $0.position, onSideLine: $0.onSideLine, rightHanded: false) }
        XCTAssertEqual(left, [.forehand, .elbow, .elbow, .backhand, .wideForehand, .wideBackhand])
    }

    func testPlaces() {
        func place(_ x: Double, _ y: Double, side: Bool = false, right: Bool = true) -> String {
            let p = Vec2(x, y)
            return Shot.name(of: p, zone: Shot.zone(of: p, onSideLine: side, rightHanded: right), rightHanded: right)
        }
        XCTAssertEqual(place(12.7, 269.5), "Deep backhand corner")
        XCTAssertEqual(place(139.8, 269.5), "Deep forehand corner")
        XCTAssertEqual(place(64, 269.5), "Deep elbow")
        XCTAssertEqual(place(63.5, 205), "Half-long elbow")
        XCTAssertEqual(place(38.1, 269.5), "Deep backhand")
        XCTAssertEqual(place(148, 205, side: true), "Wide forehand")
        XCTAssertEqual(place(148, 205, side: true, right: false), "Wide backhand")
    }

    /// Reference values from the drill's prototype (core.js): you stand beside the ball and behind it along its path.
    func testWideForehand() throws {
        let s = try XCTUnwrap(Shot(from: Vec2(64, 4.5), to: Vec2(148, 205), onSideLine: true, rightHanded: true, pivot: true,
                                   stances: .standard))
        XCTAssertEqual(s.zone, .wideForehand)
        XCTAssertEqual(s.stroke, .forehand)
        XCTAssertFalse(s.pivot)
        XCTAssertEqual(s.side, -1)
        XCTAssertEqual(s.contact.x, 181.09725685785537, accuracy: 1e-9)
        XCTAssertEqual(s.contact.y, 284, accuracy: 1e-9)
        XCTAssertEqual(s.ideal.x, 145.3887257591332, accuracy: 1e-9)
        XCTAssertEqual(s.ideal.y, 315.2234015887377, accuracy: 1e-9)
        XCTAssertEqual(s.direction.x, 0.38641115778327384, accuracy: 1e-12)
        XCTAssertEqual(s.place, "Wide forehand")
        XCTAssertEqual(s.strokeName, "Forehand")
        let st = s.stance(of: s.ideal)
        XCTAssertEqual(st.lateral, 45, accuracy: 1e-9)
        XCTAssertEqual(st.depth, 15, accuracy: 1e-9)
    }

    func testPivotOrBackhand() throws {
        let pivot = try XCTUnwrap(Shot(from: Vec2(64, 4.5), to: Vec2(12.7, 269.5), onSideLine: false, rightHanded: true, pivot: true,
                                       stances: .standard))
        XCTAssertEqual(pivot.stroke, .forehand)
        XCTAssertTrue(pivot.pivot)
        XCTAssertEqual(pivot.strokeName, "Pivot forehand")
        XCTAssertEqual(pivot.contact.y, 338.2241212887621, accuracy: 1e-9)
        XCTAssertEqual(pivot.ideal.x, -47.63459176539808, accuracy: 1e-9)
        XCTAssertEqual(pivot.ideal.y, 344.3981777916042, accuracy: 1e-9)

        let backhand = try XCTUnwrap(Shot(from: Vec2(64, 4.5), to: Vec2(12.7, 269.5), onSideLine: false, rightHanded: true,
                                          pivot: false, stances: .standard))
        XCTAssertEqual(backhand.stroke, .backhand)
        XCTAssertEqual(backhand.side, 1)
        XCTAssertEqual(backhand.ideal.x, 11.366270422428354, accuracy: 1e-9)
        XCTAssertEqual(backhand.ideal.y, 371.0983324932742, accuracy: 1e-9)
        // Behind the ball's line: the ball comes at you, in front, 18 cm to your backhand side.
        let st = backhand.stance(of: backhand.ideal)
        XCTAssertEqual(st.lateral, 18, accuracy: 1e-9)
        XCTAssertEqual(st.depth, 30, accuracy: 1e-9)
    }

    /// A diagonal ball to the wide backhand: the place to stand is behind its line, not beside it.
    func testADiagonalBallComesInFrontOfYou() throws {
        let s = try XCTUnwrap(Shot(from: Vec2(140, 4.5), to: Vec2(4.5, 205), onSideLine: true, rightHanded: true, pivot: true,
                                   stances: .standard))
        XCTAssertEqual(s.stroke, .backhand)
        let toYou = s.ideal - s.contact
        // Along the ball's path, 30 cm; square to it, 18 cm (to the right of its line, for a right-hander's backhand).
        XCTAssertEqual(toYou.x * s.direction.x + toYou.y * s.direction.y, 30, accuracy: 1e-9)
        XCTAssertEqual(toYou.x * s.direction.y - toYou.y * s.direction.x, 18, accuracy: 1e-9)
        XCTAssertEqual(toYou.length, (18.0 * 18 + 30 * 30).squareRoot(), accuracy: 1e-9)
    }

    func testLeftHandedFromTheMiddle() throws {
        let s = try XCTUnwrap(Shot(from: TableLayout.twelve.origin, to: Vec2(63.5, 205), onSideLine: false, rightHanded: false,
                                   pivot: true, stances: .standard))
        XCTAssertEqual(s.zone, .elbow)
        XCTAssertEqual(s.side, 1)
        XCTAssertEqual(s.ideal.x, 103.54840611330248, accuracy: 1e-9)
        XCTAssertEqual(s.ideal.y, 301.3184013407098, accuracy: 1e-9)
    }

    func testABallMustComeTowardYou() {
        XCTAssertNil(Shot(from: Vec2(50, 250), to: Vec2(60, 205), onSideLine: false, rightHanded: true, pivot: true, stances: .standard))
    }
}
