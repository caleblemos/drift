import Charts
import DriftKit
import SwiftUI

/// What the phone and the Mac recorded, one day at a time, over a chart of the days around it.
struct ScreenCard: View {
    let model: AppModel
    let count: Int
    @State private var picked = Day(containing: .now)
    @State private var every = false

    var body: some View {
        let days = Day(containing: .now).trailing(count)
        let all = model.screen(days), seen = model.screen([picked])
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Screen Time").font(.drift(19, .semibold, relativeTo: .headline)).accessibilityAddTraits(.isHeader)
                Text(seen.average.asDuration).font(.big(44)).monospacedDigit().contentTransition(.numericText()).padding(.top, 4)
                Text(caption(seen)).font(.drift(16)).foregroundStyle(Color.soft).fixedSize(horizontal: false, vertical: true)
                if let change = change(seen, all) { ChangeLine(change: change) }
            }
            week(all)
            HStack(spacing: 16) {
                key("Scrolling", Kind.drift.color)
                key("Everything else", Kind.life.color)
            }
            if !seen.isEmpty {
                Divider().overlay(Color.ink.opacity(0.06))
                hours(seen)
                Tiles(items: [
                    ("Scrolling", seen.scrolling.asDuration, nil), ("Not mentioned", seen.unsaid.asDuration, nil),
                    ("Pickups", "\(Int(seen.pickups.rounded()))", nil), ("Longest scroll", seen.longestScroll?.minutes.asDuration ?? "–", nil),
                    ("After hours", seen.late.asDuration, nil), ("Honesty, \(count) days", all.honesty?.formatted(.percent.precision(.fractionLength(0))) ?? "–", nil)
                ])
                apps(seen)
            }
        }
        .card()
        .onChange(of: count) { picked = Day(containing: .now) }
    }

    private var isToday: Bool { picked == Day(containing: .now) }

    private func caption(_ seen: ScreenReport) -> String {
        guard isToday else { return "on your phone on \(picked.start.formatted(.dateTime.weekday(.wide).month(.abbreviated).day()))" }
        // It arrives through iCloud, so today is never quite up to date.
        return seen.latest.map { "on your phone today, up to \($0.clock)" } ?? "on your phone today. It can take a while to arrive."
    }

    private func change(_ seen: ScreenReport, _ all: ScreenReport) -> Change? {
        let others = all.bars.filter { $0.day != picked && $0.day != Day(containing: .now) && $0.total > 0 }
        guard !isToday, seen.average > 0, others.count >= 2 else { return nil }
        let usual = others.reduce(0) { $0 + $1.total } / Double(others.count)
        guard abs(seen.average - usual) >= 1 else { return nil }
        return Change(words: "\(abs(seen.average - usual).asDuration) vs your other days", rising: seen.average > usual, good: seen.average < usual)
    }

    private func week(_ all: ScreenReport) -> some View {
        Chart(all.bars) { bar in
            ForEach([(name: "Scrolling", minutes: bar.scrolling, color: Kind.drift.color), (name: "Everything else", minutes: bar.other, color: Kind.life.color)], id: \.name) { part in
                BarMark(x: .value("Day", bar.id), y: .value("Hours", part.minutes / 60), width: .ratio(count == 7 ? 0.44 : 0.62))
                    .foregroundStyle(part.color.opacity(bar.day == picked ? 1 : 0.4))
                    .clipShape(StackGap())
                    .accessibilityLabel("\(bar.day.start.formatted(.dateTime.weekday(.wide).day())), \(part.name)")
                    .accessibilityValue(part.minutes.asDuration)
            }
        }
        .chartLegend(.hidden)
        .modifier(DayAxes(days: all.bars.map(\.day)))
        .chartOverlay { chart in
            GeometryReader { proxy in
                Rectangle().fill(.clear).contentShape(.rect).onTapGesture { place in
                    guard let plot = chart.plotFrame, let key = chart.value(atX: place.x - proxy[plot].minX, as: String.self), let day = Day(key: key) else { return }
                    withAnimation(.snappy) { picked = day }
                }
            }
        }
        .frame(height: 170)
        .sensoryFeedback(.selection, trigger: picked)
    }

    private func key(_ name: String, _ color: Color) -> some View {
        HStack(spacing: 6) {
            Circle().fill(color).frame(width: 9, height: 9)
            Text(name).font(.drift(14, relativeTo: .footnote)).foregroundStyle(Color.soft)
        }
    }

    /// Hour by hour, from 4 AM as every day here does.
    private func hours(_ seen: ScreenReport) -> some View {
        let clock = (0..<24).map { ($0 + Day.rollover) % 24 }
        return VStack(alignment: .leading, spacing: 8) {
            Text("Hour by hour").font(.drift(16, .semibold))
            HStack(alignment: .bottom, spacing: 3) {
                ForEach(clock, id: \.self) { hour in
                    UnevenRoundedRectangle(topLeadingRadius: 3, topTrailingRadius: 3)
                        .fill(seen.hours[hour] > 0 ? Color.key : Color.ink.opacity(0.08))
                        .frame(height: max(3, 56 * min(1, seen.hours[hour] / 60))).frame(maxWidth: .infinity)
                        .accessibilityLabel(hourName(hour)).accessibilityValue(seen.hours[hour].asDuration)
                }
            }
            .frame(height: 56, alignment: .bottom)
            HStack {
                ForEach([4, 10, 16, 22], id: \.self) { Text(hourName($0)).frame(maxWidth: .infinity, alignment: .leading) }
            }
            .font(.drift(12, relativeTo: .caption1)).foregroundStyle(Color.soft).accessibilityHidden(true)
        }
    }

    @ViewBuilder private func apps(_ seen: ScreenReport) -> some View {
        if let first = seen.apps.first {
            Divider().overlay(Color.ink.opacity(0.06))
            ForEach(every ? seen.apps : Array(seen.apps.prefix(6))) { app in
                Meter(name: app.name, symbol: nil, minutes: app.minutes, share: app.minutes / first.minutes, color: app.isFeed ? Kind.drift.color : Kind.life.color)
            }
        }
        if let first = seen.macApps.first {
            Text("On your Mac, \(seen.macApps.reduce(0) { $0 + $1.minutes }.asDuration)").font(.drift(16, .semibold)).padding(.top, 4)
            ForEach(every ? seen.macApps : Array(seen.macApps.prefix(4))) { app in
                Meter(name: app.name, symbol: nil, minutes: app.minutes, share: app.minutes / first.minutes, color: Kind.work.color)
            }
        }
        if seen.apps.count > 6 || seen.macApps.count > 4 {
            Button(every ? "Show fewer" : "Show every app") { withAnimation(.snappy) { every.toggle() } }
                .font(.drift(16, .medium)).foregroundStyle(Color.key).frame(minHeight: 44)
        }
    }
}
