import XCTest
@testable import CruxKit

final class PodProtocolTests: XCTestCase {
    private func bytes(_ hex: String) -> [UInt8] {
        var out: [UInt8] = []
        var i = hex.startIndex
        while i < hex.endIndex {
            let j = hex.index(i, offsetBy: 2)
            out.append(UInt8(hex[i..<j], radix: 16)!)
            i = j
        }
        return out
    }

    /// Reference values from an independent implementation of the published algorithm.
    func testUnlockMatchesTheReferenceValues() {
        let cases: [(String, [UInt8])] = [
            ("D7095A01DEADBEEF", [0x73, 0x65, 0x61, 0x03, 0x48, 0x60, 0xB6]),
            ("D7095A3312345678", [0x73, 0x65, 0x61, 0xF2, 0xBF, 0x24, 0x2E]),
            ("D7095AFF00000000", [0x73, 0x65, 0x61, 0x18, 0x16, 0x25, 0x69]),
            ("D7095A62A1B2C3D4", [0x73, 0x65, 0x61, 0xEC, 0x4E, 0x3E, 0xA5]),
        ]
        for (data, expected) in cases {
            let w = PodProtocol.unlock(manufacturerData: bytes(data))
            XCTAssertEqual(w?.bytes, expected, data)
            XCTAssertEqual(w?.characteristic, PodProtocol.unlockCharacteristic)
            XCTAssertEqual(w?.withResponse, true)
            XCTAssertEqual(w?.isValid, true)
        }
    }

    func testOnlyTheLastFiveBytesCount() {
        XCTAssertEqual(PodProtocol.unlock(manufacturerData: bytes("01DEADBEEF"))?.bytes,
                       PodProtocol.unlock(manufacturerData: bytes("D7095A01DEADBEEF"))?.bytes)
        XCTAssertNil(PodProtocol.unlock(manufacturerData: [1, 2, 3, 4]))
    }

    func testColourIsGreenBlueRed() {
        let w = PodProtocol.color(PodColor(10, 20, 30))
        XCTAssertEqual(w.bytes, [20, 30, 10])
        XCTAssertEqual(w.characteristic, PodProtocol.colorCharacteristic)
        XCTAssertFalse(w.withResponse)
        XCTAssertTrue(w.isValid)
        XCTAssertEqual(PodProtocol.color(.off, offWhenTapped: true).bytes, [0, 0, 0, 1])
    }

    /// The app can never write to the firmware update, or anywhere else but the unlock and the colour.
    func testFirmwareUpdateCanNeverBeWritten() {
        XCTAssertFalse(PodProtocol.services.contains(PodProtocol.firmwareUpdate))
        XCTAssertFalse(PodProtocol.characteristics.contains(PodProtocol.firmwareUpdate))
        for payload: [UInt8] in [[0x01], [0x73, 0x65, 0x61, 0, 0, 0, 0], [0, 0, 0], []] {
            XCTAssertFalse(PodProtocol.validate(characteristic: PodProtocol.firmwareUpdate, bytes: payload))
            XCTAssertFalse(PodProtocol.validate(characteristic: PodProtocol.firmwareUpdate.lowercased(), bytes: payload))
            XCTAssertFalse(PodProtocol.validate(characteristic: PodProtocol.tapCharacteristic, bytes: payload))
            XCTAssertFalse(PodProtocol.validate(characteristic: PodProtocol.uartService, bytes: payload))
            XCTAssertFalse(PodProtocol.validate(characteristic: "6E400003-B5A3-F393-E0A9-E50E24DCCA9E", bytes: payload))
        }
        XCTAssertFalse(PodProtocol.validate(characteristic: PodProtocol.unlockCharacteristic, bytes: [0x74, 0x65, 0x61, 0, 0, 0, 0]))
        XCTAssertFalse(PodProtocol.validate(characteristic: PodProtocol.unlockCharacteristic, bytes: [0x73, 0x65, 0x61, 0, 0, 0]))
        XCTAssertFalse(PodProtocol.validate(characteristic: PodProtocol.colorCharacteristic, bytes: [0, 0, 0, 2]))
        XCTAssertFalse(PodProtocol.validate(characteristic: PodProtocol.colorCharacteristic, bytes: [0, 0, 0, 1, 0]))
        XCTAssertTrue(PodProtocol.validate(characteristic: PodProtocol.colorCharacteristic.lowercased(), bytes: [1, 2, 3]))
    }

    func testTaps() {
        XCTAssertEqual(PodProtocol.decodeTap([0x25, 0xE8, 0x03, 0, 0, 7, 7, 7]), PodTap(state: .turnedOff, millisecondsLit: 1000))
        XCTAssertEqual(PodProtocol.decodeTap([0x21, 0x10, 0x27, 0, 0, 0, 0, 0]), PodTap(state: .stayedLit, millisecondsLit: 10000))
        XCTAssertEqual(PodProtocol.decodeTap([0x00, 0, 0, 0, 0, 0, 0, 0])?.state, .wasOff)
        XCTAssertNil(PodProtocol.decodeTap([0x99, 0, 0, 0, 0]))
        XCTAssertNil(PodProtocol.decodeTap([0x21, 0, 0]))
    }

    func testWhatLooksLikeAPod() {
        let data: [UInt8] = [0xD7, 0x09, 0x5A, 1, 2, 3, 4]
        XCTAssertTrue(PodProtocol.looksLikePod(name: "BlazePod", services: [], manufacturerData: data))
        XCTAssertTrue(PodProtocol.looksLikePod(name: nil, services: [PodProtocol.tapService.lowercased()], manufacturerData: data))
        XCTAssertFalse(PodProtocol.looksLikePod(name: "Headphones", services: [], manufacturerData: data))
        XCTAssertFalse(PodProtocol.looksLikePod(name: "BlazePod", services: [], manufacturerData: [1, 2, 3]))
        XCTAssertFalse(PodProtocol.looksLikePod(name: "BlazePod", services: [], manufacturerData: nil))
    }

    func testShortName() {
        XCTAssertEqual(PodProtocol.shortName("6F1D2C3B-0000-4000-8000-00000000A41C"), "Pod A41C")
    }
}
