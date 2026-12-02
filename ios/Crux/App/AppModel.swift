import CruxKit
import Foundation
import Observation

/// The app's state: settings, the pods and their spots, the camera and the table's corners, the set being played, and the
/// sets played before.
@Observable
final class AppModel {
    enum Tab: Hashable {
        case drill, activity, settings
    }

    enum Sheet: String, Identifiable {
        case pods, camera
        var id: String { rawValue }
    }

    var settings: DrillSettings
    var appearance: Appearance
    var demoPlayer: Bool
    var tab: Tab = .drill
    var sheet: Sheet? = nil
    var sessionOpen = false
    private(set) var placement: Placement
    private(set) var marks: TableMarks
    private(set) var sessions: [SessionRecord]
    /// Placing the pods of this layout, and the spot waiting for its pod.
    private(set) var placing: TableLayout? = nil
    private(set) var placingNext: String? = nil
    /// The set measures your stance instead of judging.
    private(set) var measuring = false
    /// When the camera last saw you (host clock).
    private(set) var lastSeen: Double = -1

    let pods = PodCentral()
    let camera = CameraService()
    let engine = DrillEngine()
    let tones = Tones()

    @ObservationIgnored private var homography: Homography? = nil
    /// The camera worked out from the corners, with the picture's shape and the lens it was made for.
    @ObservationIgnored private var tableCamera: (aspect: Double, fov: Double?, camera: TableCamera?)?
    @ObservationIgnored private var cameraForSession = false
    @ObservationIgnored private let defaults = UserDefaults.standard
    /// UI tests: nothing saved or loaded, no Bluetooth or camera, the demo player on.
    let testing = ProcessInfo.processInfo.arguments.contains("-UITesting")

    private static let settingsKey = "crux.settings"
    private static let placementKey = "crux.placement"
    private static let marksKey = "crux.marks"
    private static let appearanceKey = "crux.appearance"
    private static let demoKey = "crux.demo"

    init() {
        let d = UserDefaults.standard
        let args = ProcessInfo.processInfo.arguments
        if args.contains("-UITesting") {
            var s = DrillSettings()
            if args.contains("-HIIT") {
                s.mode = .hiit
                s.work = 10
                s.rest = 6
                s.rounds = 3
            }
            settings = s
            placement = Placement()
            marks = TableMarks()
            appearance = args.contains("-Dark") ? .dark : .light
            demoPlayer = true
            sessions = []
        } else {
            settings = AppModel.load(DrillSettings.self, AppModel.settingsKey) ?? DrillSettings()
            placement = AppModel.load(Placement.self, AppModel.placementKey) ?? Placement()
            marks = AppModel.load(TableMarks.self, AppModel.marksKey) ?? TableMarks()
            appearance = Appearance(rawValue: d.string(forKey: AppModel.appearanceKey) ?? "") ?? .light
            #if targetEnvironment(simulator)
            demoPlayer = d.object(forKey: AppModel.demoKey) as? Bool ?? true
            #else
            demoPlayer = d.bool(forKey: AppModel.demoKey)
            #endif
            sessions = AppModel.loadSessions()
        }
        homography = marks.homography
        pods.remembered = rememberedPods
        pods.onTap = { [weak self] pod, tap in self?.tapped(pod, tap) }
        camera.onBody = { [weak self] body in self?.saw(body) }
        engine.onLights = { [weak self] lights in self?.show(lights) }
        engine.onEvents = { [weak self] events in self?.handle(events) }
    }

    func activate() {
        if !testing { pods.activate() }
    }

    /// The camera, for the Camera sheet.
    func cameraOn() {
        if !testing { camera.start() }
    }

    func cameraOff() {
        if !testing { camera.stop() }
    }

    // MARK: Status

    /// Spots of the current layout with a connected pod.
    var readySpots: Set<String> { placement.ready(settings.layout, connected: pods.readyKeys) }

    /// The spots a set uses: those with a pod, or every spot (on screen only) when no pod is ready.
    var availableSpots: Set<String>? {
        let r = readySpots
        return r.isEmpty ? nil : r
    }

