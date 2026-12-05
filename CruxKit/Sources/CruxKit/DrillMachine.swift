import Foundation

/// One camera frame, on the table's plane (cm): the hips and the racket hand's wrist, and when the frame was taken.
public struct Pose: Equatable, Sendable {
    public var time: Double
    public var hips: Vec2?
    public var wrist: Vec2?

    public init(time: Double, hips: Vec2?, wrist: Vec2?) {
        self.time = time
        self.hips = hips
        self.wrist = wrist
    }
}

/// The ball in play.
public struct Ball: Equatable, Codable, Sendable {
    public let number: Int
    /// When it started, on the session's clock.
    public let start: Double
    /// The pod on the far half it comes from (6 + 6).
    public let from: Slot?
    public let target: Slot
    public let shot: Shot
    /// The slot the tracker lights.
    public var tracker: String?
    public var locked = false
    /// Seconds from the lights to the first lock.
    public var lockTime: Double?
    public var judgement: Judgement?

    public init(number: Int, start: Double, from: Slot?, target: Slot, shot: Shot) {
        self.number = number
        self.start = start
        self.from = from
        self.target = target
        self.shot = shot
    }
}

public enum DrillEvent: Equatable, Sendable {
    /// A new ball, by its number.
    case ball(Int)
    /// You got to the hitting spot (once per ball).
    case locked
    case judged(Judgement)
    /// HIIT: a round starts (its number), a rest starts (after that round), one of the rest's (or a game's changeover's)
    /// last three seconds.
    case work(Int)
    case rest(Int)
    case cue
    /// A game: the warm-up over (the turn counts from the next ball), a new level (its number), a life lost (the lives
    /// left), a turn over (its position in the game, from 0).
    case warmUpDone
    case levelUp(Int)
    case lifeLost(Int)
    case turnOver(Int)
    /// The set is over.
    case finished
}

/// A set of the drill, without Bluetooth or a camera: give it the time and what the camera sees, and it says what each pod
/// shows and how each ball went.
///
/// Each ball lights a pod on your half (and in 6 + 6 the one it comes from on the far half). The tracker lights the pod
/// whose hitting spot is nearest to you; when it reaches the target the target turns orange, then green within the
/// tolerance. The ball is judged at your swing (or on the beat), and shows green or red until the next one.
///
/// In HIIT, the balls come in rounds, as many as fit in the work time, with a rest between rounds: the pods go dark, then
/// all flash white in the rest's last three seconds.
///
/// In a game, the players take turns, one set each, by `GameRules`: three lives, combos, faster balls level by level;
/// between two turns, a changeover like a rest.
public struct DrillMachine: Sendable {
    public enum Phase: Equatable, Codable, Sendable {
        case idle
        /// Seconds left before the first ball.
        case countdown(Double)
        case running
        /// HIIT, between two rounds.
        case rest
        /// A game, between two turns.
        case changeover
        case paused
        case finished
    }

    public static let countdownTime = 3.0
    /// A swing earlier than this in a ball's time (as a share of the interval) belongs to the ball before.
    public static let swingWindowStart = 0.3
    /// A swing this close to the next ball is the last one there's time for: judged as it comes (s).
    public static let lastChance = 0.35
    /// On the beat: this share of the interval.
    public static let beat = 0.8

    public private(set) var phase: Phase = .idle
    public let settings: DrillSettings
    /// The camera follows you: the tracker and judging. Without it the pods light as they always have.
    public let tracking: Bool
    /// The spots with a pod (nil: every spot).
    public let available: Set<String>?
    /// Measuring your stance instead of judging.
    public let measuring: Bool

