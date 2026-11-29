import XCTest
@testable import CruxKit

final class GeometryTests: XCTestCase {
    /// The table's corners as the camera sees them from behind the far end: your end far away at the top, and your left on
    /// the picture's right.
    let picture = [Vec2(0.69, 0.37), Vec2(0.31, 0.37), Vec2(0.15, 0.80), Vec2(0.85, 0.80)]

    func testTheCornersMapToTheTable() throws {
        let h = try XCTUnwrap(Homography(from: picture, to: Table.corners))
        for (p, c) in zip(picture, Table.corners) {
            let q = try XCTUnwrap(h.apply(p))
            XCTAssertEqual(q.x, c.x, accuracy: 1e-6)
            XCTAssertEqual(q.y, c.y, accuracy: 1e-6)
        }
        // Reference values (numpy): the middle of the picture's top part lands behind your end line.
        let behind = try XCTUnwrap(h.apply(Vec2(0.5, 0.3)))
        XCTAssertEqual(behind.x, 76.25, accuracy: 1e-6)
        XCTAssertEqual(behind.y, 369.21985816, accuracy: 1e-5)
        let middle = try XCTUnwrap(h.apply(Vec2(0.5, 0.5)))
        XCTAssertEqual(middle.y, 152.37073171, accuracy: 1e-5)
    }

    func testMappingBack() throws {
        let h = try XCTUnwrap(Homography(from: picture, to: Table.corners))
        let back = try XCTUnwrap(h.inverse)
        for p in [Vec2(0.5, 0.5), Vec2(0.4, 0.3), Vec2(0.7, 0.2), Vec2(0.1, 0.9)] {
            let q = try XCTUnwrap(back.apply(try XCTUnwrap(h.apply(p))))
            XCTAssertEqual(q.x, p.x, accuracy: 1e-9)
            XCTAssertEqual(q.y, p.y, accuracy: 1e-9)
        }
        let corner = try XCTUnwrap(back.apply(Vec2(0, 0)))
        XCTAssertEqual(corner.x, 0.85, accuracy: 1e-9)
        XCTAssertEqual(corner.y, 0.80, accuracy: 1e-9)
    }

    func testNothingBeyondTheHorizon() throws {
        let h = try XCTUnwrap(Homography(from: picture, to: Table.corners))
        // The horizon is just above the picture (y = -0.14 at its middle).
        XCTAssertNotNil(h.apply(Vec2(0.5, 0.0)))
        XCTAssertNil(h.apply(Vec2(0.5, -0.3)))
    }

    func testCornersOutOfOrderOrInALineMakeNoMap() {
        XCTAssertNil(Homography(from: [picture[0], picture[1], picture[3], picture[2]], to: Table.corners))
        XCTAssertNil(Homography(from: [Vec2(0, 0), Vec2(0.5, 0.5), Vec2(1, 1), Vec2(0, 1)], to: Table.corners))
        XCTAssertNil(Homography(from: [picture[0], picture[0], picture[2], picture[3]], to: Table.corners))
        XCTAssertNil(Homography(from: Array(picture.prefix(3)), to: Table.corners))
    }

    func testAMirroredPictureStillMaps() throws {
        let mirrored = picture.map { Vec2(1 - $0.x, $0.y) }
        let h = try XCTUnwrap(Homography(from: mirrored, to: Table.corners))
        let q = try XCTUnwrap(h.apply(Vec2(0.5, 0.3)))
        XCTAssertEqual(q.y, 369.21985816, accuracy: 1e-5)
    }

    func testVectors() {
        XCTAssertEqual(Vec2(3, 4).length, 5)
        XCTAssertEqual(Vec2(0, 0).normalized, .zero)
        XCTAssertEqual(Vec2(0, 0).lerp(to: Vec2(10, 20), 0.5), Vec2(5, 10))
        XCTAssertEqual(Vec2(1, 2).distance(to: Vec2(4, 6)), 5)
    }
}
