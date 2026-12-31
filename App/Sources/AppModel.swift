import DriftKit
import Security
import SwiftUI

struct Window: Hashable, Identifiable {
    var start: Date
    var end: Date
    var id: Date { end }
    var minutes: Double { end.timeIntervalSince(start) / 60 }
}

@MainActor @Observable
final class AppModel {
    enum Tab: String { case now, day, stats }
    enum Sync: Equatable { case unpaired, idle, working, away }

    static let shared = AppModel()
    /// Goes up when setup asks something new, so everyone sees it once more with their answers filled in.
    private static let setup = 2

    private(set) var entries: [Entry] = []
    private(set) var profile: Profile
    private(set) var ready: Bool
    private(set) var quietUntil: Date?
    private(set) var sync = Sync.idle
    private(set) var macName: String?
    private(set) var lastSync: Date?
    private(set) var trouble: String?
    private(set) var reviews: [String: Review] = [:]
    /// What the phone and the Mac recorded, oldest first.
    private(set) var uses: [AppUse] = []
    private(set) var screenTime: ScreenTimeStatus?
    var tab = Tab.now
    var day = Day(containing: .now)
    /// Set while a check-in is up.
    var listening: Window? { didSet { if listening == nil, oldValue != nil { rebuild(after: 0.6) } } }
    /// What the days have built. It changes only while the island is in sight.
    private(set) var isle: Isle
    /// Something new on the island since the last answer.
    private(set) var arrived: Thing?
    var revealing = false
    private(set) var seenReveal: Bool
    /// A different Mac that wants to pair, waiting for a yes.
    var proposed: Pairing?
    private(set) var typing = false
    let tide: Tide
    var notice: String?

    @ObservationIgnored private let store: Store
    @ObservationIgnored private var pairing: Pairing?
    @ObservationIgnored private var syncing: Task<Void, Never>?
    @ObservationIgnored private var askingFor = Set<String>()
    let isDemo: Bool

    private init() {
        #if DEBUG
        isDemo = ProcessInfo.processInfo.environment["DRIFT_DEMO"] != nil
        #else
        isDemo = false
        #endif
        let folder = URL.applicationSupportDirectory.appending(path: "Drift")
        // Without storage nothing said could be kept, so there is no useful way to carry on.
        store = try! Store(url: isDemo ? nil : folder.appending(path: "drift.sqlite3"))
        var held: Profile = store.fact("profile") ?? Profile()
        var quiet: Date? = store.fact("quietUntil")
        var isReady = (store.fact("setup") ?? 0) >= Self.setup
        var mac: String? = store.fact("macName")
        var reached: Date? = store.fact("lastSync")
        var written: [String: Review] = [:]
        #if DEBUG
        if isDemo {
            let demo = Demo.week()
            for entry in demo.entries { try? store.save(entry) }
            (held, quiet, isReady, mac, reached, written) = (demo.profile, nil, Demo.setupStep == nil, "MacBook Pro", .now, demo.reviews)
        }
        #endif
        seenReveal = isDemo || store.fact("seenReveal") == true
        profile = held
        quietUntil = quiet
        ready = isReady
        macName = mac
        lastSync = reached
        reviews = written
        pairing = isDemo ? nil : Keychain.pairing
        tide = Tide(rule: TideRule(profile: held, lastAnswer: isDemo ? .now.addingTimeInterval(-540) : nil, quietUntil: quiet), demo: isDemo)
        let kept = (try? store.entries(from: .now.addingTimeInterval(-400 * 86400), to: .now.addingTimeInterval(86400))) ?? []
        entries = kept
        #if DEBUG
        if isDemo { try? store.save(Demo.uses(kept)) }
        #endif
        uses = (try? store.uses(from: .now.addingTimeInterval(-62 * 86400), to: .distantFuture)) ?? []
        screenTime = isDemo ? ScreenTimeStatus(state: .ready) : store.fact("screenTime")
        isle = Self.isle(kept, held)
        if pairing == nil, !isDemo { sync = .unpaired }
    }

    // MARK: Time

