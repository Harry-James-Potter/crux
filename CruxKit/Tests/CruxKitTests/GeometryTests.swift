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

    func testCornersTappedAsAMirrorAreSwappedBack() {
        let p = picture
        // The right way round: kept.
        XCTAssertEqual(Table.unmirrored(p), p)
        // Left for right, as on the picture: your end's left is on its right, since the camera faces you.
        XCTAssertEqual(Table.unmirrored([p[1], p[0], p[3], p[2]]), p)
        // One end for the other.
        XCTAssertEqual(Table.unmirrored([p[3], p[2], p[1], p[0]]), p)
        // Swapped back, they make the table the right way round: a point right of the picture's middle is on your left.
        // Reference value (numpy).
        let h = Homography(from: Table.unmirrored([p[1], p[0], p[3], p[2]]), to: Table.corners)
        XCTAssertEqual(h?.apply(Vec2(0.6, 0.45))?.x ?? -1, 41.5542328, accuracy: 1e-5)
        // A camera behind your end, the corners tapped as it sees them: the right way round already.
        let behindYou = [Vec2(0.15, 0.80), Vec2(0.85, 0.80), Vec2(0.69, 0.37), Vec2(0.31, 0.37)]
        XCTAssertEqual(Table.unmirrored(behindYou), behindYou)
        // No table at all (a bow tie, three corners): as they are, for the map to refuse.
        let bowTie = [p[0], p[1], p[3], p[2]]
        XCTAssertEqual(Table.unmirrored(bowTie), bowTie)
        XCTAssertEqual(Table.unmirrored(Array(p.prefix(3))), Array(p.prefix(3)))
    }

    func testVectors() {
        XCTAssertEqual(Vec2(3, 4).length, 5)
        XCTAssertEqual(Vec2(0, 0).normalized, .zero)
        XCTAssertEqual(Vec2(0, 0).lerp(to: Vec2(10, 20), 0.5), Vec2(5, 10))
        XCTAssertEqual(Vec2(1, 2).distance(to: Vec2(4, 6)), 5)
    }

    // MARK: The camera from the table's corners

    /// A camera at `centre` (table coordinates, z up from the table top) looking at `target`, upright, with the lens's
    /// angle `fov` across the picture's longer side: where a point is in its picture (normalised, top left 0,0).
    struct Lens {
        let centre: Vec3, right: Vec3, down: Vec3, ahead: Vec3, focal: Double, aspect: Double

        init(centre: Vec3, target: Vec3, fov: Double, aspect: Double) {
            self.centre = centre
            self.aspect = aspect
            focal = max(aspect, 1) / 2 / tan(fov * .pi / 360)
            ahead = (target - centre).unit
            right = ahead.cross(Vec3(0, 0, 1)).unit
            down = ahead.cross(right)
        }

        func picture(_ p: Vec3) -> Vec2 {
            let r = p - centre
            return Vec2(focal * r.dot(right) / r.dot(ahead) / aspect + 0.5, focal * r.dot(down) / r.dot(ahead) + 0.5)
        }

        var corners: [Vec2] { Table.corners.map { picture(Vec3($0.x, $0.y, 0)) } }
    }

    // The phone upright on its tripod behind the far end, 1.80 m off the floor (104 cm above the table top).
    let tripod = Lens(centre: Vec3(76.25, -230, 104), target: Vec3(76.25, 300, -40), fov: 70, aspect: 9.0 / 16)

    func testTheCameraIsFoundFromTheCorners() throws {
        for c in tripod.corners { XCTAssertTrue((0...1).contains(c.x) && (0...1).contains(c.y), "\(c) in the picture") }
        let camera = try XCTUnwrap(TableCamera(corners: tripod.corners, aspect: 9.0 / 16, fieldOfView: 70))
        XCTAssertEqual(camera.centre.x, 76.25, accuracy: 0.5)
        XCTAssertEqual(camera.centre.y, -230, accuracy: 0.5)
        XCTAssertEqual(camera.height, 104, accuracy: 0.5)
        XCTAssertEqual(camera.focal, tripod.focal, accuracy: 1e-9)
    }

    func testYourHipsArePlacedAtTheirHeight() throws {
        let camera = try XCTUnwrap(TableCamera(corners: tripod.corners, aspect: 9.0 / 16, fieldOfView: 70))
        let hips = Vec3(60, 330, 6)
        let seen = tripod.picture(hips)
        let placed = try XCTUnwrap(camera.locate(seen, height: 6))
        XCTAssertEqual(placed.x, 60, accuracy: 0.5)
        XCTAssertEqual(placed.y, 330, accuracy: 0.5)
        // On the table top's plane instead (the homography), the same hips look 30 cm or more further back.
        let flat = try XCTUnwrap(Homography(from: tripod.corners, to: Table.corners)?.apply(seen))
        XCTAssertGreaterThan(flat.y - 330, 30)
        let atZero = try XCTUnwrap(camera.locate(seen, height: 0))
        XCTAssertEqual(atZero.distance(to: flat), 0, accuracy: 0.5)
        // And back into the picture.
        let back = try XCTUnwrap(camera.project(placed, height: 6))
        XCTAssertEqual(back.distance(to: seen), 0, accuracy: 1e-6)
    }

    func testTheLensIsWorkedOutWhenItIsNotKnown() throws {
        let side = Lens(centre: Vec3(40, -230, 120), target: Vec3(90, 310, -30), fov: 68, aspect: 9.0 / 16)
        for lens in [tripod, side] {
            let camera = try XCTUnwrap(TableCamera(corners: lens.corners, aspect: 9.0 / 16))
            XCTAssertEqual(camera.focal, lens.focal, accuracy: lens.focal * 0.01)
            let hips = Vec3(100, 320, 8)
            let placed = try XCTUnwrap(camera.locate(lens.picture(hips), height: 8))
            XCTAssertEqual(placed.distance(to: Vec2(100, 320)), 0, accuracy: 1)
        }
    }

    func testNoPlaceForWhatTheCameraCannotSee() throws {
        let camera = try XCTUnwrap(TableCamera(corners: tripod.corners, aspect: 9.0 / 16, fieldOfView: 70))
        // Above the camera's own height, a point low in the picture is never reached.
        XCTAssertNil(camera.locate(Vec2(0.5, 0.9), height: 150))
        XCTAssertNil(TableCamera(corners: Array(tripod.corners.prefix(3)), aspect: 9.0 / 16))
        XCTAssertNil(camera.project(Vec2(76, -400), height: 0))
    }
}
