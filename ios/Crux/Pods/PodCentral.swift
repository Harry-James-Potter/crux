import CoreBluetooth
import CruxKit
import Foundation
import Observation

/// A pod nearby.
@Observable
final class Pod: Identifiable {
    enum State: Equatable {
        case found, connecting, unlocking, ready, failed
    }

    let id: UUID
    var name: String
    var rssi: Int
    var state: State = .found

    let peripheral: CBPeripheral
    /// The manufacturer data of its latest advertisement, and when it came (system uptime).
    @ObservationIgnored var advert: [UInt8] = []
    @ObservationIgnored var advertTime: TimeInterval = 0
    /// The advertisement the unlock is made from: the last one before connecting.
    @ObservationIgnored var unlockAdvert: [UInt8] = []
    @ObservationIgnored var unlockChar: CBCharacteristic?
    @ObservationIgnored var colorChar: CBCharacteristic?
    @ObservationIgnored var tapChar: CBCharacteristic?
    @ObservationIgnored var wantsConnection = false
    @ObservationIgnored var connectStarted: TimeInterval = 0
    /// The colour it should show, and the colour last sent.
    @ObservationIgnored var wanted: PodColor = .off
    @ObservationIgnored var sent: PodColor?

    init(peripheral: CBPeripheral, name: String, rssi: Int) {
        id = peripheral.identifier
        self.peripheral = peripheral
        self.name = name
        self.rssi = rssi
    }

    var key: String { id.uuidString }
    var shortName: String { PodProtocol.shortName(id.uuidString) }
    var isReady: Bool { state == .ready }
}

/// The pods over Bluetooth: finds them, connects and unlocks each, sets their colours and reports their taps.
///
/// Writes go through `PodProtocol` only (the unlock and the colour), and only the pod's UART, colour and tap services are
/// discovered: the firmware update is never reached.
@Observable
final class PodCentral {
    enum Power: Equatable {
        case unknown, off, unauthorized, unsupported, on
    }

    private(set) var power: Power = .unknown
    private(set) var pods: [Pod] = []
    private(set) var scanning = false
    /// Find pods even when they're all connected (the Pods sheet is open).
    @ObservationIgnored var searching = false {
        didSet { housekeeping() }
    }
    /// Every device with manufacturer data, not only those that look like pods.
    var showAll = false

    /// A tap on a ready pod.
    @ObservationIgnored var onTap: ((Pod, PodTap) -> Void)?
    /// The pods to connect to on their own: those with a spot on the table.
    @ObservationIgnored var remembered: Set<UUID> = [] {
        didSet { housekeeping() }
    }

    @ObservationIgnored private var central: CBCentralManager?
    @ObservationIgnored private let relay = Relay()
    @ObservationIgnored private var timer: Timer?

    static let connectTimeout: TimeInterval = 12

    var ready: [Pod] { pods.filter(\.isReady) }
    var readyKeys: Set<String> { Set(ready.map(\.key)) }

    func pod(_ key: String) -> Pod? { pods.first { $0.key == key } }

