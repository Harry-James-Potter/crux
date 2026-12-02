import CruxKit
import SwiftUI
import UIKit

/// A set, full screen: the ball in play, the table with the pods and you, the counts, Pause and Stop.
struct SessionView: View {
    @Environment(AppModel.self) private var model
    @State private var ending = false

    var body: some View {
        let m = model.shownLive
        let st = model.shownStatus
        VStack(spacing: 12) {
            topBar(m, st)
            header(m)
            TableView(scene: scene(m, st), label: tableLabel(m))
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .overlay(alignment: .topTrailing) {
                    // Following another device: what its camera sees.
                    if model.following, let picture = model.follower.picture {
                        RemotePictureView(picture: picture)
                            .frame(width: 88)
                            .padding(.top, 4)
                    }
                }
            if m.tracking { legend }
            counts(m)
            buttons(m)
            Text((m.isRunning || m.phase == .rest) && !st.ready.isEmpty ? "Tap any pod to pause." : " ")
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

    private func topBar(_ m: LiveSet, _ st: SetStatus) -> some View {
        HStack(spacing: 8) {
            Chip(text: st.pods, color: st.ready.isEmpty ? .secondary : Theme.good)
            if st.demo {
                Chip(text: "Demo", color: Theme.accent)
            } else if m.tracking {
                Chip(text: st.seesYou ? "Tracking" : "Not seen", color: st.seesYou ? Theme.good : .orange)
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
    private func header(_ m: LiveSet) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            switch m.phase {
            case let .countdown(left):
                Text("\(Int(left.rounded(.up)))").font(.largeTitle.bold()).monospacedDigit()
                Text(m.hiit ? "Get ready · \(Words.plural(m.roundsPlanned, "round")) of \(m.ballsPerRound) balls" : "Get ready")
                    .foregroundStyle(.secondary)
            case .running:
                if let b = m.ball {
                    if m.hiit { roundLine(m) }
                    Text(b.shot.place).font(.title.bold()).lineLimit(1).minimumScaleFactor(0.7)
                    subtitle(m, b)
                } else {
                    Text(" ").font(.title.bold())
                }
            case .rest:
                restHeader(m, paused: false)
            case .paused:
                if m.resting {
                    restHeader(m, paused: true)
                } else {
                    Text("Paused").font(.title.bold())
                    Text("Tap a pod or Resume.").foregroundStyle(.secondary)
                }
            case .finished:
                Text(m.measuring ? "Stance measured" : (m.hiit ? "HIIT done" : "Set done")).font(.title.bold())
                Text(summary(m)).foregroundStyle(.secondary)
            case .idle:
                Text(" ").font(.title.bold())
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    /// HIIT: the round, and the work left in it.
    private func roundLine(_ m: LiveSet) -> some View {
        Text("Round \(m.round) of \(m.roundsPlanned)" + (m.workLeft.map { " · \(Int($0.rounded(.up))) s left" } ?? ""))
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(Theme.accent)
            .monospacedDigit()
    }

    /// HIIT, between two rounds: the seconds left, and the round that comes next.
    @ViewBuilder
    private func restHeader(_ m: LiveSet, paused: Bool) -> some View {
        Text(paused ? "Rest · paused" : "Rest").font(.subheadline.weight(.semibold)).foregroundStyle(Theme.accent)
        Text(Words.clock(m.restLeft.rounded(.up))).font(.largeTitle.bold()).monospacedDigit()
        Text("Round \(m.round + 1) of \(m.roundsPlanned) next").foregroundStyle(.secondary)
    }

    @ViewBuilder
    private func subtitle(_ m: LiveSet, _ b: Ball) -> some View {
        if let j = b.judgement {
            if m.measuring {
                Text(b.shot.strokeName + " · noted").foregroundStyle(.secondary)
            } else {
                // The result, and how far from the hitting spot you stood.
                Text((j.good ? "Good" : j.misses.map(\.title).joined(separator: " · ")) + (j.distance.map { " · " + Words.centimetres($0) } ?? ""))
                    .foregroundStyle(j.good ? Theme.good : Theme.bad)
                    .fontWeight(.semibold)
            }
        } else {
            Text(b.shot.strokeName + (m.tracking ? " · " + move(m, b) : "")).foregroundStyle(.secondary)
        }
    }

    /// Which way to go, and how far.
    private func move(_ m: LiveSet, _ b: Ball) -> String {
        guard let p = m.position else { return "not seen" }
        let d = b.shot.ideal - p
        if d.length <= m.settings.tolerance { return "hold it" }
        let way = abs(d.x) >= abs(d.y) ? (d.x > 0 ? "Move right" : "Move left") : (d.y > 0 ? "Move back" : "Move in")
        return way + " · " + Words.centimetres(d.length)
    }

    private var legend: some View {
        HStack(spacing: 16) {
            legendItem("Ball", Theme.color(.target))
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
            Circle().fill(color).overlay(Circle().strokeBorder(Theme.youRing, lineWidth: 1)).frame(width: 10, height: 10)
            Text(text)
        }
    }

    private func counts(_ m: LiveSet) -> some View {
        VStack(spacing: 12) {
            HStack(alignment: .top) {
                count(m.tracking ? "\(m.stats.reps)" : "\(m.balls)", m.tracking ? "Reps" : "Balls")
                if m.tracking {
                    count(m.stats.goodRate.map { Words.percent($0) } ?? "–", "Good", color: Theme.good)
                }
                count(Words.clock(m.clock), "Time")
            }
            if m.hiit {
                Divider()
                HStack(spacing: 7) {
                    Text("Rounds").padding(.trailing, 4)
                    HStack(alignment: .bottom, spacing: 3) {
                        ForEach(0..<m.roundsPlanned, id: \.self) { i in
                            RoundBar(stats: i < m.rounds.count ? m.rounds[i] : nil,
                                     now: i == m.round - 1 && m.phase != .finished && !m.resting,
                                     tracked: m.tracking, perRound: m.ballsPerRound)
                        }
                    }
                    .frame(height: 22, alignment: .bottom)
                    Spacer(minLength: 0)
                    if m.tracking, let rate = m.rounds.last?.goodRate {
                        Text("This round " + Words.percent(rate))
                    }
                }
                .font(.footnote)
                .foregroundStyle(.secondary)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("Round \(m.round) of \(m.roundsPlanned)")
            } else if m.tracking {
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
    private func buttons(_ m: LiveSet) -> some View {
        switch m.phase {
        case .running, .rest:
            HStack(spacing: 10) {
                Button("Pause") { model.pauseSet() }.buttonStyle(ProminentButtonStyle())
                Button("Stop") { ending = true }.buttonStyle(GlassButtonStyle())
            }
        case .paused:
            HStack(spacing: 10) {
                Button("Resume") { model.resumeSet() }.buttonStyle(ProminentButtonStyle())
                Button("Stop") { ending = true }.buttonStyle(GlassButtonStyle())
            }
        case .countdown:
            Button("Stop") { model.endSet() }.buttonStyle(GlassButtonStyle())
        case .finished, .idle:
            if m.measuring {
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

    private func scene(_ m: LiveSet, _ st: SetStatus) -> TableScene {
        let ready = st.ready
        let all = Set(m.settings.layout.slots.map(\.id))
        return TableScene(layout: m.settings.layout, lights: m.lights, shot: m.isRunning ? m.ball?.shot : nil,
                          you: m.tracking ? m.position : nil, missing: ready.isEmpty ? [] : all.subtracting(ready))
    }

    private func tableLabel(_ m: LiveSet) -> String {
        if m.phase == .rest { return m.lights.values.contains(.cue) ? "Rest, every pod flashes white" : "Rest, the pods are off" }
        guard let b = m.ball, m.isRunning else { return "The table from above" }
        return "Ball from \(b.from?.name.lowercased() ?? "the middle") to \(b.target.name.lowercased()): \(b.shot.place.lowercased())"
    }

    private func summary(_ m: LiveSet) -> String {
        if m.measuring {
            let s = m.measured ?? model.settings.stances
            return "Forehand \(Words.centimetres(s.forehand.lateral)) beside, \(Words.centimetres(s.forehand.depth)) behind. "
                + "Backhand \(Words.centimetres(s.backhand.lateral)) beside, \(Words.centimetres(s.backhand.depth)) behind."
        }
        let rounds = m.hiit ? Words.plural(m.rounds.count, "round") + " · " : ""
        guard m.tracking, let rate = m.stats.goodRate else { return rounds + Words.plural(m.balls, "ball") + " in " + Words.clock(m.clock) }
        return rounds + "\(Words.percent(rate)) good of \(Words.plural(m.stats.reps, "ball"))"
    }
}

/// One HIIT round in the counts: its good rate as a bar (or how far it went, without judging); a round to come is a stub.
struct RoundBar: View {
    let stats: RoundStats?
    let now: Bool
    let tracked: Bool
    let perRound: Int

    var body: some View {
        RoundedRectangle(cornerRadius: 2, style: .continuous)
            .fill(stats == nil ? Color.secondary.opacity(0.25) : (now ? Theme.accent : Theme.good))
            .frame(width: 9, height: height)
    }

    private var height: CGFloat {
        guard let s = stats else { return 4 }
        if tracked, let rate = s.goodRate { return 22 * max(0.08, CGFloat(rate)) }
        return 22 * min(1, CGFloat(s.balls) / CGFloat(max(1, perRound)))
    }
}
