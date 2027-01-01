import DeviceActivity
import DriftKit
import FamilyControls
import SwiftUI

/// The app's side of the lock.
@MainActor @Observable
final class Tide {
    private(set) var state: TideStore.State
    private(set) var locked = false
    /// Why the lock can't be trusted right now.
    private(set) var problem: String?
    /// iOS lets Drift use Screen Time, for the lock and for the numbers in Stats.
    private(set) var canRead: Bool
    /// False in a build that isn't signed for Screen Time.
    let available: Bool

    init(rule: TideRule, demo: Bool) {
        available = demo || TideStore.folder != nil
        canRead = demo || AuthorizationCenter.shared.authorizationStatus == .approved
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
        do { try await AuthorizationCenter.shared.requestAuthorization(for: .individual) } catch { return false }
        canRead = true
        return true
    }

    /// Changes the rule, matches the shields to it and books the next wake-ups.
    func change(daily: Bool = false, _ edit: (inout TideStore.State) -> Void) {
        edit(&state)
        guard available, TideStore.folder != nil else { return }
        problem = nil
        do {
            try TideStore.save(state)
            try TideStore.book(state, daily: daily)
        } catch DeviceActivityCenter.MonitoringError.unauthorized {
            problem = "Drift lost its Screen Time permission, so nothing can lock. Pick your apps again to give it back."
        } catch {
            problem = "iOS wouldn’t set up the lock. \(error.localizedDescription)"
        }
        refresh()
    }

    func refresh() {
        guard TideStore.folder != nil else { return }
        TideStore.apply(state)
        canRead = AuthorizationCenter.shared.authorizationStatus == .approved
        locked = state.isIn(at: .now)
    }
}

/// Which apps the tide takes, and a way to see it work.
struct TidePicker: View {
    let model: AppModel
    /// Asks whether to lock them right away, to see it work.
    var offersTry = false
    @State private var offering = false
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
            offering = offersTry && tide.isOn && tide.problem == nil
        }
        .alert("See it work?", isPresented: $offering) {
            Button("Lock them now") { tide.change { $0.trying = true } }
            Button("Later", role: .cancel) {}
        } message: { Text("From now on, they lock \(tide.state.rule.grace) minutes after a check-in you skip. Lock them now, and one answer brings them back.") }
    }
}