    public private(set) var ball: Ball?
    /// Balls played to the end.
    public private(set) var balls = 0
    public private(set) var stats = SessionStats()
    /// The last 10 judgements, oldest first.
    public private(set) var recent: [Judgement] = []
    /// Every ball judged, with its points (not while measuring your stance).
    public private(set) var log: [BallRecord] = []
    /// Seconds played, pauses left out.
    public private(set) var clock = 0.0
    public private(set) var lights: [String: Light] = [:]
    public private(set) var calibrator = StanceCalibrator()
    /// HIIT: on, the balls in a round, the rounds to play; the round in play, its balls so far, the rest's seconds left,
    /// and each round's counts.
    public let hiit: Bool
    public let ballsPerRound: Int
    public let roundsPlanned: Int
    public private(set) var round = 0
    public private(set) var inRound = 0
    public private(set) var restLeft = 0.0
    public private(set) var rounds: [RoundStats] = []
    /// A game: on, its players, and how it stands (nil when not a game).
    public let game: Bool
    private let players: [GamePlayer]
    public private(set) var play: GameState?
    /// Seconds between two balls now: the drill's, or the game's level's.
    public private(set) var interval: Double
    private var pausedFrom: Phase?

    private var planner: Planner
    private var tracker = Tracker()
    private var hips = MotionTrack()
    private var swings: SwingDetector
    private var lastTick: Double?
    /// Absolute time minus the clock, while running.
    private var offset = 0.0
    /// The absolute time of the last swing's peak, not yet used.
    private var pendingSwing: Double?
    /// When the camera last saw a swing, on the set's clock: shown, so you can tell your swings are seen.
    public private(set) var swungAt: Double?
    /// A swing of this ball from out of the zone, or on the move (the moment just before it): judged at the end of the
    /// ball unless a better one comes.
    private var earlySwing: Double?
    /// The hitting spot of each slot on your half, for the ball in play (nil for a slot without a pod).
    public private(set) var spots: [Vec2?] = []
    private let near: [Slot]

    public init(settings: DrillSettings, tracking: Bool, available: Set<String>? = nil, measuring: Bool = false,
                seed: UInt64 = UInt64.random(in: 0 ... UInt64.max)) {
        self.settings = settings
        self.tracking = tracking
        self.available = available
        self.measuring = measuring
        planner = Planner(seed: seed)
        swings = SwingDetector(threshold: settings.swingSpeed)
        near = settings.layout.nearSlots
        hiit = settings.mode == .hiit && !measuring
        ballsPerRound = settings.ballsPerRound
        roundsPlanned = max(1, settings.rounds)
        // A game needs judging: without the camera, a set.
        game = settings.mode == .game && tracking && !measuring
        players = GamePlayer.named(settings.players)
        interval = settings.interval
        updateLights()
    }

    public var isRunning: Bool { phase == .running }

    public var isActive: Bool {
        switch phase {
        case .countdown, .running, .rest, .changeover, .paused: return true
        case .idle, .finished: return false
        }
    }

    /// HIIT, resting (paused in a rest too).
    public var resting: Bool { phase == .rest || (phase == .paused && pausedFrom == .rest) }

    /// A game, between two turns (paused there too).
    public var changing: Bool { phase == .changeover || (phase == .paused && pausedFrom == .changeover) }

    /// HIIT: seconds of work left in the round, the ball in play included.
    public var workLeft: Double? {
        guard hiit, let bt = ballTime else { return nil }
        return max(0, Double(ballsPerRound - inRound) * interval - bt)
    }

    /// The racket hand for the ball in play: the player's whose turn it is, in a game.
    private var rightHanded: Bool {
        guard game, let p = play, players.indices.contains(p.player) else { return settings.rightHanded }
        return players[p.player].rightHanded
    }

    /// Seconds into the ball in play.
    public var ballTime: Double? { ball.map { clock - $0.start } }

    /// Where you stand now (smoothed), while the camera sees you.
    public var position: Vec2? { lastTick.flatMap { hips.position(at: $0) } }

    // MARK: Controls

    public mutating func start(at t: Double) {
        guard !isActive else { return }
        ball = nil
        balls = 0
        stats = SessionStats()
        recent = []
        log = []
        clock = 0
        calibrator = StanceCalibrator()
        tracker.reset()
        swings.reset()
        pendingSwing = nil
        earlySwing = nil
        swungAt = nil
        round = 0
        inRound = 0
        restLeft = 0
        rounds = []
        play = game ? GameState(players: players.map(\.name), warmUp: settings.warmUp) : nil
        interval = settings.interval
        pausedFrom = nil
        lastTick = t
        phase = .countdown(DrillMachine.countdownTime)
        updateLights()
    }