    /// The time the next answer covers. After a long silence it is only the last interval; the hole shows in Day.
    var window: Window {
        let now = Date.now
        let today = Day(containing: now)
        let step = Double(profile.interval) * 60
        let covered = entries.last { $0.end > today.start }?.covered
        let start = covered.map { now.timeIntervalSince($0) > 2 * 3600 ? now.addingTimeInterval(-step) : $0 }
        return Window(start: min(start ?? max(today.start, now.addingTimeInterval(-step)), now.addingTimeInterval(-60)), end: now)
    }

    func entries(in day: Day) -> [Entry] {
        entries.filter { $0.end > day.start && ($0.start < day.end || $0.segments.contains { $0.start < day.end }) }
    }

    func report(_ days: [Day]) -> Report {
        let first = days[0].start.addingTimeInterval(-86400)
        // A single day from the trial run still shows what was said.
        let trial = days.count == 1 && days[0] < Day(containing: profile.began)
        return Report(entries: entries.filter { $0.end > first }, days: days, profile: profile, trial: trial)
    }

    func screen(_ days: [Day]) -> ScreenReport {
        ScreenReport(uses: uses.filter { $0.end > days[0].start }, entries: days.flatMap(entries(in:)), days: days, profile: profile)
    }

    var isLocked: Bool { tide.locked }
    /// The lock works in this build, but no apps were ever picked for it.
    var wantsApps: Bool {
        #if DEBUG
        if isDemo { return Demo.stage == "unpicked" }
        #endif
        return tide.available && !tide.state.hasApps
    }
    var tideLevel: Double {
        #if DEBUG
        if let level = Demo.tide { return level }
        #endif
        return isLocked ? 1 : 0.82 * tide.state.rule.level(at: .now)
    }
    var nextCheckIn: Date? { profile.nextSlot(after: max(.now, profile.began)) }
    var canRepeat: Bool { entries.last.map { $0.end > Day(containing: .now).start && !$0.segments.isEmpty } ?? false }

    /// Which day of the audit this is, from 1. Zero or less is the trial run before it.
    var auditDay: Int { Self.auditDay(profile) }

    private static func auditDay(_ profile: Profile) -> Int {
        (Calendar.current.dateComponents([.day], from: Day(containing: profile.began).start, to: Day(containing: .now).start).day ?? 0) + 1
    }

    // MARK: The island

    private static func isle(_ entries: [Entry], _ profile: Profile) -> Isle {
        let today = Day(containing: .now), number = auditDay(profile)
        #if DEBUG
        if let built = Demo.built { return built }
        #endif
        return Isle(audit: Report(entries: entries, days: today.trailing(min(400, max(1, number))), profile: profile),
                    today: Report(entries: entries.filter { $0.end > today.start }, days: [today], profile: profile, trial: number < 1))
    }

    private func rebuild(after delay: Double = 0) {
        Task {
            if delay > 0 { try? await Task.sleep(for: .seconds(delay)) }
            guard listening == nil else { return }
            let new = Self.isle(entries, profile)
            guard new != isle else { return }
            if let thing = Thing.allCases.last(where: { new.things.contains($0) && !isle.things.contains($0) }) { arrived = thing }
            isle = new
        }
    }

    /// The first seven days, once they are over.
    var sevenDays: Report? {
        guard auditDay > 7 else { return nil }
        let report = report(Day(containing: profile.began).adding(6).trailing(7))
        return report.accounted >= 60 ? report : nil
    }

    func reveal() {
        revealing = true
        seenReveal = true
        if !isDemo { try? store.set("seenReveal", true) }
    }

    // MARK: Answers

    func listen(_ window: Window? = nil, typing: Bool = false) {
        guard ready, listening == nil else { return }
        Nudges.clear()
        self.typing = typing
        listening = window ?? self.window
    }

    @discardableResult
    func log(_ words: String, over window: Window, send: Bool = true) -> UUID? {
        let words = words.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !words.isEmpty else { return nil }
        let entry = Entry(start: window.start, end: window.end, transcript: words)
        put(entry, send: send)
        spoke()
        return entry.id
    }

    /// Something was said, so the tide goes out.
    private func spoke() {
        tide.change { $0.rule.lastAnswer = .now; $0.trying = false }
        arrived = nil
        Live.show(self)
    }

