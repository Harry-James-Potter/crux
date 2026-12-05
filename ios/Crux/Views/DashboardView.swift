import Charts
import CruxKit
import SwiftUI

/// Progress: the last 7 days against the 7 before; then, over the period chosen, the score set by set, where the points
/// go, weak spots on the table and each stroke.
struct DashboardView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.horizontalSizeClass) private var sizeClass
    @State private var span: Span = .month
    /// Whose progress: nil for your sets, or a player of the games (their turns).
    @State private var player: String?

    enum Span: String, CaseIterable, Identifiable {
        case month, quarter, all

        var id: String { rawValue }

        var title: String {
            switch self {
            case .month: return "4 weeks"
            case .quarter: return "3 months"
            case .all: return "All"
            }
        }

        var words: String {
            switch self {
            case .month: return "the last 4 weeks"
            case .quarter: return "the last 3 months"
            case .all: return "any set"
            }
        }

        func start(_ now: Date) -> Date? {
            switch self {
            case .month: return now.addingTimeInterval(-28 * 86_400)
            case .quarter: return now.addingTimeInterval(-91 * 86_400)
            case .all: return nil
            }
        }
    }

    private var wide: Bool { sizeClass == .regular }

    /// Whose progress is shown, and the others to choose from.
    private func whose(_ players: [String]) -> some View {
        Menu {
            Picker("Whose progress", selection: $player) {
                Text("Your sets").tag(String?.none)
                ForEach(players, id: \.self) { name in
                    Text(name).tag(String?.some(name))
                }
            }
        } label: {
            HStack(spacing: 8) {
                Image(systemName: "person.2")
                Text(player ?? "Your sets").fontWeight(.semibold).lineLimit(1)
                Image(systemName: "chevron.down").font(.caption.weight(.semibold))
            }
            .font(.subheadline)
            .foregroundStyle(.primary)
            .padding(.horizontal, 14)
            .frame(minHeight: 38)
            .glassCapsule()
        }
        .accessibilityLabel("Whose progress: \(player ?? "your sets")")
        .accessibilityIdentifier("player")
    }

    var body: some View {
        Group {
            if model.sessions.isEmpty {
                ContentUnavailableView("No progress yet", systemImage: "chart.line.uptrend.xyaxis",
                                       description: Text("Play a set with the camera: each ball gets a score."))
            } else {
                let now = Date()
                let players = ProgressReport.players(in: model.sessions)
                let who = player.flatMap { players.contains($0) ? $0 : nil }
                let records = who.map { ProgressReport.turns(of: $0, in: model.sessions) } ?? model.sessions
                let report = ProgressReport(records: records, since: span.start(now), now: now)
                ScrollView {
                    content(report, players: players)
                        .padding(.horizontal, wide ? 24 : 16)
                        .padding(.vertical, 12)
                        .frame(maxWidth: 1100)
                        .frame(maxWidth: .infinity)
                }
            }
        }
        .background(Theme.floor.ignoresSafeArea())
        .navigationTitle("Progress")
    }

    private func content(_ r: ProgressReport, players: [String]) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            // Each player of the games has progress of their own: their turns, apart from your sets.
            if !players.isEmpty { whose(players) }
            WeekCard(report: r, large: true)
            // One choice of period, above everything it changes.
            Picker("Period", selection: $span) {
                ForEach(Span.allCases) { s in
                    Text(s.title).tag(s)
                }
            }
            .pickerStyle(.segmented)
            .padding(.top, 6)
            if r.sets.isEmpty {
                card {
                    Text(r.period.sets == 0 ? "No sets in \(span.words)." : "No set judged in \(span.words): mark the table so the camera judges each ball.")
                        .foregroundStyle(.secondary)
                }
            } else {
                card { ScoreChart(sets: r.sets, tall: wide) }
                LazyVGrid(columns: wide ? [GridItem(.flexible(), spacing: 14, alignment: .top), GridItem(.flexible(), spacing: 14, alignment: .top)]
                                        : [GridItem(.flexible(), alignment: .top)],
                          alignment: .leading, spacing: 14) {
                    if let b = r.breakdown {
                        card { points(b, r.period) }
                    }
                    if !r.strokes.isEmpty {
                        card { strokes(r.strokes) }
                    }
                }
                if !r.spreads.isEmpty {
                    card { spreads(r.spreads) }
                }
                ForEach(layouts(r), id: \.self) { layout in
                    card { spots(layout, r.targets.filter { TableLayout.of(slot: $0.id) == layout }) }
                }
            }
        }
    }

    private func card<C: View>(@ViewBuilder _ content: () -> C) -> some View {
        content()
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .floorCard()
    }

    // MARK: Cards

    private func points(_ b: BallScore, _ period: ProgressReport.Window) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            CardTitle("Where the points go", detail: "per ball")
            ForEach(BallScore.Part.allCases, id: \.self) { part in
                MeterRow(title: part.title, value: b[part], max: part.max, figure: "\(Words.points(b[part])) of \(Int(part.max))")
            }
            VStack(alignment: .leading, spacing: 4) {
                if let d = period.distance, let t = period.lockTime {
                    Text("On average \(Words.centimetres(d)) from the spot, there in \(Words.seconds(t)).")
                }
                Text(b.weakest.tip)
            }
            .font(.footnote)
            .foregroundStyle(.secondary)
        }
    }

    private func strokes(_ strokes: [ProgressReport.StrokeStat]) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            CardTitle("Strokes", detail: "points per ball")
            ForEach(strokes) { s in
                MeterRow(title: s.name, value: s.points, max: 100, figure: Words.points(s.points), detail: Words.plural(s.balls, "ball"))
            }
        }
    }

    /// Where you stood against the hitting spot, stroke by stroke: each ball, and on average.
    private func spreads(_ spreads: [ProgressReport.Spread]) -> some View {
        let t = model.settings.tolerance
        let rings = [t / 2, t, 2 * t].map { "\(Int($0.rounded()))" }.joined(separator: ", ") + " and \(Int((4 * t).rounded())) cm"
        return VStack(alignment: .leading, spacing: 12) {
            CardTitle("Where you stood", detail: "at each ball")
            HStack(spacing: 16) {
                HStack(spacing: 6) {
                    Circle().fill(Theme.accent.opacity(0.45)).frame(width: 8, height: 8)
                    Text("Each ball")
                }
                HStack(spacing: 6) {
                    Circle().fill(Color.white).overlay(Circle().strokeBorder(Theme.youRing, lineWidth: 1.5)).frame(width: 10, height: 10)
                    Text("On average")
                }
            }
            .font(.footnote)
            .foregroundStyle(.secondary)
            .accessibilityHidden(true)
            HStack(alignment: .top, spacing: wide ? 24 : 10) {
                ForEach(spreads) { s in
                    VStack(spacing: 6) {
                        Text(s.stroke).font(.subheadline.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.7)
                        StanceTarget(offset: s.mean, tolerance: t, marks: s.offsets.map { TargetMark(offset: $0, good: nil) },
                                     fades: false, showsTable: false,
                                     label: "\(s.stroke), \(Words.plural(s.balls, "ball")): on average \(Words.offset(s.mean)) from the hitting spot")
                            .aspectRatio(1, contentMode: .fit)
                            .frame(maxWidth: 280)
                        Text(Words.offset(s.mean)).font(.footnote).foregroundStyle(.secondary).multilineTextAlignment(.center)
                    }
                    .frame(maxWidth: .infinity)
                }
            }
            Text("Seen from above, the table at the top. Rings at \(rings) from the spot.")
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
    }

    private func spots(_ layout: TableLayout, _ targets: [ProgressReport.TargetStat]) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            CardTitle("Weak spots", detail: layout.title)
            if wide {
                HStack(alignment: .top, spacing: 24) {
                    heat(layout, targets)
                        .frame(maxWidth: 520)
                    VStack(alignment: .leading, spacing: 14) {
                        heatScale
                        weakest(targets, count: 6)
                    }
                    .frame(maxWidth: .infinity)
                }
            } else {
                heat(layout, targets)
                heatScale
                weakest(targets, count: 3)
            }
        }
    }

    private func heat(_ layout: TableLayout, _ targets: [ProgressReport.TargetStat]) -> some View {
        TableView(scene: TableScene(layout: layout, camera: false, halfOnly: true,
                                    heat: Dictionary(targets.map { ($0.id, $0.points) }, uniquingKeysWith: { a, _ in a })),
                  label: "Points per ball on each spot, weakest first: "
                      + targets.map { "\($0.place), \(Words.points($0.points))" }.joined(separator: "; "))
            .aspectRatio(192.5 / 160, contentMode: .fit)
            .frame(maxWidth: .infinity)
            .background(Theme.floor, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }

    private var heatScale: some View {
        HStack(spacing: 8) {
            Text("0")
            Capsule()
                .fill(LinearGradient(gradient: Theme.heatScale, startPoint: .leading, endPoint: .trailing))
                .frame(height: 6)
            Text("100 points per ball")
        }
        .font(.caption)
        .foregroundStyle(.secondary)
        .accessibilityHidden(true)
    }

    private func weakest(_ targets: [ProgressReport.TargetStat], count: Int) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            ForEach(targets.prefix(count)) { t in
                MeterRow(title: t.place, value: t.points, max: 100, figure: Words.points(t.points), detail: Words.plural(t.balls, "ball"))
            }
        }
    }

    /// The layouts with balls in the period, most first: one drawing each.
    private func layouts(_ r: ProgressReport) -> [TableLayout] {
        var balls: [TableLayout: Int] = [:]
        for t in r.targets {
            if let l = TableLayout.of(slot: t.id) { balls[l, default: 0] += t.balls }
        }
        return balls.sorted { ($0.value, $0.key.rawValue) > ($1.value, $1.key.rawValue) }.map(\.key)
    }
}

