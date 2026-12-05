import Foundation

/// When a ball is judged.
public enum JudgeMoment: String, Codable, CaseIterable, Sendable {
    /// On the beat, at 80% of the time between two balls: where you stand then, no swing needed. The footwork itself.
    case beat
    /// At your swing, seen by the camera (no swing: a miss).
    case swing

    public var title: String { self == .swing ? "Your swing" : "The beat" }
}

/// A set of a number of balls, or HIIT: rounds of balls with a rest between them.
public enum DrillMode: String, Codable, CaseIterable, Sendable {
    case set, hiit, game

    public var title: String {
        switch self {
        case .set: return "Set"
        case .hiit: return "HIIT"
        case .game: return "Game"
        }
    }
}

/// The drill's settings, kept between launches. A setting added later decodes to its default from what was saved before.
public struct DrillSettings: Equatable, Codable, Sendable {
    public var layout: TableLayout = .sixAndSix
    /// Seconds between two balls.
    public var interval: Double = 1.25
    public var rightHanded = true
    /// Backhand and elbow balls are played with a pivot forehand.
    public var pivot = true
    /// How near the hitting spot counts as there (cm).
    public var tolerance: Double = 10
    public var judgeAt: JudgeMoment = .beat
    /// Balls in a set; 0 for no limit.
    public var ballsPerSet = 30
    public var lockSound = true
    public var stances: Stances = .standard
    /// The wrist's speed that makes a swing (cm/s).
    public var swingSpeed: Double = 220
    public var mode: DrillMode = .set
    /// HIIT: seconds of work in a round, seconds of rest between rounds, how many rounds, and its sounds.
    public var work: Double = 30
    public var rest: Double = 15
    public var rounds = 8
    public var hiitSounds = true
    /// Your height (cm): the camera places your hips from it.
    public var playerHeight: Double = 175
    /// A game's players, in turn order.
    public var players: [GamePlayer] = [.first]
    /// A game: balls at the drill's speed that start each turn and don't count (0: none).
    public var warmUp = 10

    public static let intervals: [Double] = [1.0, 1.25, 1.5, 1.75, 2.0, 2.5]
    /// A game's warm-up, in balls per turn.
    public static let warmUps = [0, 10, 20, 30]
    public static let tolerances: [Double] = [6, 8, 10, 12, 15, 20]
    public static let setLengths = [20, 30, 50, 100, 0]
    public static let works: [Double] = [20, 30, 40, 45, 60]
    public static let rests: [Double] = [10, 15, 20, 30, 45, 60]
    public static let roundCounts = [4, 6, 8, 10, 12]
    public static let playerHeights: [Double] = Array(stride(from: 140.0, through: 210.0, by: 5.0))

    /// The drill's choices from another device's settings (the one following a set, or the one running it): the layout,
    /// mode, timing and judging. Your stances, height, swing speed and sounds stay this device's.
    public func withDrill(from other: DrillSettings) -> DrillSettings {
        var s = self
        s.layout = other.layout
        s.mode = other.mode
        s.interval = other.interval
        s.rightHanded = other.rightHanded
        s.pivot = other.pivot
        s.tolerance = other.tolerance
        s.judgeAt = other.judgeAt
        s.ballsPerSet = other.ballsPerSet
        s.work = other.work
        s.rest = other.rest
        s.rounds = other.rounds
        s.players = other.players
        s.warmUp = other.warmUp
        return s
    }

    /// Your hips above the table top (cm), in the ready position: about half your height off the floor, a little lower with
    /// the knees bent. The camera sees your hips, and needs their height to tell how far back you are.
    public var hipsAboveTable: Double { playerHeight * 0.52 - 10 - Table.height }

    /// HIIT: the balls in a round, as many as fit in the work time.
    public var ballsPerRound: Int { max(1, Int((work / interval).rounded())) }

