import CruxKit
import Foundation
import Network
import Observation
import UIKit

/// A stream of RemoteWire messages to or from another device: over the network (`NetworkLink`), or within the app for
/// the UI tests (`LoopbackLink`).
protocol RemoteTransport: AnyObject {
    var onMessage: ((RemoteMessage) -> Void)? { get set }
    var onClose: (() -> Void)? { get set }
    func start()
    /// `droppable`: what's sent again a moment later anyway (the set, a picture) is dropped while the link is behind.
    func send(_ message: RemoteMessage, droppable: Bool)
    func close()
}

/// One TCP stream to Crux on another device nearby: over Wi-Fi, or directly between the two (peer to peer).
final class NetworkLink: RemoteTransport {
    var onMessage: ((RemoteMessage) -> Void)?
    var onClose: (() -> Void)?
    private let connection: NWConnection
    private var reader = RemoteWire.Reader()
    private var inFlight = 0
    private var closed = false

    init(_ connection: NWConnection) {
        self.connection = connection
    }

    static var parameters: NWParameters {
        let p = NWParameters.tcp
        p.includePeerToPeer = true
        return p
    }

    func start() {
        // Everything on the main queue, like the rest of the app.
        connection.stateUpdateHandler = { [weak self] state in
            switch state {
            case .failed, .cancelled: self?.finish()
            default: break
            }
        }
        connection.start(queue: .main)
        receive()
    }

    private func receive() {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 1 << 16) { [weak self] data, _, isComplete, error in
            guard let self, !self.closed else { return }
            if let data, !data.isEmpty {
                guard let messages = try? self.reader.push(data) else { return self.close() }
                for m in messages { self.onMessage?(m) }
            }
            if isComplete || error != nil { return self.close() }
            self.receive()
        }
    }

    func send(_ message: RemoteMessage, droppable: Bool) {
        guard !closed, !(droppable && inFlight > 3), let data = try? RemoteWire.frame(message) else { return }
        inFlight += 1
        connection.send(content: data, completion: .contentProcessed { [weak self] _ in
            DispatchQueue.main.async { self?.inFlight -= 1 }
        })
    }

    func close() {
        guard !closed else { return }
        connection.cancel()
        finish()
    }

    private func finish() {
        guard !closed else { return }
        closed = true
        onClose?()
    }
}

/// Two ends of a stream within the app, through RemoteWire's frames as the network would carry them (the UI tests).
final class LoopbackLink: RemoteTransport {
    var onMessage: ((RemoteMessage) -> Void)?
    var onClose: (() -> Void)?
    weak var other: LoopbackLink?
    private var reader = RemoteWire.Reader()
    private var closed = false

    static func pair() -> (LoopbackLink, LoopbackLink) {
        let a = LoopbackLink(), b = LoopbackLink()
        a.other = b
        b.other = a
        return (a, b)
    }

    func start() {}

    func send(_ message: RemoteMessage, droppable: Bool) {
        guard let data = try? RemoteWire.frame(message) else { return }
        DispatchQueue.main.async { [weak other] in other?.arrive(data) }
    }

    private func arrive(_ data: Data) {
        for m in (try? reader.push(data)) ?? [] { onMessage?(m) }
    }

    func close() {
        guard !closed else { return }
        closed = true
        let o = other
        other = nil
        onClose?()
        o?.close()
    }
}

/// This device runs the set; Crux on another device nearby can follow it (Settings › Let another device follow). It
/// advertises itself on the local network, and directly to devices nearby.
@Observable
final class RemoteHost {
    static let service = "_crux._tcp"

    /// The devices following, by what they are ("iPad").
    private(set) var followers: [String] = []
    /// A follower wants the camera's pictures.
    private(set) var wantsPictures = false
    @ObservationIgnored var onCommand: ((RemoteCommand) -> Void)?
    @ObservationIgnored private var listener: NWListener?
    @ObservationIgnored private var links: [ObjectIdentifier: Follower] = [:]

    private struct Follower {
        let link: RemoteTransport
        var device: String?
        var pictures = false
    }

    var running: Bool { listener != nil }

    func start() {
        guard listener == nil, let l = try? NWListener(using: NetworkLink.parameters) else { return }
        l.service = NWListener.Service(type: RemoteHost.service)
        l.newConnectionHandler = { [weak self] c in self?.attach(NetworkLink(c)) }
        l.stateUpdateHandler = { [weak self] state in
            if case .failed = state { self?.restart() }
        }
        l.start(queue: .main)
        listener = l
    }

    func stop() {
        listener?.cancel()
        listener = nil
        for f in links.values { f.link.close() }
        links = [:]
        refresh()
    }

