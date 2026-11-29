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

    /// Reference values from the drill's prototype (the same formulas in Python).
    func testWideForehand() throws {
        let s = try XCTUnwrap(Shot(from: Vec2(64, 4.5), to: Vec2(148, 205), onSideLine: true, rightHanded: true, pivot: true,
                                   stances: .standard))
        XCTAssertEqual(s.zone, .wideForehand)
        XCTAssertEqual(s.stroke, .forehand)
        XCTAssertFalse(s.pivot)
        XCTAssertEqual(s.side, -1)
        XCTAssertEqual(s.contact.x, 181.09725685785537, accuracy: 1e-9)
        XCTAssertEqual(s.contact.y, 284, accuracy: 1e-9)
        XCTAssertEqual(s.ideal.x, 136.09725685785537, accuracy: 1e-9)
        XCTAssertEqual(s.ideal.y, 299, accuracy: 1e-9)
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
        XCTAssertEqual(pivot.ideal.x, -45.60395253627733, accuracy: 1e-9)
        XCTAssertEqual(pivot.ideal.y, 353.2241212887621, accuracy: 1e-9)

        let backhand = try XCTUnwrap(Shot(from: Vec2(64, 4.5), to: Vec2(12.7, 269.5), onSideLine: false, rightHanded: true,
                                          pivot: false, stances: .standard))
        XCTAssertEqual(backhand.stroke, .backhand)
        XCTAssertEqual(backhand.side, 1)
        XCTAssertEqual(backhand.ideal.x, 17.396047463722667, accuracy: 1e-9)
        XCTAssertEqual(backhand.ideal.y, 368.2241212887621, accuracy: 1e-9)
    }

    func testLeftHandedFromTheMiddle() throws {
        let s = try XCTUnwrap(Shot(from: TableLayout.twelve.origin, to: Vec2(63.5, 205), onSideLine: false, rightHanded: false,
                                   pivot: true, stances: .standard))
        XCTAssertEqual(s.zone, .elbow)
        XCTAssertEqual(s.side, 1)
        XCTAssertEqual(s.ideal.x, 104.38877551020408, accuracy: 1e-9)
        XCTAssertEqual(s.ideal.y, 299, accuracy: 1e-9)
    }

    func testABallMustComeTowardYou() {
        XCTAssertNil(Shot(from: Vec2(50, 250), to: Vec2(60, 205), onSideLine: false, rightHanded: true, pivot: true, stances: .standard))
    }
}