    func rate(_ entry: Entry, _ rating: WritableKeyPath<Entry, Int?>, _ value: Int) {
        var entry = entry
        change(&entry, send: false) { $0[keyPath: rating] = value }
    }

    func answer(_ words: String, for entry: Entry) {
        var entry = entry
        change(&entry) { $0.answer(words) }
    }

    /// Carries the last activity on, without asking the Mac.
    func logSame() {
        guard let last = entries.flatMap(\.segments).max(by: { $0.end < $1.end }) else { return }
        let window = window
        let segment = Segment(start: window.start, end: window.end, title: last.title, category: last.category, project: last.project)
        put(Entry(start: window.start, end: window.end, transcript: "Same as before", state: .sorted, segments: [segment], reply: "Still on it: \(last.title)."))
        spoke()
    }

    func replace(_ segment: Segment, in entry: Entry) {
        var entry = entry
        if let at = entry.segments.firstIndex(where: { $0.id == segment.id }) { entry.segments[at] = segment } else { entry.segments.append(segment) }
        entry.segments.sort { $0.start < $1.start }
        change(&entry) { $0.edited = true; $0.state = .sorted }
    }

    func remove(_ segment: Segment, from entry: Entry) {
        var entry = entry
        entry.segments.removeAll { $0.id == segment.id }
        change(&entry) { $0.edited = true; $0.deleted = $0.segments.isEmpty }
    }

    func remove(_ entry: Entry) {
        var entry = entry
        change(&entry) { $0.deleted = true }
    }

    func retry(_ entry: Entry) {
        var entry = entry
        change(&entry) { $0.state = .waiting; $0.reply = nil }
    }

    private func change(_ entry: inout Entry, send: Bool = true, _ edit: (inout Entry) -> Void) {
        edit(&entry)
        entry.version += 1
        put(entry, send: send)
    }

    private func put(_ entry: Entry, send: Bool = true) {
        do { try store.save(entry, unsent: true) }
        catch { notice = "Couldn’t save that. \(error.localizedDescription)"; return }
        show(entry)
        if send { syncNow() }
    }

    private func show(_ entry: Entry) {
        withAnimation(.snappy) {
            entries.removeAll { $0.id == entry.id }
            guard !entry.deleted else { return }
            entries.insert(entry, at: (entries.lastIndex { $0.end <= entry.end } ?? -1) + 1)
        }
        rebuild()
    }

    // MARK: Settings

    func update(_ change: (inout Profile) -> Void) {
        let before = profile
        change(&profile)
        guard profile != before else { return }
        if !isDemo { try? store.set("profile", profile) }
        if before.slots != profile.slots { reschedule() }
        rebuild()
        syncNow()
    }

    /// Starts the audit on that day. Anything said before it is a trial and stays out of the stats.
    func finishSetup(starting day: Day) {
        profile.began = day.start
        try? store.set("profile", profile)
        try? store.set("setup", Self.setup)
        withAnimation { ready = true }
        reschedule()
        syncNow()
    }

    func quiet(until date: Date?) {
        quietUntil = date
        try? store.set("quietUntil", date)
        reschedule()
    }

    private func reschedule() {
        guard ready, !isDemo else { return }
        let profile = profile, quiet = max(quietUntil ?? .distantPast, profile.began)
        tide.change(daily: true) { $0.rule.profile = profile; $0.rule.quietUntil = quietUntil }
        Task { await Nudges.schedule(profile, quietUntil: quiet) }
        Live.show(self)
    }

    func cameForward() {
        Nudges.clear()
        if let quietUntil, quietUntil <= .now { quiet(until: nil) } else { reschedule() }
        tide.refresh()
        rebuild()
        if ready { LiveSky.shared.refresh() }
        if tide.locked, TideStore.takeKnock() { tab = .now; listen() }
        syncNow()
    }

    // MARK: The Mac

    var isPaired: Bool { pairing != nil || isDemo }
    var unsorted: Int { entries.count { $0.state == .waiting } }

    func open(_ url: URL) {
        if url.host() == "talk" { tab = .now; listen(); return }
        guard let pairing = Pairing(url: url) else { return }
        // Any page can open a link, so a new Mac never takes over from the old one without a yes.
        if let known = self.pairing, known.key != pairing.key { proposed = pairing } else { pair(pairing) }
    }

