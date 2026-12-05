import Foundation

/// The table, in centimetres. x runs from the player's left side line (0) to the right one (152.5), y from the far end (0)
/// to the player's end (274); the player stands beyond 274.
public enum Table {
    public static let width = 152.5
    public static let length = 274.0
    public static let net = 137.0
    /// The table top's height above the floor.
    public static let height = 76.0

    /// The four corners, in the order they are tapped on the camera picture.
    public static let corners: [Vec2] = [Vec2(0, length), Vec2(width, length), Vec2(width, 0), Vec2(0, 0)]
    public static let cornerNames = ["Your end, left", "Your end, right", "Far end, right", "Far end, left"]
    /// Where each corner is in the picture of a camera behind the far end, facing you: your end at the top, your left on
    /// the picture's right.
    public static let cornerPlaces = ["Top right", "Top left", "Bottom left", "Bottom right"]

    /// The table's corners tapped on the camera's picture, in `cornerNames`' order, the right way round. A camera above
    /// the table can't see it mirrored, so corners tapped as a mirror image (left for right, as the camera faces you, or
    /// one end for the other) are swapped back. Which is told by the camera's place, behind the far end: that end is the
    /// nearer one, lower in the picture (y grows downwards). Corners that make no table come back as they are.
    public static func unmirrored(_ tapped: [Vec2]) -> [Vec2] {
        guard tapped.count == 4 else { return tapped }
        let seen = Homography.turns(tapped), table = Homography.turns(corners)
        guard seen != 0, seen != table else { return tapped }
        let yours = tapped[0].y + tapped[1].y, far = tapped[2].y + tapped[3].y
        // Left for right: swap the two corners of each end. One end for the other: swap the ends.
        return far > yours ? [tapped[1], tapped[0], tapped[3], tapped[2]] : [tapped[3], tapped[2], tapped[1], tapped[0]]
    }
}

/// How the pods are set out.
public enum TableLayout: String, Codable, CaseIterable, Identifiable, Sendable {
    /// Six on each half: deep backhand, two at the elbow and deep forehand along the end line, and one on each side line.
    case sixAndSix = "six"
    /// Twelve on your half: six along the end line, six halfway with the outer two on the side lines.
    case twelve

    public var id: String { rawValue }
    public var title: String { self == .sixAndSix ? "6 + 6" : "12 on my side" }

    public var slots: [Slot] { self == .sixAndSix ? TableLayout.six : TableLayout.twelveSlots }
    public var farSlots: [Slot] { slots.filter { $0.half == .far } }
    public var nearSlots: [Slot] { slots.filter { $0.half == .near } }

    /// Where the ball comes from when no pod on the far half says so: the opponent's middle.
    public var origin: Vec2 { Vec2(Table.width / 2, -40) }

    public func slot(_ id: String) -> Slot? { slots.first { $0.id == id } }

    /// The layout a slot belongs to.
    public static func of(slot id: String) -> TableLayout? {
        TableLayout.allCases.first { id.hasPrefix($0.rawValue + ".") }
    }

    /// The spot of this layout at the same place on the table as `slot` (within 1 cm), if there is one: 6 + 6's near half
    /// and 12's end line and middle share six.
    public func twin(of slot: Slot) -> Slot? {
        slots.first { $0.half == slot.half && $0.position.distance(to: slot.position) < 1 }
    }

    private static let endX = [12.7, 64, 88.5, 139.8]
    private static let columns = [12.7, 38.1, 63.5, 89, 114.4, 139.8]
    private static let sideIn = 4.5
    private static let halfway = 69.0

    private static let six: [Slot] = {
        let farNames = ["Far left", "Far middle left", "Far middle right", "Far right"]
        let nearNames = ["Deep left", "Middle left", "Middle right", "Deep right"]
        var s: [Slot] = []
        for (i, x) in endX.enumerated() {
            s.append(Slot(id: "six.far.\(i)", half: .far, position: Vec2(x, sideIn), onSideLine: false, name: farNames[i]))
        }
        s.append(Slot(id: "six.far.4", half: .far, position: Vec2(sideIn, halfway), onSideLine: true, name: "Far left side"))
        s.append(Slot(id: "six.far.5", half: .far, position: Vec2(Table.width - sideIn, halfway), onSideLine: true, name: "Far right side"))
        for (i, x) in endX.enumerated() {
            s.append(Slot(id: "six.near.\(i)", half: .near, position: Vec2(x, Table.length - sideIn), onSideLine: false, name: nearNames[i]))
        }
        s.append(Slot(id: "six.near.4", half: .near, position: Vec2(sideIn, Table.length - halfway), onSideLine: true, name: "Left side"))
        s.append(Slot(id: "six.near.5", half: .near, position: Vec2(Table.width - sideIn, Table.length - halfway), onSideLine: true, name: "Right side"))
        return s
    }()

