import AVFoundation
import DriftKit
import SwiftUI

struct SetupView: View {
    let model: AppModel
    @State private var step = 0
    @State private var claim: Double
    @State private var interval: Int
    @AppStorage("withoutLock") private var withoutLock = false
    @State private var wake: Int
    @State private var sleep: Int
    @State private var today = false
    @State private var asking = false

    init(model: AppModel) {
        self.model = model
        _claim = State(initialValue: model.profile.claim)
        _interval = State(initialValue: model.profile.interval)
        _wake = State(initialValue: model.profile.wake)
        _sleep = State(initialValue: model.profile.sleep)
        #if DEBUG
        if let at = Demo.setupStep { _step = State(initialValue: at) }
        #endif
    }

    var body: some View {
        let sky = LiveSky.shared.sky
        VStack(spacing: 0) {
            HStack {
                if step > 0 {
                    Button { withAnimation(.snappy) { step -= 1 } } label: {
                        Image(systemName: "chevron.left").font(.system(size: 16, weight: .semibold)).frame(width: 44, height: 44)
                            .background(.white.opacity(0.2), in: .circle)
                    }
                    .buttonStyle(.plain).foregroundStyle(.white).accessibilityLabel("Back")
                }
                Spacer()
            }
            .frame(height: 44).padding(.bottom, 14)
            Group {
                switch step {
                case 0: page("How many hours do you really work a day?", "Go with your gut. In seven days you’ll see how close you were.")
                case 1: page("Every \(interval) minutes, say what you did", "Your Mac does the rest.")
                case 2: page("Ignore it and the tide comes in", model.tide.available
                             ? "Miss a check-in by five minutes and the apps you pick lock until you answer."
                             : "Locking your scrolling apps isn’t switched on in this build yet. Everything else is ready.")
                default: page("When does day\u{00A0}1 start?", "Anything you say before then is a trial run and stays out of your stats.")
                }
            }
            .foregroundStyle(.white).transition(.opacity)
            Spacer(minLength: 20)
            VStack(spacing: 20) {
                switch step {
                case 0:
                    VStack(spacing: 4) {
                        Text(claim.asHours).font(.system(size: 64, weight: .bold, design: .rounded)).monospacedDigit().contentTransition(.numericText(value: claim))
                        Slider(value: $claim, in: 1...16, step: 0.5) { Text("Hours a day") }.tint(.key).sensoryFeedback(.selection, trigger: claim)
                    }
                case 1: Schedule(interval: $interval, wake: $wake, sleep: $sleep)
                case 2: if model.tide.available { TidePicker(model: model).buttonStyle(MainKey()) }
                default:
                    Picker("Start", selection: $today) {
                        Text("Tomorrow").tag(false)
                        Text("Right now").tag(true)
                    }
                    .pickerStyle(.segmented)
                }
                if step == 2, model.tide.available, !model.tide.isOn {
                    Button("Not now") { withoutLock = true; withAnimation(.snappy) { step += 1 } }.font(.drift(16, .medium)).foregroundStyle(Color.soft).frame(minHeight: 30)
                } else {
                    Button(step < 3 ? "Next" : today ? "Start day 1" : "Start tomorrow") { step < 3 ? withAnimation(.snappy) { step += 1 } : start() }
                        .buttonStyle(MainKey()).disabled(asking || (step == 1 && sleep <= wake))
                }
            }
            .foregroundStyle(Color.ink)
            .card()
        }
        .padding(.horizontal, 20).padding(.top, 6).padding(.bottom, 14)
        .background { IslandScene(tide: step == 2 ? 0.9 : 0.1, sky: sky).animation(.easeInOut(duration: 2), value: step) }
    }

    private func page(_ title: String, _ detail: String) -> some View {
        VStack(spacing: 10) {
            Text(title).font(.big(31, .bold)).fixedSize(horizontal: false, vertical: true)
            Text(detail).font(.drift(16)).opacity(0.82).fixedSize(horizontal: false, vertical: true)
        }
        .multilineTextAlignment(.center).frame(maxWidth: 330)
    }

    private func start() {
        asking = true
        model.update { $0.claim = claim; $0.interval = interval; $0.wake = wake; $0.sleep = sleep }
        Task {
            _ = await AVAudioApplication.requestRecordPermission()
            _ = await Nudges.ask()
            Task { await Listener.warmUp() }
            let now = Day(containing: .now)
            model.finishSetup(starting: today ? now : now.adding(1))
        }
    }
}

struct Schedule: View {
    @Binding var interval: Int
    @Binding var wake: Int
    @Binding var sleep: Int

    private func time(_ minutes: Binding<Int>) -> Binding<Date> {
        Binding {
            Calendar.current.startOfDay(for: .now).addingTimeInterval(Double(minutes.wrappedValue) * 60)
        } set: {
            let parts = Calendar.current.dateComponents([.hour, .minute], from: $0)
            minutes.wrappedValue = (parts.hour ?? 0) * 60 + (parts.minute ?? 0)
        }
    }

