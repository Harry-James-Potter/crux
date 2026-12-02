import Foundation

/// A player in a game: a name, and the racket hand.
public struct GamePlayer: Equatable, Codable, Sendable, Identifiable {
    public var id: UUID
    public var name: String
    public var rightHanded: Bool

    public init(id: UUID = UUID(), name: String, rightHanded: Bool = true) {
        self.id = id
        self.name = name
        self.rightHanded = rightHanded
    }

    /// The one player of a new game, the same in all default settings.
    public static let first = GamePlayer(id: UUID(uuidString: "00000000-0000-0000-0000-000000000001")!, name: "Player 1")

    /// The players a game is played with: at least one, at most `GameRules.maxPlayers`, names trimmed, a blank name
    /// "Player N" for its place.
    public static func named(_ players: [GamePlayer]) -> [GamePlayer] {
        let list = players.isEmpty ? [first] : Array(players.prefix(GameRules.maxPlayers))
        return list.enumerated().map { i, p in
            var p = p
            p.name = p.name.trimmingCharacters(in: .whitespacesAndNewlines)
            if p.name.isEmpty { p.name = "Player \(i + 1)" }
            return p
        }
    }
}

/// The game's rules, arcade style. The players take turns, one set each, a turn starting with its warm-up balls (at the
/// drill's speed; they don't count). A turn has three lives: a miss scores nothing and loses one, and the third ends the
/// turn. A good ball scores its points times the run of good balls (×2 from 3 in a
/// row, ×3 from 6, ×4 from 10), and every five good balls make a new level, its balls 10% faster.
public enum GameRules {
    public static let lives = 3
    public static let maxPlayers = 6
    public static let goodPerLevel = 5
    public static let speedUp = 0.9
    /// The fastest the balls come (seconds between two), unless the game starts faster.
    public static let fastest = 0.7
    /// A turn ends at this many balls, whatever the lives left.
    public static let maxBalls = 120
    /// Seconds between two turns: the turn's points, the next player's name, and the pods flashing for the last three.
    public static let changeover = 6.0

    /// The multiplier for a run of good balls, this one included.
    public static func multiplier(combo: Int) -> Int { combo >= 10 ? 4 : combo >= 6 ? 3 : combo >= 3 ? 2 : 1 }

    /// The level after so many good balls in a turn (the first is 1).
    public static func level(good: Int) -> Int { 1 + max(0, good) / goodPerLevel }

    /// Seconds between two balls at a level.
    public static func interval(start: Double, level: Int) -> Double {
        max(min(start, fastest), start * pow(speedUp, Double(max(1, level) - 1)))
    }
}

/// A turn played: whose, its points, balls and good balls, the best run, the level reached.
public struct GameTurn: Equatable, Codable, Sendable {
    public var player: String
    public var points: Int
    public var balls: Int
    public var good: Int
    public var bestCombo: Int
    public var level: Int

    public init(player: String, points: Int, balls: Int, good: Int, bestCombo: Int, level: Int) {
        self.player = player
        self.points = points
        self.balls = balls
        self.good = good
        self.bestCombo = bestCombo
        self.level = level
    }
}

/// A place in a game's results: most points first, equal points sharing a place.
public struct GameStanding: Equatable, Sendable {
    public var place: Int
    public var turn: GameTurn
    /// The turn's position in the game, from 0.
    public var index: Int
}

/// The game under way, for the set screen: the players in turn order, whose turn it is (the next one's, between turns),
/// the warm-up balls left, the turn's lives, run, level, points and balls, the turns played, and the seconds left before
/// the next turn.
public struct GameState: Equatable, Codable, Sendable {
    public var players: [String]
    public var player: Int
    /// Balls of warm-up each turn starts with (at the drill's speed; they don't count), and those left in this one.
    public var warmUp = 0
    public var warmUpLeft = 0
    public var lives = GameRules.lives
    public var combo = 0
    public var bestCombo = 0
    public var level = 1
    public var points = 0
    public var balls = 0
    public var good = 0
    /// The last ball's points in the game: its points times the run, or 0 for a miss.
    public var lastPoints: Int?
    public var turns: [GameTurn] = []
    public var changeLeft = 0.0

    public init(players: [String], warmUp: Int = 0) {
        self.players = players
        player = 0
        self.warmUp = max(0, warmUp)
        warmUpLeft = self.warmUp
    }

    public var multiplier: Int { GameRules.multiplier(combo: combo) }

    /// The turn hasn't started counting yet.
    public var warming: Bool { warmUpLeft > 0 }

    /// The name of the player whose turn it is.
    public var name: String { players.indices.contains(player) ? players[player] : "" }

    /// The game's results so far.
    public var standings: [GameStanding] { GameState.standings(turns) }

    /// What the turn under way plays for: the best turn of the game so far, then the high score (`table`: the high
    /// scores' points when the game started, most first), the lower first; once past both, the best ever. Nil with
    /// neither.
    public func goal(table: [Int]) -> GameGoal? {
        var targets: [(String?, Int)] = []
        if let lead = standings.first, lead.turn.points > 0 { targets.append((Optional(lead.turn.player), lead.turn.points)) }
        if let high = table.first, high > 0 { targets.append((nil, high)) }
        guard !targets.isEmpty else { return nil }
        for t in targets.sorted(by: { $0.1 < $1.1 }) where points <= t.1 {
            return .beat(name: t.0, points: t.1)
        }
        return .best
    }

