import Charts
import DriftKit
import SwiftUI

struct StatsView: View {
    @Bindable var model: AppModel
    @State private var count = 7
    @State private var picked: String?
    @State private var cell: (weekday: Int, hour: Int)?

    var body: some View {
        let today = Day(containing: .now)
        let report = model.report(today.trailing(count))
        let before = model.report(today.adding(-count).trailing(count))
        ScrollViewReader { reader in
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    HStack {
                        Text("Stats").font(.big(32, .bold))
                        Spacer()
                        Picker("Range", selection: $count) {
                            Text("7 days").tag(7)
                            Text("30 days").tag(30)
                        }
                        .pickerStyle(.segmented).frame(width: 170)
                    }
                    .padding(.top, 8)
                    if report.isEmpty {
                        Text("\(model.auditDay < 1 ? "Your numbers start with day 1. Trial answers only show in Day." : "Your numbers show up here once your first answer is sorted.")").font(.drift(17)).foregroundStyle(Color.soft).card()
                    } else {
                        claimed(report).id("claimed")
                        IsleCard(isle: model.isle).id("island")
                        screen(model.screen(today.trailing(count))).id("screen")
                        if model.sevenDays != nil {
                            Button { model.reveal() } label: { Label("Replay your seven days", systemImage: "sparkles") }.buttonStyle(MainKey())
                        }
                        split(report).id("split")
                        hours(report).id("hours")
                        focus(report, before).id("focus")
                        drift(report, before).id("drift")
                        if !report.projects.isEmpty { projects(report).id("projects") }
                        rhythm(report).id("rhythm")
                    }
                }
                .padding(.horizontal, 16).padding(.bottom, 24)
            }
            .refreshable { await model.syncAndWait() }
            #if DEBUG
            .task {
                guard let to = ProcessInfo.processInfo.environment["DRIFT_SCROLL"] else { return }
                try? await Task.sleep(for: .milliseconds(600))
                reader.scrollTo(to, anchor: .top)
            }
            #endif
        }
        .background { Color.ground.ignoresSafeArea() }
        .onChange(of: count) { picked = nil; cell = nil }
        .task(id: "\(count)\(model.tab == .stats)") {
            guard model.tab == .stats, report.accounted >= 60 else { return }
            await model.fetchReview(ReviewScope(day: today.key, count: count))
        }
    }

    private func heading(_ words: String) -> some View { Text(words).font(.drift(19, .semibold, relativeTo: .headline)).accessibilityAddTraits(.isHeader) }

    // MARK: Claimed against real

    private func claimed(_ report: Report) -> some View {
        let chosen = report.days.first { $0.id == picked }
        return VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 6) {
                Text(chosen.map { $0.day.start.formatted(.dateTime.weekday(.wide).month(.abbreviated).day()) } ?? "You said \(model.profile.claim.asHours) a day. It’s really")
                    .font(.drift(16)).foregroundStyle(Color.soft)
                Text((chosen?.work ?? report.averageWork).asDuration).font(.big(52)).monospacedDigit().contentTransition(.numericText())
                Text(chosen.map { "\($0.focus.asDuration) of it focused, \($0.drift.asDuration) drifted" } ?? verdict(report))
                    .font(.drift(16)).foregroundStyle(Color.key)
            }
            Chart {
                ForEach(report.days) { day in
                    BarMark(x: .value("Day", day.id), y: .value("Hours", day.work / 60), width: .ratio(count == 7 ? 0.44 : 0.62))
                        .foregroundStyle(Kind.work.color.opacity(picked == nil || picked == day.id ? 1 : 0.4))
                        .clipShape(.rect(topLeadingRadius: 4, topTrailingRadius: 4))
                        .accessibilityLabel(day.day.start.formatted(.dateTime.weekday(.wide).day()))
                        .accessibilityValue(day.work.asDuration)
                }
                RuleMark(y: .value("Claimed", model.profile.claim))
                    .foregroundStyle(Color.soft).lineStyle(StrokeStyle(lineWidth: 1.5, dash: [6, 4]))
                    .annotation(position: .top, alignment: .trailing, spacing: 3) {
                        Text("Claimed \(model.profile.claim.asHours)").font(.drift(12, relativeTo: .caption1)).foregroundStyle(Color.soft)
                    }
            }
            .chartXSelection(value: $picked)
            .chartYScale(domain: 0...max(model.profile.claim + 1.5, (report.days.map(\.work).max() ?? 0) / 60 + 1))
            .modifier(DayAxes(days: report.days.map(\.day)))
            .frame(height: 190)
            if let review = model.reviews[ReviewScope(day: Day(containing: .now).key, count: count).name] {
                Divider().overlay(Color.ink.opacity(0.06))
                Text(review.text).font(.drift(17)).lineSpacing(3).fixedSize(horizontal: false, vertical: true)
            }
        }
        .card()
    }

    private func verdict(_ report: Report) -> String {
        if report.countedDays.count == 1, report.countedDays[0].running { return "so far today" }
        guard let inflation = report.inflation else { return "No work logged yet" }
        if inflation < -0.05 { return "\(abs(report.gap).asDuration) a day more than you gave yourself" }
        if inflation < 0.05 { return "You called it" }
        return "\(report.gap.asDuration) a day that didn’t happen"
    }

    // MARK: What the phone saw

    @ViewBuilder private func screen(_ seen: ScreenReport) -> some View {
        if !seen.apps.isEmpty {
            let most = seen.apps[0].minutes
            VStack(alignment: .leading, spacing: 16) {
                heading("What your phone saw")
                VStack(alignment: .leading, spacing: 4) {
                    Text(seen.unsaid.asDuration).font(.big(36)).monospacedDigit()
                    Text(seen.unsaid < 1 ? "of scrolling you didn’t mention. Honest." : "of scrolling you didn’t mention, inside time you called work or life.")
                        .font(.drift(16)).foregroundStyle(Color.soft).fixedSize(horizontal: false, vertical: true)
                }
                Tiles(items: [
                    ("Phone a day", seen.average.asDuration, nil), ("Scrolling a day", seen.scrolling.asDuration, nil),
                    ("Pickups a day", "\(Int(seen.pickups.rounded()))", nil),
                    ("Honesty", seen.honesty?.formatted(.percent.precision(.fractionLength(0))) ?? "–", nil),
                    ("Longest scroll", seen.longestScroll?.minutes.asDuration ?? "–", nil), ("After hours, a day", seen.late.asDuration, nil)
                ])
                Divider().overlay(Color.ink.opacity(0.06))
                ForEach(seen.apps.prefix(8)) { Meter(name: $0.name, symbol: nil, minutes: $0.minutes, share: $0.minutes / most, color: $0.isFeed ? Kind.drift.color : Kind.life.color) }
                if let first = seen.macApps.first {
                    Text("On your Mac").font(.drift(16, .semibold)).padding(.top, 4)
                    ForEach(seen.macApps.prefix(5)) { Meter(name: $0.name, symbol: nil, minutes: $0.minutes, share: $0.minutes / first.minutes, color: Kind.work.color) }
                }
            }
            .card()
        }
    }

    // MARK: Where it went

    private func split(_ report: Report) -> some View {
        let most = report.categories.values.max() ?? 1
        return VStack(alignment: .leading, spacing: 16) {
            heading("Where it went")
            Chart(report.days) { day in
                ForEach(Kind.allCases) { kind in
                    BarMark(x: .value("Day", day.id), y: .value("Hours", (day.minutes[kind] ?? 0) / 60), width: .ratio(count == 7 ? 0.44 : 0.62))
                        .foregroundStyle(by: .value("Kind", kind.label))
                        .clipShape(StackGap())
                        .accessibilityLabel("\(day.day.start.formatted(.dateTime.weekday(.wide).day())), \(kind.label)")
                        .accessibilityValue((day.minutes[kind] ?? 0).asDuration)
                }
            }
            .chartForegroundStyleScale(domain: Kind.allCases.map(\.label), range: Kind.allCases.map(\.color))
            .chartLegend(.hidden)
            .modifier(DayAxes(days: report.days.map(\.day)))
            .frame(height: 170)
            KindLegend(minutes: Dictionary(uniqueKeysWithValues: Kind.allCases.map { ($0, report.total($0)) }))
            Divider().overlay(Color.ink.opacity(0.06))
            ForEach(report.categories.sorted { $0.value > $1.value }, id: \.key) { category, minutes in
                Meter(name: category.label, symbol: category.symbol, minutes: minutes, share: minutes / most, color: category.kind.color)
            }
        }
        .card()
    }

    // MARK: When

    private func hours(_ report: Report) -> some View {
        let first = min(model.profile.wake / 60, (0..<24).first { hour in hour >= Day.rollover && report.workGrid.contains { $0[hour] > 0 } } ?? 24)
        let last = max((model.profile.sleep + 59) / 60, ((0..<24).last { hour in report.workGrid.contains { $0[hour] > 0 } } ?? 0) + 1)
        let start = Calendar.current.firstWeekday - 1
        let weekdays = (0..<7).map { ($0 + start) % 7 }
        let symbols = Calendar.current.shortWeekdaySymbols
        return VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 4) {
                heading("When you actually work")
                Text(cell.map { "\(symbols[$0.weekday]) \(hourName($0.hour)): \(report.workGrid[$0.weekday][$0.hour].asDuration) work, \(report.driftGrid[$0.weekday][$0.hour].asDuration) drift" }
                     ?? "Minutes of work in each hour. Tap one.")
                    .font(.drift(15)).foregroundStyle(Color.soft).contentTransition(.opacity)
            }
            Grid(horizontalSpacing: 3, verticalSpacing: 3) {
                GridRow {
                    Color.clear.frame(width: 44, height: 1)
                    ForEach(weekdays, id: \.self) { Text(symbols[$0]).font(.drift(12, relativeTo: .caption1)).foregroundStyle(Color.soft).lineLimit(1).minimumScaleFactor(0.7) }
                }
                ForEach(first..<max(last, first + 1), id: \.self) { hour in
                    GridRow {
                        Text((hour - first) % 2 == 0 ? hourName(hour) : " ").font(.drift(12, relativeTo: .caption1)).foregroundStyle(Color.soft)
                            .lineLimit(1).minimumScaleFactor(0.7).frame(width: 44, alignment: .trailing)
                        ForEach(weekdays, id: \.self) { weekday in
                            let minutes = report.workGrid[weekday][hour]
                            RoundedRectangle(cornerRadius: 4).fill(Color.ink.opacity(0.06))
                                .overlay { RoundedRectangle(cornerRadius: 4).fill(Color(hex: 0x0E9C97).opacity(minutes > 0 ? 0.18 + 0.82 * min(1, minutes / 60) : 0)) }
                                .overlay { if cell?.weekday == weekday, cell?.hour == hour { RoundedRectangle(cornerRadius: 4).strokeBorder(Color.ink, lineWidth: 1.5) } }
                                .frame(height: 18)
                                .contentShape(.rect)
                                .onTapGesture { withAnimation(.snappy) { cell = (weekday, hour) } }
                                .accessibilityLabel("\(symbols[weekday]) \(hourName(hour))").accessibilityValue(minutes.asDuration)
                        }
                    }
                }
            }
            HStack(spacing: 6) {
                Text("None")
                ForEach([0.0, 0.18, 0.45, 0.72, 1.0], id: \.self) { step in
                    RoundedRectangle(cornerRadius: 3).fill(step == 0 ? Color.ink.opacity(0.06) : Color(hex: 0x0E9C97).opacity(step)).frame(width: 18, height: 10)
                }
                Text("Full hour")
            }
            .font(.drift(12, relativeTo: .caption1)).foregroundStyle(Color.soft)
            Tiles(items: [("Best hour", report.bestHour.map(hourName) ?? "–", nil), ("Most drift", report.driftHour.map(hourName) ?? "–", nil)])
        }
        .card()
    }

    // MARK: Focus

    private func focus(_ report: Report, _ before: Report) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            heading("Focus")
            if let block = report.longestBlock {
                VStack(alignment: .leading, spacing: 4) {
                    Text(block.minutes.asDuration).font(.big(36)).monospacedDigit()
                    Text("longest stretch, on \(block.title), \(block.start.formatted(.dateTime.weekday(.wide))) at \(block.start.clock)")
                        .font(.drift(16)).foregroundStyle(Color.soft).fixedSize(horizontal: false, vertical: true)
                }
            }
            Tiles(items: [
                ("Focused a day", report.averageFocus.asDuration, change(report.averageFocus, before.averageFocus, before, better: .up)),
                ("Average stretch", report.averageBlock.asDuration, change(report.averageBlock, before.averageBlock, before, better: .up)),
                ("Stretches over an hour", "\(report.longBlocks)", nil),
                ("Switches an hour", report.switchesPerHour.formatted(.number.precision(.fractionLength(1))), nil),
                ("Felt locked in", report.lockedIn?.formatted(.percent.precision(.fractionLength(0))) ?? "–", nil),
                ("Went to plan", report.onPlan?.formatted(.percent.precision(.fractionLength(0))) ?? "–", nil),
                ("Pulse", report.pulse.map(String.init) ?? "–", report.pulse.flatMap { now in before.pulse.map { Change(words: "\(abs(now - $0)) vs before", rising: now >= $0, good: now >= $0) } }),
                ("Best day", report.bestDay.map { $0.day.start.formatted(.dateTime.weekday(.wide)) } ?? "–", nil)
            ])
        }
        .card()
    }

    // MARK: Drift

    private func drift(_ report: Report, _ before: Report) -> some View {
        let most = report.sinks.first?.minutes ?? 1
        return VStack(alignment: .leading, spacing: 16) {
            heading("What got away")
            VStack(alignment: .leading, spacing: 4) {
                Text(report.averageDrift.asDuration).font(.big(36)).monospacedDigit()
                Text("drifting a day. Kept up for a year, that’s \(Int(report.driftDaysPerYear.rounded())) full days.")
                    .font(.drift(16)).foregroundStyle(Color.soft).fixedSize(horizontal: false, vertical: true)
                if let change = change(report.averageDrift, before.averageDrift, before, better: .down) { ChangeLine(change: change) }
            }
            ForEach(report.sinks.prefix(6)) { Meter(name: $0.name, symbol: nil, minutes: $0.minutes, share: $0.minutes / most, color: Kind.drift.color) }
        }
        .card()
    }

    private func projects(_ report: Report) -> some View {
        let most = report.projects.first?.minutes ?? 1
        return VStack(alignment: .leading, spacing: 16) {
            heading("Projects")
            ForEach(report.projects.prefix(8)) { Meter(name: $0.name, symbol: nil, minutes: $0.minutes, share: $0.minutes / most, color: $0.kind.color) }
        }
        .card()
    }

    private func rhythm(_ report: Report) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            heading("Rhythm")
            Tiles(items: [
                ("Work starts", report.usualStart.map(clock) ?? "–", nil),
                ("Work ends", report.usualFinish.map(clock) ?? "–", nil),
                ("Check-ins answered", report.expected > 0 ? "\(report.answered) of \(report.expected)" : "–", nil),
                ("Day accounted for", report.coverage.formatted(.percent.precision(.fractionLength(0))), nil),
                ("Times you talked", "\(report.checkIns)", nil),
                ("Words spoken", report.words.formatted(), nil)
            ])
        }
        .card()
    }

    private enum Better { case up, down }

    private func change(_ now: Double, _ then: Double, _ before: Report, better: Better) -> Change? {
        guard !before.isEmpty, abs(now - then) >= 1 else { return nil }
        return Change(words: "\(abs(now - then).asDuration) vs the \(count) days before", rising: now > then, good: (now > then) == (better == .up))
    }
}

