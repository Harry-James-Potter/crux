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
public struct Ball: Equatable, Sendable {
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
    /// The set is over.
    case finished
}

/// A set of the drill, without Bluetooth or a camera: give it the time and what the camera sees, and it says what each pod
/// shows and how each ball went.
///
/// Each ball lights a pod on your half (and in 6 + 6 the one it comes from on the far half). The tracker lights the pod
/// whose hitting spot is nearest to you; when it reaches the target the target turns orange, then green within the
/// tolerance. The ball is judged at your swing (or on the beat), and shows green or red until the next one.
public struct DrillMachine: Sendable {
    public enum Phase: Equatable, Sendable {
        case idle
        /// Seconds left before the first ball.
        case countdown(Double)
        case running
        case paused
        case finished
    }

    public static let countdownTime = 3.0
    /// A swing earlier than this in a ball's time (as a share of the interval) belongs to the ball before.
    public static let swingWindowStart = 0.3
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
    /// Seconds played, pauses left out.
    public private(set) var clock = 0.0
    public private(set) var lights: [String: Light] = [:]
    public private(set) var calibrator = StanceCalibrator()

    private var planner: Planner
    private var tracker = Tracker()
    private var hips = MotionTrack()
    private var swings: SwingDetector
    private var lastTick: Double?
    /// Absolute time minus the clock, while running.
    private var offset = 0.0
    /// The absolute time of the last swing's peak, not yet used.
    private var pendingSwing: Double?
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
        updateLights()
    }

    public var isRunning: Bool { phase == .running }

    public var isActive: Bool {
        switch phase {
        case .countdown, .running, .paused: return true
        case .idle, .finished: return false
        }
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
        clock = 0
        calibrator = StanceCalibrator()
        tracker.reset()
        swings.reset()
        pendingSwing = nil
        lastTick = t
        phase = .countdown(DrillMachine.countdownTime)
        updateLights()
    }

    public mutating func pause(at t: Double) {
        guard phase == .running else { return }
        phase = .paused
        updateLights()
    }

    public mutating func resume(at t: Double) {
        guard phase == .paused else { return }
        phase = .running
        lastTick = t
        offset = t - clock
        pendingSwing = nil
        updateLights()
    }

    @discardableResult
    public mutating func stop(at t: Double) -> [DrillEvent] {
        guard isActive else { return [] }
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
        if let w = pose.wrist, let s = swings.add(w - h, at: pose.time) { pendingSwing = s }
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
                events += newBall()
            }
        case .running:
            clock += dt
            offset = t - clock
            events += advance(now: t)
        case .idle, .paused, .finished:
            break
        }
        updateLights()
        return events
    }

    private mutating func advance(now t: Double) -> [DrillEvent] {
        guard var b = ball else { return newBall() }
        var events: [DrillEvent] = []
        let interval = settings.interval
        let bt = clock - b.start
        if tracking, b.judgement == nil {
            if let p = hips.position(at: t) {
                let target = near.firstIndex(of: b.target)
                if let i = tracker.update(position: p, spots: spots, target: target) {
                    b.tracker = near[i].id
                } else {
                    b.tracker = nil
                }
                let lockedNow = b.tracker == b.target.id && p.distance(to: b.shot.ideal) <= settings.tolerance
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
                        events += judge(&b, at: s, swung: true)
                    }
                    pendingSwing = nil
                }
            }
        } else {
            pendingSwing = nil
        }
        if bt >= interval {
            if tracking, b.judgement == nil { events += judge(&b, at: t, swung: false) }
            ball = b
            balls += 1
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

    private mutating func judge(_ b: inout Ball, at time: Double, swung: Bool) -> [DrillEvent] {
        let p = hips.position(at: time)
        let j = Judge.judge(shot: b.shot, position: p, speed: hips.speed(at: time), trackerOnTarget: b.tracker == b.target.id,
                            tolerance: settings.tolerance, swung: swung, requireSwing: settings.judgeAt == .swing,
                            stances: settings.stances, lockTime: b.lockTime)
        b.judgement = j
        if measuring, let p = p { calibrator.add(position: p, shot: b.shot) }
        stats.add(j)
        recent.append(j)
        if recent.count > 10 { recent.removeFirst(recent.count - 10) }
        return [.judged(j)]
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
        guard let shot = Shot(from: from, to: pick.target.position, onSideLine: pick.target.onSideLine,
                              rightHanded: s.rightHanded, pivot: s.pivot, stances: s.stances) else {
            phase = .finished
            ball = nil
            return [.finished]
        }
        let available = self.available
        spots = near.map { (slot: Slot) -> Vec2? in
            if let a = available, !a.contains(slot.id) { return nil }
            return Shot(from: from, to: slot.position, onSideLine: slot.onSideLine, rightHanded: s.rightHanded,
                        pivot: s.pivot, stances: s.stances)?.ideal
        }
        pendingSwing = nil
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
                    l[b.target.id] = b.locked ? .locked : .almost
                } else {
                    l[b.target.id] = .target
                    if let tr = b.tracker { l[tr] = .tracker }
                }
            } else {
                l[b.target.id] = .target
            }
        }
        lights = l
    }

    /// The set, for Activity (nil before the first ball ended).
    public func record(date: Date) -> SessionRecord? {
        guard balls > 0 || stats.reps > 0 else { return nil }
        return SessionRecord(date: date, duration: clock, layout: settings.layout, interval: settings.interval, balls: balls,
                             tracked: tracking, stats: stats)
    }
}