extension BallScore.Part {
    /// What to work on when this part loses the most.
    var tip: String {
        switch self {
        case .position: return "Most points go on position: stand on the hitting spot."
        case .speed: return "Most points go on speed: get to the spot sooner."
        case .balance: return "Most points go on balance: be still as you swing."
        }
    }
}

/// The last 7 days: the score (against the 7 days before), sets, balls, the good rate, days in a row. On Progress, and
/// beside the drill on an iPad.
struct WeekCard: View {
    let report: ProgressReport
    var large = false
    @ScaledMetric(relativeTo: .largeTitle) private var heroSize: CGFloat = 56

    var body: some View {
        let w = report.thisWeek
        VStack(alignment: .leading, spacing: 12) {
            CardTitle("Last 7 days", detail: w.minutes > 0 ? "\(Int(w.minutes.rounded())) min" : nil)
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Text(w.score.map(Words.points) ?? "–")
                    .font(large ? Font.system(size: heroSize, weight: .semibold) : Font.largeTitle.weight(.semibold))
                VStack(alignment: .leading, spacing: 2) {
                    Text("Score").font(.subheadline).foregroundStyle(.secondary)
                    ScoreChange(now: w.score, before: report.lastWeek.score, sets: w.sets)
                }
            }
            .accessibilityElement(children: .combine)
            HStack(alignment: .top) {
                stat("\(w.sets)", w.sets == 1 ? "Set" : "Sets")
                stat("\(w.balls)", "Balls")
                stat(w.goodRate.map { Words.percent($0) } ?? "–", "Good")
                stat("\(report.streak)", report.streak == 1 ? "Day in a row" : "Days in a row")
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .floorCard()
    }

    private func stat(_ value: String, _ title: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(value).font(.title2.weight(.semibold))
            Text(title).font(.footnote).foregroundStyle(.secondary).lineLimit(2)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}

/// The score against the week before: an arrow and a few words.
struct ScoreChange: View {
    let now: Double?
    let before: Double?
    let sets: Int

    var body: some View {
        Group {
            if let now, let before {
                let d = Int(now.rounded()) - Int(before.rounded())
                HStack(spacing: 4) {
                    Image(systemName: d > 0 ? "arrow.up.right" : d < 0 ? "arrow.down.right" : "arrow.right")
                        .foregroundStyle(d > 0 ? Theme.good : d < 0 ? Theme.bad : Color.secondary)
                        .fontWeight(.semibold)
                    Text(d > 0 ? "Up \(d) on the week before" : d < 0 ? "Down \(-d) on the week before" : "Same as the week before")
                }
            } else if now != nil {
                Text("Nothing the week before")
            } else {
                Text(sets == 0 ? "No sets yet" : "No set judged")
            }
        }
        .font(.subheadline)
        .foregroundStyle(.secondary)
    }
}

/// Each set's score over time, and the average of the last five through them: the trend. Touch to read a set.
struct ScoreChart: View {
    let sets: [ProgressReport.SetPoint]
    var tall = false
    @State private var selected: Date?

    private struct Point: Identifiable {
        let id: UUID
        let date: Date
        let score: Double
        let average: Double
        let goodRate: Double?
    }

    var body: some View {
        let points = makePoints()
        let chosen = pick(points)
        VStack(alignment: .leading, spacing: 10) {
            CardTitle("Score per set", detail: chosen.map(readout) ?? Words.plural(points.count, "set"))
            if points.isEmpty {
                Text("No scores in this period.").foregroundStyle(.secondary)
            } else {
                HStack(spacing: 16) {
                    HStack(spacing: 6) {
                        Circle().fill(Theme.accent.opacity(0.45)).frame(width: 8, height: 8)
                        Text("Each set")
                    }
                    HStack(spacing: 6) {
                        Capsule().fill(Theme.accent).frame(width: 16, height: 2)
                        Text("Average of the last 5")
                    }
                }
                .font(.footnote)
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)
                chart(points, chosen)
                    .frame(height: tall ? 300 : 220)
            }
        }
    }

    private func chart(_ points: [Point], _ chosen: Point?) -> some View {
        // From a little under the lowest score to 100, on round steps: a line needn't start at zero.
        let raw = max(0, (points.map(\.score).min() ?? 0) - 5)
        let step: Double = 100 - raw <= 40 ? 10 : (100 - raw <= 80 ? 20 : 25)
        let lower = (raw / step).rounded(.down) * step
        let ticks = Array(stride(from: lower, through: 100, by: step))
        return Chart {
            ForEach(points) { p in
                LineMark(x: .value("Date", p.date), y: .value("Score", p.average), series: .value("Line", "Average"))
                    .interpolationMethod(.monotone)
                    .lineStyle(StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
                    .foregroundStyle(Theme.accent)
                    .accessibilityHidden(true)
            }
            ForEach(points) { p in
                // A ring of the card's colour keeps each set clear of the line.
                PointMark(x: .value("Date", p.date), y: .value("Score", p.score))
                    .symbolSize(120)
                    .foregroundStyle(Theme.card)
                    .accessibilityHidden(true)
                PointMark(x: .value("Date", p.date), y: .value("Score", p.score))
                    .symbolSize(50)
                    .foregroundStyle(Theme.accent.opacity(0.45))
                    .accessibilityLabel(p.date.formatted(.dateTime.weekday(.wide).day().month()))
                    .accessibilityValue("Score \(Words.points(p.score)), average \(Words.points(p.average))")
            }
            if let c = chosen {
                RuleMark(x: .value("Date", c.date))
                    .foregroundStyle(Color.secondary.opacity(0.5))
                    .lineStyle(StrokeStyle(lineWidth: 1))
                    .accessibilityHidden(true)
                PointMark(x: .value("Date", c.date), y: .value("Score", c.score))
                    .symbolSize(80)
                    .foregroundStyle(Theme.accent)
                    .accessibilityHidden(true)
            } else if let last = points.last {
                // The latest set, labelled.
                PointMark(x: .value("Date", last.date), y: .value("Score", last.score))
                    .symbolSize(80)
                    .foregroundStyle(Theme.accent)
                    .annotation(position: .top, spacing: 4) {
                        Text(Words.points(last.score)).font(.caption.weight(.semibold)).foregroundStyle(.primary)
                    }
                    .accessibilityHidden(true)
            }
        }
        .chartYScale(domain: lower ... 100)
        .chartYAxis {
            AxisMarks(position: .leading, values: ticks) { _ in
                AxisGridLine(stroke: StrokeStyle(lineWidth: 1))
                    .foregroundStyle(Theme.hairline)
                AxisValueLabel()
            }
        }
        .chartXAxis {
            AxisMarks(values: .automatic(desiredCount: 4)) { _ in
                AxisValueLabel(format: .dateTime.day().month(.abbreviated))
            }
        }
        .chartXSelection(value: $selected)
    }

    private func makePoints() -> [Point] {
        let scored = sets.filter { $0.score != nil }
        let trend = ProgressReport.trend(scored.map(\.score))
        return zip(scored, trend).map { s, t in
            Point(id: s.id, date: s.date, score: s.score ?? 0, average: t ?? s.score ?? 0, goodRate: s.goodRate)
        }
    }

    /// The set nearest the finger.
    private func pick(_ points: [Point]) -> Point? {
        guard let s = selected else { return nil }
        return points.min { abs($0.date.timeIntervalSince(s)) < abs($1.date.timeIntervalSince(s)) }
    }

    private func readout(_ p: Point) -> String {
        "\(Words.points(p.score)) · " + p.date.formatted(.dateTime.weekday(.abbreviated).day().month())
            + (p.goodRate.map { " · " + Words.percent($0) + " good" } ?? "")
    }
}
