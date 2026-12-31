import DriftKit
import SwiftUI

struct NowView: View {
    @Bindable var model: AppModel
    @State private var settings = false
    @AppStorage("withoutLock") private var withoutLock = false

    var body: some View {
        TimelineView(.periodic(from: .now, by: 15)) { _ in
            let window = model.window
            let locked = model.isLocked
            let sky = LiveSky.shared.sky
            VStack(spacing: 0) {
                HStack {
                    Text(dayName).font(.drift(15, .semibold, relativeTo: .subheadline))
                        .padding(.horizontal, 14).frame(height: 36).background(.white.opacity(0.2), in: .capsule)
                    Spacer()
                    menu(sky)
                }
                .padding(.bottom, 20)
                Text(locked ? "The tide’s in" : "What have you done since \(window.start.clock)?")
                    .font(.big(31, .bold)).multilineTextAlignment(.center).lineLimit(3).minimumScaleFactor(0.7)
                    .fixedSize(horizontal: false, vertical: true).frame(maxWidth: 320)
                    .contentTransition(.opacity)
                Text(locked ? "Your apps are locked. Say what you’ve been doing and they come back." : today)
                    .font(.drift(16)).multilineTextAlignment(.center).opacity(0.92).padding(.top, 8).frame(maxWidth: 300)
                Spacer(minLength: 0)
                last.frame(maxWidth: 330).padding(.bottom, 20)
                controls(window, locked)
                next(locked).font(.drift(14, relativeTo: .footnote)).foregroundStyle(.white.opacity(0.85)).padding(.top, 12)
            }
            .foregroundStyle(.white)
            .padding(.horizontal, 20).padding(.top, 6).padding(.bottom, 10)
            .background {
                IslandScene(tide: model.tideLevel, sky: sky, things: model.isle.things, bottles: model.isle.bottles).animation(.easeInOut(duration: 2.6), value: model.tideLevel)
            }
            .animation(.easeInOut(duration: 0.4), value: locked)
        }
        .task { LiveSky.shared.refresh() }
        .sheet(isPresented: $settings) { SettingsView(model: model) }
    }

    private var dayName: String {
        let day = model.auditDay
        return day < 1 ? "Trial run" : day <= 7 ? "Day \(day) of 7" : "Day \(day)"
    }

    private var today: String {
        if model.auditDay < 1 {
            return "Play around. Day 1 is \(model.auditDay == 0 ? "tomorrow" : model.profile.began.formatted(.dateTime.weekday(.wide)))."
        }
        return "\(model.report([Day(containing: .now)]).total(.work).asDuration) of real work today"
    }

    private func menu(_ sky: Sky) -> some View {
        let quiet = (model.quietUntil ?? .distantPast) > .now
        return Menu {
            if model.isLocked {
                Text("Answer first to change check-ins")
            } else {
                if quiet { Button("Turn check-ins back on", systemImage: "bell") { model.quiet(until: nil) } }
                Button("Quiet for an hour", systemImage: "clock") { model.quiet(until: .now.addingTimeInterval(3600)) }
                Button("Quiet for the rest of today", systemImage: "moon") {
                    model.quiet(until: Calendar.current.startOfDay(for: Day(containing: .now).adding(1).start).addingTimeInterval(Double(model.profile.wake) * 60))
                }
            }
            Divider()
            Button("Settings", systemImage: "slider.horizontal.3") { settings = true }
        } label: {
            Image(systemName: quiet ? "bell.slash" : "ellipsis").font(.system(size: 17, weight: .semibold)).frame(width: 44, height: 44)
                .background(.white.opacity(0.2), in: .circle).contentShape(.circle)
        }
        .buttonStyle(.plain).accessibilityLabel("More")
    }