    var tableMarked: Bool { homography != nil }

    var seesYou: Bool { camera.running && camera.latest?.hips != nil }

    var podsText: String {
        let n = readySpots.count
        return n == 0 ? "Pods" : "\(n) pods"
    }

    var podsReady: Bool { readySpots.count == settings.layout.slots.count }

    var someNotPlaced: Bool { placement.placed(settings.layout) < settings.layout.slots.count }

    private var rememberedPods: Set<UUID> { Set(placement.pods.values.compactMap { UUID(uuidString: $0) }) }

    // MARK: Saving

    func saveSettings() { save(settings, AppModel.settingsKey) }

    func setAppearance(_ a: Appearance) {
        appearance = a
        if !testing { defaults.set(a.rawValue, forKey: AppModel.appearanceKey) }
    }

    func setDemo(_ on: Bool) {
        demoPlayer = on
        if !testing { defaults.set(on, forKey: AppModel.demoKey) }
    }

    private func save<T: Encodable>(_ value: T, _ key: String) {
        guard !testing, let data = try? JSONEncoder().encode(value) else { return }
        defaults.set(data, forKey: key)
    }

    private static func load<T: Decodable>(_ type: T.Type, _ key: String) -> T? {
        guard let data = UserDefaults.standard.data(forKey: key) else { return nil }
        return try? JSONDecoder().decode(type, from: data)
    }

    private static var sessionsURL: URL? {
        guard let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first else { return nil }
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("sessions.json")
    }

    private static func loadSessions() -> [SessionRecord] {
        guard let url = sessionsURL, let data = try? Data(contentsOf: url) else { return [] }
        return (try? JSONDecoder().decode([SessionRecord].self, from: data)) ?? []
    }

    private func saveSessions() {
        guard !testing, let url = AppModel.sessionsURL, let data = try? JSONEncoder().encode(sessions) else { return }
        try? data.write(to: url, options: .atomic)
    }

    func deleteSessions(_ ids: Set<UUID>) {
        sessions.removeAll { ids.contains($0.id) }
        saveSessions()
    }

    // MARK: The table's corners

    /// Keeps four corners tapped on the camera picture; false when they don't make a table.
    @discardableResult
    func useCorners(_ corners: [Vec2]) -> Bool {
        let m = TableMarks(corners: corners)
        guard let h = m.homography else { return false }
        marks = m
        homography = h
        tableCamera = nil
        save(m, AppModel.marksKey)
        return true
    }

    // MARK: Placing the pods

    /// Lights the pods without a spot; a tap on one puts it on the spot waiting.
    func startPlacing(_ layout: TableLayout, over: Bool = false) {
        if over {
            placement.clear(layout)
            savePlacement()
        }
        placing = layout
        placingNext = placement.firstFree(layout)?.id
        if placingNext == nil { placing = nil }
        refreshPlacingLights()
    }

    func stopPlacing() {
        placing = nil
        placingNext = nil
        pods.allOff()
    }

    /// Choose the spot to place next (tap it on the drawing).
    func placeNext(_ slot: String) {
        guard placing != nil else { return }
        placingNext = slot
    }

    func forget(_ pod: Pod) {
        placement.remove(pod.key)
        savePlacement()
        pods.disconnect(pod)
        refreshPlacingLights()
    }

    private func savePlacement() {
        save(placement, AppModel.placementKey)
        pods.remembered = rememberedPods
    }

    private func refreshPlacingLights() {
        guard let layout = placing else { return }
        for p in pods.ready {
            pods.set(placement.slot(of: p.key, in: layout) == nil ? Light.waiting.podColor : .off, on: p.key)
        }
    }

    // MARK: Sets

    func startSet(measuring: Bool = false) {
        guard !engine.machine.isActive else {
            sessionOpen = true
            return
        }
        stopPlacing()
        let tracking = homography != nil && !demoPlayer && camera.access != .denied && camera.access != .unavailable
        if tracking, !cameraForSession {
            camera.start()
            cameraForSession = true
        }
        self.measuring = measuring
        engine.begin(settings: settings, tracking: tracking, available: availableSpots, demo: demoPlayer, measuring: measuring)
        sessionOpen = true
    }

