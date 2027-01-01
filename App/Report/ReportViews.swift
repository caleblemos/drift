import DriftKit
import SwiftUI

// Drawn inside Apple's report extension, where the numbers are. The app around it never learns them, so it only knows
// how tall these are and where each day's column stands.

enum ReportSize {
    static let days: CGFloat = 130
    static let day: CGFloat = 820
}

/// One column a day: scrolling at the bottom, everything else on top.
struct ScreenDays: View {
    let report: ScreenReport

    var body: some View {
        let most = max(60, report.bars.map(\.total).max() ?? 0)
        let few = report.bars.count <= 7
        HStack(alignment: .bottom, spacing: 0) {
            ForEach(report.bars) { bar in
                VStack(spacing: 2) {
                    if few || bar.total == most {
                        Text(bar.total >= 1 ? (bar.total / 60).asHours : "–").font(.system(size: 12, weight: .medium)).foregroundStyle(Color.soft)
                            .fixedSize().frame(width: 0)
                    }
                    piece(bar.total - bar.scrolling, most, Kind.life.color, top: true)
                    piece(bar.scrolling, most, Kind.drift.color, top: bar.total == bar.scrolling)
                }
                .padding(.horizontal, few ? 10 : 1.5).frame(maxWidth: .infinity)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(bar.day.start.formatted(.dateTime.weekday(.wide).day()))
                .accessibilityValue("\(bar.total.asDuration), \(bar.scrolling.asDuration) of it scrolling")
            }
        }
        .frame(height: ReportSize.days, alignment: .bottom)
    }

    @ViewBuilder private func piece(_ minutes: Double, _ most: Double, _ color: Color, top: Bool) -> some View {
        if minutes >= 1 {
            UnevenRoundedRectangle(topLeadingRadius: top ? 4 : 0, topTrailingRadius: top ? 4 : 0).fill(color)
                .frame(height: max(2, (ReportSize.days - 24) * minutes / most))
        }
    }
}

/// One day in full.
struct ScreenDay: View {
    let report: ScreenReport

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 2) {
                Text(report.total.asDuration).font(.big(44)).monospacedDigit()
                Text(caption).font(.drift(16)).foregroundStyle(Color.soft)
            }
            if report.total > 0 {
                hours
                Tiles(items: [("Scrolling", report.scrolling.asDuration, nil), ("Pickups", "\(report.pickups)", nil),
                              ("Longest stretch", report.longest.asDuration, nil), ("Scrolling after hours", report.late.asDuration, nil)])
                if let first = report.apps.first {
                    Divider().overlay(Color.ink.opacity(0.06))
                    ForEach(report.apps.prefix(8), id: \.name) { app in
                        Meter(name: app.name, symbol: nil, minutes: app.minutes, share: app.minutes / first.minutes, color: app.isFeed ? Kind.drift.color : Kind.life.color)
                    }
                    let rest = report.apps.dropFirst(8)
                    if !rest.isEmpty {
                        Text("\(rest.count) more, \(rest.reduce(0) { $0 + $1.minutes }.asDuration)").font(.drift(14, relativeTo: .footnote)).foregroundStyle(Color.soft)
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .dynamicTypeSize(...DynamicTypeSize.xLarge)
    }

    private var caption: String {
        let day = report.bars[0].day
        return day == Day(containing: .now) ? "on your phone today" : "on your phone on \(day.start.formatted(.dateTime.weekday(.wide).month(.abbreviated).day()))"
    }

    /// Hour by hour, from 4 AM as every day here does.
    private var hours: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .bottom, spacing: 3) {
                ForEach((0..<24).map { ($0 + Day.rollover) % 24 }, id: \.self) { hour in
                    UnevenRoundedRectangle(topLeadingRadius: 3, topTrailingRadius: 3)
                        .fill(report.hours[hour] > 0 ? Color.key : Color.ink.opacity(0.08))
                        .frame(height: max(3, 56 * min(1, report.hours[hour] / 60))).frame(maxWidth: .infinity)
                        .accessibilityLabel(hourName(hour)).accessibilityValue(report.hours[hour].asDuration)
                }
            }
            .frame(height: 56, alignment: .bottom)
            HStack {
                ForEach([4, 10, 16, 22], id: \.self) { Text(hourName($0)).frame(maxWidth: .infinity, alignment: .leading) }
            }
            .font(.drift(12, relativeTo: .caption1)).foregroundStyle(Color.soft).accessibilityHidden(true)
        }
    }
}
