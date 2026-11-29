import Foundation

/// The BlazePod's Bluetooth messages, as reverse-engineered by github.com/sasodoma/blazepod-hacking (the unlock) and
/// github.com/Snerls/blazepod (scanning, write types). This file is Crux's own code.
///
/// Crux makes two writes only: the unlock, once per connection, and a colour. `PodWrite` can't be built for anything else,
/// and `validate` checks each write again before it goes out: the pods' firmware update (Nordic's buttonless DFU) can never
/// be reached from the app.
public enum PodProtocol {
    public static let uartService = "6E400001-B5A3-F393-E0A9-E50E24DCCA9E"
    /// Written once after connecting, with response: "sea" and a key from the pod's advertisement.
    public static let unlockCharacteristic = "6E400002-B5A3-F393-E0A9-E50E24DCCA9E"
    public static let colorService = "50C97BFA-4CB8-4C84-B745-0E58A0280CD6"
    /// Written without response: green, blue, red, and 0x01 for "off when tapped".
    public static let colorCharacteristic = "50C912A2-4CB8-4C84-B745-0E58A0280CD6"
    public static let tapService = "50C928BD-4CB8-4C84-B745-0E58A0280CD6"
    /// Notifies each tap.
    public static let tapCharacteristic = "50C9727E-4CB8-4C84-B745-0E58A0280CD6"
    /// The firmware update (Nordic's buttonless DFU). Never discovered, never written.
    public static let firmwareUpdate = "8E400001-F315-4F60-9FB8-838830DAEA50"

    /// The services Crux discovers, and the characteristics it looks for in them.
    public static let services = [uartService, colorService, tapService]
    public static let characteristics = [unlockCharacteristic, colorCharacteristic, tapCharacteristic]

    /// The advertisement is a few seconds old at most when connecting: the pods change it often, and the unlock key comes
    /// from it.
    public static let advertMaxAge = 20.0

    /// The unlock to write after connecting, from the manufacturer data of the pod's latest advertisement (with or without
    /// its 2-byte company id: only the last 5 bytes count).
    public static func unlock(manufacturerData: [UInt8]) -> PodWrite? {
        guard let key = unlockKey(manufacturerData) else { return nil }
        let bytes: [UInt8] = [0x73, 0x65, 0x61, UInt8(key & 0xFF), UInt8((key >> 8) & 0xFF), UInt8((key >> 16) & 0xFF), UInt8(key >> 24)]
        return PodWrite(characteristic: unlockCharacteristic, bytes: bytes, withResponse: true)
    }

    /// The last 5 bytes: an offset and 4 data bytes. A CRC-32 of the data with the polynomial 0xEDB88321 + offset % 50,
    /// then mixed.
    public static func unlockKey(_ data: [UInt8]) -> UInt32? {
        guard data.count >= 5 else { return nil }
        let tail = Array(data.suffix(5))
        let poly: UInt32 = 0xEDB8_8321 &+ UInt32(tail[0] % 50)
        var crc: UInt32 = 0xFFFF_FFFF
        for byte in tail[1...] {
            crc ^= UInt32(byte)
            for _ in 0..<8 {
                crc = (crc & 1) != 0 ? (crc >> 1) ^ poly : crc >> 1
            }
        }
        crc ^= 0xFFFF_FFFF
        crc = crc &+ (crc << 3)
        crc ^= crc >> 11
        crc = crc &+ (crc << 15)
        return crc
    }

    public static func color(_ c: PodColor, offWhenTapped: Bool = false) -> PodWrite {
        var bytes = [c.g, c.b, c.r]
        if offWhenTapped { bytes.append(0x01) }
        return PodWrite(characteristic: colorCharacteristic, bytes: bytes, withResponse: false)
    }

    /// Whether a write may go out: only the unlock and the colour, each in its own shape.
    public static func validate(characteristic: String, bytes: [UInt8]) -> Bool {
        switch characteristic.uppercased() {
        case unlockCharacteristic:
            return bytes.count == 7 && Array(bytes.prefix(3)) == [0x73, 0x65, 0x61]
        case colorCharacteristic:
            return bytes.count == 3 || (bytes.count == 4 && bytes[3] == 0x01)
        default:
            return false
        }
    }

    public static func decodeTap(_ bytes: [UInt8]) -> PodTap? {
        guard bytes.count >= 5, let state = PodTap.State(rawValue: bytes[0]) else { return nil }
        let ms = UInt32(bytes[1]) | UInt32(bytes[2]) << 8 | UInt32(bytes[3]) << 16 | UInt32(bytes[4]) << 24
        return PodTap(state: state, millisecondsLit: ms)
    }

    /// Whether an advertisement looks like a pod's: manufacturer data long enough for the unlock, and the pod's services or
    /// its name.
    public static func looksLikePod(name: String?, services: [String], manufacturerData: [UInt8]?) -> Bool {
        guard let m = manufacturerData, m.count >= 5 else { return false }
        let ids = Set(services.map { $0.uppercased() })
        if ids.contains(colorService) || ids.contains(tapService) { return true }
        let n = (name ?? "").lowercased()
        return n.hasPrefix("blazepod") || n.hasPrefix("bp")
    }

    /// A short name for a pod in lists: "Pod 3C9A", from the end of its identifier.
    public static func shortName(_ id: String) -> String {
        let hex = id.uppercased().filter { $0.isHexDigit }
        return "Pod " + String(hex.suffix(4))
    }
}

/// A write to a pod. Only `PodProtocol` makes them.
public struct PodWrite: Equatable, Sendable {
    public let characteristic: String
    public let bytes: [UInt8]
    public let withResponse: Bool

    fileprivate init(characteristic: String, bytes: [UInt8], withResponse: Bool) {
        self.characteristic = characteristic
        self.bytes = bytes
        self.withResponse = withResponse
    }

    public var isValid: Bool { PodProtocol.validate(characteristic: characteristic, bytes: bytes) }
}

/// A tap on a pod.
public struct PodTap: Equatable, Sendable {
    public enum State: UInt8, Sendable {
        /// The pod was off.
        case wasOff = 0x00
        /// The pod was lit and stays lit.
        case stayedLit = 0x21
        /// The pod was lit and turned off.
        case turnedOff = 0x25
    }

    public let state: State
    /// Since the pod was lit (0 when it was off).
    public let millisecondsLit: UInt32

    public init(state: State, millisecondsLit: UInt32) {
        self.state = state
        self.millisecondsLit = millisecondsLit
    }
}