/// What the island has, and what the rest would take.
private struct IsleCard: View {
    let isle: Isle

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Your island").font(.drift(19, .semibold, relativeTo: .headline)).accessibilityAddTraits(.isHeader)
                Text("Your days build it. Every hour you drift today washes up a bottle.").font(.drift(15)).foregroundStyle(Color.soft)
            }
            ForEach(isle.goals) { goal in
                HStack(spacing: 14) {
                    Image(goal.thing.rawValue).resizable().scaledToFit().frame(width: 44, height: 44)
                        .saturation(goal.isMet ? 1 : 0).opacity(goal.isMet ? 1 : 0.35)
                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Text(goal.thing.name).font(.drift(16, .medium))
                            Spacer()
                            if goal.isMet { Image(systemName: "checkmark").font(.system(size: 13, weight: .bold)).foregroundStyle(Color.key) }
                        }
                        if !goal.isMet {
                            Text(goal.task).font(.drift(14, relativeTo: .footnote)).foregroundStyle(Color.soft)
                            Capsule().fill(Color.ink.opacity(0.08)).frame(height: 5)
                                .overlay(alignment: .leading) { GeometryReader { Capsule().fill(Color.key).frame(width: $0.size.width * goal.share) } }
                        }
                    }
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(goal.thing.name).accessibilityValue(goal.isMet ? "On your island" : "\(goal.task), \(Int(goal.share * 100)) percent")
            }
        }
        .card()
    }
}

