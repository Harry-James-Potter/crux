import Foundation

/// The tracker light: the pod on your half whose hitting spot is nearest to where you stand. It holds on a little, so it
/// doesn't flicker between two pods, and the target wins a near tie.
public struct Tracker: Sendable {
    public static let targetBias = 8.0
    public static let hysteresis = 6.0

    public private(set) var current: Int?

    public init() {}

    public mutating func reset() { current = nil }

    /// Lights pod `j`, as when you're where its ball is met from.
    public mutating func hold(_ j: Int) { current = j }

    /// `spots[j]`: where to stand if pod j were the target (nil for a pod that isn't there). Returns the pod to light.
    @discardableResult
    public mutating func update(position p: Vec2, spots: [Vec2?], target: Int?) -> Int? {
        func score(_ j: Int) -> Double? {
            guard j < spots.count, let s = spots[j] else { return nil }
            return p.distance(to: s) - (j == target ? Tracker.targetBias : 0)
        }
        var best: Int?
        var bestScore = Double.infinity
        for j in spots.indices {
            if let s = score(j), s < bestScore {
                best = j
                bestScore = s
            }
        }
        guard let b = best else {
            current = nil
            return nil
        }
        if let c = current, let held = score(c) {
            if b != c, held - bestScore > Tracker.hysteresis { current = b }
        } else {
            current = b
        }
        return current
    }
}

/// Why a ball wasn't good.
public enum Miss: String, Codable, CaseIterable, Sendable {
    case wrongSide, tooClose, tooFar, late, tooFarBack, stillMoving, noSwing, notSeen

    public var title: String {
        switch self {
        case .wrongSide: return "Wrong side"
        case .tooClose: return "Too close"
        case .tooFar: return "Too far"
        case .late: return "Late"
        case .tooFarBack: return "Too far back"
        case .stillMoving: return "Still moving"
        case .noSwing: return "No swing"
        case .notSeen: return "Not seen"
        }
    }
}

/// How one ball went.
public struct Judgement: Equatable, Codable, Sendable {
    public var misses: [Miss]
    /// From where you stood to the hitting spot, in cm.
    public var distance: Double?
    /// You stood in the hitting zone, the tracker on the target.
    public var locked: Bool
    /// Seconds from the lights to the first lock.
    public var lockTime: Double?
    /// How far into the hitting zone you stood: 0 on the hitting spot, 1 at the zone's edge, more outside it (see
    /// `HittingZone.ratio`). Nil when not seen, and for balls judged before the zone.
    public var zone: Double?

    public var good: Bool { misses.isEmpty }

    public init(misses: [Miss], distance: Double?, locked: Bool, lockTime: Double?, zone: Double? = nil) {
        self.misses = misses
        self.distance = distance
        self.locked = locked
        self.lockTime = lockTime
        self.zone = zone
    }
}

/// Where you can stand for a ball and still meet it well: your stroke crosses the ball's path. Across the path, within
/// half again the tolerance of your stance's distance from it (your reach); along it, from twice the tolerance nearer to
/// five times it further back, as you meet the ball a little sooner or later on its way. At the 10 cm tolerance: 15 cm
/// either way across, and from 20 cm nearer to 50 cm further back.
public struct HittingZone: Equatable, Sendable {
    public var across: Double
    public var nearer: Double
    public var back: Double

    public init(tolerance: Double) {
        let t = max(tolerance, 1)
        self.init(across: 1.5 * t, nearer: 2 * t, back: 5 * t)
    }

    public init(across: Double, nearer: Double, back: Double) {
        self.across = across
        self.nearer = nearer
        self.back = back
    }

    /// How far into the zone a stance is, from its error against your stance (across the ball's path, and along it):
    /// 0 on the hitting spot, 1 at the zone's edge, more outside.
    public func ratio(_ error: Stance) -> Double {
        max(abs(error.lateral) / across, error.depth < 0 ? -error.depth / nearer : error.depth / back)
    }
}

public enum Judge {
    /// Hips faster than this just before the swing: still moving (cm/s).
    public static let stillSpeed = 100.0
    /// How long before the swing's peak your place and speed are taken: the stance you swing from, before the stroke
    /// itself turns the hips (s).
    public static let beforeSwing = 0.15

    /// Your stance against the one for the ball (across its path, and along it).
    static func error(shot: Shot, position p: Vec2, stances: Stances) -> (now: Stance, error: Stance) {
        let want = stances[shot.stroke]
        let now = shot.stance(of: p)
        return (now, Stance(lateral: now.lateral - want.lateral, depth: now.depth - want.depth))
    }

    /// You stand where the ball can be met well (see `HittingZone`): on the side of your stroke, inside the zone.
    public static func inZone(shot: Shot, position p: Vec2, tolerance: Double, stances: Stances) -> Bool {
        let e = error(shot: shot, position: p, stances: stances)
        return e.now.lateral >= 0 && HittingZone(tolerance: tolerance).ratio(e.error) <= 1
    }

