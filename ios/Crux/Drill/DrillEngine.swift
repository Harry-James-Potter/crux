import CruxKit
import Foundation
import Observation
import QuartzCore

/// Runs a set: `DrillMachine` on a 60 Hz clock, fed by the camera (or by the demo player), its lights passed on to the pods.
@Observable
final class DrillEngine {
    private(set) var machine = DrillMachine(settings: DrillSettings(), tracking: false)
    /// The demo player moves instead of you.
    private(set) var demo = false

    /// The pods' lights changed (slot id → light).
    @ObservationIgnored var onLights: (([String: Light]) -> Void)?
    @ObservationIgnored var onEvents: (([DrillEvent]) -> Void)?

    @ObservationIgnored private var timer: Timer?
    @ObservationIgnored private var player: SimulatedPlayer?
    @ObservationIgnored private var playerAt = SimulatedPlayer.ready(rightHanded: true)
    /// A game: whose turn the demo player plays.
    @ObservationIgnored private var demoTurn = 0
    /// How well the demo player plays.
    @ObservationIgnored var demoLevel: SimulatedPlayer.Level = .average
    @ObservationIgnored private var lastTick = 0.0

    private var now: Double { CACurrentMediaTime() }

    func begin(settings: DrillSettings, tracking: Bool, available: Set<String>?, demo: Bool, measuring: Bool) {
        stopTimer()
        machine = DrillMachine(settings: settings, tracking: tracking || demo, available: available, measuring: measuring)
        self.demo = demo
        demoTurn = 0
        player = demo ? SimulatedPlayer(level: demoLevel, rightHanded: settings.mode == .game ? (settings.players.first?.rightHanded ?? true) : settings.rightHanded,
                                        seed: UInt64.random(in: 1 ... 1_000_000)) : nil
        playerAt = SimulatedPlayer.ready(rightHanded: settings.mode == .game ? (settings.players.first?.rightHanded ?? true) : settings.rightHanded)
        machine.start(at: now)
        lastTick = now
        onLights?(machine.lights)
        let t = Timer(timeInterval: 1.0 / 60, repeats: true) { [weak self] _ in self?.tick() }
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    func pause() {
        machine.pause(at: now)
        onLights?(machine.lights)
    }

    func resume() {
        machine.resume(at: now)
        lastTick = now
        onLights?(machine.lights)
    }

    func stop() {
        let events = machine.stop(at: now)
        stopTimer()
        onLights?(machine.lights)
        if !events.isEmpty { onEvents?(events) }
    }

    /// What the camera saw, on the table.
    func see(_ pose: Pose) {
        guard !demo, machine.isActive else { return }
        machine.see(pose)
    }

    private func stopTimer() {
        timer?.invalidate()
        timer = nil
    }

    private func tick() {
        let t = now
        if demo, machine.isRunning, machine.ball != nil, let p = player, let bt = machine.ballTime {
            // The demo player moves at 60 frames a second even when a tick comes late (the machine's clock moves 0.1 s
            // at most per tick), so a swing isn't lost in a gap.
            let span = min(max(t - lastTick, 1.0 / 60), 0.1)
            let steps = max(1, Int((span * 60).rounded()))
            for i in 1...steps {
                let f = Double(i) / Double(steps)
                let hips = p.hips(at: bt + span * f)
                playerAt = hips
                machine.see(Pose(time: t - span + span * f, hips: hips, wrist: p.wrist(at: bt + span * f)))
            }
        }
        lastTick = t
        let before = machine.lights
        let events = machine.tick(at: t)
        for e in events {
            if case .ball = e, let b = machine.ball {
                // A game's next turn: a demo player with that player's racket hand walks in.
                if demo, let p = machine.play, p.player != demoTurn {
                    demoTurn = p.player
                    let players = machine.settings.players
                    let right = players.indices.contains(p.player) ? players[p.player].rightHanded : machine.settings.rightHanded
                    player = SimulatedPlayer(level: demoLevel, rightHanded: right, seed: UInt64.random(in: 1 ... 1_000_000))
                    playerAt = SimulatedPlayer.ready(rightHanded: right)
                }
                player?.plan(b.shot, interval: machine.interval, tolerance: machine.settings.tolerance, from: playerAt)
            }
        }
        if machine.lights != before { onLights?(machine.lights) }
        if !events.isEmpty { onEvents?(events) }
        if machine.phase == .finished { stopTimer() }
    }
}