    public mutating func pause(at t: Double) {
        guard phase == .running || phase == .rest || phase == .changeover else { return }
        pausedFrom = phase
        phase = .paused
        updateLights()
    }

    public mutating func resume(at t: Double) {
        guard phase == .paused else { return }
        phase = pausedFrom ?? .running
        lastTick = t
        offset = t - clock
        pendingSwing = nil
        updateLights()
    }

    @discardableResult
    public mutating func stop(at t: Double) -> [DrillEvent] {
        guard isActive else { return [] }
        // A game stopped during a turn: the turn so far counts.
        if game, !changing, var p = play, p.balls > 0 {
            _ = p.turnEnded()
            play = p
        }
        phase = .finished
        ball = nil
        updateLights()
        return [.finished]
    }

    // MARK: What the camera sees

    /// The swing is the wrist moving fast against the hips: a step to the side moves both and isn't a swing.
    public mutating func see(_ pose: Pose) {
        guard let h = pose.hips else { return }
        hips.add(h, at: pose.time)
        if let w = pose.wrist, let s = swings.add(w - h, at: pose.time) {
            pendingSwing = s
            swungAt = s - offset
        }
    }

    // MARK: Time

    public mutating func tick(at t: Double) -> [DrillEvent] {
        let dt = lastTick.map { min(max(t - $0, 0), 0.1) } ?? 0
        lastTick = t
        var events: [DrillEvent] = []
        switch phase {
        case let .countdown(left):
            if left - dt > 0 {
                phase = .countdown(left - dt)
            } else {
                phase = .running
                offset = t - clock
                if hiit { events += startRound() }
                events += newBall()
            }
        case .running:
            clock += dt
            offset = t - clock
            events += advance(now: t)
        case .rest:
            clock += dt
            offset = t - clock
            let before = restLeft
            restLeft -= dt
            if restLeft <= 0 {
                restLeft = 0
                phase = .running
                events += startRound()
                events += newBall()
            } else if restLeft < 3, before.rounded(.down) != restLeft.rounded(.down) {
                events.append(.cue)
            }
        case .changeover:
            clock += dt
            offset = t - clock
            guard var p = play else { break }
            let before = p.changeLeft
            p.changeLeft -= dt
            play = p
            if p.changeLeft <= 0 {
                play?.changeLeft = 0
                phase = .running
                tracker.reset()
                swings.reset()
                pendingSwing = nil
                earlySwing = nil
                events += newBall()
            } else if p.changeLeft < 3, before.rounded(.down) != p.changeLeft.rounded(.down) {
                events.append(.cue)
            }
        case .idle, .paused, .finished:
            break
        }
        updateLights()
        return events
    }