    func endSet() {
        engine.stop()
    }

    func closeSession() {
        if engine.machine.isActive { engine.stop() }
        sessionOpen = false
        if cameraForSession {
            camera.stop()
            cameraForSession = false
        }
        pods.allOff()
    }

    /// The stance measured in the last set.
    var measuredStances: Stances { engine.machine.calibrator.result(base: settings.stances) }

    func useMeasuredStance() {
        settings.stances = measuredStances
        saveSettings()
    }

    func resetStance() {
        settings.stances = .standard
        saveSettings()
    }

    // MARK: Events

    private func tapped(_ pod: Pod, _ tap: PodTap) {
        if let layout = placing, let next = placingNext {
            placement.place(pod.key, at: next)
            savePlacement()
            pods.set(Light.placed.podColor, on: pod.key)
            placingNext = placement.firstFree(layout)?.id
            if placingNext == nil { placing = nil }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { [weak self] in
                guard let self else { return }
                if self.placing == nil {
                    if !self.engine.machine.isActive { self.pods.set(.off, on: pod.key) }
                } else {
                    self.refreshPlacingLights()
                }
            }
            return
        }
        switch engine.machine.phase {
        case .running, .rest:
            engine.pause()
        case .paused:
            engine.resume()
        case .idle, .finished:
            // A tap on a pod of the table starts a set from the drill page.
            if !sessionOpen, sheet == nil, tab == .drill, placement.slot(of: pod.key, in: settings.layout) != nil { startSet() }
        case .countdown:
            break
        }
    }

    private func saw(_ body: BodyPoints) {
        guard let h = homography else { return }
        // Your hips at their height, from yours; the wrist at the same height, so a swing is measured against the hips.
        let above = settings.hipsAboveTable
        let place: (CGPoint) -> Vec2?
        if let view = viewOfTable() {
            place = { view.locate(Vec2($0.x, $0.y), height: above) }
        } else {
            place = { h.apply(Vec2($0.x, $0.y)) }
        }
        let hips = body.hips.flatMap(place)
        let wrist = body.wrist(rightHanded: settings.rightHanded).flatMap(place)
        if hips != nil { lastSeen = body.time }
        engine.see(Pose(time: body.time, hips: hips, wrist: wrist))
    }

    /// The camera, worked out from the corners and the lens; remade when the picture or the lens changes.
    private func viewOfTable() -> TableCamera? {
        let size = camera.pictureSize
        guard size.width > 0, size.height > 0 else { return nil }
        let aspect = Double(size.width / size.height)
        let fov = camera.fieldOfView
        if let c = tableCamera, c.aspect == aspect, c.fov == fov { return c.camera }
        let made = TableCamera(corners: marks.corners, aspect: aspect, fieldOfView: fov)
        tableCamera = (aspect, fov, made)
        return made
    }

    private func show(_ lights: [String: Light]) {
        guard placing == nil else { return }
        var colors: [String: PodColor] = [:]
        for (slot, light) in lights {
            if let key = placement.pod(at: slot) { colors[key] = light.podColor }
        }
        for p in pods.ready { pods.set(colors[p.key] ?? .off, on: p.key) }
    }

    private func handle(_ events: [DrillEvent]) {
        for e in events {
            switch e {
            case .locked:
                if settings.lockSound, !testing { tones.lock() }
            case .work:
                if settings.hiitSounds, !testing { tones.work() }
            case .rest:
                if settings.hiitSounds, !testing { tones.rest() }
            case .cue:
                if settings.hiitSounds, !testing { tones.tick() }
            case .finished:
                if !measuring, let r = engine.machine.record(date: Date()) {
                    sessions.insert(r, at: 0)
                    saveSessions()
                }
            case .ball, .judged:
                break
            }
        }
    }
}
