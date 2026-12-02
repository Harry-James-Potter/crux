import Foundation

/// What a pod shows.
public enum Light: String, Codable, CaseIterable, Sendable {
    case off
    /// Where the ball comes from (far half, 6 + 6). Blue, as the target: the two show the ball's line.
    case from
    /// Where the ball bounces on your half: the target. Blue.
    case target
    /// You are on the target, within the tolerance. Green.
    case locked
    /// The tracker: the pod whose hitting spot is nearest to you, the target too until you're within the tolerance. White.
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
        case .from, .target: return PodColor(0, 60, 255)
        case .locked, .good, .placed: return PodColor(0, 255, 30)
        case .miss: return PodColor(255, 0, 0)
        case .tracker, .waiting, .cue: return PodColor(255, 255, 255)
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
    /// The balls' points (BallScore) added up, and how many balls were scored.
    public var scored = 0
    public var points = 0.0
    public var positionPoints = 0.0
    public var speedPoints = 0.0
    public var balancePoints = 0.0

    public init() {}

    enum CodingKeys: String, CodingKey {
        case reps, good, misses, lockTimes, scored, points, positionPoints, speedPoints, balancePoints
    }

    /// Sets saved before the score have none: each value falls back to its start.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        reps = try c.decodeIfPresent(Int.self, forKey: .reps) ?? 0
        good = try c.decodeIfPresent(Int.self, forKey: .good) ?? 0
        misses = try c.decodeIfPresent([String: Int].self, forKey: .misses) ?? [:]
        lockTimes = try c.decodeIfPresent([Double].self, forKey: .lockTimes) ?? []
        scored = try c.decodeIfPresent(Int.self, forKey: .scored) ?? 0
        points = try c.decodeIfPresent(Double.self, forKey: .points) ?? 0
        positionPoints = try c.decodeIfPresent(Double.self, forKey: .positionPoints) ?? 0
        speedPoints = try c.decodeIfPresent(Double.self, forKey: .speedPoints) ?? 0
        balancePoints = try c.decodeIfPresent(Double.self, forKey: .balancePoints) ?? 0
    }

    public mutating func add(_ j: Judgement) {
        reps += 1
        if j.good { good += 1 }
        for m in j.misses { misses[m.rawValue, default: 0] += 1 }
        if let t = j.lockTime { lockTimes.append(t) }
    }

    public mutating func add(_ s: BallScore) {
        scored += 1
        points += s.total
        positionPoints += s.position
        speedPoints += s.speed
        balancePoints += s.balance
    }

    /// The set's score: the balls' average points, out of 100.
    public var score: Double? { scored > 0 ? points / Double(scored) : nil }

    /// The average of each part.
    public var breakdown: BallScore? {
        guard scored > 0 else { return nil }
        let n = Double(scored)
        return BallScore(position: positionPoints / n, speed: speedPoints / n, balance: balancePoints / n)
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
    /// Every ball judged, with its points (nil for sets saved before the score).
    public var log: [BallRecord]?
    /// A game's turns (nil for a set or HIIT).
    public var game: GameRecord?

    public init(id: UUID = UUID(), date: Date, duration: Double, layout: TableLayout, interval: Double, balls: Int, tracked: Bool,
                stats: SessionStats, hiit: HIITRecord? = nil, log: [BallRecord]? = nil, game: GameRecord? = nil) {
        self.id = id
        self.date = date
        self.duration = duration
        self.layout = layout
        self.interval = interval
        self.balls = balls
        self.tracked = tracked
        self.stats = stats
        self.hiit = hiit
        self.log = log
        self.game = game
    }

    /// How far from the hitting spot you stood, on average (cm).
    public var averageDistance: Double? {
        let d = (log ?? []).compactMap(\.distance)
        return d.isEmpty ? nil : d.reduce(0, +) / Double(d.count)
    }

    /// The sets saved as a list: one that can't be read is left out, and the others are kept.
    public static func list(from data: Data) -> [SessionRecord] {
        struct Each: Decodable {
            let record: SessionRecord?
            init(from decoder: Decoder) throws { record = try? SessionRecord(from: decoder) }
        }
        return ((try? JSONDecoder().decode([Each].self, from: data)) ?? []).compactMap(\.record)
    }

    /// One line per set, for a spreadsheet.
    public static func csv(_ records: [SessionRecord]) -> String {
        let iso = ISO8601DateFormatter()
        var lines = ["date,mode,layout,interval_s,balls,judged,good,good_pct,avg_lock_s,top_miss,"
            + Miss.allCases.map(\.rawValue).joined(separator: ",") + ",rounds,duration_s,score,position,speed,balance,avg_distance_cm"]
        for r in records {
            let s = r.stats
            var f: [String] = [
                iso.string(from: r.date), r.game != nil ? "game" : r.hiit == nil ? "set" : "hiit", r.layout.rawValue, String(format: "%.2f", r.interval), "\(r.balls)",
                "\(s.reps)", "\(s.good)", s.goodRate.map { String(format: "%.1f", $0 * 100) } ?? "",
                s.averageLock.map { String(format: "%.2f", $0) } ?? "", s.topMiss?.rawValue ?? ""
            ]
            f += Miss.allCases.map { "\(s.count($0))" }
            f.append(r.hiit.map { "\($0.rounds.count)" } ?? "")
            f.append(String(format: "%.0f", r.duration))
            let b = s.breakdown
            f += [s.score, b?.position, b?.speed, b?.balance, r.averageDistance].map { $0.map { String(format: "%.1f", $0) } ?? "" }
            lines.append(f.joined(separator: ","))
        }
        return lines.joined(separator: "\n") + "\n"
    }
}
