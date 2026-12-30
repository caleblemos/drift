import DriftKit
import FamilyControls
import SwiftUI

/// The app's side of the lock.
@MainActor @Observable
final class Tide {
    private(set) var state: TideStore.State
    private(set) var locked = false
    /// False in a build that isn't signed for Screen Time.
    let available: Bool

    init(rule: TideRule, demo: Bool) {
        available = demo || TideStore.folder != nil
        state = TideStore.load() ?? TideStore.State(rule: rule)
        state.rule.profile = rule.profile
        state.rule.quietUntil = rule.quietUntil
        #if DEBUG
        if demo {
            state.enabled = true
            state.trying = ProcessInfo.processInfo.environment["DRIFT_SCREEN"] == "locked"
            locked = state.trying
            state.rule = rule
        }
        #endif
    }

    var isOn: Bool { state.enabled && state.hasApps }
    var count: Int { state.apps.applicationTokens.count + state.apps.categoryTokens.count + state.apps.webDomainTokens.count }

    func authorize() async -> Bool {
        if TideStore.folder == nil { return available }
        do { try await AuthorizationCenter.shared.requestAuthorization(for: .individual); return true }
        catch { return false }
    }

    /// Changes the rule, matches the shields to it and books the next wake-ups.
    func change(daily: Bool = false, _ edit: (inout TideStore.State) -> Void) {
        edit(&state)
        guard available, TideStore.folder != nil else { return }
        try? TideStore.save(state)
        TideStore.apply(state)
        TideStore.book(state, daily: daily)
        refresh()
    }

    func refresh() {
        guard TideStore.folder != nil else { return }
        TideStore.apply(state)
        locked = state.isIn(at: .now)
    }
}

/// Which apps the tide takes, and a way to see it work.
struct TidePicker: View {
    let model: AppModel
    @State private var picking = false
    @State private var refused = false
    @State private var apps = FamilyActivitySelection()

    var body: some View {
        let tide = model.tide
        VStack(spacing: 10) {
            Button {
                Task {
                    guard await tide.authorize() else { refused = true; return }
                    apps = tide.state.apps
                    picking = true
                }
            } label: {
                Label(tide.isOn ? "\(tide.count) picked. Change" : "Pick the apps to lock", systemImage: "lock.iphone")
            }
            .disabled(tide.locked)
            if refused { Text("Drift needs Screen Time access to lock apps. Tap again and choose Continue.").font(.drift(14, relativeTo: .footnote)) }
        }
        .familyActivityPicker(headerText: "Pick what you scroll. Apps, or a whole category such as Social.", isPresented: $picking, selection: $apps)
        .onChange(of: picking) {
            guard !picking else { return }
            refused = false
            tide.change(daily: true) { $0.apps = apps; $0.enabled = $0.hasApps }
        }
    }
}
