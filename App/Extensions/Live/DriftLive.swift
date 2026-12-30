import ActivityKit
import SwiftUI
import WidgetKit

@main
struct DriftLive: WidgetBundle {
    var body: some Widget { TideWidget() }
}

private let lagoon = Color(red: 0.38, green: 0.85, blue: 0.81)
private let coral = Color(red: 1, green: 0.5, blue: 0.45)
private let talk = URL(string: "drift://talk")!

struct TideWidget: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: TideActivity.self) { context in
            LockScreen(state: context.state, due: context.isStale)
                .activityBackgroundTint(Color(red: 0.03, green: 0.2, blue: 0.27))
                .activitySystemActionForegroundColor(.white)
                .widgetURL(talk)
        } dynamicIsland: { context in
            let state = context.state, due = context.isStale
            return DynamicIsland {
                DynamicIslandExpandedRegion(.leading) { Islet(high: due).frame(width: 58, height: 58).padding(.leading, 4) }
                DynamicIslandExpandedRegion(.center) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(due ? "What did you do?" : "Check in").font(.system(.headline, design: .rounded))
                        Text(due ? (state.locks == nil ? "Say it in a sentence" : "Before the tide’s in") : worked(state.work)).font(.footnote).foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    Countdown(state: state, due: due).font(.system(.title2, design: .rounded, weight: .semibold)).frame(width: 74).padding(.top, 8)
                }
                DynamicIslandExpandedRegion(.bottom) {
                    if due { TalkKey() } else { Water(state: state).padding(.horizontal, 4).padding(.top, 6) }
                }
            } compactLeading: {
                Islet(high: due).frame(width: 24, height: 24)
            } compactTrailing: {
                Countdown(state: state, due: due).font(.system(.footnote, design: .rounded, weight: .semibold)).frame(width: 44)
            } minimal: {
                Islet(high: due).frame(width: 24, height: 24)
            }
            .keylineTint(due ? coral : lagoon)
            .widgetURL(talk)
        }
    }
}

private func worked(_ minutes: Double) -> String {
    let total = Int(minutes.rounded())
    return (total >= 60 ? "\(total / 60)h \(String(format: "%02d", total % 60))m" : "\(total)m") + " of real work"
}

private struct LockScreen: View {
    let state: TideActivity.ContentState
    let due: Bool

    var body: some View {
        VStack(spacing: 14) {
            HStack(spacing: 14) {
                Islet(high: due).frame(width: 60, height: 60)
                VStack(alignment: .leading, spacing: 3) {
                    Text(due ? "What did you just do?" : "Check in").font(.system(.title3, design: .rounded, weight: .semibold))
                    Text(due ? (state.locks == nil ? "Tap and say it in a sentence" : "Tap and answer before your apps lock") : worked(state.work))
                        .font(.subheadline).foregroundStyle(.white.opacity(0.75))
                }
                Spacer(minLength: 0)
                Countdown(state: state, due: due).font(.system(.title2, design: .rounded, weight: .semibold)).frame(width: 76)
            }
            if !due { Water(state: state) }
        }
        .foregroundStyle(.white).padding(16)
    }
}

/// Down to the check-in, then down to the lock.
private struct Countdown: View {
    let state: TideActivity.ContentState
    let due: Bool

    var body: some View {
        Group {
            if !due { Text(timerInterval: min(state.from, state.next)...state.next, countsDown: true) }
            else if let locks = state.locks { Text(timerInterval: state.next...locks, countsDown: true).foregroundStyle(coral) }
            else { Text("Now").foregroundStyle(coral) }
        }
        .monospacedDigit().multilineTextAlignment(.trailing).lineLimit(1).minimumScaleFactor(0.7).frame(maxWidth: .infinity, alignment: .trailing)
    }
}

/// The tide as a bar iOS fills on its own.
private struct Water: View {
    let state: TideActivity.ContentState
    var body: some View {
        ProgressView(timerInterval: state.from...state.next, countsDown: false) { EmptyView() } currentValueLabel: { EmptyView() }
            .tint(lagoon)
    }
}

private struct TalkKey: View {
    var body: some View {
        Link(destination: talk) {
            Label("Talk", systemImage: "mic.fill").font(.system(.headline, design: .rounded)).foregroundStyle(Color(red: 0.03, green: 0.2, blue: 0.27))
                .frame(maxWidth: .infinity, minHeight: 42).background(.white, in: .capsule)
        }
        .padding(.top, 6)
    }
}

/// The island in a porthole.
private struct Islet: View {
    let high: Bool

    var body: some View {
        Image(high ? "IsletHigh" : "Islet").resizable().aspectRatio(1, contentMode: .fit).clipShape(.circle).accessibilityHidden(true)
    }
}
