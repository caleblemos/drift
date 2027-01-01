import AppIntents
import BackgroundTasks
import DriftKit
import SwiftUI
import UserNotifications

@main
struct DriftApp: App {
    @UIApplicationDelegateAdaptor(Delegate.self) private var delegate
    @Environment(\.scenePhase) private var phase
    private let model = AppModel.shared

    var body: some Scene {
        WindowGroup {
            #if DEBUG
            if Demo.stage == "film" { Film() } else { root }
            #else
            root
            #endif
        }
        .onChange(of: phase) {
            if phase == .active { model.cameForward() }
            if phase == .background { Delegate.bookRefresh() }
        }
        .backgroundTask(.appRefresh(Delegate.refresh)) {
            await Delegate.bookRefresh()
            await AppModel.shared.tide.refresh()
            await AppModel.shared.syncAndWait()
        }
    }

    private var root: some View { Root(model: model).tint(.key).onOpenURL { model.open($0) } }
}

final class Delegate: NSObject, UIApplicationDelegate, UNUserNotificationCenterDelegate {
    nonisolated static let refresh = "\(TideStore.id).refresh"

    func application(_ application: UIApplication, didFinishLaunchingWithOptions options: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        UNUserNotificationCenter.current().delegate = self
        Nudges.register()
        return true
    }

    static func bookRefresh() {
        let request = BGAppRefreshTaskRequest(identifier: refresh)
        request.earliestBeginDate = .now.addingTimeInterval(1800)
        try? BGTaskScheduler.shared.submit(request)
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse) async {
        let model = AppModel.shared
        switch response.actionIdentifier {
        case Nudges.same:
            model.logSame()
            await model.syncAndWait()
        case Nudges.type:
            if let words = (response as? UNTextInputNotificationResponse)?.userText {
                model.log(words, over: model.window)
                await model.syncAndWait()
            }
        case UNNotificationDismissActionIdentifier: break
        default:
            model.tab = .now
            model.listen()
        }
    }

    /// Already in the app: a sound and a banner, unless an answer is being given.
    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification) async -> UNNotificationPresentationOptions {
        AppModel.shared.listening == nil ? [.banner, .sound] : []
    }
}

/// "Log my time in Drift", from Siri, the Action button or Shortcuts.
struct LogTime: AppIntent {
    static let title: LocalizedStringResource = "Log my time"
    static let description = IntentDescription("Opens Drift already listening.")
    static let openAppWhenRun = true

    @MainActor func perform() async throws -> some IntentResult {
        AppModel.shared.tab = .now
        AppModel.shared.listen()
        return .result()
    }
}

struct DriftShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: LogTime(), phrases: ["Log my time in \(.applicationName)", "Talk to \(.applicationName)", "Check in with \(.applicationName)"],
                    shortTitle: "Log my time", systemImageName: "mic")
    }
}

struct Root: View {
    @Bindable var model: AppModel

    var body: some View {
        Group {
            if model.ready {
                TabView(selection: $model.tab) {
                    SwiftUI.Tab("Now", systemImage: "beach.umbrella", value: .now) { NowView(model: model) }
                    SwiftUI.Tab("Day", systemImage: "calendar.day.timeline.left", value: .day) { DayView(model: model) }
                    SwiftUI.Tab("Stats", systemImage: "chart.bar.xaxis", value: .stats) { StatsView(model: model) }
                }
                .fullScreenCover(item: $model.listening) { CheckInView(model: model, window: $0, typing: model.typing) }
                .fullScreenCover(isPresented: $model.revealing) { if let report = model.sevenDays { RevealView(model: model, report: report) } }
            } else {
                SetupView(model: model)
            }
        }
        .foregroundStyle(Color.ink)
        .alert("Drift", isPresented: Binding { model.notice != nil } set: { if !$0 { model.notice = nil } }) {
            Button("OK") {}
        } message: { Text(model.notice ?? "") }
        .alert("Pair with another server?", isPresented: Binding { model.proposed != nil } set: { if !$0 { model.proposed = nil } }, presenting: model.proposed) { pairing in
            Button("Pair") { model.pair(pairing) }
            Button("Keep \(model.serverName ?? "this one")", role: .cancel) {}
        } message: { Text("Everything you say would go to \($0.hosts.first ?? "it") from now on. Only do this if you just asked for it.") }
        .task {
            #if DEBUG
            Demo.open(model)
            #endif
            // Bring the tide in on time, and keep trying the server while something is unsorted.
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(30))
                guard UIApplication.shared.applicationState == .active else { continue }
                model.tide.refresh()
                if model.unsorted > 0 { model.syncNow() }
            }
        }
    }
}
