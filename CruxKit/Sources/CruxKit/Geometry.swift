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

/// A point or a direction in space, in centimetres.
public struct Vec3: Equatable, Sendable {
    public var x, y, z: Double

    public init(_ x: Double, _ y: Double, _ z: Double) {
        self.x = x
        self.y = y
        self.z = z
    }

    public static func + (a: Vec3, b: Vec3) -> Vec3 { Vec3(a.x + b.x, a.y + b.y, a.z + b.z) }
    public static func - (a: Vec3, b: Vec3) -> Vec3 { Vec3(a.x - b.x, a.y - b.y, a.z - b.z) }
    public static func * (a: Vec3, k: Double) -> Vec3 { Vec3(a.x * k, a.y * k, a.z * k) }
    public func dot(_ b: Vec3) -> Double { x * b.x + y * b.y + z * b.z }
    public func cross(_ b: Vec3) -> Vec3 { Vec3(y * b.z - z * b.y, z * b.x - x * b.z, x * b.y - y * b.x) }
    public var length: Double { dot(self).squareRoot() }
    public var unit: Vec3 { self * (1 / length) }
}

/// The camera, worked out from where the table's four corners are in its picture: where it stands, where it looks, and
/// its lens. The homography places a point of the picture on the table top only; this places it at any height, which
/// matters for your hips: seen from a camera a few metres away, each centimetre above the table top moves the spot several
/// centimetres further back.
///
/// Picture points are normalised (0…1, top left 0,0); table points are in centimetres (Table.corners), with heights
/// measured up from the table top.
public struct TableCamera: Equatable, Sendable {
    /// The picture's width over its height.
    public let aspect: Double
    /// The focal length, in picture heights.
    public let focal: Double
    /// The table's axes (x, y, and z = x × y) and its corner (0, 0), in the camera's frame (x right, y down, z ahead).
    let r1, r2, r3, t: Vec3
    /// The camera's centre, in table coordinates.
    public let centre: Vec3
    /// The sign of the table's z on the camera's side: heights are `up` × z.
    let up: Double
    /// How far the corners are from a table's: its two sides, as seen through the lens, should be square and as long as
    /// each other once scaled to the table's size. 0 for a table exactly; a half of the table taken for all of it is 0.67.
    public let misfit: Double

    /// `corners`: the table's corners in the picture, in the order of `Table.corners`. `aspect`: the picture's width over
    /// its height. `fieldOfView`: the lens's angle across the picture's longer side, in degrees; without it, the lens is
    /// worked out from the corners too (less surely). Nil when the corners can't be a table seen by a camera.
    public init?(corners: [Vec2], aspect: Double, fieldOfView: Double? = nil) {
        guard corners.count == 4, aspect > 0 else { return nil }
        // Centred, in picture heights.
        let q = corners.map { Vec2(($0.x - 0.5) * aspect, $0.y - 0.5) }
        guard let g = Homography(from: Table.corners, to: q) else { return nil }
        let m = g.m
        let f: Double
        if let fov = fieldOfView, fov > 1, fov < 179 {
            f = max(aspect, 1) / 2 / tan(fov * .pi / 360)
        } else if let estimate = TableCamera.focalLength(m) {
            f = estimate
        } else {
            return nil
        }
        // The homography is the lens times [r1 r2 t], up to a scale.
        let c1 = Vec3(m[0] / f, m[3] / f, m[6]), c2 = Vec3(m[1] / f, m[4] / f, m[7]), c3 = Vec3(m[2] / f, m[5] / f, m[8])
        guard c1.length > 0, c2.length > 0 else { return nil }
        let l1 = c1.length, l2 = c2.length
        let unlike = abs(l1 - l2) / ((l1 + l2) / 2) + abs(c1.dot(c2)) / (l1 * l2)
        var k = 2 / (c1.length + c2.length)
        if c3.z * k < 0 { k = -k }  // the table is in front of the camera
        let a1 = (c1 * k).unit
        let b2 = c2 * k
        let a2 = (b2 - a1 * a1.dot(b2)).unit
        let a3 = a1.cross(a2)
        let tt = c3 * k
        let c = Vec3(-a1.dot(tt), -a2.dot(tt), -a3.dot(tt))
        guard [a1.x, a2.x, a3.x, c.x, c.y, c.z].allSatisfy({ $0.isFinite }), abs(c.z) > 1 else { return nil }
        self.aspect = aspect
        focal = f
        r1 = a1
        r2 = a2
        r3 = a3
        t = tt
        centre = c
        up = c.z > 0 ? 1 : -1
        misfit = unlike
    }

    /// The camera's height above the table top.
    public var height: Double { up * centre.z }

    /// Where the point `p` of the picture is on the table, for something `height` centimetres above the table top; nil
    /// when the camera can't see that height there (the line of sight never comes down to it).
    public func locate(_ p: Vec2, height h: Double) -> Vec2? {
        let d = Vec3((p.x - 0.5) * aspect / focal, (p.y - 0.5) / focal, 1)
        let w = Vec3(r1.dot(d), r2.dot(d), r3.dot(d))
        guard abs(w.z) > 1e-12 else { return nil }
        let s = (up * h - centre.z) / w.z
        guard s > 0 else { return nil }
        return Vec2(centre.x + w.x * s, centre.y + w.y * s)
    }

    /// Where the point `q` (table coordinates, `height` above the table top) is in the picture; nil behind the camera.
    public func project(_ q: Vec2, height h: Double) -> Vec2? {
        let p = r1 * q.x + r2 * q.y + r3 * (up * h) + t
        guard p.z > 1e-9 else { return nil }
        return Vec2(p.x / p.z * focal / aspect + 0.5, p.y / p.z * focal + 0.5)
    }

    /// The focal length (in the units of the homography's picture side) that makes the table's two axes square and
    /// equally long, as a table's are: two equations for one unknown, solved together. Nil when the view can't tell
    /// (seen straight from above, with no perspective at all).
    static func focalLength(_ m: [Double]) -> Double? {
        // With ω = diag(1/f², 1/f², 1): g1ᵀωg2 = 0 and g1ᵀωg1 = g2ᵀωg2, each linear in w = 1/f².
        let a1 = m[0] * m[1] + m[3] * m[4], b1 = m[6] * m[7]
        let a2 = m[0] * m[0] + m[3] * m[3] - m[1] * m[1] - m[4] * m[4], b2 = m[6] * m[6] - m[7] * m[7]
        let den = a1 * a1 + a2 * a2
        guard den > 0 else { return nil }
        let w = -(a1 * b1 + a2 * b2) / den
        guard w > 0, w.isFinite else { return nil }
        return 1 / w.squareRoot()
    }
}