    private func controls(_ window: Window, _ locked: Bool) -> some View {
        HStack(alignment: .center, spacing: 34) {
            side("Same", "arrow.uturn.left") { model.logSame() }.disabled(!model.canRepeat).opacity(model.canRepeat ? 1 : 0.35)
            Button { model.listen(window) } label: {
                Image(systemName: "mic.fill").font(.system(size: 34, weight: .medium)).foregroundStyle(Color(hex: 0x0A5E72))
                    .frame(width: 92, height: 92).background(.white, in: .circle)
                    .background { Circle().fill(.white.opacity(0.22)).padding(-10) }
                    .contentShape(.circle)
            }
            .buttonStyle(Press()).accessibilityLabel("Talk")
            side("Type", "keyboard") { model.listen(window, typing: true) }
        }
        .foregroundStyle(.white)
    }

    private func side(_ name: String, _ symbol: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 6) {
                Image(systemName: symbol).font(.system(size: 18, weight: .semibold)).frame(width: 52, height: 52).background(.white.opacity(0.18), in: .circle)
                Text(name).font(.drift(13, .medium, relativeTo: .footnote))
            }
            .contentShape(.rect)
        }
        .buttonStyle(Press()).accessibilityLabel(name == "Same" ? "Same as before" : "Type an answer")
    }

    @ViewBuilder private func next(_ locked: Bool) -> some View {
        if locked {
            Text("One sentence is enough")
        } else if let quiet = model.quietUntil, quiet > .now {
            Label("Quiet until \(quiet.clock)", systemImage: "bell.slash")
        } else if let slot = model.nextCheckIn {
            if slot.timeIntervalSinceNow < 3600 {
                Text("Next check-in in \(Text(timerInterval: Date.now...slot, countsDown: true, showsHours: false).monospacedDigit())")
            } else {
                Text("Next check-in \(Calendar.current.isDateInToday(slot) ? "at" : "tomorrow at") \(slot.clock)")
            }
        }
    }

    /// Anything wrong with the lock, or what became of the last answer.
    @ViewBuilder private var last: some View {
        if model.wantsApps, !withoutLock {
            VStack(spacing: 10) {
                Text("Your scrolling apps don’t lock yet.").font(.drift(15, .medium, relativeTo: .subheadline)).multilineTextAlignment(.center)
                TidePicker(model: model, offersTry: true).buttonStyle(MainKey(onWater: true)).frame(maxWidth: 280)
                Button("I don’t want a lock") { withAnimation { withoutLock = true } }
                    .buttonStyle(.plain).font(.drift(14, .medium, relativeTo: .footnote)).opacity(0.85).frame(minHeight: 32)
            }
            .padding(.horizontal, 18).padding(.top, 16).padding(.bottom, 6).background(Color.deep.opacity(0.62), in: .rect(cornerRadius: 26))
        } else if let problem = model.tide.problem {
            Button { settings = true } label: {
                Label(problem, systemImage: "exclamationmark.triangle.fill").font(.drift(15, .medium, relativeTo: .subheadline)).multilineTextAlignment(.leading)
                    .padding(.horizontal, 16).padding(.vertical, 10).background(Color.deep.opacity(0.62), in: .rect(cornerRadius: 20))
            }
            .buttonStyle(Press()).foregroundStyle(.white)
        } else {
            outcome
        }
    }

    @ViewBuilder private var outcome: some View {
        if !model.isLocked, !model.seenReveal, model.sevenDays != nil {
            Button { model.reveal() } label: { Label("Your seven days are in", systemImage: "sparkles") }
                .buttonStyle(MainKey(onWater: true)).frame(maxWidth: 280)
        } else if !model.isLocked, let thing = model.arrived {
            Button { model.tab = .stats } label: {
                Label("New on your island: \(thing.name)", systemImage: "sparkles").font(.drift(15, .medium, relativeTo: .subheadline))
                    .padding(.horizontal, 16).padding(.vertical, 10).background(Color.deep.opacity(0.42), in: .capsule)
            }
            .buttonStyle(Press()).foregroundStyle(.white).transition(.opacity)
            .sensoryFeedback(.success, trigger: thing)
        } else if !model.isLocked, let entry = model.entries.last, entry.end > Day(containing: .now).start {
            Button { model.day = Day(containing: .now); model.tab = .day } label: {
                HStack(spacing: 8) {
                    switch entry.state {
                    case .waiting:
                        if model.sync == .working { ProgressView().controlSize(.small).tint(.white) }
                        Text(waiting)
                    case .failed: Text("Couldn’t sort the last one. Tap to fix it.")
                    case .sorted:
                        if let kind = entry.segments.last?.category.kind { Circle().fill(kind.color).stroke(.white, lineWidth: 1.5).frame(width: 10, height: 10) }
                        Text(entry.reply ?? entry.segments.last?.title ?? "Nothing to log")
                    }
                }
                .font(.drift(15, .medium, relativeTo: .subheadline)).lineLimit(2).multilineTextAlignment(.leading)
                .padding(.horizontal, 16).padding(.vertical, 10)
                .background(Color.deep.opacity(0.42), in: .rect(cornerRadius: 20))
            }
            .buttonStyle(Press()).foregroundStyle(.white)
            .transition(.opacity).id("\(entry.id)\(entry.state)")
        }
    }

    private var waiting: String {
        switch model.sync {
        case .unpaired: "Saved. Pair your Mac to sort it."
        case .away: "Saved. Sorts when your Mac is in reach."
        case .idle, .working: model.trouble ?? "Sorting on your Mac…"
        }
    }
}