    func pair(_ pairing: Pairing) {
        guard Keychain.save(pairing) else { notice = "Couldn’t keep the pairing on this iPhone."; return }
        self.pairing = pairing
        sync = .idle
        syncNow()
    }

    func syncNow() {
        guard pairing != nil else { return }
        guard syncing == nil else { return }
        // Buys a little time to send what was just said when the app is on its way out.
        let hold = UIApplication.shared.beginBackgroundTask(withName: "Send to Mac")
        syncing = Task {
            await exchange()
            syncing = nil
            UIApplication.shared.endBackgroundTask(hold)
            // Something may have been said between the last send and now.
            if sync == .idle, (try? store.unsent(limit: 1).isEmpty) == false { syncNow() }
        }
    }

    /// Waits for the round in progress, or one new round.
    func syncAndWait() async {
        syncNow()
        await syncing?.value
    }

    private func exchange() async {
        guard let pairing else { return }
        sync = .working
        var rounds = 0
        do {
            while rounds < 90 {
                rounds += 1
                let push = try store.unsent()
                let server: String? = store.fact("server")
                let reply = try await Link.send(Request(push: push, since: store.fact("since") ?? 0, server: server, profile: profile, usesSince: store.fact("usesSince") ?? 0), to: pairing)
                if server != reply.server {
                    // A Mac that hasn’t seen this phone before gets everything.
                    if server != nil { try store.markAllUnsent() }
                    try store.set("server", reply.server)
                }
                try store.markSent(push)
                for entry in reply.entries where try store.merge(entry) { show(entry) }
                try store.set("since", reply.rev)
                if let new = reply.uses, let rev = reply.usesRev {
                    if !new.isEmpty {
                        try store.save(new)
                        uses = try store.uses(from: .now.addingTimeInterval(-62 * 86400), to: .distantFuture)
                    }
                    try store.set("usesSince", rev)
                }
                if let status = reply.screenTime { screenTime = status; try? store.set("screenTime", status) }
                macName = reply.name
                lastSync = .now
                trouble = reply.trouble
                try? store.set("macName", reply.name)
                try? store.set("lastSync", lastSync)
                if reply.more || (try? store.unsent(limit: 1).isEmpty) == false { continue }
                guard reply.waiting > 0, reply.trouble == nil, UIApplication.shared.applicationState != .background else { break }
                try await Task.sleep(for: .milliseconds(1200))
            }
            sync = .idle
        } catch { sync = .away }
    }

    /// The written read-out for a stretch of days. The last one stays while a new one is written.
    func fetchReview(_ scope: ReviewScope) async {
        if reviews[scope.name] == nil, let kept: Review = store.fact(scope.name) { reviews[scope.name] = kept }
        guard let pairing, !askingFor.contains(scope.name) else { return }
        askingFor.insert(scope.name)
        defer { askingFor.remove(scope.name) }
        await syncAndWait()
        let request = Request(since: store.fact("since") ?? 0, server: store.fact("server"), profile: profile, review: scope)
        guard let review = try? await Link.send(request, to: pairing, timeout: 60).review else { return }
        try? store.set(scope.name, review)
        withAnimation { reviews[scope.name] = review }
    }
}

enum Keychain {
    private static let query: [CFString: Any] = [kSecClass: kSecClassGenericPassword, kSecAttrService: TideStore.id, kSecAttrAccount: "pairing"]

    static var pairing: Pairing? {
        var found: AnyObject?
        guard SecItemCopyMatching(query.merging([kSecReturnData: true]) { $1 } as CFDictionary, &found) == errSecSuccess,
              let data = found as? Data else { return nil }
        return try? JSONDecoder().decode(Pairing.self, from: data)
    }

    static func save(_ pairing: Pairing) -> Bool {
        guard let data = try? JSONEncoder().encode(pairing) else { return false }
        SecItemDelete(query as CFDictionary)
        let item = query.merging([kSecValueData: data, kSecAttrAccessible: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly]) { $1 }
        return SecItemAdd(item as CFDictionary, nil) == errSecSuccess
    }
}
