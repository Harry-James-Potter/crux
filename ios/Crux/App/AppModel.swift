import CruxKit
import Foundation
import UIKit
import Observation

/// The app's state: settings, the pods and their spots, the camera and the table's corners, the set being played, and the
/// sets played before.
@Observable
final class AppModel {
    enum Tab: Hashable {
        case drill, progress, activity, settings
    }

    enum Sheet: String, Identifiable {
        case pods, camera, follow, players, highScores
        var id: String { rawValue }
    }

    var settings: DrillSettings
    var appearance: Appearance
    var demoPlayer: Bool
    /// Another device may follow this one's set (Settings › Let another device follow).
    private(set) var allowFollowers: Bool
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
    /// This device's set, followed from another; or the set followed on another device.
    let host = RemoteHost()
    let follower = RemoteFollower()

    @ObservationIgnored private var homography: Homography? = nil
    /// The camera worked out from the corners, with the picture's shape and the lens it was made for.
    @ObservationIgnored private var tableCamera: (aspect: Double, fov: Double?, camera: TableCamera?)?
    @ObservationIgnored private var cameraForSession = false
    @ObservationIgnored private var cameraForFollowers = false
    @ObservationIgnored private var broadcast: Timer?
    @ObservationIgnored private var followedOnce = false
    @ObservationIgnored private var podsReleased = false
    @ObservationIgnored private var sheetClosed = Date.distantPast
    @ObservationIgnored private var testPictures = 0
    @ObservationIgnored private let defaults = UserDefaults.standard
    /// Your best score before the set on show: the best of the sets with 10 balls scored or more.
    private var bestBefore: Double?
    /// The high scores' points when the game on show started.
    private var tableBefore: [Int] = []
    /// Where the player's hips were last seen on the table, and when: the person to follow among several.
    @ObservationIgnored private var lastPlace: (place: Vec2, time: Double)?
    /// UI tests: nothing saved or loaded, no Bluetooth or camera, the demo player on.
    let testing = ProcessInfo.processInfo.arguments.contains("-UITesting")