    /// Where the slots stop when iOS can't hold them all.
    private var short: Int? {
        let profile = Profile(interval: interval, wake: wake, sleep: sleep)
        guard let last = profile.slots.last, last + interval <= sleep else { return nil }
        return last
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Picker("Every", selection: $interval) {
                ForEach([15, 20, 30, 60], id: \.self) { Text("\($0) min").tag($0) }
            }
            .pickerStyle(.segmented)
            DatePicker("First thing", selection: time($wake), displayedComponents: .hourAndMinute)
            DatePicker("Last thing", selection: time($sleep), displayedComponents: .hourAndMinute)
            if sleep <= wake {
                Text("The last check-in has to be later than the first, and before midnight.").font(.drift(14)).foregroundStyle(Kind.drift.color)
            } else if let short {
                Text("iOS only holds so many reminders, so these stop at \(clock(Double(short))).").font(.drift(14)).foregroundStyle(Kind.drift.color)
            }
        }
        .font(.drift(17))
    }
}

struct SettingsView: View {
    let model: AppModel
    @State private var claim: Double
    @State private var interval: Int
    @State private var wake: Int
    @State private var sleep: Int
    @AppStorage("finishWhenQuiet") private var finishWhenQuiet = true
    @Environment(\.dismiss) private var dismiss

    init(model: AppModel) {
        self.model = model
        _claim = State(initialValue: model.profile.claim)
        _interval = State(initialValue: model.profile.interval)
        _wake = State(initialValue: model.profile.wake)
        _sleep = State(initialValue: model.profile.sleep)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Check-ins") {
                    Schedule(interval: $interval, wake: $wake, sleep: $sleep).padding(.vertical, 6).disabled(model.tide.locked)
                    Toggle("Finish when I stop talking", isOn: $finishWhenQuiet)
                }
                Section {
                    Stepper("I work \(claim.asHours) a day", value: $claim, in: 1...16, step: 0.5)
                } header: { Text("Your claim") } footer: { Text("Everything is measured against this.") }
                if model.tide.available {
                    Section {
                        TidePicker(model: model)
                        if model.tide.isOn {
                            Picker("Locks after", selection: grace) {
                                ForEach([2, 5, 10, 15], id: \.self) { Text("\($0) minutes").tag($0) }
                            }
                            if !model.tide.locked { Button("Try it now") { model.tide.change { $0.trying = true }; dismiss() } }
                            Toggle("Lock my apps", isOn: on)
                            LabeledContent("iOS last checked", value: TideStore.woke?.formatted(.relative(presentation: .named)) ?? "Not yet")
                        }
                    } header: { Text("The tide") } footer: {
                        Text(model.tide.locked ? "The tide’s in. Answer first, then you can change this."
                             : model.tide.problem ?? "Miss a check-in and these apps lock until you answer. Check-ins run from \(clock(Double(wake + interval))) to \(clock(Double(sleep))), so nothing new locks outside that. “Try it now” locks them right away so you can see it.")
                    }
                    .disabled(model.tide.locked)
                }
                Section {
                    LabeledContent("Weather", value: LiveSky.shared.isPlaced ? "Where you are" : "By the clock")
                } footer: {
                    Text(LiveSky.shared.isPlaced ? "The sky over your island is the one over you. Only your rough area is sent, to [Open-Meteo](https://open-meteo.com)."
                         : "Allow location in iOS Settings > Apps > Drift and the island gets your real weather, sunrise and sunset.")
                }
                Section {
                    LabeledContent("Screen Time", value: model.uses.contains { $0.device != .mac } ? "On" : "Off")
                } footer: { Text(screenTime) }
                Section {
                    LabeledContent(model.macName ?? "Your Mac", value: state)
                    if model.isPaired {
                        if let last = model.lastSync { LabeledContent("Last reached", value: last.formatted(.relative(presentation: .named))) }
                        if model.unsorted > 0 { LabeledContent("Waiting to be sorted", value: "\(model.unsorted)") }
                        Button("Sync now") { model.syncNow() }
                    }
                } header: { Text("Mac") } footer: {
                    Text(model.trouble ?? (model.isPaired ? "Answers you give away from home wait here and sort when your Mac is in reach."
                                                          : "On your Mac, run “driftd pair” and point the iPhone camera at the code."))
                }
            }
            .navigationTitle("Settings").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
        .onDisappear {
            model.update {
                $0.claim = claim
                guard sleep > wake, !model.tide.locked else { return }
                $0.interval = interval
                $0.wake = wake
                $0.sleep = sleep
            }
        }
    }

    private var screenTime: String {
        switch model.screenTime?.state {
        case .ready: "Drift compares what you say with the apps your phone was in. It arrives through iCloud, so it can run a little behind."
        case .empty: "Your Mac can’t see this iPhone yet. Turn on Settings > Screen Time > Share Across Devices, here and on the Mac."
        case .denied, nil: "Compare what you say with what your phone saw. On your Mac, run “driftd screentime” and follow the two steps."
        }
    }

    private var grace: Binding<Int> {
        Binding { model.tide.state.rule.grace } set: { value in model.tide.change(daily: true) { $0.rule.grace = value } }
    }

    private var on: Binding<Bool> {
        Binding { model.tide.state.enabled } set: { value in model.tide.change(daily: true) { $0.enabled = value } }
    }

    private var state: String {
        switch model.sync {
        case .unpaired: "Not paired"
        case .working: "Syncing"
        case .away: "Out of reach"
        case .idle: "Connected"
        }
    }
}
