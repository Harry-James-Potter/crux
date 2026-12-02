import Foundation

public enum Stroke: String, Codable, CaseIterable, Sendable {
    case forehand, backhand

    public var title: String { self == .forehand ? "Forehand" : "Backhand" }
}

/// Where a ball lands across your half, seen from your racket hand.
public enum Zone: String, Codable, Sendable {
    case wideBackhand, backhand, elbow, forehand, wideForehand
}

/// Where you stand to play a stroke: beside the ball and behind it, from the point where you meet it, along the ball's
/// path (not across the table): on a diagonal ball you stand behind its line, so you meet it in front of you.
public struct Stance: Equatable, Codable, Sendable {
    public var lateral: Double
    public var depth: Double

    public init(lateral: Double, depth: Double) {
        self.lateral = lateral
        self.depth = depth
    }
}

public struct Stances: Equatable, Codable, Sendable {
    public var forehand: Stance
    public var backhand: Stance

    public init(forehand: Stance = Stance(lateral: 45, depth: 15), backhand: Stance = Stance(lateral: 18, depth: 30)) {
        self.forehand = forehand
        self.backhand = backhand
    }

    public static let standard = Stances()

    public subscript(stroke: Stroke) -> Stance {
        get { stroke == .forehand ? forehand : backhand }
        set { if stroke == .forehand { forehand = newValue } else { backhand = newValue } }
    }
}

/// One ball: where it comes from, where it bounces on your half (the lit pod), where you meet it and where to stand.
public struct Shot: Equatable, Codable, Sendable {
    /// The ball travels this far past the bounce before you meet it…
    public static let afterBounce = 70.0
    /// …and you meet it at least this far behind the end line.
    public static let minContactY = Table.length + 10

    public let from: Vec2
    public let bounce: Vec2
    /// The ball's direction across the table (unit vector).
    public let direction: Vec2
    public let contact: Vec2
    public let zone: Zone
    public let stroke: Stroke
    /// A forehand played from the backhand side or the elbow.
    public let pivot: Bool
    /// Which way "beside the ball" is along x: -1 to the left of it, +1 to the right.
    public let side: Double
    /// Where to stand.
    public let ideal: Vec2
    /// The bounce in words: "Wide forehand", "Deep backhand corner"…
    public let place: String

    public var strokeName: String { pivot ? "Pivot forehand" : stroke.title }

    public init?(from: Vec2, to bounce: Vec2, onSideLine: Bool, rightHanded: Bool, pivot allowPivot: Bool, stances: Stances) {
        let d = bounce - from
        guard d.y > 1 else { return nil }
        let u = d.normalized
        let yC = max(bounce.y + Shot.afterBounce * u.y, Shot.minContactY)
        let contact = Vec2(from.x + d.x * (yC - from.y) / d.y, yC)
        let zone = Shot.zone(of: bounce, onSideLine: onSideLine, rightHanded: rightHanded)
        var stroke = Stroke.forehand
        var pivot = false
        switch zone {
        case .wideBackhand:
            stroke = .backhand
        case .backhand, .elbow:
            if allowPivot { pivot = true } else { stroke = .backhand }
        case .forehand, .wideForehand:
            break
        }
        let side: Double = (stroke == .forehand) == rightHanded ? -1 : 1
        let stance = stances[stroke]
        self.from = from
        self.bounce = bounce
        direction = u
        self.contact = contact
        self.zone = zone
        self.stroke = stroke
        self.pivot = pivot
        self.side = side
        // Beside: square to the ball's path; behind: along it.
        ideal = Vec2(contact.x + side * stance.lateral * u.y + stance.depth * u.x, contact.y - side * stance.lateral * u.x + stance.depth * u.y)
        place = Shot.name(of: bounce, zone: zone, rightHanded: rightHanded)
    }

    /// How far across the table from your backhand side (0) to your forehand side (1).
    public static func across(_ x: Double, rightHanded: Bool) -> Double {
        rightHanded ? x / Table.width : 1 - x / Table.width
    }

    public static func zone(of p: Vec2, onSideLine: Bool, rightHanded: Bool) -> Zone {
        let f = across(p.x, rightHanded: rightHanded)
        if onSideLine { return f < 0.5 ? .wideBackhand : .wideForehand }
        return f < 0.3 ? .backhand : (f < 0.62 ? .elbow : .forehand)
    }

    public static func name(of p: Vec2, zone: Zone, rightHanded: Bool) -> String {
        switch zone {
        case .wideBackhand: return "Wide backhand"
        case .wideForehand: return "Wide forehand"
        default: break
        }
        let f = across(p.x, rightHanded: rightHanded)
        let part: String
        switch zone {
        case .backhand: part = f < 0.12 ? "backhand corner" : "backhand"
        case .forehand: part = f > 0.88 ? "forehand corner" : "forehand"
        default: part = "elbow"
        }
        return (p.y > 240 ? "Deep " : "Half-long ") + part
    }

    /// Where you stand now, as the stance it would be for this ball.
    public func stance(of position: Vec2) -> Stance {
        let dx = position.x - contact.x, dy = position.y - contact.y
        return Stance(lateral: (dx * direction.y - dy * direction.x) * side, depth: dx * direction.x + dy * direction.y)
    }
}
