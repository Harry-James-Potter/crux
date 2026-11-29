import Foundation

/// A point or a direction in a plane. On the table, in centimetres: x from the player's left side line, y from the far end.
public struct Vec2: Equatable, Hashable, Codable, Sendable {
    public var x: Double
    public var y: Double

    public init(_ x: Double, _ y: Double) {
        self.x = x
        self.y = y
    }

    public static let zero = Vec2(0, 0)

    public var length: Double { (x * x + y * y).squareRoot() }

    public var normalized: Vec2 {
        let l = length
        return l > 0 ? Vec2(x / l, y / l) : .zero
    }

    public func distance(to other: Vec2) -> Double { (self - other).length }

    public func lerp(to other: Vec2, _ t: Double) -> Vec2 { self + (other - self) * t }

    public static func + (a: Vec2, b: Vec2) -> Vec2 { Vec2(a.x + b.x, a.y + b.y) }
    public static func - (a: Vec2, b: Vec2) -> Vec2 { Vec2(a.x - b.x, a.y - b.y) }
    public static func * (a: Vec2, k: Double) -> Vec2 { Vec2(a.x * k, a.y * k) }
    public static func * (k: Double, a: Vec2) -> Vec2 { Vec2(a.x * k, a.y * k) }
    public static func / (a: Vec2, k: Double) -> Vec2 { Vec2(a.x / k, a.y / k) }
}

/// A projective map from one plane to another, made from four pairs of points. Crux maps the camera picture
/// (normalised: 0…1, top left 0,0) onto the table (centimetres) with the table's four corners.
public struct Homography: Equatable, Codable, Sendable {
    /// The 3×3 matrix, row by row; the last value is 1.
    public var m: [Double]
    /// The sign of the projective weight on the side of the plane the four points are on: a point beyond the horizon gets
    /// the other sign, and no place.
    public var front: Double

    public init(m: [Double], front: Double = 1) {
        self.m = m
        self.front = front
    }

    /// The map that takes each point of `from` to the point of `to` at the same index, or nil when the four points can't
    /// make one (three of them in a line, or two the same).
    public init?(from: [Vec2], to: [Vec2]) {
        guard from.count == 4, to.count == 4 else { return nil }
        var rows: [[Double]] = []
        for i in 0..<4 {
            let x = from[i].x, y = from[i].y, u = to[i].x, v = to[i].y
            rows.append([x, y, 1, 0, 0, 0, -u * x, -u * y, u])
            rows.append([0, 0, 0, x, y, 1, -v * x, -v * y, v])
        }
        guard let h = Homography.solve(rows) else { return nil }
        let m = h + [1]
        guard m.allSatisfy({ $0.isFinite }) else { return nil }
        self.m = m
        let c = (from[0] + from[1] + from[2] + from[3]) / 4
        front = m[6] * c.x + m[7] * c.y + m[8] < 0 ? -1 : 1
        // Each point must map back where it belongs: a nearly flat set of points solves, but badly.
        for i in 0..<4 {
            guard let p = apply(from[i]), p.distance(to: to[i]) < 0.01 * max(1, to[i].length) else { return nil }
        }
        // Corners tapped out of order (a bow tie) or three in a line: both sets of points must make a convex quadrilateral.
        guard Homography.turns(from) != 0, Homography.turns(to) != 0 else { return nil }
    }

    /// Where `p` lands, or nil for a point the map sends to infinity or beyond the horizon.
    public func apply(_ p: Vec2) -> Vec2? {
        let w = m[6] * p.x + m[7] * p.y + m[8]
        guard abs(w) > 1e-12, w * front > 0 else { return nil }
        return Vec2((m[0] * p.x + m[1] * p.y + m[2]) / w, (m[3] * p.x + m[4] * p.y + m[5]) / w)
    }

    /// The map back.
    public var inverse: Homography? {
        let a = m[0], b = m[1], c = m[2], d = m[3], e = m[4], f = m[5], g = m[6], h = m[7], i = m[8]
        let A = e * i - f * h, B = -(d * i - f * g), C = d * h - e * g
        let D = -(b * i - c * h), E = a * i - c * g, F = -(a * h - b * g)
        let G = b * f - c * e, H = -(a * f - c * d), I = a * e - b * d
        let det = a * A + b * B + c * C
        guard abs(det) > 1e-15 else { return nil }
        var inv = [A, D, G, B, E, H, C, F, I].map { $0 / det }
        // Mapped back, a point's weight is 1/w times the scale: its sign follows the scale's.
        var front = self.front
        if abs(inv[8]) > 1e-15 {
            let k = inv[8]
            inv = inv.map { $0 / k }
            if k < 0 { front = -front }
        }
        return Homography(m: inv, front: front)
    }

    /// Solves an n×(n+1) augmented system by Gaussian elimination with partial pivoting.
    static func solve(_ input: [[Double]]) -> [Double]? {
        var a = input
        let n = a.count
        for col in 0..<n {
            var pivot = col
            for r in (col + 1)..<n where abs(a[r][col]) > abs(a[pivot][col]) {
                pivot = r
            }
            guard abs(a[pivot][col]) > 1e-12 else { return nil }
            if pivot != col { a.swapAt(pivot, col) }
            let p = a[col][col]
            for c in col...n { a[col][c] /= p }
            for r in 0..<n where r != col {
                let f = a[r][col]
                if f != 0 {
                    for c in col...n { a[r][c] -= f * a[col][c] }
                }
            }
        }
        return a.map { $0[n] }
    }

    /// +1 or -1 when the four points go round the same way at each corner (a convex quadrilateral), 0 otherwise.
    static func turns(_ p: [Vec2]) -> Int {
        var sign = 0
        for i in 0..<4 {
            let a = p[i], b = p[(i + 1) % 4], c = p[(i + 2) % 4]
            let cross = (b.x - a.x) * (c.y - b.y) - (b.y - a.y) * (c.x - b.x)
            let s = cross > 0 ? 1 : (cross < 0 ? -1 : 0)
            if s == 0 { return 0 }
            if sign == 0 { sign = s } else if s != sign { return 0 }
        }
        return sign
    }
}