    /// Starts Bluetooth (the first time, iOS asks for permission).
    func activate() {
        guard central == nil else { return }
        relay.owner = self
        central = CBCentralManager(delegate: relay, queue: nil)
        timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in self?.housekeeping() }
    }

    func connect(_ pod: Pod) {
        pod.wantsConnection = true
        guard let central, central.state == .poweredOn, pod.state == .found || pod.state == .failed else { return }
        // The unlock comes from the advertisement, which changes often: connect on a fresh one, or wait for the next.
        guard now - pod.advertTime < PodProtocol.advertMaxAge, pod.advert.count >= 5 else {
            startScan()
            return
        }
        pod.unlockAdvert = pod.advert
        pod.state = .connecting
        pod.connectStarted = now
        central.connect(pod.peripheral, options: nil)
    }

    func disconnect(_ pod: Pod) {
        pod.wantsConnection = false
        central?.cancelPeripheralConnection(pod.peripheral)
        pod.state = .found
    }

    /// The colour a pod should show; it's sent as soon as the pod can take it, and not again while it stays the same.
    func set(_ color: PodColor, on key: String) {
        guard let pod = pod(key) else { return }
        pod.wanted = color
        flush(pod)
    }

    func allOff() {
        for p in pods { p.wanted = .off; flush(p) }
    }

    /// Lights a pod white for a moment, to find it on the table.
    func identify(_ key: String) {
        guard let pod = pod(key) else { return }
        let before = pod.wanted
        set(PodColor(255, 255, 255), on: key)
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) { [weak self, weak pod] in
            guard let self, let pod, pod.wanted == PodColor(255, 255, 255) else { return }
            self.set(before, on: pod.key)
        }
    }

    // MARK: Scanning

    private var now: TimeInterval { ProcessInfo.processInfo.systemUptime }

    private func startScan() {
        guard let central, central.state == .poweredOn, !scanning else { return }
        // Duplicates: each advertisement carries new data for the unlock.
        central.scanForPeripherals(withServices: nil, options: [CBCentralManagerScanOptionAllowDuplicatesKey: true])
        scanning = true
    }

    private func stopScan() {
        guard scanning else { return }
        central?.stopScan()
        scanning = false
    }

    /// Every second: give up slow connections, scan while a pod is wanted, and send colours that couldn't go out.
    private func housekeeping() {
        guard let central, central.state == .poweredOn else { return }
        for p in pods where p.state == .connecting || p.state == .unlocking {
            if now - p.connectStarted > PodCentral.connectTimeout {
                central.cancelPeripheralConnection(p.peripheral)
                p.state = .failed
            }
        }
        let missing = remembered.contains { id in pods.first { $0.id == id }?.isReady != true }
        if searching || missing { startScan() } else { stopScan() }
        for p in pods { flush(p) }
    }

    private func flush(_ pod: Pod) {
        guard pod.isReady, pod.colorChar != nil, pod.wanted != pod.sent, pod.peripheral.canSendWriteWithoutResponse else { return }
        if write(PodProtocol.color(pod.wanted), to: pod) { pod.sent = pod.wanted }
    }

    @discardableResult
    private func write(_ w: PodWrite, to pod: Pod) -> Bool {
        guard PodProtocol.validate(characteristic: w.characteristic, bytes: w.bytes) else { return false }
        let target: CBCharacteristic?
        switch w.characteristic {
        case PodProtocol.unlockCharacteristic: target = pod.unlockChar
        case PodProtocol.colorCharacteristic: target = pod.colorChar
        default: target = nil
        }
        guard let c = target, c.uuid.uuidString.uppercased() == w.characteristic else { return false }
        pod.peripheral.writeValue(Data(w.bytes), for: c, type: w.withResponse ? .withResponse : .withoutResponse)
        return true
    }

    private func pod(for peripheral: CBPeripheral) -> Pod? { pods.first { $0.id == peripheral.identifier } }

    // MARK: From Core Bluetooth

    fileprivate func didUpdateState(_ c: CBCentralManager) {
        switch c.state {
        case .poweredOn: power = .on
        case .poweredOff: power = .off
        case .unauthorized: power = .unauthorized
        case .unsupported: power = .unsupported
        default: power = .unknown
        }
        if c.state != .poweredOn {
            scanning = false
            for p in pods { p.state = .found; p.sent = nil }
        }
        housekeeping()
    }

    fileprivate func didDiscover(_ peripheral: CBPeripheral, _ adv: [String: Any], _ rssi: Int) {
        let data = (adv[CBAdvertisementDataManufacturerDataKey] as? Data).map { [UInt8]($0) }
        let name = (adv[CBAdvertisementDataLocalNameKey] as? String) ?? peripheral.name
        let services = ((adv[CBAdvertisementDataServiceUUIDsKey] as? [CBUUID]) ?? []).map(\.uuidString)
        guard let m = data, m.count >= 5 else { return }
        let known = pod(for: peripheral)
        guard known != nil || showAll || PodProtocol.looksLikePod(name: name, services: services, manufacturerData: m) else { return }
        let pod: Pod
        if let k = known {
            pod = k
        } else {
            pod = Pod(peripheral: peripheral, name: name ?? "Pod", rssi: rssi)
            pods.append(pod)
        }
        pod.advert = m
        pod.advertTime = now
        if rssi != 127 { pod.rssi = rssi }
        if let name { pod.name = name }
        // While the Pods sheet is open every pod found connects; otherwise those with a spot, or asked for.
        let wanted = pod.wantsConnection || remembered.contains(pod.id) || (searching && known == nil && !showAll)
        if pod.state == .found || pod.state == .failed, wanted {
            connect(pod)
        }
    }

    fileprivate func didConnect(_ peripheral: CBPeripheral) {
        guard let pod = pod(for: peripheral) else { return }
        pod.state = .unlocking
        peripheral.delegate = relay
        peripheral.discoverServices(PodProtocol.services.map { CBUUID(string: $0) })
    }

    fileprivate func didFail(_ peripheral: CBPeripheral) {
        pod(for: peripheral)?.state = .failed
    }

    fileprivate func didDisconnect(_ peripheral: CBPeripheral) {
        guard let pod = pod(for: peripheral) else { return }
        pod.state = .found
        pod.unlockChar = nil
        pod.colorChar = nil
        pod.tapChar = nil
        pod.sent = nil
    }

    fileprivate func didDiscoverServices(_ peripheral: CBPeripheral, _ error: Error?) {
        guard let pod = pod(for: peripheral) else { return }
        guard error == nil, let services = peripheral.services, !services.isEmpty else {
            central?.cancelPeripheralConnection(peripheral)
            pod.state = .failed
            return
        }
        let wanted = PodProtocol.characteristics.map { CBUUID(string: $0) }
        for s in services where PodProtocol.services.contains(s.uuid.uuidString.uppercased()) {
            peripheral.discoverCharacteristics(wanted, for: s)
        }
    }

    fileprivate func didDiscoverCharacteristics(_ peripheral: CBPeripheral, _ service: CBService) {
        guard let pod = pod(for: peripheral) else { return }
        for c in service.characteristics ?? [] {
            switch c.uuid.uuidString.uppercased() {
            case PodProtocol.unlockCharacteristic:
                pod.unlockChar = c
                if let w = PodProtocol.unlock(manufacturerData: pod.unlockAdvert), write(w, to: pod) {
                    // The answer comes in didWrite.
                } else {
                    central?.cancelPeripheralConnection(peripheral)
                    pod.state = .failed
                }
            case PodProtocol.colorCharacteristic:
                pod.colorChar = c
            case PodProtocol.tapCharacteristic:
                pod.tapChar = c
                peripheral.setNotifyValue(true, for: c)
            default:
                break
            }
        }
    }

    fileprivate func didWrite(_ peripheral: CBPeripheral, _ characteristic: CBCharacteristic, _ error: Error?) {
        guard let pod = pod(for: peripheral), characteristic.uuid.uuidString.uppercased() == PodProtocol.unlockCharacteristic else { return }
        if error != nil {
            central?.cancelPeripheralConnection(peripheral)
            pod.state = .failed
            return
        }
        pod.state = .ready
        pod.sent = nil
        flush(pod)
    }

    fileprivate func didUpdateValue(_ peripheral: CBPeripheral, _ characteristic: CBCharacteristic) {
        guard let pod = pod(for: peripheral), pod.isReady,
              characteristic.uuid.uuidString.uppercased() == PodProtocol.tapCharacteristic,
              let data = characteristic.value, let tap = PodProtocol.decodeTap([UInt8](data)) else { return }
        onTap?(pod, tap)
    }

    fileprivate func readyToSend(_ peripheral: CBPeripheral) {
        if let pod = pod(for: peripheral) { flush(pod) }
    }
}

