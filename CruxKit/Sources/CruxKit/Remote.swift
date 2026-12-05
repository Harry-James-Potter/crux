import Foundation

/// What a set shows, as the set screen draws it. Made from the drill machine on the device running the set; a device
/// following that one gets a copy over the network, a few times a second.
public struct LiveSet: Equatable, Codable, Sendable {
    public var phase: DrillMachine.Phase
    public var settings: DrillSettings
    public var tracking: Bool
    public var measuring: Bool
    public var ball: Ball?
    public var balls: Int
    public var stats: SessionStats
    public var recent: [Judgement]
    public var clock: Double
    public var lights: [String: Light]
    /// Where you are on the table.
    public var position: Vec2?
    public var hiit: Bool
    public var ballsPerRound: Int
    public var roundsPlanned: Int
    public var round: Int
    public var restLeft: Double
    public var rounds: [RoundStats]
    public var resting: Bool
    public var workLeft: Double?
    /// Measuring your stance: the stances found so far (each stroke keeps `base`'s until it has enough swings).
    public var measured: Stances?
    /// The last balls judged with their points, up to 10 (none while measuring).
    public var recentBalls: [BallRecord]?
    /// The points of the ball in play, once it's judged.
    public var ballScore: BallScore?
    /// Your best set's score before this one: the score to beat (the app sets it; nil without one).
    public var best: Double?
    /// A game: how it stands (nil when not a game), and whether it's between two turns.
    public var game: GameState?
    public var changing: Bool?
    /// A game: the high scores' points when it started, most first (the app sets them), for the turns that make the table.
    public var tablePoints: [Int]?
    /// The camera saw a swing a moment ago (shown, so you can tell your swings are seen).
    public var swingSeen: Bool?

    public init(_ m: DrillMachine, base: Stances = .standard) {
        phase = m.phase
        settings = m.settings
        tracking = m.tracking
        measuring = m.measuring
        ball = m.ball
        balls = m.balls
        stats = m.stats
        recent = m.recent
        clock = m.clock
        lights = m.lights
        position = m.position
        hiit = m.hiit
        ballsPerRound = m.ballsPerRound
        roundsPlanned = m.roundsPlanned
        round = m.round
        restLeft = m.restLeft
        rounds = m.rounds
        resting = m.resting
        workLeft = m.workLeft
        measured = m.measuring ? m.calibrator.result(base: base) : nil
        recentBalls = m.log.isEmpty ? nil : Array(m.log.suffix(10))
        ballScore = m.ball?.judgement != nil && !m.measuring && m.play?.warming != true ? m.log.last?.score : nil
        game = m.play
        changing = m.game ? m.changing : nil
        swingSeen = m.swungAt.map { m.clock - $0 < LiveSet.swingShown }
    }

    /// How long a swing is shown (s).
    public static let swingShown = 0.8

    public var isRunning: Bool { phase == .running }

    public var isActive: Bool {
        switch phase {
        case .countdown, .running, .rest, .changeover, .paused: return true
        case .idle, .finished: return false
        }
    }
}

/// A device running a set (the host) and a device following it talk in these: the host sends what the set shows, and a
/// small picture from its camera when asked; the follower says what to do.
public enum RemoteMessage: Equatable, Codable, Sendable {
    case hello(RemoteHello)
    case state(RemoteState)
    case picture(RemotePicture)
    case command(RemoteCommand)
}

/// The first message each way.
public struct RemoteHello: Equatable, Codable, Sendable {
    /// Both sides must speak the same version: the follower says so when they don't.
    public static let current = 1

    public var version: Int
    /// What the device is: "iPhone", "iPad".
    public var device: String

    public init(device: String, version: Int = RemoteHello.current) {
        self.version = version
        self.device = device
    }
}

/// The host's set, and what's around it.
public struct RemoteState: Equatable, Codable, Sendable {
    /// The set screen is open on the host.
    public var sessionOpen: Bool
    public var live: LiveSet
    /// The pods' words ("12 pods"), and the spots with a pod ready.
    public var pods: String
    public var ready: Set<String>
    /// The demo player plays instead of you.
    public var demo: Bool
    /// The camera sees you now.
    public var seesYou: Bool
    /// The table is marked on the camera picture.
    public var tableMarked: Bool
    /// The host's settings now (the set's are in `live`).
    public var settings: DrillSettings

