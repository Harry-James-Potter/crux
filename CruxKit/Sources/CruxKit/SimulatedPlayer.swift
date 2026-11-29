import Foundation

/// A player in software, for the demo and the tests: after a reaction time it moves to the hitting spot, with an error
/// that depends on its level, sometimes corrects it, and swings on the beat.
public struct SimulatedPlayer: Sendable {
    public enum Level: String, CaseIterable, Sendable {
        case accurate, average, sloppy

        /// How far off it lands (cm, one standard deviation).
        var spread: Double { self == .accurate ? 4 : (self == .average ? 9 : 16) }
        /// How often it reacts late.
        var lateChance: Double { self == .accurate ? 0.03 : (self == .average ? 0.1 : 0.22) }
        /// What's left of the error after a correction.
        var fix: Double { self == .accurate ? 0.2 : (self == .average ? 0.3 : 0.5) }
    }

    public var level: Level
    public let rightHanded: Bool
    private var rng: SplitMix64
    private var start: Vec2
    private var p0: Vec2
    private var target1: Vec2
    private var target2: Vec2?
    private var react = 0.2
    private var move = 0.4
    private var t2 = 0.0
    private var move2 = 0.0
    private var swingSide = 1.0
    /// When it swings, in seconds into the ball.
    public private(set) var swingAt = 1.0

    public init(level: Level = .average, rightHanded: Bool = true, seed: UInt64 = 7) {
        self.level = level
        self.rightHanded = rightHanded
        rng = SplitMix64(seed: seed)
        let r = SimulatedPlayer.ready(rightHanded: rightHanded)
        start = r
        p0 = r
        target1 = r
    }

    /// Where it waits: behind the table, a little to the backhand side.
    public static func ready(rightHanded: Bool) -> Vec2 {
        Vec2(Table.width * (rightHanded ? 0.42 : 0.58), Table.length + 75)
    }

    /// Plans its moves for a new ball, from where it stands.
    public mutating func plan(_ shot: Shot, interval: Double, tolerance: Double, from current: Vec2) {
        let ready = SimulatedPlayer.ready(rightHanded: rightHanded)
        let err = Vec2(gauss() * level.spread, gauss() * level.spread)
        start = current
        p0 = current.lerp(to: ready, 0.3)
        target1 = shot.ideal + err
        react = 0.17 + unit() * 0.08 + (unit() < level.lateChance ? 0.25 : 0)
        move = 0.12 + target1.distance(to: p0) / 260
        swingAt = 0.8 * interval
        target2 = nil
        if err.length > tolerance * 0.8, react + move + 0.12 < swingAt {
            let fixed = shot.ideal + err * level.fix
            target2 = fixed
            t2 = react + move + 0.12
            move2 = 0.1 + fixed.distance(to: target1) / 220
        }
        let forehandSide: Double = rightHanded ? 1 : -1
        swingSide = shot.stroke == .forehand ? forehandSide : -forehandSide
    }

    /// Its hips, `t` seconds into the ball.
    public func hips(at t: Double) -> Vec2 {
        if t <= react { return start.lerp(to: p0, SimulatedPlayer.ease(t / react)) }
        let p1 = p0.lerp(to: target1, SimulatedPlayer.ease((t - react) / move))
        guard let second = target2, t > t2 else { return p1 }
        return target1.lerp(to: second, SimulatedPlayer.ease((t - t2) / move2))
    }

    /// Its racket hand's wrist: beside the hips, then a quick swing across around `swingAt`.
    public func wrist(at t: Double) -> Vec2 {
        let base = hips(at: t) + Vec2(28 * swingSide, -10)
        let s = (t - (swingAt - 0.12)) / 0.24
        guard s > 0 else { return base }
        if s < 1 {
            return base + Vec2(-swingSide * 70 * SimulatedPlayer.ease(s), -25 * sin(Double.pi * s))
        }
        let back = min(1, (s - 1) * 0.24 / 0.5)
        return base + Vec2(-swingSide * 70 * (1 - back), 0)
    }

    static func ease(_ q: Double) -> Double {
        let x = min(1, max(0, q))
        return x < 0.5 ? 2 * x * x : 1 - (2 - 2 * x) * (2 - 2 * x) / 2
    }

    private mutating func unit() -> Double { Double.random(in: 0..<1, using: &rng) }

    private mutating func gauss() -> Double {
        var u = 0.0
        while u == 0 { u = unit() }
        let v = unit()
        return max(-2.5, min(2.5, (-2 * log(u)).squareRoot() * cos(2 * Double.pi * v)))
    }
}