    /// HIIT: the whole session, rests included (seconds).
    public var hiitLength: Double { Double(rounds * ballsPerRound) * interval + Double(max(0, rounds - 1)) * rest }

    public init() {}

    enum CodingKeys: String, CodingKey {
        case layout, interval, rightHanded, pivot, tolerance, judgeAt, ballsPerSet, lockSound, stances, swingSpeed
        case mode, work, rest, rounds, hiitSounds, playerHeight, players, warmUp
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = DrillSettings()
        layout = (try? c.decodeIfPresent(TableLayout.self, forKey: .layout)) ?? d.layout
        interval = (try? c.decodeIfPresent(Double.self, forKey: .interval)) ?? d.interval
        rightHanded = (try? c.decodeIfPresent(Bool.self, forKey: .rightHanded)) ?? d.rightHanded
        pivot = (try? c.decodeIfPresent(Bool.self, forKey: .pivot)) ?? d.pivot
        tolerance = (try? c.decodeIfPresent(Double.self, forKey: .tolerance)) ?? d.tolerance
        judgeAt = (try? c.decodeIfPresent(JudgeMoment.self, forKey: .judgeAt)) ?? d.judgeAt
        ballsPerSet = (try? c.decodeIfPresent(Int.self, forKey: .ballsPerSet)) ?? d.ballsPerSet
        lockSound = (try? c.decodeIfPresent(Bool.self, forKey: .lockSound)) ?? d.lockSound
        stances = (try? c.decodeIfPresent(Stances.self, forKey: .stances)) ?? d.stances
        swingSpeed = (try? c.decodeIfPresent(Double.self, forKey: .swingSpeed)) ?? d.swingSpeed
        mode = (try? c.decodeIfPresent(DrillMode.self, forKey: .mode)) ?? d.mode
        work = (try? c.decodeIfPresent(Double.self, forKey: .work)) ?? d.work
        rest = (try? c.decodeIfPresent(Double.self, forKey: .rest)) ?? d.rest
        rounds = (try? c.decodeIfPresent(Int.self, forKey: .rounds)) ?? d.rounds
        hiitSounds = (try? c.decodeIfPresent(Bool.self, forKey: .hiitSounds)) ?? d.hiitSounds
        playerHeight = (try? c.decodeIfPresent(Double.self, forKey: .playerHeight)) ?? d.playerHeight
        players = (try? c.decodeIfPresent([GamePlayer].self, forKey: .players)) ?? d.players
        players = players.isEmpty ? d.players : Array(players.prefix(GameRules.maxPlayers))
        warmUp = min(max((try? c.decodeIfPresent(Int.self, forKey: .warmUp)) ?? d.warmUp, 0), DrillSettings.warmUps.last ?? 30)
        playerHeight = min(max(playerHeight, 100), 230)
        work = min(max(work, 5), 300)
        rest = min(max(rest, 0), 300)
        rounds = min(max(rounds, 1), 50)
        interval = min(max(interval, 0.6), 5)
        tolerance = min(max(tolerance, 3), 40)
        ballsPerSet = max(ballsPerSet, 0)
    }
}

/// Words for numbers, in the app's style.
public enum Words {
    /// "1.25 s", "1.5 s", "2 s".
    public static func seconds(_ s: Double) -> String {
        let r = (s * 100).rounded() / 100
        if r == r.rounded() { return "\(Int(r)) s" }
        if (r * 10) == (r * 10).rounded() { return String(format: "%.1f s", r) }
        return String(format: "%.2f s", r)
    }

    /// "3:07".
    public static func clock(_ seconds: Double) -> String {
        let s = max(0, Int(seconds.rounded(.down)))
        return String(format: "%ld:%02ld", s / 60, s % 60)
    }

    public static func percent(_ v: Double) -> String { "\(Int((v * 100).rounded()))%" }

    public static func centimetres(_ v: Double) -> String { "\(Int(v.rounded())) cm" }

