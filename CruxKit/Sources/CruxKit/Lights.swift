import Foundation

/// What a pod shows.
public enum Light: String, Codable, CaseIterable, Sendable {
    case off
    /// Where the ball comes from (far half, 6 + 6). Blue.
    case from
    /// Where the ball bounces on your half: the target. Yellow.
    case target
    /// The tracker is on the target, not yet within the tolerance. Orange.
    case almost
    /// The tracker is on the target, within the tolerance. Green.
    case locked
    /// The tracker: the pod whose hitting spot is nearest to you. Magenta.
    case tracker
    /// The ball was good. Green.
    case good
    /// The ball was missed. Red.
    case miss
    /// Placing the pods: a pod waiting for its spot. White.
    case waiting
    /// Placing the pods: a pod just placed. Green.
    case placed
    /// HIIT: the last seconds of a rest, every pod at once. White.
    case cue

    public var podColor: PodColor {
        switch self {
        case .off: return .off
        case .from: return PodColor(0, 60, 255)
        case .target: return PodColor(255, 190, 0)
        case .almost: return PodColor(255, 70, 0)
        case .locked, .good, .placed: return PodColor(0, 255, 30)
        case .tracker: return PodColor(255, 0, 160)
        case .miss: return PodColor(255, 0, 0)
        case .waiting, .cue: return PodColor(255, 255, 255)
        }
    }
}

/// A pod's LED colour.
public struct PodColor: Equatable, Hashable, Codable, Sendable {
    public var r: UInt8
    public var g: UInt8
    public var b: UInt8

    public init(_ r: UInt8, _ g: UInt8, _ b: UInt8) {
        self.r = r
        self.g = g
        self.b = b
    }

    public static let off = PodColor(0, 0, 0)

    public var isOff: Bool { r == 0 && g == 0 && b == 0 }
}

/// The counts of a set.
public struct SessionStats: Equatable, Codable, Sendable {
    public var reps = 0
    public var good = 0
    /// Miss → how many times (keyed by `Miss.rawValue`, so the JSON stays a plain object).
    public var misses: [String: Int] = [:]
    public var lockTimes: [Double] = []

    public init() {}

    public mutating func add(_ j: Judgement) {
        reps += 1
        if j.good { good += 1 }
        for m in j.misses { misses[m.rawValue, default: 0] += 1 }
        if let t = j.lockTime { lockTimes.append(t) }
    }

    public var goodRate: Double? { reps > 0 ? Double(good) / Double(reps) : nil }

    public var averageLock: Double? { lockTimes.isEmpty ? nil : lockTimes.reduce(0, +) / Double(lockTimes.count) }

    public func count(_ m: Miss) -> Int { misses[m.rawValue] ?? 0 }

    /// The most frequent miss (the first in `Miss`'s order on a tie).
    public var topMiss: Miss? {
        var best: Miss?
        var n = 0
        for m in Miss.allCases where count(m) > n {
            best = m
            n = count(m)
        }
        return best
    }
}

/// One HIIT round's counts.
public struct RoundStats: Equatable, Codable, Sendable {
    public var reps = 0
    public var good = 0
    public var balls = 0

    public init(reps: Int = 0, good: Int = 0, balls: Int = 0) {
        self.reps = reps
        self.good = good
        self.balls = balls
    }

    public var goodRate: Double? { reps > 0 ? Double(good) / Double(reps) : nil }
}

/// How a HIIT session was set, and each of its rounds.
public struct HIITRecord: Equatable, Codable, Sendable {
    public var work: Double
    public var rest: Double
    public var perRound: Int
    public var roundsPlanned: Int
    public var rounds: [RoundStats]

    public init(work: Double, rest: Double, perRound: Int, roundsPlanned: Int, rounds: [RoundStats]) {
        self.work = work
        self.rest = rest
        self.perRound = perRound
        self.roundsPlanned = roundsPlanned
        self.rounds = rounds
    }
}

/// A set you played, for Activity.
public struct SessionRecord: Identifiable, Equatable, Codable, Sendable {
    public var id: UUID
    public var date: Date
    /// Seconds played (pauses left out).
    public var duration: Double
    public var layout: TableLayout
    public var interval: Double
    public var balls: Int
    /// The camera followed you: the balls were judged.
    public var tracked: Bool
    public var stats: SessionStats
    /// HIIT's rounds, for a HIIT session (nil for a set, and for sets saved before HIIT).
    public var hiit: HIITRecord?

    public init(id: UUID = UUID(), date: Date, duration: Double, layout: TableLayout, interval: Double, balls: Int, tracked: Bool,
                stats: SessionStats, hiit: HIITRecord? = nil) {
        self.id = id
        self.date = date
        self.duration = duration
        self.layout = layout
        self.interval = interval
        self.balls = balls
        self.tracked = tracked
        self.stats = stats
        self.hiit = hiit
    }

    /// One line per set, for a spreadsheet.
    public static func csv(_ records: [SessionRecord]) -> String {
        let iso = ISO8601DateFormatter()
        var lines = ["date,mode,layout,interval_s,balls,judged,good,good_pct,avg_lock_s,top_miss,"
            + Miss.allCases.map(\.rawValue).joined(separator: ",") + ",rounds,duration_s"]
        for r in records {
            let s = r.stats
            var f: [String] = [
                iso.string(from: r.date), r.hiit == nil ? "set" : "hiit", r.layout.rawValue, String(format: "%.2f", r.interval), "\(r.balls)",
                "\(s.reps)", "\(s.good)", s.goodRate.map { String(format: "%.1f", $0 * 100) } ?? "",
                s.averageLock.map { String(format: "%.2f", $0) } ?? "", s.topMiss?.rawValue ?? ""
            ]
            f += Miss.allCases.map { "\(s.count($0))" }
            f.append(r.hiit.map { "\($0.rounds.count)" } ?? "")
            f.append(String(format: "%.0f", r.duration))
            lines.append(f.joined(separator: ","))
        }
        return lines.joined(separator: "\n") + "\n"
    }
}
