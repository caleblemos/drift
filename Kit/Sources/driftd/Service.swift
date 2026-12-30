import CryptoKit
import DriftKit
import Foundation

/// The Mac side: keeps every entry, sorts new ones one at a time and writes the read-outs.
actor Service {
    static let sorter = "claude-haiku-5-5"
    static let writer = "claude-sonnet-5-6"

    let store: Store
    private let folder: URL
    private let id: String
    private var sorting = false
    private var trouble: String?
    private var retryAt = Date.distantPast
    private var retryDelay: TimeInterval = 30
    /// Answers that made no sense, by entry.
    private var misses: [UUID: Int] = [:]

    init(folder: URL) throws {
        self.folder = folder
        for name in ["days", "work"] {
            try FileManager.default.createDirectory(at: folder.appending(path: name), withIntermediateDirectories: true)
        }
        store = try Store(url: folder.appending(path: "drift.sqlite3"))
        if let known: String = store.fact("server") { id = known }
        else {
            id = UUID().uuidString
            try store.set("server", id)
        }
    }

    func answer(_ request: Request) async throws -> Reply {
        for entry in request.push { try store.accept(entry) }
        for day in Set(request.push.map { Day(containing: $0.end) }) { try? export(day) }
        try store.set("profile", request.profile)
        // Someone is looking, so don’t sit out a long wait.
        if trouble != nil { retryAt = min(retryAt, .now.addingTimeInterval(10)) }
        wake()
        let changed = try store.changed(since: request.server == id ? request.since : 0)
        var reply = Reply(server: id, name: Host.current().localizedName ?? "Mac", rev: changed.rev, entries: changed.entries,
                          more: changed.entries.count == 200, waiting: try store.waiting().count, trouble: trouble)
        if let since = request.usesSince {
            let seen = try store.uses(since: request.server == id ? since : 0)
            (reply.uses, reply.usesRev, reply.screenTime) = (seen.uses, seen.rev, store.fact("screenTime"))
            if seen.uses.count == 4000 { reply.more = true }
        }
        if let scope = request.review { reply.review = try? await review(scope, request.profile) }
        return reply
    }

    // MARK: Sorting

    func wake() {
        guard !sorting else { return }
        sorting = true
        Task { await sortAll() }
    }

    private func sortAll() async {
        defer { sorting = false }
        while let entry = try? store.waiting().first {
            let pause = retryAt.timeIntervalSinceNow
            if pause > 0 { try? await Task.sleep(for: .seconds(min(pause, 5))); continue }
            do {
                try store.finish(try await sort(entry))
                misses[entry.id] = nil
                trouble = nil
                retryDelay = 30
                try? export(Day(containing: entry.end))
            } catch let error as Claude.Unavailable {
                trouble = error.localizedDescription
                log("Claude unavailable: \(error.localizedDescription)")
                retryAt = .now.addingTimeInterval(retryDelay)
                retryDelay = min(retryDelay * 2, 900)
            } catch {
                misses[entry.id, default: 0] += 1
                log("Couldn’t sort \(entry.id): \(error)")
                if misses[entry.id]! >= 3 {
                    var failed = entry
                    failed.state = .failed
                    try? store.finish(failed)
                    misses[entry.id] = nil
                }
            }
        }
    }

    private func sort(_ entry: Entry) async throws -> Entry {
        let recent = try store.entries(from: entry.end.addingTimeInterval(-45 * 86400), to: entry.end.addingTimeInterval(86400))
        let floor = Sorting.floor(for: entry, among: recent)
        guard entry.end.timeIntervalSince(floor) >= 60 else {
            var covered = entry
            covered.state = .sorted
            covered.reply = "That time was already logged. Tap it in Day to change it."
            return covered
        }
        let named = Dictionary(grouping: recent.flatMap(\.segments).compactMap(\.project)) { $0 }.sorted { $0.value.count > $1.value.count }
        let examples = recent.filter { $0.edited && !$0.transcript.isEmpty && !$0.segments.isEmpty }.suffix(10)
        let before = recent.flatMap(\.segments).filter { $0.end <= entry.end && $0.end > entry.end.addingTimeInterval(-8 * 3600) }
            .sorted { $0.start < $1.start }.suffix(4)
        let prompt = Sorting.prompt(for: entry, floor: floor, before: Array(before), projects: named.prefix(40).map(\.key), examples: Array(examples),
                                    uses: try store.uses(from: floor, to: entry.end))
        let data = try await Claude.ask(prompt, system: Sorting.system, model: Self.sorter, schema: Sorting.schema, folder: folder.appending(path: "work"))
        let answer = try JSONDecoder().decode(Sorting.Answer.self, from: data)
        var sorted = entry
        sorted.segments = Sorting.place(answer, on: entry, floor: floor)
        guard answer.segments.isEmpty || !sorted.segments.isEmpty else { throw CocoaError(.coderInvalidValue) }
        sorted.reply = String(answer.reply.prefix(120))
        let question = answer.question?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        sorted.question = question.isEmpty || entry.transcript.contains("\nAsked: ") ? nil : String(question.prefix(120))
        sorted.state = .sorted
        return sorted
    }

    // MARK: Read-outs

    private func review(_ scope: ReviewScope, _ profile: Profile) async throws -> Review? {
        guard let last = Day(key: scope.day), (1...366).contains(scope.count) else { return nil }
        let days = last.trailing(scope.count)
        let entries = try store.entries(from: days[0].start, to: last.end)
        let segments = entries.flatMap(\.segments)
        guard segments.reduce(0, { $0 + $1.minutes }) >= 60 else { return nil }
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        let basis = SHA256.hash(data: try encoder.encode(segments) + Data("\(profile.claim)".utf8)).prefix(8).map { String(format: "%02x", $0) }.joined()
        if let known: Review = store.fact(scope.name), known.basis == basis { return known }
        let report = Report(entries: entries, days: days, profile: profile)
        let text = try await Claude.ask(Review.facts(report, entries: entries), system: Review.system, model: Self.writer, folder: folder.appending(path: "work"))
        let review = Review(text: String(decoding: text, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines), basis: basis)
        guard !review.text.isEmpty else { return nil }
        try store.set(scope.name, review)
        return review
    }

    // MARK: Files

    /// One readable page a day, for people and agents that would rather not open a database.
    private func export(_ day: Day) throws {
        try Self.page(day, store: store).write(to: folder.appending(path: "days/\(day.key).md"), atomically: true, encoding: .utf8)
    }

    static func page(_ day: Day, store: Store) throws -> String {
        let entries = try store.entries(from: day.start, to: day.end)
        let report = Report(entries: entries, days: [day], profile: store.fact("profile") ?? Profile(), trial: true)
        var lines = ["# \(day.start.formatted(date: .complete, time: .omitted))", ""]
        lines.append(Kind.allCases.map { "\($0.label) \(report.total($0).asDuration)" }.joined(separator: " · "))
        lines.append("")
        for entry in entries {
            for s in entry.segments {
                let time = "\(s.start.formatted(date: .omitted, time: .shortened)) to \(s.end.formatted(date: .omitted, time: .shortened))"
                lines.append("- \(time) · **\(s.title)** · \(s.category.label)" + (s.project.map { " · \($0)" } ?? ""))
            }
            if !entry.transcript.isEmpty { lines.append("  > \(entry.transcript.replacingOccurrences(of: "\n", with: " "))") }
        }
        let screen = ScreenReport(uses: try store.uses(from: day.start, to: day.end), entries: entries, days: [day], profile: report.profile)
        if !screen.apps.isEmpty {
            lines += ["", "Phone \(screen.average.asDuration), scrolling \(screen.scrolling.asDuration), not mentioned \(screen.unsaid.asDuration)", ""]
            lines += screen.apps.prefix(12).map { "- \($0.name) \($0.minutes.asDuration)" }
        }
        return lines.joined(separator: "\n") + "\n"
    }
}

func log(_ words: String) {
    FileHandle.standardError.write(Data("\(Date.now.ISO8601Format()) \(words)\n".utf8))
}