    private static let twelveSlots: [Slot] = {
        var s: [Slot] = []
        for (i, x) in columns.enumerated() {
            s.append(Slot(id: "twelve.near.\(i)", half: .near, position: Vec2(x, Table.length - sideIn), onSideLine: false, name: "End line \(i + 1)"))
        }
        s.append(Slot(id: "twelve.near.6", half: .near, position: Vec2(sideIn, Table.length - halfway), onSideLine: true, name: "Middle 1"))
        for (i, x) in columns[1...4].enumerated() {
            s.append(Slot(id: "twelve.near.\(7 + i)", half: .near, position: Vec2(x, Table.length - halfway), onSideLine: false, name: "Middle \(i + 2)"))
        }
        s.append(Slot(id: "twelve.near.11", half: .near, position: Vec2(Table.width - sideIn, Table.length - halfway), onSideLine: true, name: "Middle 6"))
        return s
    }()
}

public enum Half: String, Codable, Sendable {
    case far, near
}

/// A spot on the table where a pod sits.
public struct Slot: Identifiable, Hashable, Codable, Sendable {
    public let id: String
    public let half: Half
    public let position: Vec2
    public let onSideLine: Bool
    public let name: String

    public init(id: String, half: Half, position: Vec2, onSideLine: Bool, name: String) {
        self.id = id
        self.half = half
        self.position = position
        self.onSideLine = onSideLine
        self.name = name
    }
}

/// Which pod sits on which spot, for both layouts (a pod can have a spot in each).
public struct Placement: Codable, Equatable, Sendable {
    /// Slot id → pod id.
    public private(set) var pods: [String: String] = [:]

    public init() {}

    public func pod(at slot: String) -> String? { pods[slot] }

    public func slot(of pod: String, in layout: TableLayout) -> Slot? {
        layout.slots.first { pods[$0.id] == pod }
    }

    /// Puts `pod` on `slot`: it leaves the spot it had in that layout, and a pod already on `slot` leaves it.
    public mutating func place(_ pod: String, at slot: String) {
        guard let layout = TableLayout.of(slot: slot) else { return }
        for s in layout.slots where pods[s.id] == pod { pods[s.id] = nil }
        pods[slot] = pod
    }

    public mutating func remove(_ pod: String) {
        for (k, v) in pods where v == pod { pods[k] = nil }
    }

    public mutating func clear(_ layout: TableLayout) {
        for s in layout.slots { pods[s.id] = nil }
    }

    /// Gives `layout`'s empty spots the pods on the other layout's spots at the same place, so the pods that stay put when
    /// you change layouts light at once. A pod that has a spot in `layout` keeps it. Returns how many were given one.
    @discardableResult
    public mutating func carry(to layout: TableLayout) -> Int {
        var given = 0
        for other in TableLayout.allCases where other != layout {
            for s in other.slots {
                guard let pod = pods[s.id], let twin = layout.twin(of: s), pods[twin.id] == nil, slot(of: pod, in: layout) == nil
                else { continue }
                pods[twin.id] = pod
                given += 1
            }
        }
        return given
    }

    public func placed(_ layout: TableLayout) -> Int { layout.slots.filter { pods[$0.id] != nil }.count }

    /// The first spot without a pod, in the layout's order.
    public func firstFree(_ layout: TableLayout) -> Slot? { layout.slots.first { pods[$0.id] == nil } }

    /// The spots with a pod among `connected` (all placed spots when nil).
    public func ready(_ layout: TableLayout, connected: Set<String>?) -> Set<String> {
        var out = Set<String>()
        for s in layout.slots {
            if let p = pods[s.id], connected?.contains(p) ?? true { out.insert(s.id) }
        }
        return out
    }
}