struct Press: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.scaleEffect(configuration.isPressed ? 0.95 : 1).animation(.snappy(duration: 0.16), value: configuration.isPressed)
    }
}

/// A day laid out left to right. Empty track is time nobody has accounted for.
struct Ribbon: View {
    let day: Day
    let segments: [Segment]
    let profile: Profile

    private var span: (start: Date, end: Date) {
        let midnight = Calendar.current.startOfDay(for: day.start)
        let shown = segments.filter { $0.end > day.start && $0.start < day.end }
        let start = min(midnight.addingTimeInterval(Double(profile.wake) * 60), shown.map(\.start).min() ?? .distantFuture)
        let end = max(midnight.addingTimeInterval(Double(profile.sleep) * 60), shown.map(\.end).max() ?? .distantPast)
        return (max(day.start, start), min(day.end, max(end, start.addingTimeInterval(3600))))
    }

    var body: some View {
        let span = span
        let length = span.end.timeIntervalSince(span.start)
        VStack(spacing: 6) {
            Canvas { context, size in
                func x(_ date: Date) -> Double { min(1, max(0, date.timeIntervalSince(span.start) / length)) * size.width }
                let track = Path(roundedRect: CGRect(origin: .zero, size: size), cornerRadius: 8)
                context.clip(to: track)
                context.fill(track, with: .color(.ink.opacity(0.08)))
                for s in segments where s.end > span.start && s.start < span.end {
                    let left = x(s.start), width = max(1.5, x(s.end) - left - 1.5)
                    context.fill(Path(CGRect(x: left, y: 0, width: width, height: size.height)), with: .color(s.category.kind.color))
                }
                if Date.now > span.start, Date.now < span.end {
                    context.fill(Path(CGRect(x: x(.now) - 1, y: 0, width: 2, height: size.height)), with: .color(.ink))
                }
            }
            .frame(height: 26)
            HStack {
                Text(span.start.clock)
                Spacer()
                Text(span.start.addingTimeInterval(length / 2).clock)
                Spacer()
                Text(span.end.clock)
            }
            .font(.drift(12, relativeTo: .caption1)).foregroundStyle(Color.soft)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Timeline")
        .accessibilityValue(Kind.allCases.map { kind in "\(kind.label) \(segments.filter { $0.category.kind == kind }.reduce(0) { $0 + $1.minutes }.asDuration)" }.joined(separator: ", "))
    }
}
