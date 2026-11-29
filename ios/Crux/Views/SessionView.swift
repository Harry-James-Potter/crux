import CruxKit
import SwiftUI
import UIKit

/// A set, full screen: the ball in play, the table with the pods and you, the counts, Pause and Stop.
struct SessionView: View {
    @Environment(AppModel.self) private var model
    @State private var ending = false

    var body: some View {
        let m = model.engine.machine
        VStack(spacing: 12) {
            topBar(m)
            header(m)
            TableView(scene: scene(m), label: tableLabel(m))
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            if m.tracking { legend }
            counts(m)
            buttons(m)
            Text(m.isRunning && !model.pods.ready.isEmpty ? "Tap any pod to pause." : " ")
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
        .padding(.horizontal, 16)
        .padding(.bottom, 8)
        .background(Theme.floor.ignoresSafeArea())
        .onAppear { UIApplication.shared.isIdleTimerDisabled = true }
        .onDisappear { UIApplication.shared.isIdleTimerDisabled = false }
        .alert("End this set?", isPresented: $ending) {
            Button("End set", role: .destructive) { model.endSet() }
            Button("Keep playing", role: .cancel) {}
        } message: {
            Text("The balls you played are saved.")
        }
    }

    // MARK: Parts

    private func topBar(_ m: DrillMachine) -> some View {
        HStack(spacing: 8) {
            Chip(text: model.podsText, color: model.readySpots.isEmpty ? .secondary : Theme.good)
            if model.demoPlayer {
                Chip(text: "Demo", color: Theme.accent)
            } else if m.tracking {
                Chip(text: model.seesYou ? "Tracking" : "Not seen", color: model.seesYou ? Theme.good : .orange)
            }
            Spacer()
            Button {
                if m.isActive { ending = true } else { model.closeSession() }
            } label: {
                Image(systemName: "xmark")
                    .font(.body.weight(.semibold))
                    .frame(width: 40, height: 40)
                    .glassCapsule()
            }
            .buttonStyle(.plain)
            .accessibilityLabel(m.isActive ? "End set" : "Close")
        }
        .padding(.top, 8)
    }

    @ViewBuilder
    private func header(_ m: DrillMachine) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            switch m.phase {
            case let .countdown(left):
                Text("\(Int(left.rounded(.up)))").font(.largeTitle.bold()).monospacedDigit()
                Text("Get ready").foregroundStyle(.secondary)
            case .running:
                if let b = m.ball {
                    Text(b.shot.place).font(.title.bold()).lineLimit(1).minimumScaleFactor(0.7)
                    subtitle(m, b)
                } else {
                    Text(" ").font(.title.bold())
                }
            case .paused:
                Text("Paused").font(.title.bold())
                Text("Tap a pod or Resume.").foregroundStyle(.secondary)
            case .finished:
                Text(model.measuring ? "Stance measured" : "Set done").font(.title.bold())
                Text(summary(m)).foregroundStyle(.secondary)
            case .idle:
                Text(" ").font(.title.bold())
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder
    private func subtitle(_ m: DrillMachine, _ b: Ball) -> some View {
        if let j = b.judgement {
            if model.measuring {
                Text(b.shot.strokeName + " · noted").foregroundStyle(.secondary)
            } else {
                Text(j.good ? "Good" : j.misses.map(\.title).joined(separator: " · "))
                    .foregroundStyle(j.good ? Theme.good : Theme.bad)
                    .fontWeight(.semibold)
            }
        } else {
            Text(b.shot.strokeName + (m.tracking ? " · " + move(m, b) : "")).foregroundStyle(.secondary)
        }
    }

    /// Which way to go, and how far.
    private func move(_ m: DrillMachine, _ b: Ball) -> String {
        guard let p = m.position else { return "not seen" }
        let d = b.shot.ideal - p
        if d.length <= m.settings.tolerance { return "hold it" }
        let way = abs(d.x) >= abs(d.y) ? (d.x > 0 ? "Move right" : "Move left") : (d.y > 0 ? "Move back" : "Move in")
        return way + " · " + Words.centimetres(d.length)
    }

    private var legend: some View {
        HStack(spacing: 16) {
            legendItem("From", Theme.color(.from))
            legendItem("Target", Theme.color(.target))
            legendItem("You", Theme.color(.tracker))
            HStack(spacing: 6) {
                Circle().strokeBorder(style: StrokeStyle(lineWidth: 1.5, dash: [2, 2])).frame(width: 10, height: 10)
                Text("Hit from")
            }
        }
        .font(.footnote)
        .foregroundStyle(.secondary)
        .accessibilityHidden(true)
    }

    private func legendItem(_ text: String, _ color: Color) -> some View {
        HStack(spacing: 6) {
            Circle().fill(color).frame(width: 10, height: 10)
            Text(text)
        }
    }

    private func counts(_ m: DrillMachine) -> some View {
        VStack(spacing: 12) {
            HStack(alignment: .top) {
                count(m.tracking ? "\(m.stats.reps)" : "\(m.balls)", m.tracking ? "Reps" : "Balls")
                if m.tracking {
                    count(m.stats.goodRate.map { Words.percent($0) } ?? "–", "Good", color: Theme.good)
                }
                count(Words.clock(m.clock), "Time")
            }
            if m.tracking {
                Divider()
                HStack(spacing: 7) {
                    Text("Last 10").padding(.trailing, 4)
                    ForEach(Array(m.recent.enumerated()), id: \.offset) { _, j in
                        if j.good {
                            Circle().fill(Theme.good).frame(width: 9, height: 9)
                        } else {
                            Circle().strokeBorder(Theme.bad, lineWidth: 2).frame(width: 9, height: 9)
                        }
                    }
                    Spacer(minLength: 0)
                    if let top = m.stats.topMiss {
                        Text(top.title).foregroundStyle(Theme.bad).fontWeight(.semibold)
                    }
                }
                .font(.footnote)
                .foregroundStyle(.secondary)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("Last ten: \(m.recent.filter(\.good).count) good")
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 14)
        .floorCard()
    }

    private func count(_ value: String, _ title: String, color: Color = .primary) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(value).font(.title.weight(.semibold)).monospacedDigit().foregroundStyle(color)
            Text(title).font(.footnote).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder
    private func buttons(_ m: DrillMachine) -> some View {
        switch m.phase {
        case .running:
            HStack(spacing: 10) {
                Button("Pause") { model.engine.pause() }.buttonStyle(ProminentButtonStyle())
                Button("Stop") { ending = true }.buttonStyle(GlassButtonStyle())
            }
        case .paused:
            HStack(spacing: 10) {
                Button("Resume") { model.engine.resume() }.buttonStyle(ProminentButtonStyle())
                Button("Stop") { ending = true }.buttonStyle(GlassButtonStyle())
            }
        case .countdown:
            Button("Stop") { model.endSet() }.buttonStyle(GlassButtonStyle())
        case .finished, .idle:
            if model.measuring {
                HStack(spacing: 10) {
                    Button("Use this stance") {
                        model.useMeasuredStance()
                        model.closeSession()
                    }
                    .buttonStyle(ProminentButtonStyle())
                    Button("Close") { model.closeSession() }.buttonStyle(GlassButtonStyle())
                }
            } else {
                HStack(spacing: 10) {
                    Button("Done") { model.closeSession() }.buttonStyle(ProminentButtonStyle())
                    Button("Again") { model.startSet() }.buttonStyle(GlassButtonStyle(tint: Theme.accent))
                }
            }
        }
    }

    // MARK: Words and drawing

    private func scene(_ m: DrillMachine) -> TableScene {
        let ready = model.readySpots
        let all = Set(m.settings.layout.slots.map(\.id))
        return TableScene(layout: m.settings.layout, lights: m.lights, shot: m.isRunning ? m.ball?.shot : nil,
                          you: m.tracking ? m.position : nil, missing: ready.isEmpty ? [] : all.subtracting(ready))
    }

    private func tableLabel(_ m: DrillMachine) -> String {
        guard let b = m.ball, m.isRunning else { return "The table from above" }
        return "Ball from \(b.from?.name.lowercased() ?? "the middle") to \(b.target.name.lowercased()): \(b.shot.place.lowercased())"
    }

    private func summary(_ m: DrillMachine) -> String {
        if model.measuring {
            let s = model.measuredStances
            return "Forehand \(Words.centimetres(s.forehand.lateral)) beside, \(Words.centimetres(s.forehand.depth)) behind. "
                + "Backhand \(Words.centimetres(s.backhand.lateral)) beside, \(Words.centimetres(s.backhand.depth)) behind."
        }
        guard m.tracking, let rate = m.stats.goodRate else { return Words.plural(m.balls, "ball") + " in " + Words.clock(m.clock) }
        return "\(Words.percent(rate)) good of \(Words.plural(m.stats.reps, "ball"))"
    }
}
