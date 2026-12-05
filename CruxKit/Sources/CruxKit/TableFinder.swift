import Foundation

extension Table {
    /// Four corners found or placed on the camera's picture (0…1, y downwards), in any order, as the table's corners in
    /// the order of `corners`. The camera is behind the far end, facing you, so the shape tells which is which: the far
    /// end is the side lowest in the picture, your end the side across from it, and your left is on the picture's right.
    /// Nil when the four points don't make a quadrilateral without a dent.
    public static func assign(_ points: [Vec2]) -> [Vec2]? {
        guard points.count == 4 else { return nil }
        let mid = Vec2(points.map(\.x).reduce(0, +) / 4, points.map(\.y).reduce(0, +) / 4)
        // Round the middle, in the order of their angles: the quadrilateral's sides, one after the other.
        let ring = points.sorted { atan2($0.y - mid.y, $0.x - mid.x) < atan2($1.y - mid.y, $1.x - mid.x) }
        guard Homography.turns(ring) != 0 else { return nil }
        // The far end: the side lowest in the picture.
        let far = (0..<4).max { ring[$0].y + ring[($0 + 1) % 4].y < ring[$1].y + ring[($1 + 1) % 4].y } ?? 0
        let a = (far + 1) % 4, b = (far + 2) % 4, c = (far + 3) % 4
        // Your left is on the picture's right at both ends, and each end's left corner shares a side line with the other's.
        if ring[far].x > ring[a].x {
            return [ring[c], ring[b], ring[a], ring[far]]
        }
        return [ring[b], ring[c], ring[far], ring[a]]
    }

    /// Of the people the camera sees (where each one's hips are on the table, nil when they can't be placed), the one
    /// playing: the nearest to where the player was a moment ago (`last`), else the nearest to the middle behind your
    /// end. Anyone on the far half, by the camera, or far off doesn't count. Nil when no one does.
    public static func playing(_ places: [Vec2?], last: Vec2?) -> Int? {
        let home = Vec2(width / 2, length + 50)
        let around = places.enumerated().compactMap { i, p -> (Int, Vec2)? in
            guard let p, p.y > length / 2, p.y < length + 400, abs(p.x - width / 2) < 300 else { return nil }
            return (i, p)
        }
        if let last, let near = around.min(by: { $0.1.distance(to: last) < $1.1.distance(to: last) }), near.1.distance(to: last) < 120 {
            return near.0
        }
        return around.min { $0.1.distance(to: home) < $1.1.distance(to: home) }?.0
    }
}

/// Finds the table in the camera's picture among the quadrilaterals seen there (Vision's rectangles), the way the Notes
/// app finds a page: the one most like the table seen from the tripod, for you to check and adjust.
public enum TableFinder {
    /// Where a phone on a tripod about 2 m behind the far end, 1.8 m high, upright, usually sees the corners (in the order
    /// of `Table.corners`): where they start when nothing is found.
    public static let guess: [Vec2] = [Vec2(0.70, 0.40), Vec2(0.30, 0.40), Vec2(0.085, 0.58), Vec2(0.915, 0.58)]

    /// How unlike the table seen from behind the far end four corners are (in the order of `Table.corners`): 0 for a
    /// table exactly (see `TableCamera.misfit`); nil when no camera behind the far end, above the table, could see them so.
    public static func misfit(_ corners: [Vec2], aspect: Double, fieldOfView: Double?) -> Double? {
        guard let camera = TableCamera(corners: corners, aspect: aspect, fieldOfView: fieldOfView) else { return nil }
        let c = camera.centre
        guard c.y < 0, c.y > -800, camera.height > 30, camera.height < 400, c.x > -250, c.x < Table.width + 250 else { return nil }
        return camera.misfit
    }

    /// Of the quadrilaterals found in the picture (each four points, 0…1, y downwards, in any order), the table's corners in
    /// the order of `Table.corners`: the one most like a table seen from the tripod, the larger of two nearly as like (the
    /// table's outer edge, not the inside of its white lines). The two halves on either side of the net count as one.
    /// Nil when none is like enough.
    public static func best(_ quads: [[Vec2]], aspect: Double, fieldOfView: Double?, within limit: Double = 0.5) -> [Vec2]? {
        var tables = quads.compactMap(Table.assign).filter { area($0) > 0.02 }
        // The half nearer the camera (far end to net), then the one beyond it (net to your end): one table.
        let halves = tables
        for near in halves {
            for beyond in halves where beyond != near {
                if near[0].distance(to: beyond[3]) < 0.05, near[1].distance(to: beyond[2]) < 0.05 {
                    tables.append([beyond[0], beyond[1], near[2], near[3]])
                }
            }
        }
        let liked = tables.compactMap { t -> ([Vec2], Double)? in
            guard let m = misfit(t, aspect: aspect, fieldOfView: fieldOfView), m <= limit else { return nil }
            return (t, m)
        }
        guard let top = liked.map({ $0.1 }).min() else { return nil }
        return liked.filter { $0.1 <= top + 0.05 }.max { area($0.0) < area($1.0) }?.0
    }

    /// A quadrilateral's area, in the picture's (0…1 by 0…1).
    static func area(_ q: [Vec2]) -> Double {
        var s = 0.0
        for i in q.indices {
            let a = q[i], b = q[(i + 1) % q.count]
            s += a.x * b.y - b.x * a.y
        }
        return abs(s) / 2
    }
}
