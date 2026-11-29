import Foundation

/// The tracker light: the pod on your half whose hitting spot is nearest to where you stand. It holds on a little, so it
/// doesn't flicker between two pods, and the target wins a near tie.
public struct Tracker: Sendable {
    public static let targetBias = 8.0
    public static let hysteresis = 6.0

    public private(set) var current: Int?

    public init() {}

    public mutating func reset() { current = nil }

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
    /// The tracker was on the target, within the tolerance.
    public var locked: Bool
    /// Seconds from the lights to the first lock.
    public var lockTime: Double?

    public var good: Bool { misses.isEmpty }

    public init(misses: [Miss], distance: Double?, locked: Bool, lockTime: Double?) {
        self.misses = misses
        self.distance = distance
        self.locked = locked
        self.lockTime = lockTime
    }
}

public enum Judge {
    /// Hips faster than this at the swing: still moving (cm/s).
    public static let stillSpeed = 70.0

    public static func judge(shot: Shot, position: Vec2?, speed: Double, trackerOnTarget: Bool, tolerance: Double,
                             swung: Bool, requireSwing: Bool, stances: Stances, lockTime: Double?) -> Judgement {
        guard let p = position else {
            return Judgement(misses: [.notSeen], distance: nil, locked: false, lockTime: lockTime)
        }
        let d = p.distance(to: shot.ideal)
        let want = stances[shot.stroke]
        let now = shot.stance(of: p)
        let eLat = now.lateral - want.lateral, eDep = now.depth - want.depth
        let locked = trackerOnTarget && d <= tolerance
        var misses: [Miss] = []
        if !locked {
            if now.lateral < 0 {
                misses.append(.wrongSide)
            } else if abs(eLat) >= abs(eDep) {
                misses.append(eLat < 0 ? .tooClose : .tooFar)
            } else {
                misses.append(eDep < 0 ? .late : .tooFarBack)
            }
        }
        if speed > stillSpeed { misses.append(.stillMoving) }
        if requireSwing && !swung { misses.append(.noSwing) }
        return Judgement(misses: misses, distance: d, locked: locked, lockTime: lockTime)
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