    /// A score or a ball's points, rounded: "78".
    public static func points(_ v: Double) -> String { "\(Int(v.rounded()))" }

    /// Where you stood against the hitting spot: "3 cm behind, 2 cm left", "On the spot".
    public static func offset(_ v: Vec2) -> String {
        let depth = Int(v.y.rounded()), side = Int(v.x.rounded())
        var parts: [String] = []
        if depth != 0 { parts.append("\(abs(depth)) cm " + (depth > 0 ? "behind" : "in front")) }
        if side != 0 { parts.append("\(abs(side)) cm " + (side > 0 ? "right" : "left")) }
        return parts.isEmpty ? "On the spot" : parts.joined(separator: ", ")
    }

    public static func plural(_ n: Int, _ word: String) -> String { "\(n) \(word)\(n == 1 ? "" : "s")" }

    public static func setLength(_ n: Int) -> String { n == 0 ? "No limit" : plural(n, "ball") }
}

/// A random number generator that can start from a seed, so tests and the demo can repeat themselves.
public struct SplitMix64: RandomNumberGenerator, Sendable {
    private var state: UInt64

    public init(seed: UInt64) {
        state = seed
    }

    public mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}

/// Picks each ball: a pod on the far half (6 + 6) and a pod on your half, never the same pod on your half twice in a row.
public struct Planner: Sendable {
    private var rng: SplitMix64
    public private(set) var lastTarget: String?

    public init(seed: UInt64) {
        rng = SplitMix64(seed: seed)
    }

    /// `available`: the spots with a pod (nil: every spot). With no pod on the far half, the ball still comes from one of
    /// its spots (6 + 6) or from the opponent's middle (12 on my side).
    public mutating func next(layout: TableLayout, available: Set<String>?) -> (from: Slot?, target: Slot)? {
        let near = layout.nearSlots
        var targets = available.map { a in near.filter { a.contains($0.id) } } ?? near
        if targets.isEmpty { return nil }
        if targets.count > 1, let last = lastTarget { targets.removeAll { $0.id == last } }
        guard let target = targets.randomElement(using: &rng) else { return nil }
        lastTarget = target.id
        let far = layout.farSlots
        guard !far.isEmpty else { return (nil, target) }
        let lit = available.map { a in far.filter { a.contains($0.id) } } ?? far
        let from = (lit.isEmpty ? far : lit).randomElement(using: &rng)
        return (from, target)
    }
}

/// Learns where you stand for each stroke: the stance at each swing while measuring, then the middle value of each.
public struct StanceCalibrator: Sendable {
    public private(set) var forehand: [Stance] = []
    public private(set) var backhand: [Stance] = []

    public static let needed = 4

    public init() {}

    public mutating func add(position p: Vec2, shot: Shot) {
        let s = shot.stance(of: p)
        // Not a stance at all: on the wrong side, or nowhere near the ball.
        guard s.lateral > -5, s.lateral < 100, s.depth > -20, s.depth < 120 else { return }
        if shot.stroke == .forehand { forehand.append(s) } else { backhand.append(s) }
    }

    public func count(_ stroke: Stroke) -> Int { stroke == .forehand ? forehand.count : backhand.count }

    /// The measured stances; a stroke with too few swings keeps `base`'s.
    public func result(base: Stances) -> Stances {
        var out = base
        if let f = StanceCalibrator.middle(forehand) { out.forehand = f }
        if let b = StanceCalibrator.middle(backhand) { out.backhand = b }
        return out
    }

    static func middle(_ list: [Stance]) -> Stance? {
        guard list.count >= needed else { return nil }
        func median(_ v: [Double]) -> Double {
            let s = v.sorted()
            return s.count % 2 == 1 ? s[s.count / 2] : (s[s.count / 2 - 1] + s[s.count / 2]) / 2
        }
        return Stance(lateral: median(list.map(\.lateral)), depth: median(list.map(\.depth)))
    }
}
