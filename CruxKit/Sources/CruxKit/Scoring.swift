import Foundation

/// Points for one ball, out of 100: where you stood (60), how quickly you got there (30), and keeping still as you swung
/// (10). A ball not played (not seen, no swing, on the wrong side of it) scores nothing. A set's score is the average.
public struct BallScore: Equatable, Codable, Sendable {
    public static let positionMax = 60.0
    public static let speedMax = 30.0
    public static let balanceMax = 10.0

    public var position: Double
    public var speed: Double
    public var balance: Double

    public var total: Double { position + speed + balance }

    public init(position: Double, speed: Double, balance: Double) {
        self.position = position
        self.speed = speed
        self.balance = balance
    }

    /// Position: full on the hitting spot, 70% at the edge of the hitting zone, none from three times as far (balls judged
    /// before the zone: full within half the tolerance of the spot, none from four times it). Speed: full when you got
    /// there in the first 35% of the time between balls, none when you never did. Balance: none when still moving.
    public init(_ j: Judgement, interval: Double, tolerance: Double) {
        let unplayed: Set<Miss> = [.notSeen, .noSwing, .wrongSide]
        guard let d = j.distance, !j.misses.contains(where: unplayed.contains) else {
            self.init(position: 0, speed: 0, balance: 0)
            return
        }
        let position: Double
        if let z = j.zone {
            position = BallScore.positionMax * (z <= 1 ? 1 - 0.3 * z : 0.7 * max(0, 1 - (z - 1) / 2))
        } else {
            let t = max(tolerance, 1)
            let near = t / 2, far = 4 * t
            position = BallScore.positionMax * min(max((far - d) / (far - near), 0), 1)
        }
        var speed = 0.0
        if let lt = j.lockTime, interval > 0 {
            speed = BallScore.speedMax * min(max((interval - lt) / (0.65 * interval), 0), 1)
        }
        let balance = j.misses.contains(.stillMoving) ? 0 : BallScore.balanceMax
        self.init(position: position, speed: speed, balance: balance)
    }

    /// Where the points went: the part that lost the most, against what it could give.
    public var weakest: Part {
        let lost = [(Part.position, 1 - position / BallScore.positionMax), (.speed, 1 - speed / BallScore.speedMax),
                    (.balance, 1 - balance / BallScore.balanceMax)]
        return lost.max { $0.1 < $1.1 }!.0
    }

    public enum Part: String, CaseIterable, Sendable {
        case position, speed, balance

        public var title: String {
            switch self {
            case .position: return "Position"
            case .speed: return "Speed"
            case .balance: return "Balance"
            }
        }

        public var max: Double {
            switch self {
            case .position: return BallScore.positionMax
            case .speed: return BallScore.speedMax
            case .balance: return BallScore.balanceMax
            }
        }
    }

    public subscript(part: Part) -> Double {
        switch part {
        case .position: return position
        case .speed: return speed
        case .balance: return balance
        }
    }
}

/// One ball of a set, kept with the set for Progress: where it went, how you played it.
public struct BallRecord: Equatable, Codable, Sendable {
    /// The target's spot (its slot id) and its words ("Wide forehand").
    public var target: String
    public var place: String
    public var stroke: Stroke
    public var pivot: Bool
    public var score: BallScore
    public var distance: Double?
    public var lockTime: Double?
    public var misses: [Miss]
    /// Where you stood against the hitting spot as the ball was judged (you − the spot, cm: x to your right, y away
    /// from the table); nil when not seen, and for balls kept before.
    public var offset: Vec2?

    public init(target: String, place: String, stroke: Stroke, pivot: Bool, score: BallScore, distance: Double?, lockTime: Double?,
                misses: [Miss], offset: Vec2? = nil) {
        self.target = target
        self.place = place
        self.stroke = stroke
        self.pivot = pivot
        self.score = score
        self.distance = distance
        self.lockTime = lockTime
        self.misses = misses
        self.offset = offset
    }

    /// "Forehand", "Pivot forehand", "Backhand".
    public var strokeName: String { pivot ? "Pivot forehand" : stroke.title }
}
