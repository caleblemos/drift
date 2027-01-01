import DriftKit
import SwiftUI

/// One check-in: say it, two taps, then what the server made of it and anything it still wants to know.
struct CheckInView: View {
    let model: AppModel
    let window: Window
    @State private var listener = Listener()
    @State private var stage: Stage
    @State private var start: Date
    @State private var typed = ""
    @State private var entry: UUID?
    @FocusState private var focused: Bool
    @AppStorage("finishWhenQuiet") private var finishWhenQuiet = true
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var phase
    @Environment(\.openURL) private var openURL

    enum Stage: Equatable { case talk, type, focus, plan, result }
    /// Seconds of quiet after speech before the answer is taken as finished.
    private static let patience = 5.0

    init(model: AppModel, window: Window, typing: Bool) {
        self.model = model
        self.window = window
        _start = State(initialValue: window.start)
        _stage = State(initialValue: typing ? .type : .talk)
    }

    private var saved: Entry? { entry.flatMap { id in model.entries.first { $0.id == id } } }
    /// The server's follow-up, while it is being answered.
    private var question: String? { stage == .talk || stage == .type ? saved?.question : nil }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                if entry == nil { span } else { Text(progress).font(.drift(15, .medium)).foregroundStyle(Color.soft) }
                Spacer()
                Button(entry == nil ? "Cancel" : "Done", action: close).font(.drift(16, .medium)).foregroundStyle(Color.soft).frame(minWidth: 60, minHeight: 44, alignment: .trailing)
            }
            .padding(.bottom, 22)
            Group {
                switch stage {
                case .talk, .type: speaking
                case .focus: choices("How focused were you?", ["Locked in", "Half there", "Gone"], ["scope", "circle.lefthalf.filled", "wind"]) { set(\.focus, 3 - $0, then: .plan) }
                case .plan: choices("Was that the plan?", ["Yes", "Sort of", "No"], ["checkmark", "plusminus", "arrow.triangle.branch"]) { set(\.plan, 3 - $0, then: .result) }
                case .result: result
                }
            }
            .transition(.asymmetric(insertion: .opacity.combined(with: .offset(y: 14)), removal: .opacity))
            Spacer(minLength: 0)
            bottom
        }
        .padding(.horizontal, 24).padding(.top, 10).padding(.bottom, 14)
        .foregroundStyle(Color.ink)
        .background { ground }
        .animation(.snappy(duration: 0.3), value: stage)
        .task { await opening() }
        .onChange(of: phase) { if phase == .background { leaving() } }
        .onDisappear { listener.discard(); model.syncNow() }
        .interactiveDismissDisabled()
    }

    /// The water at the bottom moves with the voice.
    private var ground: some View {
        let voice = listener.levels.suffix(6).reduce(0, +) / 6
        return GeometryReader { proxy in
            let size = Plate.size(filling: proxy.size, over: 1)
            Plate(sky: Sky(mood: .day))
                .modifier(Water(size: size, surface: size.height * (stage == .talk ? 0.79 - voice * 0.03 : stage == .type ? 0.95 : 0.85),
                                swell: stage == .talk ? 1.4 + voice * 3 : 1.2, still: reduceMotion, alone: true))
                .frame(width: size.width, height: size.height)
                .position(x: proxy.size.width / 2, y: proxy.size.height / 2)
                .animation(.easeOut(duration: 0.25), value: voice)
                .animation(.easeInOut(duration: 0.8), value: stage)
        }
        .background(Color.ground).ignoresSafeArea().accessibilityHidden(true)
    }

    private var progress: String {
        switch stage {
        case .focus: "1 of 2"
        case .plan: "2 of 2"
        case .talk, .type: "One more thing"
        case .result: ""
        }
    }

    // MARK: Saying it

    private func opening() async {
        #if DEBUG
        switch Demo.stage {
        case "listen": listener.pretend(Demo.heard); return
        case "focus": keep(Demo.heard); return
        case "result": entry = model.entries.last?.id; stage = .result; return
        default: break
        }
        #endif
        if stage == .type { focused = true } else { await listen() }
    }

    private func listen() async {
        // Opened from a notification, the app can get here a moment before iOS lets it use the microphone.
        for _ in 0..<30 where UIApplication.shared.applicationState != .active { try? await Task.sleep(for: .milliseconds(100)) }
        await listener.start()
        while !Task.isCancelled, stage == .talk, listener.phase == .listening {
            try? await Task.sleep(for: .milliseconds(250))
            let quiet = Date.now.timeIntervalSince(listener.lastHeard)
            // A call or another app took the microphone, so keep what there is.
            if listener.lastHeard == .distantPast { await done() }
            else if finishWhenQuiet, !listener.text.isEmpty, quiet > Self.patience { await done() }
        }
    }

    private func done() async {
        if let said = await listener.finish() { keep(said) }
    }

    private func keep(_ said: String) {
        let said = said.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !said.isEmpty else { type(); return }
        listener.discard()
        focused = false
        UINotificationFeedbackGenerator().notificationOccurred(.success)
        if question != nil, let saved {
            model.answer(said, for: saved)
            stage = .result
        } else {
            // Saved at once, which also unlocks the apps. It goes to the server with the two taps.
            entry = model.log(said, over: Window(start: start, end: window.end), send: false)
            stage = .focus
        }
        typed = ""
    }

    private func type() {
        typed = listener.text
        listener.discard()
        stage = .type
        focused = true
    }

    private func set(_ rating: WritableKeyPath<Entry, Int?>, _ value: Int, then next: Stage) {
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        if let saved { model.rate(saved, rating, value) }
        stage = next
        if next == .result { model.syncNow() }
    }

    private func close() {
        listener.discard()
        dismiss()
    }

    private func leaving() {
        if listener.phase == .listening { Task { await done(); model.syncNow() } } else { model.syncNow() }
    }

    /// What the answer covers, with a way to reach further back or stay short.
    private var span: some View {
        let options = [window.start] + [Double(model.profile.interval), 60, 120].map { window.end.addingTimeInterval(-$0 * 60) }
            .filter { abs($0.timeIntervalSince(window.start)) > 90 && $0 > Day(containing: window.end).start }
        return Menu {
            ForEach(options, id: \.self) { option in
                Button { start = option } label: {
                    let words = "Since \(option.clock) · \((window.end.timeIntervalSince(option) / 60).asDuration)"
                    if option == start { Label(words, systemImage: "checkmark") } else { Text(words) }
                }
            }
        } label: {
            HStack(spacing: 6) {
                Text("\(start.clock) to \(window.end.clock)")
                Image(systemName: "chevron.down").font(.system(size: 11, weight: .bold))
            }
            .font(.drift(15, .medium)).padding(.horizontal, 14).frame(height: 36).background(Color.card, in: .capsule).contentShape(.capsule)
        }
        .buttonStyle(.plain)
    }

    @ViewBuilder private var speaking: some View {
        VStack(alignment: .leading, spacing: 18) {
            Text(question ?? "What did you do?").font(.big(34, .bold)).fixedSize(horizontal: false, vertical: true)
            if stage == .type {
                TextField("Say it like it was", text: $typed, axis: .vertical).font(.drift(22)).focused($focused).lineLimit(1...7).tint(.key)
            } else {
                switch listener.phase {
                case .denied: trouble("Drift needs the microphone to hear you.")
                case let .failed(why): trouble(why)
                default:
                    ScrollView {
                        Group {
                            if !listener.text.isEmpty {
                                Text("\(listener.settled.trimmingCharacters(in: .whitespaces))\(Text(listener.draft.isEmpty ? "" : " " + listener.draft).foregroundStyle(Color.key))")
                            } else {
                                Text(listener.phase == .listening ? (question == nil ? "“Emails for ten minutes, then I got lost in reels.”" : "Listening…")
                                     : listener.download != nil ? "Getting the speech model…" : " ")
                                    .foregroundStyle(Color.soft.opacity(0.75))
                            }
                        }
                        .font(.drift(24)).lineSpacing(5).frame(maxWidth: .infinity, alignment: .leading)
                        .contentTransition(.opacity).animation(.easeOut(duration: 0.15), value: listener.text)
                    }
                    .defaultScrollAnchor(.bottom, for: .sizeChanges).scrollBounceBehavior(.basedOnSize)
                }
            }
        }
    }

    private func trouble(_ why: String) -> some View {
        Text(why).font(.drift(19)).foregroundStyle(Color.soft).fixedSize(horizontal: false, vertical: true)
    }

    // MARK: Two taps

    private func choices(_ title: String, _ names: [String], _ symbols: [String], _ pick: @escaping (Int) -> Void) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(title).font(.big(34, .bold)).fixedSize(horizontal: false, vertical: true).padding(.bottom, 14)
            ForEach(names.indices, id: \.self) { i in
                Button { pick(i) } label: {
                    HStack(spacing: 14) {
                        Image(systemName: symbols[i]).font(.system(size: 19, weight: .semibold)).foregroundStyle(Color.key).frame(width: 28)
                        Text(names[i]).font(.big(20, .medium))
                        Spacer()
                    }
                    .padding(.horizontal, 20).frame(minHeight: 66).background(Color.card, in: .rect(cornerRadius: 22, style: .continuous)).contentShape(.rect)
                }
                .buttonStyle(Press())
            }
        }
        .id(title)
    }

    // MARK: What came of it

    @ViewBuilder private var result: some View {
        if let saved {
            VStack(alignment: .leading, spacing: 18) {
                switch saved.state {
                case .waiting:
                    Text(model.sync == .away || model.sync == .unpaired ? "Got it" : "Sorting…").font(.big(34, .bold))
                    Text(model.sync == .away || model.sync == .unpaired ? "It’s saved here and sorts when your server is in reach." : model.trouble ?? "Your server is on it.")
                        .font(.drift(19)).foregroundStyle(Color.soft)
                case .failed:
                    Text("Got it").font(.big(34, .bold))
                    Text("Your server couldn’t sort this one. You can set it by hand in Day.").font(.drift(19)).foregroundStyle(Color.soft)
                case .sorted:
                    Text(saved.question ?? saved.reply ?? "Logged").font(.big(saved.question == nil ? 28 : 32, .bold)).fixedSize(horizontal: false, vertical: true)
                    if !saved.segments.isEmpty {
                        VStack(alignment: .leading, spacing: 16) {
                            ForEach(saved.segments) { segment in
                                HStack(alignment: .firstTextBaseline, spacing: 12) {
                                    Circle().fill(segment.category.kind.color).frame(width: 10, height: 10)
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(segment.title).font(.drift(17, .medium))
                                        Text([segment.category.label, segment.project].compactMap { $0 }.joined(separator: " · ")).font(.drift(14, relativeTo: .footnote)).foregroundStyle(Color.soft)
                                    }
                                    Spacer(minLength: 8)
                                    Text(segment.minutes.asDuration).font(.drift(16)).monospacedDigit().foregroundStyle(Color.soft)
                                }
                                .accessibilityElement(children: .combine)
                            }
                        }
                        .card()
                    }
                }
            }
            .animation(.snappy, value: saved.state)
        }
    }

    // MARK: Buttons

    @ViewBuilder private var bottom: some View {
        switch stage {
        case .type:
            Button(question == nil ? "Log it" : "Answer") { keep(typed) }.buttonStyle(MainKey(onWater: false)).disabled(typed.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        case .talk:
            switch listener.phase {
            case .denied:
                VStack(spacing: 4) {
                    Button("Open Settings") { openURL(URL(string: UIApplication.openSettingsURLString)!) }.buttonStyle(MainKey(onWater: true))
                    typeInstead
                }
            case .failed:
                VStack(spacing: 4) {
                    Button("Try again") {
                        Task { if listener.canReread { if let said = await listener.reread() { keep(said) } } else { await listen() } }
                    }.buttonStyle(MainKey(onWater: true))
                    typeInstead
                }
            default:
                VStack(spacing: 4) {
                    Button { Task { await done() } } label: {
                        HStack(spacing: 10) {
                            RoundedRectangle(cornerRadius: 4).fill(Color.coral).frame(width: 16, height: 16)
                            Text(listener.phase == .finishing ? "Finishing…" : "Done")
                            if listener.phase == .listening { Text(listener.began, style: .timer).monospacedDigit().foregroundStyle(Color(hex: 0x4B666E)) }
                        }
                    }
                    .buttonStyle(MainKey(onWater: true)).disabled(listener.phase != .listening)
                    typeInstead
                }
            }
        case .focus, .plan:
            Button("Skip") { stage = stage == .focus ? .plan : .result; if stage == .result { model.syncNow() } }
                .font(.drift(16, .medium)).foregroundStyle(.white).frame(maxWidth: .infinity, minHeight: 44)
        case .result:
            if let saved, saved.state == .sorted, saved.question != nil {
                VStack(spacing: 4) {
                    Button { stage = .talk; Task { await listen() } } label: { Label("Answer", systemImage: "mic.fill") }.buttonStyle(MainKey(onWater: true))
                    Button("Leave it") { close() }.font(.drift(16, .medium)).foregroundStyle(.white).frame(maxWidth: .infinity, minHeight: 44)
                }
            } else {
                Button("Done", action: close).buttonStyle(MainKey(onWater: true))
            }
        }
    }

    private var typeInstead: some View {
        Button("Type instead", action: type).font(.drift(16, .medium)).foregroundStyle(.white).frame(maxWidth: .infinity, minHeight: 44)
    }
}