    private static let settingsKey = "crux.settings"
    /// Set once the balls were moved to being judged on the beat.
    private static let beatKey = "crux.judgedOnTheBeat"
    private static let placementKey = "crux.placement"
    private static let marksKey = "crux.marks"
    private static let appearanceKey = "crux.appearance"
    private static let demoKey = "crux.demo"
    private static let followKey = "crux.allowFollowers"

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
            if args.contains("-Game") {
                // Two players, a short warm-up.
                s.mode = .game
                s.warmUp = 5
                s.players = [GamePlayer(name: "Player 1"), GamePlayer(name: "Player 2", rightHanded: false)]
            }
            settings = s
            placement = Placement()
            marks = TableMarks()
            appearance = args.contains("-Dark") ? .dark : .light
            demoPlayer = true
            allowFollowers = false
            // Sets over the last weeks, for Progress.
            sessions = args.contains("-History") ? (SampleHistory.make() + SampleHistory.games()).sorted { $0.date > $1.date } : []
        } else {
            var stored = AppModel.load(DrillSettings.self, AppModel.settingsKey) ?? DrillSettings()
            // Balls judged on the beat from now on: it was at your swing, which the camera can miss, and nothing said so.
            // Once; after that, Settings › Judge at keeps your choice.
            if !d.bool(forKey: AppModel.beatKey) {
                stored.judgeAt = .beat
                if let data = try? JSONEncoder().encode(stored) { d.set(data, forKey: AppModel.settingsKey) }
                d.set(true, forKey: AppModel.beatKey)
            }
            settings = stored
            placement = AppModel.load(Placement.self, AppModel.placementKey) ?? Placement()
            // Corners saved in any order, or tapped as a mirror image before: each named by the table's shape.
            let saved = AppModel.load(TableMarks.self, AppModel.marksKey) ?? TableMarks()
            marks = TableMarks(corners: Table.assign(saved.corners) ?? saved.corners)
            appearance = Appearance(rawValue: d.string(forKey: AppModel.appearanceKey) ?? "") ?? .light
            #if targetEnvironment(simulator)
            demoPlayer = d.object(forKey: AppModel.demoKey) as? Bool ?? true
            #else
            demoPlayer = d.bool(forKey: AppModel.demoKey)
            #endif
            sessions = AppModel.loadSessions()
            allowFollowers = d.bool(forKey: AppModel.followKey)
        }
        homography = marks.homography
        if !testing, placement.carry(to: settings.layout) > 0 { save(placement, AppModel.placementKey) }
        pods.remembered = rememberedPods
        pods.onTap = { [weak self] pod, tap in self?.tapped(pod, tap) }
        camera.onBody = { [weak self] body in self?.saw(body) }
        camera.choose = { [weak self] bodies in self?.playing(bodies) }
        engine.onLights = { [weak self] lights in self?.show(lights) }
        engine.onEvents = { [weak self] events in self?.handle(events) }
        host.onCommand = { [weak self] c in self?.remote(c) }
        follower.onState = { [weak self] s in self?.followed(s) }
        follower.onEnd = { [weak self] in self?.followingEnded() }
        camera.onPicture = { [weak self] jpeg, body in self?.sendPicture(jpeg, body) }
        if testing, args.contains("-Following") {
            // The UI tests: follow this app's own set, through the wire format as the network would carry it.
            DispatchQueue.main.async { [weak self] in self?.followItself() }
        }
    }

    func activate() {
        if !testing { pods.activate() }
        if allowFollowers { startHosting() }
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

    /// The camera in use (marking the table, a set it judges, a device following its pictures): the iPad stays upright,
    /// as the picture and the table's corners are.
    var needsPortrait: Bool { sheet == .camera || camera.running }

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
        return SessionRecord.list(from: data)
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
    /// Finds the table on a frame of the camera, as the Notes app finds a page: the frame, the corners (where the tripod
    /// usually sees them when nothing like a table is found), and whether they were found. The UI tests, without a
    /// camera, look on a drawn table.
    func findTable(_ done: @escaping (CGImage?, [Vec2], Bool) -> Void) {
        let look: (CGImage?) -> Void = { [weak self] image in
            guard let self, let image else {
                done(nil, TableFinder.guess, false)
                return
            }
            let aspect = Double(image.width) / Double(max(image.height, 1))
            let fov = self.testing ? nil : self.camera.fieldOfView
            DispatchQueue.global(qos: .userInitiated).async {
                let best = TableFinder.best(TableDetector.quads(in: image), aspect: aspect, fieldOfView: fov)
                DispatchQueue.main.async { done(image, best ?? TableFinder.guess, best != nil) }
            }
        }
        if testing {
            look(TableDetector.sample())
        } else {
            camera.snapshot(look)
        }
    }

    /// A frame of the camera to adjust the corners on (the drawn table in the UI tests).
    func frameForCorners(_ done: @escaping (CGImage?) -> Void) {
        if testing { done(TableDetector.sample()) } else { camera.snapshot(done) }
    }

    /// The table's corners on the camera's picture, in any order: the shape tells which is which (see `Table.assign`).
    func useCorners(_ corners: [Vec2]) -> Bool {
        guard let named = Table.assign(corners) else { return false }
        let m = TableMarks(corners: named)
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

    /// A new layout: the pods on the spots both layouts share keep lighting there.
    func layoutChanged() {
        if placement.carry(to: settings.layout) > 0 { savePlacement() }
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
        if following {
            follower.send(measuring ? .measure(settings) : .start(settings))
            return
        }
        startLocalSet(measuring: measuring)
    }

    private func startLocalSet(measuring: Bool = false) {
        guard !engine.machine.isActive else {
            sessionOpen = true
            return
        }
        // A game is judged: without the camera (or the demo player), it doesn't start.
        if settings.mode == .game, !measuring, !canPlayGame { return }
        stopPlacing()
        let tracking = homography != nil && !demoPlayer && camera.access != .denied && camera.access != .unavailable
        if tracking, !cameraForSession {
            camera.start()
            cameraForSession = true
        }
        self.measuring = measuring
        bestBefore = bestScore
        tableBefore = highScores.map(\.points)
        engine.begin(settings: settings, tracking: tracking, available: availableSpots, demo: demoPlayer, measuring: measuring)
        sessionOpen = true
    }

    func endSet() {
        if following { return follower.send(.stop) }
        engine.stop()
    }

    func pauseSet() {
        if following { return follower.send(.pause) }
        engine.pause()
    }

    func resumeSet() {
        if following { return follower.send(.resume) }
        engine.resume()
    }

    func closeSession() {
        if following { return follower.send(.close) }
        closeLocalSession()
    }

    private func closeLocalSession() {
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
        if following { return follower.send(.useStance) }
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
        case .running, .rest, .changeover:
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

    /// A point of the picture on the table, at the height of your hips; nil without the table marked.
    private func onTable(_ p: CGPoint) -> Vec2? {
        guard let h = homography else { return nil }
        if let view = viewOfTable() { return view.locate(Vec2(p.x, p.y), height: settings.hipsAboveTable) }
        return h.apply(Vec2(p.x, p.y))
    }

    /// Of the people the camera sees (the surest first), the one playing (see `Table.playing`): not a partner waiting
    /// beside the table. The surest without the table marked, or when no one is behind your end.
    private func playing(_ bodies: [BodyPoints]) -> Int? {
        guard bodies.count > 1, homography != nil else { return nil }
        let last = lastPlace.flatMap { bodies[0].time - $0.time < 1 ? $0.place : nil }
        return Table.playing(bodies.map { $0.hips.flatMap(onTable) }, last: last)
    }

    private func saw(_ body: BodyPoints) {
        guard homography != nil else { return }
        // Your hips at their height, from yours; the wrist at the same height, so a swing is measured against the hips.
        let place = onTable
        let hips = body.hips.flatMap(place)
        if let hips { lastPlace = (hips, body.time) }
        // A game: the racket hand of the player whose turn it is.
        let players = engine.machine.settings.players
        let right = engine.machine.play.flatMap { players.indices.contains($0.player) ? players[$0.player].rightHanded : nil }
            ?? settings.rightHanded
        let wrist = body.wrist(rightHanded: right).flatMap(place)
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
            case .warmUpDone, .levelUp:
                // The turn starts counting; a new level.
                if settings.hiitSounds, !testing { tones.work() }
            case .lifeLost:
                if settings.hiitSounds, !testing { tones.rest() }
            case .turnOver:
                break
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

// MARK: Following

/// What the set screen shows around the set: this device's pods and camera, or those of the device it follows.
struct SetStatus: Equatable {
    var pods: String
    var ready: Set<String>
    var demo: Bool
    var seesYou: Bool
    var tableMarked: Bool
}

extension AppModel {
    /// This device follows a set running on another one.
    var following: Bool { follower.following }

    /// What the set screen shows: this device's set, or the one it follows.
    var shownLive: LiveSet {
        if following, let s = follower.state { return s.live }
        return localLive
    }

    /// This device's set, with your best score to beat (a game: the high scores it started with).
    private var localLive: LiveSet {
        var live = LiveSet(engine.machine, base: settings.stances)
        live.best = bestBefore
        live.tablePoints = live.game == nil ? nil : tableBefore
        return live
    }

    /// The best turns of every game kept.
    var highScores: [HighScore] { HighScores.top(sessions) }

    /// A game needs the camera to judge the balls (or the demo player).
    var canPlayGame: Bool {
        demoPlayer || (tableMarked && camera.access != .denied && camera.access != .unavailable)
    }

    var bestScore: Double? {
        sessions.filter { $0.tracked && $0.game == nil && $0.stats.scored >= 10 }.compactMap(\.stats.score).max()
    }

    var shownStatus: SetStatus {
        if following, let s = follower.state {
            return SetStatus(pods: s.pods, ready: s.ready, demo: s.demo, seesYou: s.seesYou, tableMarked: s.tableMarked)
        }
        return SetStatus(pods: podsText, ready: readySpots, demo: demoPlayer, seesYou: seesYou, tableMarked: tableMarked)
    }

    func follow(_ d: RemoteFollower.Found) {
        follower.follow(d)
    }

    func stopFollowing() {
        follower.stop()
    }

    func setAllowFollowers(_ on: Bool) {
        allowFollowers = on
        if !testing { UserDefaults.standard.set(on, forKey: AppModel.followKey) }
        if on { startHosting() } else { stopHosting() }
    }

    fileprivate func startHosting() {
        host.start()
        startBroadcast()
    }

    fileprivate func stopHosting() {
        host.stop()
        updateFollowerCamera()
    }

    /// The set, 15 times a second, to the devices following.
    fileprivate func startBroadcast() {
        guard broadcast == nil else { return }
        let t = Timer(timeInterval: 1.0 / 15, repeats: true) { [weak self] _ in self?.sendState() }
        RunLoop.main.add(t, forMode: .common)
        broadcast = t
    }

    private func sendState() {
        updateFollowerCamera()
        // Awake while a device follows: asleep, this one would drop it.
        let awake = !host.followers.isEmpty || sessionOpen
        if !testing, UIApplication.shared.isIdleTimerDisabled != awake { UIApplication.shared.isIdleTimerDisabled = awake }
        guard !host.followers.isEmpty else { return }
        host.send(.state(RemoteState(sessionOpen: sessionOpen, live: localLive, pods: podsText,
                                     ready: readySpots, demo: demoPlayer, seesYou: seesYou, tableMarked: tableMarked,
                                     settings: settings)))
        if testing, host.wantsPictures { sendTestPicture() }
    }

    /// The camera runs while a device following wants its pictures, to check what it sees.
    private func updateFollowerCamera() {
        let want = host.wantsPictures && !testing
        camera.sendPictures = want
        guard want != cameraForFollowers else { return }
        cameraForFollowers = want
        if want { camera.start() } else { camera.stop() }
    }

    fileprivate func sendPicture(_ jpeg: Data, _ body: BodyPoints) {
        guard host.wantsPictures else { return }
        let wrist = body.wrist(rightHanded: settings.rightHanded)
        host.send(.picture(RemotePicture(jpeg: jpeg, hips: body.hips.map { Vec2($0.x, $0.y) }, wrist: wrist.map { Vec2($0.x, $0.y) },
                                         corners: marks.corners)))
    }

    /// What a device following asks.
    fileprivate func remote(_ c: RemoteCommand) {
        let m = engine.machine
        // A sheet open on this device (the pods, the camera) closes first: the set screen can't open over it.
        let opensTheSet: Bool
        switch c {
        case .start, .measure, .again: opensTheSet = true
        default: opensTheSet = false
        }
        if sheet != nil, !m.isActive, opensTheSet {
            sheet = nil
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.7) { [weak self] in self?.remote(c) }
            return
        }
        switch c {
        case let .start(s):
            guard !m.isActive else { return }
            settings = settings.withDrill(from: s)
            startLocalSet()
        case let .measure(s):
            guard !m.isActive else { return }
            settings = settings.withDrill(from: s)
            startLocalSet(measuring: true)
        case .pause:
            if m.phase == .running || m.phase == .rest || m.phase == .changeover { engine.pause() }
        case .resume:
            if m.phase == .paused { engine.resume() }
        case .stop:
            if m.isActive { engine.stop() }
        case .again:
            if !m.isActive { startLocalSet(measuring: measuring) }
        case .close:
            if !m.isActive { closeLocalSession() }
        case .useStance:
            guard !m.isActive, measuring else { return }
            settings.stances = measuredStances
            saveSettings()
            closeLocalSession()
        case .pictures:
            break
        }
    }

    /// The set followed changed: the set screen opens and closes with the other device's, and this device lets go of its
    /// pods (they can only be connected to one device).
    fileprivate func followed(_ s: RemoteState) {
        if !followedOnce {
            followedOnce = true
            settings = settings.withDrill(from: s.settings)
            releasePods()
        }
        if !testing, !UIApplication.shared.isIdleTimerDisabled { UIApplication.shared.isIdleTimerDisabled = true }
        // The set screen opens with the other device's, once a sheet open here has gone.
        if s.sessionOpen, !sessionOpen, sheet != nil {
            sheet = nil
            sheetClosed = Date()
            return
        }
        if s.sessionOpen, !sessionOpen, Date().timeIntervalSince(sheetClosed) < 0.7 { return }
        if sessionOpen != s.sessionOpen { sessionOpen = s.sessionOpen }
    }

    fileprivate func followingEnded() {
        followedOnce = false
        if !testing, !sessionOpen { UIApplication.shared.isIdleTimerDisabled = false }
        if sessionOpen, !engine.machine.isActive { sessionOpen = false }
        restorePods()
    }

    private func releasePods() {
        guard !podsReleased, !testing else { return }
        podsReleased = true
        pods.remembered = []
        for p in pods.ready { pods.disconnect(p) }
    }

    private func restorePods() {
        guard podsReleased else { return }
        podsReleased = false
        pods.remembered = Set(placement.pods.values.compactMap { UUID(uuidString: $0) })
    }

    /// The UI tests: this app follows its own set, through a loopback in the wire format.
    fileprivate func followItself() {
        let (hostEnd, followerEnd) = LoopbackLink.pair()
        host.attach(hostEnd)
        follower.connect(followerEnd, name: "iPhone")
        startBroadcast()
    }

    /// The UI tests: a drawn camera picture (no camera in the simulator), with the hips and wrist on it.
    private func sendTestPicture() {
        testPictures += 1
        guard testPictures % 5 == 1 else { return }
        let size = CGSize(width: 203, height: 360)
        let corners = [Vec2(0.26, 0.47), Vec2(0.74, 0.47), Vec2(0.93, 0.62), Vec2(0.07, 0.62)]
        let image = UIGraphicsImageRenderer(size: size).image { r in
            let c = r.cgContext
            c.setFillColor(UIColor(white: 0.32, alpha: 1).cgColor)
            c.fill(CGRect(origin: .zero, size: size))
            c.setFillColor(UIColor(white: 0.42, alpha: 1).cgColor)
            c.fill(CGRect(x: 0, y: size.height * 0.55, width: size.width, height: size.height * 0.45))
            c.setFillColor(UIColor(white: 0.08, alpha: 1).cgColor)
            c.beginPath()
            for (i, p) in corners.enumerated() {
                let q = CGPoint(x: p.x * size.width, y: p.y * size.height)
                if i == 0 { c.move(to: q) } else { c.addLine(to: q) }
            }
            c.closePath()
            c.fillPath()
            c.setFillColor(UIColor(white: 0.7, alpha: 1).cgColor)
            c.fillEllipse(in: CGRect(x: size.width * 0.47, y: size.height * 0.29, width: size.width * 0.06, height: size.width * 0.06))
            c.fill(CGRect(x: size.width * 0.46, y: size.height * 0.33, width: size.width * 0.08, height: size.height * 0.12))
        }
        guard let jpeg = image.jpegData(compressionQuality: 0.5) else { return }
        host.send(.picture(RemotePicture(jpeg: jpeg, hips: Vec2(0.5, 0.44), wrist: Vec2(0.62, 0.38), corners: corners)))
    }
}
