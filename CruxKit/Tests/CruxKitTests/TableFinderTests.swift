import XCTest
@testable import CruxKit

final class TableFinderTests: XCTestCase {
    /// What a real camera sees through the tests' lens (`GeometryTests.Lens`): unmirrored, your left on its right.
    private func photo(_ lens: GeometryTests.Lens, _ x: Double, _ y: Double) -> Vec2 {
        let q = lens.picture(Vec3(x, y, 0))
        return Vec2(1 - q.x, q.y)
    }

    private let tripod = GeometryTests.Lens(centre: Vec3(76.25, -230, 104), target: Vec3(76.25, 300, -40), fov: 70, aspect: 9.0 / 16)

    /// The table's corners in the photo, in the order of `Table.corners`.
    private var table: [Vec2] { Table.corners.map { photo(tripod, $0.x, $0.y) } }

    private func orders<T>(_ items: [T]) -> [[T]] {
        guard items.count > 1 else { return [items] }
        return items.indices.flatMap { i -> [[T]] in
            var rest = items
            let first = rest.remove(at: i)
            return orders(rest).map { [first] + $0 }
        }
    }

    func testTheShapeTellsWhichCornerIsWhich() {
        let t = table
        // Seen from behind the far end: your end at the top, its left corner on the picture's right.
        XCTAssertGreaterThan(t[0].x, t[1].x)
        XCTAssertLessThan(t[0].y, t[3].y)
        // In whatever order the four points come.
        for order in orders(t) { XCTAssertEqual(Table.assign(order), t) }
        // The prototype's picture too.
        let picture = [Vec2(0.69, 0.37), Vec2(0.31, 0.37), Vec2(0.15, 0.80), Vec2(0.85, 0.80)]
        for order in orders(picture) { XCTAssertEqual(Table.assign(order), picture) }
        // Not a table: a dent, a line, three corners.
        XCTAssertNil(Table.assign([Vec2(0.1, 0.1), Vec2(0.9, 0.1), Vec2(0.5, 0.9), Vec2(0.5, 0.3)]))
        XCTAssertNil(Table.assign([Vec2(0.1, 0.1), Vec2(0.2, 0.2), Vec2(0.3, 0.3), Vec2(0.4, 0.4)]))
        XCTAssertNil(Table.assign(Array(t.prefix(3))))
    }

    func testTheTableIsFoundAmongTheShapes() throws {
        let t = table
        let near = [(0.0, 137.0), (Table.width, 137.0), (Table.width, 0.0), (0.0, 0.0)].map { photo(tripod, $0.0, $0.1) }
        let beyond = [(0.0, Table.length), (Table.width, Table.length), (Table.width, 137.0), (0.0, 137.0)].map { photo(tripod, $0.0, $0.1) }
        let inside = [(2.0, Table.length - 2), (Table.width - 2, Table.length - 2), (Table.width - 2, 2.0), (2.0, 2.0)].map { photo(tripod, $0.0, $0.1) }
        let window = [Vec2(0.1, 0.05), Vec2(0.32, 0.05), Vec2(0.32, 0.28), Vec2(0.1, 0.28)]
        // A table exactly; half of it taken for all of it is far off.
        XCTAssertEqual(try XCTUnwrap(TableFinder.misfit(t, aspect: 9.0 / 16, fieldOfView: 70)), 0, accuracy: 1e-6)
        XCTAssertEqual(try XCTUnwrap(TableFinder.misfit(near, aspect: 9.0 / 16, fieldOfView: 70)), 2.0 / 3, accuracy: 0.01)
        // Among other shapes, in any order of corners.
        XCTAssertEqual(TableFinder.best([window, Array(near.reversed()), [t[2], t[0], t[3], t[1]]], aspect: 9.0 / 16, fieldOfView: 70), t)
        // The outer edge rather than the inside of the white lines.
        XCTAssertEqual(TableFinder.best([inside, t], aspect: 9.0 / 16, fieldOfView: 70), t)
        // The two halves on either side of the net make the table.
        let joined = try XCTUnwrap(TableFinder.best([near, beyond], aspect: 9.0 / 16, fieldOfView: 70))
        for (a, b) in zip(joined, t) { XCTAssertEqual(a.distance(to: b), 0, accuracy: 1e-9) }
        // A table found a few pixels off is still a table, the lens known or not.
        let off = zip(t, [Vec2(0.004, -0.003), Vec2(-0.003, 0.004), Vec2(0.004, 0.003), Vec2(-0.004, -0.004)]).map { $0 + $1 }
        XCTAssertNotNil(TableFinder.best([off], aspect: 9.0 / 16, fieldOfView: 70))
        XCTAssertNotNil(TableFinder.best([t], aspect: 9.0 / 16, fieldOfView: nil))
        // Nothing like a table.
        XCTAssertNil(TableFinder.best([near], aspect: 9.0 / 16, fieldOfView: 70))
        XCTAssertNil(TableFinder.best([window], aspect: 9.0 / 16, fieldOfView: 70))
        XCTAssertNil(TableFinder.best([], aspect: 9.0 / 16, fieldOfView: 70))
        // The starting guess is a table seen from the tripod.
        XCTAssertNotNil(TableFinder.best([TableFinder.guess], aspect: 9.0 / 16, fieldOfView: 70))
    }

    func testThePlayerIsTheOneBehindYourEnd() {
        // The player waiting beside the table, and the one playing.
        XCTAssertEqual(Table.playing([Vec2(-80, 280), Vec2(100, 320)], last: nil), 1)
        // Someone just behind the player: the player, then followed even far out wide.
        XCTAssertEqual(Table.playing([Vec2(76, 450), Vec2(60, 330)], last: nil), 1)
        XCTAssertEqual(Table.playing([Vec2(76, 450), Vec2(-40, 300)], last: Vec2(-30, 305)), 1)
        // Someone by the camera, or not placed, doesn't count.
        XCTAssertEqual(Table.playing([Vec2(76, -150), nil, Vec2(140, 360)], last: nil), 2)
        XCTAssertNil(Table.playing([Vec2(76, -150), nil], last: nil))
        XCTAssertNil(Table.playing([], last: nil))
    }
}