    /// A ball: good when you stood in the hitting zone, settled just before the swing, and swung (when the swing is
    /// judged). Otherwise the misses: where you stood against the zone (the side it's furthest out on), moving, no swing.
    public static func judge(shot: Shot, position: Vec2?, speed: Double, tolerance: Double, swung: Bool, requireSwing: Bool,
                             stances: Stances, lockTime: Double?) -> Judgement {
        guard let p = position else {
            return Judgement(misses: [.notSeen], distance: nil, locked: false, lockTime: lockTime)
        }
        let zone = HittingZone(tolerance: tolerance)
        let (now, e) = error(shot: shot, position: p, stances: stances)
        let r = zone.ratio(e)
        let locked = now.lateral >= 0 && r <= 1
        var misses: [Miss] = []
        if !locked {
            // How far past the zone's edge across the path and along it, each in the zone's own size there.
            let across = abs(e.lateral) / zone.across
            let along = e.depth < 0 ? -e.depth / zone.nearer : e.depth / zone.back
            if now.lateral < 0 {
                misses.append(.wrongSide)
            } else if across >= along {
                misses.append(e.lateral < 0 ? .tooClose : .tooFar)
            } else {
                misses.append(e.depth < 0 ? .late : .tooFarBack)
            }
        }
        if speed > stillSpeed { misses.append(.stillMoving) }
        if requireSwing && !swung { misses.append(.noSwing) }
        return Judgement(misses: misses, distance: p.distance(to: shot.ideal), locked: locked, lockTime: lockTime, zone: r)
    }
}

/// The last moments of a moving point (the hips), lightly smoothed: where it was at a given time, and how fast it went.
public struct MotionTrack: Sendable {
    public struct Sample: Equatable, Sendable {
        public var t: Double
        public var p: Vec2
    }

    /// The weight of a new sample against the smoothed position.
    public var smoothing: Double
    public private(set) var samples: [Sample] = []

    public init(smoothing: Double = 0.5) {
        self.smoothing = smoothing
    }

    public mutating func reset() { samples.removeAll() }

    public mutating func add(_ p: Vec2, at t: Double) {
        if let last = samples.last {
            guard t > last.t else { return }
            if t - last.t > 0.5 { samples.removeAll() }
        }
        let q = samples.last.map { $0.p.lerp(to: p, smoothing) } ?? p
        samples.append(Sample(t: t, p: q))
        if let i = samples.firstIndex(where: { $0.t >= t - 1.5 }), i > 0 { samples.removeFirst(i) }
    }

    /// The position at `t`: the last sample at or before it, if it's recent enough.
    public func position(at t: Double, maxAge: Double = 0.5) -> Vec2? {
        sample(at: t, maxAge: maxAge)?.p
    }

    func sample(at t: Double, maxAge: Double) -> Sample? {
        guard let first = samples.first else { return nil }
        var found: Sample?
        for s in samples.reversed() where s.t <= t {
            found = s
            break
        }
        if found == nil, first.t - t < 0.05 { found = first }
        guard let s = found, t - s.t <= maxAge else { return nil }
        return s
    }

    /// Speed at `t` (cm/s), over the window before it.
    public func speed(at t: Double, window: Double = 0.15) -> Double {
        guard let a = sample(at: t, maxAge: 0.5), let b = sample(at: t - window, maxAge: 0.5), a.t - b.t > 0.04 else { return 0 }
        return a.p.distance(to: b.p) / (a.t - b.t)
    }
}

/// Finds swings in the racket hand's wrist: its speed rises above a threshold and comes down again. The swing's time is
/// its peak.
public struct SwingDetector: Sendable {
    public var threshold: Double
    /// The shortest time between two swings.
    public var refractory: Double

    private var last: Vec2?
    private var lastT: Double?
    private var speed = 0.0
    private var peak: (t: Double, v: Double)?
    private var lastSwing = -Double.infinity

    public init(threshold: Double = 220, refractory: Double = 0.45) {
        self.threshold = threshold
        self.refractory = refractory
    }

    public mutating func reset() {
        last = nil
        lastT = nil
        speed = 0
        peak = nil
        lastSwing = -Double.infinity
    }

    /// Adds a wrist sample (cm on the table's plane); returns the time of a swing that has just ended.
    public mutating func add(_ p: Vec2, at t: Double) -> Double? {
        defer {
            last = p
            lastT = t
        }
        guard let l = last, let lt = lastT, t > lt else { return nil }
        let dt = t - lt
        guard dt < 0.25 else {
            speed = 0
            peak = nil
            return nil
        }
        speed = speed * 0.4 + p.distance(to: l) / dt * 0.6
        if speed >= threshold {
            if let pk = peak {
                if speed > pk.v { peak = (t, speed) }
            } else {
                peak = (t, speed)
            }
            return nil
        }
        if let pk = peak, speed < threshold * 0.6 || t - pk.t > 0.2 {
            peak = nil
            guard pk.t - lastSwing >= refractory else { return nil }
            lastSwing = pk.t
            return pk.t
        }
        return nil
    }
}