    private mutating func advance(now t: Double) -> [DrillEvent] {
        guard var b = ball else { return newBall() }
        var events: [DrillEvent] = []
        let interval = self.interval
        let bt = clock - b.start
        if tracking, b.judgement == nil {
            if let p = hips.position(at: t) {
                let target = near.firstIndex(of: b.target)
                // Where the ball is met from (your stroke crosses its path): the white light on the target, which turns
                // green, wherever along the path you are.
                let inZone = Judge.inZone(shot: b.shot, position: p, tolerance: settings.tolerance, stances: settings.stances)
                if inZone, let target {
                    tracker.hold(target)
                    b.tracker = b.target.id
                } else if let i = tracker.update(position: p, spots: spots, target: target) {
                    b.tracker = near[i].id
                } else {
                    b.tracker = nil
                }
                let lockedNow = inZone && b.tracker == b.target.id
                if lockedNow, b.lockTime == nil {
                    b.lockTime = bt
                    events.append(.locked)
                }
                b.locked = lockedNow
            } else {
                b.tracker = nil
                b.locked = false
            }
            switch settings.judgeAt {
            case .beat:
                if bt >= DrillMachine.beat * interval { events += judge(&b, at: t, swung: true) }
            case .swing:
                if let s = pendingSwing {
                    let sbt = s - offset - b.start
                    if sbt >= DrillMachine.swingWindowStart * interval, sbt <= interval + 0.05 {
                        // Judged from the stance just before the swing. One from out of the zone, or on the move (an arm
                        // swinging on the way), doesn't end the ball while there's time for another: the last one
                        // counts, at the end of the ball.
                        let at = s - Judge.beforeSwing
                        if judgement(b, at: at, swung: true).good || sbt > interval - DrillMachine.lastChance {
                            events += judge(&b, at: at, swung: true)
                        } else {
                            earlySwing = at
                        }
                    }
                    pendingSwing = nil
                }
            }
        } else {
            pendingSwing = nil
        }
        if bt >= interval {
            if tracking, b.judgement == nil { events += judge(&b, at: earlySwing ?? t, swung: earlySwing != nil) }
            ball = b
            balls += 1
            if game, var p = play {
                if p.warming {
                    // A warm-up ball: the turn counts from the ball after the last one.
                    p.warmUpLeft -= 1
                    play = p
                    if !p.warming { events.append(.warmUpDone) }
                    return events + newBall()
                }
                p.balls += 1
                play = p
                guard p.lives <= 0 || p.balls >= GameRules.maxBalls else { return events + newBall() }
                // The turn is over: the next player's after a changeover, or the end of the game.
                _ = p.turnEnded()
                events.append(.turnOver(p.turns.count - 1))
                ball = nil
                if p.player + 1 >= p.players.count {
                    play = p
                    phase = .finished
                    events.append(.finished)
                    return events
                }
                p.nextTurn()
                p.changeLeft = GameRules.changeover
                play = p
                self.interval = settings.interval
                phase = .changeover
                return events
            }
            if hiit {
                if round >= 1, round <= rounds.count { rounds[round - 1].balls += 1 }
                inRound += 1
                if inRound < ballsPerRound { return events + newBall() }
                ball = nil
                if round >= roundsPlanned {
                    phase = .finished
                    events.append(.finished)
                    return events
                }
                phase = .rest
                restLeft = settings.rest
                events.append(.rest(round))
                return events
            }
            if settings.ballsPerSet > 0, balls >= settings.ballsPerSet {
                phase = .finished
                ball = nil
                events.append(.finished)
                return events
            }
            return events + newBall()
        }
        ball = b
        return events
    }

    /// A ball judged from where you were at `time`, and how fast you moved then.
    private func judgement(_ b: Ball, at time: Double, swung: Bool) -> Judgement {
        Judge.judge(shot: b.shot, position: hips.position(at: time), speed: hips.speed(at: time), tolerance: settings.tolerance,
                    swung: swung, requireSwing: settings.judgeAt == .swing, stances: settings.stances, lockTime: b.lockTime)
    }

    private mutating func judge(_ b: inout Ball, at time: Double, swung: Bool) -> [DrillEvent] {
        let p = hips.position(at: time)
        let j = judgement(b, at: time, swung: swung)
        b.judgement = j
        // A game's warm-up: judged, so you see how it went, but nothing counts.
        if game, play?.warming == true { return [.judged(j)] }
        if measuring, let p = p { calibrator.add(position: p, shot: b.shot) }
        stats.add(j)
        var events: [DrillEvent] = [.judged(j)]
        if !measuring {
            let s = BallScore(j, interval: interval, tolerance: settings.tolerance)
            stats.add(s)
            log.append(BallRecord(target: b.target.id, place: b.shot.place, stroke: b.shot.stroke, pivot: b.shot.pivot, score: s,
                                  distance: j.distance, lockTime: j.lockTime, misses: j.misses, offset: p.map { $0 - b.shot.ideal }))
            if game, var g = play {
                if j.good {
                    // A good ball: its points times the run; five more good balls, a new level.
                    g.combo += 1
                    g.bestCombo = max(g.bestCombo, g.combo)
                    let points = Int((s.total * Double(g.multiplier)).rounded())
                    g.points += points
                    g.lastPoints = points
                    g.good += 1
                    let level = GameRules.level(good: g.good)
                    if level > g.level {
                        g.level = level
                        events.append(.levelUp(level))
                    }
                } else {
                    // A miss: nothing, the run starts again, a life lost.
                    g.combo = 0
                    g.lastPoints = 0
                    g.lives = max(0, g.lives - 1)
                    events.append(.lifeLost(g.lives))
                }
                play = g
            }
        }
        if hiit, round >= 1, round <= rounds.count {
            rounds[round - 1].reps += 1
            if j.good { rounds[round - 1].good += 1 }
        }
        recent.append(j)
        if recent.count > 10 { recent.removeFirst(recent.count - 10) }
        return events
    }

