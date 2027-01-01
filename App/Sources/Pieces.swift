import Charts
import DriftKit
import SwiftUI

// Parts that several cards are made of, in the app and in the Screen Time report.

struct Change { let words: String, rising: Bool, good: Bool }

struct ChangeLine: View {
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
struct StackGap: Shape {
    func path(in rect: CGRect) -> Path {
        Path(CGRect(x: rect.minX, y: rect.minY + min(2, rect.height / 2), width: rect.width, height: max(0, rect.height - 2)))
    }
}

struct Tiles: View {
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

struct Meter: View {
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

struct DayAxes: ViewModifier {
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
