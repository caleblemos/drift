import DeviceActivity
import DriftKit
import SwiftUI

/// Apple's Screen Time, a column for each day and one day in full. The numbers are drawn by the report extension; this is the frame.
struct ScreenCard: View {
    let model: AppModel
    let count: Int
    @State private var picked = Day(containing: .now)

    var body: some View {
        let days = Day(containing: .now).trailing(count)
        VStack(alignment: .leading, spacing: 16) {
            Text("Screen Time").font(.drift(19, .semibold, relativeTo: .headline)).accessibilityAddTraits(.isHeader)
            if model.tide.canRead {
                chart(days)
                HStack(spacing: 16) {
                    key("Scrolling", Kind.drift.color)
                    key("Everything else", Kind.life.color)
                }
                Divider().overlay(Color.ink.opacity(0.06))
                report(.day, [picked]).frame(height: ReportSize.day)
            } else {
                Text("See every app, hour and pickup next to what you said you did. It stays on this iPhone.").font(.drift(16)).foregroundStyle(Color.soft)
                Button("Show my Screen Time") { Task { _ = await model.tide.authorize() } }.buttonStyle(MainKey())
            }
        }
        .card()
        .onChange(of: count) { picked = Day(containing: .now) }
    }

    private func chart(_ days: [Day]) -> some View {
        VStack(spacing: 6) {
            report(.days, days).frame(height: ReportSize.days)
                .background { HStack(spacing: 0) { ForEach(days) { RoundedRectangle(cornerRadius: 8).fill(Color.ink.opacity($0 == picked ? 0.07 : 0)) } } }
                .overlay {
                    HStack(spacing: 0) {
                        ForEach(days) { day in
                            Button { withAnimation(.snappy) { picked = day } } label: { Color.clear.contentShape(.rect) }
                                .buttonStyle(.plain)
                                .accessibilityLabel(day.start.formatted(.dateTime.weekday(.wide).month().day()))
                                .accessibilityAddTraits(day == picked ? .isSelected : [])
                        }
                    }
                }
            HStack(spacing: 0) {
                ForEach(Array(days.enumerated()), id: \.element) { i, day in
                    Text(count == 7 ? day.start.formatted(.dateTime.weekday(.abbreviated)) : (days.count - 1 - i) % 7 == 0 ? day.start.formatted(.dateTime.month(.abbreviated).day()) : "")
                        .fixedSize().frame(maxWidth: .infinity).frame(width: count == 7 ? nil : 0).frame(maxWidth: .infinity)
                }
            }
            .font(.drift(12, relativeTo: .caption1)).foregroundStyle(Color.soft).accessibilityHidden(true)
        }
        .sensoryFeedback(.selection, trigger: picked)
    }

    @ViewBuilder private func report(_ context: DeviceActivityReport.Context, _ days: [Day]) -> some View {
        #if DEBUG
        if model.isDemo {
            let made = ScreenReport(hours: Demo.phone(model.entries), days: days, profile: model.profile)
            if context == .days { ScreenDays(report: made) } else { ScreenDay(report: made) }
        } else { real(context, days) }
        #else
        real(context, days)
        #endif
    }

    private func real(_ context: DeviceActivityReport.Context, _ days: [Day]) -> some View {
        DeviceActivityReport(context, filter: DeviceActivityFilter(segment: .hourly(during: DateInterval(start: days[0].start, end: days[days.count - 1].end)), devices: .init([.iPhone])))
    }

    private func key(_ name: String, _ color: Color) -> some View {
        HStack(spacing: 6) {
            Circle().fill(color).frame(width: 9, height: 9)
            Text(name).font(.drift(14, relativeTo: .footnote)).foregroundStyle(Color.soft)
        }
    }
}