    public init(sessionOpen: Bool, live: LiveSet, pods: String, ready: Set<String>, demo: Bool, seesYou: Bool, tableMarked: Bool,
                settings: DrillSettings = DrillSettings()) {
        self.sessionOpen = sessionOpen
        self.live = live
        self.pods = pods
        self.ready = ready
        self.demo = demo
        self.seesYou = seesYou
        self.tableMarked = tableMarked
        self.settings = settings
    }
}

/// A small picture from the host's camera, with what Vision found in it.
public struct RemotePicture: Equatable, Codable, Sendable {
    public var jpeg: Data
    /// The hips and the racket hand's wrist, in the picture (0…1, top left 0,0).
    public var hips: Vec2?
    public var wrist: Vec2?
    /// The table's corners as marked, in the picture.
    public var corners: [Vec2]

    public init(jpeg: Data, hips: Vec2?, wrist: Vec2?, corners: [Vec2]) {
        self.jpeg = jpeg
        self.hips = hips
        self.wrist = wrist
        self.corners = corners
    }
}

/// What the follower asks the host to do.
public enum RemoteCommand: Equatable, Codable, Sendable {
    /// Start a set, or measure your stance, with these settings.
    case start(DrillSettings)
    case measure(DrillSettings)
    case pause
    case resume
    /// End the set (the balls played are kept).
    case stop
    /// The same set again.
    case again
    /// Close the set screen.
    case close
    /// Use the stance just measured.
    case useStance
    /// Send the camera's pictures, or stop sending them.
    case pictures(Bool)
}

/// Messages on a stream: each one is its JSON after its length, in 4 bytes (big-endian).
public enum RemoteWire {
    /// Longer than this, it isn't one of ours: the stream is dropped.
    public static let maxLength = 4 << 20

    public enum Failure: Error, Equatable {
        case tooLong(Int)
    }

    public static func frame(_ message: RemoteMessage) throws -> Data {
        let body = try encoder().encode(message)
        let n = UInt32(body.count)
        var out = Data([UInt8(n >> 24 & 0xFF), UInt8(n >> 16 & 0xFF), UInt8(n >> 8 & 0xFF), UInt8(n & 0xFF)])
        out.append(body)
        return out
    }

    static func encoder() -> JSONEncoder {
        let e = JSONEncoder()
        e.nonConformingFloatEncodingStrategy = .convertToString(positiveInfinity: "inf", negativeInfinity: "-inf", nan: "nan")
        return e
    }

    static func decoder() -> JSONDecoder {
        let d = JSONDecoder()
        d.nonConformingFloatDecodingStrategy = .convertFromString(positiveInfinity: "inf", negativeInfinity: "-inf", nan: "nan")
        return d
    }

    /// Reads messages from the bytes as they arrive, in pieces of any size. A message it can't read (from a newer
    /// version) is skipped.
    public struct Reader {
        private var buffer = Data()
        private let decoder = RemoteWire.decoder()
        public private(set) var skipped = 0

        public init() {}

        public mutating func push(_ data: Data) throws -> [RemoteMessage] {
            buffer.append(data)
            var out: [RemoteMessage] = []
            while buffer.count >= 4 {
                let s = buffer.startIndex
                let n = Int(buffer[s]) << 24 | Int(buffer[s + 1]) << 16 | Int(buffer[s + 2]) << 8 | Int(buffer[s + 3])
                guard n <= RemoteWire.maxLength else {
                    buffer.removeAll()
                    throw Failure.tooLong(n)
                }
                guard buffer.count >= 4 + n else { break }
                let body = buffer.subdata(in: (s + 4) ..< (s + 4 + n))
                buffer = buffer.subdata(in: (s + 4 + n) ..< buffer.endIndex)
                if let m = try? decoder.decode(RemoteMessage.self, from: body) {
                    out.append(m)
                } else {
                    skipped += 1
                }
            }
            return out
        }
    }
}