    private mutating func startRound() -> [DrillEvent] {
        round += 1
        inRound = 0
        rounds.append(RoundStats())
        return [.work(round)]
    }

    private mutating func newBall() -> [DrillEvent] {
        let layout = settings.layout
        let s = settings
        guard let pick = planner.next(layout: layout, available: available) else {
            phase = .finished
            ball = nil
            return [.finished]
        }
        let from = pick.from?.position ?? layout.origin
        let right = rightHanded
        if game, let p = play { interval = GameRules.interval(start: s.interval, level: p.level) }
        guard let shot = Shot(from: from, to: pick.target.position, onSideLine: pick.target.onSideLine,
                              rightHanded: right, pivot: s.pivot, stances: s.stances) else {
            phase = .finished
            ball = nil
            return [.finished]
        }
        let available = self.available
        spots = near.map { (slot: Slot) -> Vec2? in
            if let a = available, !a.contains(slot.id) { return nil }
            return Shot(from: from, to: slot.position, onSideLine: slot.onSideLine, rightHanded: right,
                        pivot: s.pivot, stances: s.stances)?.ideal
        }
        pendingSwing = nil
        earlySwing = nil
        ball = Ball(number: balls + 1, start: clock, from: pick.from, target: pick.target, shot: shot)
        return [.ball(balls + 1)]
    }

    private mutating func updateLights() {
        var l: [String: Light] = [:]
        for s in settings.layout.slots { l[s.id] = .off }
        if phase == .running, let b = ball {
            if let f = b.from { l[f.id] = .from }
            if let j = b.judgement {
                l[b.target.id] = (j.good || measuring) ? .good : .miss
            } else if tracking {
                if b.tracker == b.target.id {
                    l[b.target.id] = b.locked ? .locked : .tracker
                } else {
                    l[b.target.id] = .target
                    if let tr = b.tracker { l[tr] = .tracker }
                }
            } else {
                l[b.target.id] = .target
            }
        }
        // The last three seconds of a rest, or of a game's changeover: every pod flashes white, once a second.
        if phase == .rest, restLeft < 3, restLeft.truncatingRemainder(dividingBy: 1) > 0.5 {
            for s in settings.layout.slots { l[s.id] = .cue }
        }
        if phase == .changeover, let left = play?.changeLeft, left < 3, left.truncatingRemainder(dividingBy: 1) > 0.5 {
            for s in settings.layout.slots { l[s.id] = .cue }
        }
        lights = l
    }

    /// The set, for Activity (nil before the first ball ended).
    public func record(date: Date) -> SessionRecord? {
        guard balls > 0 || stats.reps > 0 else { return nil }
        let h = hiit ? HIITRecord(work: settings.work, rest: settings.rest, perRound: ballsPerRound, roundsPlanned: roundsPlanned,
                                  rounds: rounds) : nil
        return SessionRecord(date: date, duration: clock, layout: settings.layout, interval: settings.interval, balls: balls,
                             tracked: tracking, stats: stats, hiit: h, log: tracking ? log : nil,
                             game: play.map { GameRecord(turns: $0.turns, startInterval: settings.interval) })
    }
}