struct Change { let words: String, rising: Bool, good: Bool }

private struct ChangeLine: View {
    let change: Change
    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 4) {
            Image(systemName: change.rising ? "arrow.up" : "arrow.down").font(.system(size: 11, weight: .bold))
                .foregroundStyle(change.good ? Kind.work.color : Kind.drift.color)
            Text(change.words)
        }
        .font(.drift(13, relativeTo: .footnote)).foregroundStyle(Color.soft)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(change.rising ? "Up" : "Down") \(change.words), \(change.good ? "better" : "worse")")
    }
}

/// Leaves two points of the card showing above each piece of a stack.
private struct StackGap: Shape {
    func path(in rect: CGRect) -> Path {
        Path(CGRect(x: rect.minX, y: rect.minY + min(2, rect.height / 2), width: rect.width, height: max(0, rect.height - 2)))
    }
}

private struct Tiles: View {
    let items: [(String, String, Change?)]
    @Environment(\.dynamicTypeSize) private var size

    var body: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 16, alignment: .topLeading), count: size.isAccessibilitySize ? 1 : 2), alignment: .leading, spacing: 18) {
            ForEach(items, id: \.0) { name, value, change in
                VStack(alignment: .leading, spacing: 3) {
                    Text(name).font(.drift(14, relativeTo: .footnote)).foregroundStyle(Color.soft)
                    Text(value).font(.drift(23, .semibold, relativeTo: .title2)).lineLimit(1).minimumScaleFactor(0.7)
                    if let change { ChangeLine(change: change) }
                }
                .accessibilityElement(children: .combine)
            }
        }
    }
}