    public static func standings(_ turns: [GameTurn]) -> [GameStanding] {
        let order = turns.indices.sorted { (turns[$0].points, -$0) > (turns[$1].points, -$1) }
        var out: [GameStanding] = []
        for (k, i) in order.enumerated() {
            let place = k > 0 && turns[i].points == out[k - 1].turn.points ? out[k - 1].place : k + 1
            out.append(GameStanding(place: place, turn: turns[i], index: i))
        }
        return out
    }

    mutating func turnEnded() -> GameTurn {
        let t = GameTurn(player: name, points: points, balls: balls, good: good, bestCombo: bestCombo, level: level)
        turns.append(t)
        return t
    }

    mutating func nextTurn() {
        player += 1
        warmUpLeft = warmUp
        lives = GameRules.lives
        combo = 0
        bestCombo = 0
        level = 1
        points = 0
        balls = 0
        good = 0
        lastPoints = nil
    }
}

/// What a turn plays for: the points to pass (a player's turn in this game, or the high score when `name` is nil), or,
/// past them all, the best ever.
public enum GameGoal: Equatable, Sendable {
    case beat(name: String?, points: Int)
    case best

    /// In a line: "To beat: Player 1 · 1,240", "To beat: high score · 2,310", "New high score".
    public var words: String {
        switch self {
        case let .beat(name, points): return "To beat: \(name ?? "high score") · \(Words.number(points))"
        case .best: return "New high score"
        }
    }
}

/// A game kept with its set: the turns in the order played, and the speed it started at.
public struct GameRecord: Equatable, Codable, Sendable {
    public var turns: [GameTurn]
    public var startInterval: Double

    public init(turns: [GameTurn], startInterval: Double) {
        self.turns = turns
        self.startInterval = startInterval
    }
}

/// A high score: a turn's points, with the player's name, when, the level reached, the best run, and the game's table and
/// speed.
public struct HighScore: Equatable, Sendable, Identifiable {
    public var id: String
    public var recordID: UUID
    public var name: String
    public var points: Int
    public var date: Date
    public var level: Int
    public var bestCombo: Int
    public var layout: TableLayout
    public var startInterval: Double
}

public enum HighScores {
    public static let count = 10

    /// The best turns of every game kept: the most points first, the earlier first on equal points.
    public static func top(_ records: [SessionRecord], count: Int = HighScores.count) -> [HighScore] {
        var all: [HighScore] = []
        for r in records {
            guard let g = r.game else { continue }
            for (i, t) in g.turns.enumerated() where t.points > 0 {
                all.append(HighScore(id: "\(r.id.uuidString)-\(i)", recordID: r.id, name: t.player, points: t.points, date: r.date,
                                     level: t.level, bestCombo: t.bestCombo, layout: r.layout, startInterval: g.startInterval))
            }
        }
        return Array(all.sorted { ($0.points, -$0.date.timeIntervalSince1970, $0.id) > ($1.points, -$1.date.timeIntervalSince1970, $1.id) }
            .prefix(count))
    }

    /// Where `points` would rank among a table's points (from 1, after those equal to it); nil when it doesn't make the
    /// table.
    public static func rank(of points: Int, among table: [Int], count: Int = HighScores.count) -> Int? {
        guard points > 0 else { return nil }
        let place = table.filter { $0 >= points }.count + 1
        return place <= count ? place : nil
    }

    /// The places a game's turns take in the high scores with it: among the table it started with (`table`: its points)
    /// and the game's other turns, after equal points that came first. Nil for a turn that doesn't make the table.
    public static func ranks(_ turns: [GameTurn], among table: [Int], count: Int = HighScores.count) -> [Int?] {
        turns.indices.map { (i: Int) -> Int? in
            let points = turns[i].points
            guard points > 0 else { return nil }
            let others = turns.indices.filter { j in j != i && (turns[j].points > points || (turns[j].points == points && j < i)) }
            let above = table.filter { $0 >= points }.count + others.count
            return above < count ? above + 1 : nil
        }
    }
}


extension Words {
    /// A whole number with its thousands apart: "1,240".
    public static func number(_ n: Int) -> String {
        let digits = String(n.magnitude)
        var out = ""
        for (i, c) in digits.enumerated() {
            if i > 0, (digits.count - i) % 3 == 0 { out.append(",") }
            out.append(c)
        }
        return (n < 0 ? "-" : "") + out
    }

    /// A place: "1st", "2nd", "3rd", "4th", "11th", "22nd".
    public static func place(_ n: Int) -> String {
        let tens = n % 100
        if (11...13).contains(tens) { return "\(n)th" }
        switch n % 10 {
        case 1: return "\(n)st"
        case 2: return "\(n)nd"
        case 3: return "\(n)rd"
        default: return "\(n)th"
        }
    }

    /// A game's result in a line: one player's points and level, who wins with how many, or who tie.
    public static func gameResult(_ turns: [GameTurn]) -> String {
        let s = GameState.standings(turns)
        guard let first = s.first else { return "No turn played" }
        if turns.count == 1 { return "\(number(first.turn.points)) points · level \(first.turn.level)" }
        let top = s.filter { $0.place == 1 }
        if top.count > 1 {
            let names = top.map(\.turn.player)
            return "\(names.dropLast().joined(separator: ", ")) and \(names.last!) tie on \(number(first.turn.points))"
        }
        return "\(first.turn.player) wins with \(number(first.turn.points)) points"
    }
}
