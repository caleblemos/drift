import ActivityKit
import SwiftUI
import WidgetKit

@main
struct DriftLive: WidgetBundle {
    var body: some Widget { TideWidget() }
}

private let coral = Color(red: 1, green: 0.5, blue: 0.45)
private let talk = URL(string: "drift://talk")!

struct TideWidget: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: TideActivity.self) { context in
            LockScreen(state: context.state, locked: context.isLocked)
                .activityBackgroundTint(Color(red: 0.03, green: 0.2, blue: 0.27))
                .activitySystemActionForegroundColor(.white)
                .widgetURL(talk)
        } dynamicIsland: { context in
            let state = context.state, locked = context.isLocked
            return DynamicIsland {
                DynamicIslandExpandedRegion(.leading) { Islet(high: locked).frame(width: 58, height: 58).padding(.leading, 4) }
                DynamicIslandExpandedRegion(.center) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(locked ? "The tide’s in" : "What did you do?").font(.system(.headline, design: .rounded))
                        Text(locked ? "Your apps are locked" : state.locks == nil ? "Say it in a sentence" : "Answer to keep your apps").font(.footnote).foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    Countdown(state: state, locked: locked).font(.system(.title2, design: .rounded, weight: .semibold)).frame(width: 60).padding(.top, 8)
                }
                DynamicIslandExpandedRegion(.bottom) { TalkKey() }
            } compactLeading: {
                Islet(high: locked).frame(width: 24, height: 24)
            } compactTrailing: {
                Countdown(state: state, locked: locked).font(.system(.footnote, design: .rounded, weight: .semibold)).frame(width: 36)
            } minimal: {
                Islet(high: locked).frame(width: 24, height: 24)
            }
            .keylineTint(coral)
            .widgetURL(talk)
        }
    }
}

private extension ActivityViewContext<TideActivity> {
    /// iOS redraws a little after the lock, or not at all, so the words before it have to fit either way.
    var isLocked: Bool { state.locks.map { isStale || $0 <= .now } ?? false }
}

private struct LockScreen: View {
    let state: TideActivity.ContentState
    let locked: Bool

    var body: some View {
        HStack(spacing: 14) {
            Islet(high: locked).frame(width: 60, height: 60)
            VStack(alignment: .leading, spacing: 3) {
                Text(locked ? "The tide’s in" : "What did you do?").font(.system(.title3, design: .rounded, weight: .semibold))
                Text(locked ? "Answer to get your apps back" : state.locks == nil ? "Say it in a sentence" : "Answer to keep your apps")
                    .font(.subheadline).foregroundStyle(.white.opacity(0.75))
            }
            Spacer(minLength: 0)
            Countdown(state: state, locked: locked).font(.system(.title2, design: .rounded, weight: .semibold)).frame(width: 60)
        }
        .foregroundStyle(.white).padding(16)
    }
}

/// Down to the lock.
private struct Countdown: View {
    let state: TideActivity.ContentState
    let locked: Bool

    var body: some View {
        Group {
            if locked { Image(systemName: "lock.fill").accessibilityLabel("Locked") }
            else if let locks = state.locks { Text(timerInterval: state.due...max(state.due, locks), countsDown: true) }
            else { Image(systemName: "mic.fill").accessibilityLabel("Talk") }
        }
        .foregroundStyle(coral).monospacedDigit().multilineTextAlignment(.trailing).lineLimit(1).minimumScaleFactor(0.7).frame(maxWidth: .infinity, alignment: .trailing)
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