/// Core Bluetooth's delegate, passing everything on to `PodCentral` (on the main queue).
private final class Relay: NSObject, CBCentralManagerDelegate, CBPeripheralDelegate {
    weak var owner: PodCentral?

    func centralManagerDidUpdateState(_ central: CBCentralManager) {
        owner?.didUpdateState(central)
    }

    func centralManager(_ central: CBCentralManager, didDiscover peripheral: CBPeripheral, advertisementData: [String: Any],
                        rssi RSSI: NSNumber) {
        owner?.didDiscover(peripheral, advertisementData, RSSI.intValue)
    }

    func centralManager(_ central: CBCentralManager, didConnect peripheral: CBPeripheral) {
        owner?.didConnect(peripheral)
    }

    func centralManager(_ central: CBCentralManager, didFailToConnect peripheral: CBPeripheral, error: Error?) {
        owner?.didFail(peripheral)
    }

    func centralManager(_ central: CBCentralManager, didDisconnectPeripheral peripheral: CBPeripheral, error: Error?) {
        owner?.didDisconnect(peripheral)
    }

    func peripheral(_ peripheral: CBPeripheral, didDiscoverServices error: Error?) {
        owner?.didDiscoverServices(peripheral, error)
    }

    func peripheral(_ peripheral: CBPeripheral, didDiscoverCharacteristicsFor service: CBService, error: Error?) {
        owner?.didDiscoverCharacteristics(peripheral, service)
    }

    func peripheral(_ peripheral: CBPeripheral, didWriteValueFor characteristic: CBCharacteristic, error: Error?) {
        owner?.didWrite(peripheral, characteristic, error)
    }

    func peripheral(_ peripheral: CBPeripheral, didUpdateValueFor characteristic: CBCharacteristic, error: Error?) {
        owner?.didUpdateValue(peripheral, characteristic)
    }

    func peripheralIsReady(toSendWriteWithoutResponse peripheral: CBPeripheral) {
        owner?.readyToSend(peripheral)
    }
}