private struct Meter: View {
    let name: String
    let symbol: String?
    let minutes: Double
    let share: Double
    let color: Color

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack(alignment: .firstTextBaseline, spacing: 9) {
                if let symbol { Image(systemName: symbol).font(.system(size: 14)).foregroundStyle(Color.soft).frame(width: 20) }
                Text(name).font(.drift(16)).lineLimit(1)
                Spacer(minLength: 8)
                Text(minutes.asDuration).font(.drift(16)).monospacedDigit().foregroundStyle(Color.soft)
            }
            GeometryReader { proxy in
                UnevenRoundedRectangle(bottomTrailingRadius: 4, topTrailingRadius: 4).fill(color).frame(width: max(3, proxy.size.width * share))
            }
            .frame(height: 6)
        }
        .accessibilityElement(children: .combine)
    }
}

private struct DayAxes: ViewModifier {
    let days: [Day]
    func body(content: Content) -> some View {
        content
            .chartXAxis {
                AxisMarks(values: days.count <= 7 ? days.map(\.key) : stride(from: days.count - 1, through: 0, by: -7).map { days[$0].key }) { value in
                    AxisValueLabel(centered: days.count <= 7) {
                        if let key = value.as(String.self), let day = Day(key: key) {
                            Text(day.start.formatted(days.count <= 7 ? .dateTime.weekday(.abbreviated) : .dateTime.month(.abbreviated).day())).foregroundStyle(Color.soft)
                        }
                    }
                }
            }
            .chartYAxis {
                AxisMarks(position: .leading, values: .automatic(desiredCount: 4)) { value in
                    AxisGridLine(stroke: StrokeStyle(lineWidth: 1)).foregroundStyle(Color.ink.opacity(0.08))
                    AxisValueLabel { if let hours = value.as(Double.self) { Text(hours.asHours).foregroundStyle(Color.soft) } }
                }
            }
    }
}