    private func restart() {
        listener?.cancel()
        listener = nil
        DispatchQueue.main.asyncAfter(deadline: .now() + 2) { [weak self] in self?.start() }
    }

    /// A device that asked to follow (or, in the UI tests, the app's own follower).
    func attach(_ link: RemoteTransport) {
        let id = ObjectIdentifier(link)
        links[id] = Follower(link: link)
        link.onMessage = { [weak self] m in self?.received(m, from: id) }
        link.onClose = { [weak self] in
            self?.links[id] = nil
            self?.refresh()
        }
        link.start()
        link.send(.hello(RemoteHello(device: UIDevice.current.model)), droppable: false)
    }

    private func received(_ m: RemoteMessage, from id: ObjectIdentifier) {
        switch m {
        case let .hello(h):
            // A follower of another version only hears this side's hello, and says so.
            guard h.version == RemoteHello.current else { return }
            links[id]?.device = h.device
            refresh()
        case let .command(c):
            guard links[id]?.device != nil else { return }
            if case let .pictures(on) = c {
                links[id]?.pictures = on
                refresh()
            } else {
                onCommand?(c)
            }
        case .state, .picture:
            break
        }
    }

    private func refresh() {
        let following = links.values.filter { $0.device != nil }
        followers = following.compactMap(\.device).sorted()
        wantsPictures = following.contains { $0.pictures }
    }

    /// To every device following.
    func send(_ m: RemoteMessage) {
        for f in links.values where f.device != nil { f.link.send(m, droppable: true) }
    }
}

/// This device follows a set running on another one nearby: it finds them, shows the one it follows, and sends what to do.
@Observable
final class RemoteFollower {
    enum Status: Equatable {
        case off, looking
        case connecting(String)
        /// Following the device (its name, as found).
        case following(String)
        case lost(String)
        /// The other device runs another version of Crux.
        case update
    }

    struct Found: Identifiable, Equatable {
        let name: String
        let endpoint: NWEndpoint
        var id: String { name }
    }

    private(set) var status: Status = .off
    private(set) var found: [Found] = []
    /// The set followed, and what the device running it is ("iPhone").
    private(set) var state: RemoteState?
    private(set) var device = ""
    private(set) var picture: RemotePicture?
    @ObservationIgnored var onState: ((RemoteState) -> Void)?
    @ObservationIgnored var onEnd: (() -> Void)?
    @ObservationIgnored private var browser: NWBrowser?
    @ObservationIgnored private var link: RemoteTransport?

    var following: Bool {
        if case .following = status { return state != nil }
        return false
    }

    /// Looks for devices running Crux with "Let another device follow" on.
    func look() {
        guard browser == nil else { return }
        let b = NWBrowser(for: .bonjour(type: RemoteHost.service, domain: nil), using: NetworkLink.parameters)
        b.browseResultsChangedHandler = { [weak self] results, _ in
            self?.found = results.compactMap { r -> Found? in
                if case let .service(name, _, _, _) = r.endpoint { return Found(name: name, endpoint: r.endpoint) }
                return nil
            }
            .sorted { $0.name < $1.name }
        }
        b.start(queue: .main)
        browser = b
        if status == .off { status = .looking }
    }

    func follow(_ f: Found) {
        connect(NetworkLink(NWConnection(to: f.endpoint, using: NetworkLink.parameters)), name: f.name)
    }

    /// Follows over this link (the network, or the UI tests' loopback).
    func connect(_ l: RemoteTransport, name: String) {
        link?.onClose = nil
        link?.close()
        state = nil
        picture = nil
        status = .connecting(name)
        link = l
        l.onMessage = { [weak self] m in self?.received(m, name: name) }
        l.onClose = { [weak self] in self?.lost(name) }
        l.start()
        l.send(.hello(RemoteHello(device: UIDevice.current.model)), droppable: false)
        l.send(.command(.pictures(true)), droppable: false)
    }

    private func received(_ m: RemoteMessage, name: String) {
        switch m {
        case let .hello(h):
            device = h.device
            if h.version != RemoteHello.current {
                status = .update
                link?.onClose = nil
                link?.close()
                link = nil
            }
        case let .state(s):
            state = s
            if status != .following(name) { status = .following(name) }
            onState?(s)
        case let .picture(p):
            picture = p
        case .command:
            break
        }
    }

    func send(_ c: RemoteCommand) {
        link?.send(.command(c), droppable: false)
    }

    /// Stops following and looking.
    func stop() {
        link?.onClose = nil
        link?.close()
        link = nil
        browser?.cancel()
        browser = nil
        state = nil
        picture = nil
        found = []
        status = .off
        onEnd?()
    }

    private func lost(_ name: String) {
        link = nil
        state = nil
        picture = nil
        if status != .update { status = .lost(name) }
        onEnd?()
    }
}
