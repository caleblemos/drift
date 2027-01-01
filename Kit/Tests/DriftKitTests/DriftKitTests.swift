import Foundation
#if canImport(Network)
import Network
#endif
import Testing
@testable import DriftKit

private let calendar: Calendar = {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: "America/Los_Angeles")!
    return calendar
}()

private func at(_ day: Int, _ hour: Int, _ minute: Int = 0, _ second: Int = 0) -> Date {
    calendar.date(from: DateComponents(year: 2026, month: 12, day: day, hour: hour, minute: minute, second: second))!
}

private func entry(_ start: Date, _ end: Date, _ pieces: [(Date, Date, String, DriftKit.Category)] = [], project: String? = nil) -> Entry {
    Entry(start: start, end: end, transcript: "two words", timeZone: "America/Los_Angeles", state: pieces.isEmpty ? .waiting : .sorted,
          segments: pieces.map { Segment(start: $0.0, end: $0.1, title: $0.2, category: $0.3, project: project) })
}

private func answer(_ pieces: [(String, String, DriftKit.Category)]) -> Sorting.Answer {
    Sorting.Answer(segments: pieces.map { .init(start: $0.0, end: $0.1, title: "Thing", category: $0.2, project: " ") }, reply: "ok")
}

@Suite struct Days {
    @Test func lateNightBelongsToTheDayBefore() {
        #expect(Day(containing: at(30, 2), calendar: calendar).key == "2026-12-29")
        #expect(Day(containing: at(30, 4), calendar: calendar).key == "2026-12-30")
        #expect(Day(key: "2026-12-29", calendar: calendar)?.start == at(29, 4))
    }

    @Test func trailingCrossesDaylightSaving() {
        let spring = calendar.date(from: DateComponents(year: 2026, month: 3, day: 10, hour: 9))!
        #expect(Day(containing: spring, calendar: calendar).trailing(4, calendar: calendar).map(\.key)
                == ["2026-03-07", "2026-03-08", "2026-03-09", "2026-03-10"])
    }

    @Test func slotsStayUnderTheNotificationLimit() {
        #expect(Profile(interval: 20, wake: 480, sleep: 1320).slots.count == 42)
        #expect(Profile(interval: 15, wake: 360, sleep: 1439).slots.count == Profile.slotLimit)
        let profile = Profile(interval: 20, wake: 480, sleep: 1320)
        #expect(profile.nextSlot(after: at(29, 9, 1), calendar: calendar) == at(29, 9, 20))
        #expect(profile.nextSlot(after: at(29, 23), calendar: calendar) == at(30, 8, 20))
    }
}

@Suite struct Placing {
    @Test func snapsToTheWindowAndKeepsSeconds() {
        let e = entry(at(29, 14, 0, 12), at(29, 14, 40, 31))
        let placed = Sorting.place(answer([("14:00", "14:20", .deep), ("14:20", "14:40", .drift)]), on: e, floor: at(29, 13))
        #expect(placed.map(\.start) == [e.start, at(29, 14, 20, 12)])
        #expect(placed.last?.end == e.end)
        #expect(placed.first?.project == nil)
    }

    @Test func overlapsAndFutureTimeAreCut() {
        let e = entry(at(29, 14), at(29, 15))
        let placed = Sorting.place(answer([("13:00", "14:30", .deep), ("14:10", "14:50", .admin), ("14:50", "16:00", .rest)]), on: e, floor: at(29, 13, 30))
        #expect(placed.first?.start == at(29, 13, 30))
        #expect(zip(placed, placed.dropFirst()).allSatisfy { $0.end <= $1.start })
        // 16:00 hasn't happened yet, so that piece reads as yesterday's and is dropped.
        #expect(placed.allSatisfy { $0.end <= e.end })
    }

    @Test func worksAcrossMidnight() {
        let e = entry(at(29, 23, 30), at(30, 0, 30))
        let placed = Sorting.place(answer([("23:30", "00:10", .deep), ("00:10", "00:30", .drift)]), on: e, floor: at(29, 23, 30))
        #expect(placed.map(\.minutes) == [40, 20])
    }

    @Test func floorIsWhereEarlierEntriesStop() {
        let first = entry(at(29, 9), at(29, 9, 20), [(at(29, 9), at(29, 9, 20), "A", .deep)])
        let next = entry(at(29, 9, 20), at(29, 9, 45))
        #expect(Sorting.floor(for: next, among: [first, next]) == at(29, 9, 20))
        #expect(Sorting.floor(for: first, among: [first, next]) == at(29, 4))
    }
}

@Suite struct Storing {
    @Test func staleAnswersNeverReplaceNewerEdits() throws {
        let store = try Store(url: nil)
        var e = entry(at(29, 9), at(29, 9, 20))
        try store.accept(e)
        var sorted = e
        sorted.state = .sorted
        e.version = 2
        e.transcript = "changed"
        try store.accept(e)
        try store.finish(sorted)
        #expect(try store.entry(e.id)?.state == .waiting)
        #expect(try store.merge(sorted) == false)
        sorted.version = 2
        try store.finish(sorted)
        #expect(try store.waiting().isEmpty)
    }

    @Test func sendingClearsOnlyWhatWasSent() throws {
        let store = try Store(url: nil)
        var e = entry(at(29, 9), at(29, 9, 20))
        try store.save(e, unsent: true)
        let sent = try store.unsent()
        e.version = 2
        try store.save(e, unsent: true)
        try store.markSent(sent)
        #expect(try store.unsent().count == 1)
        try store.markSent([e])
        #expect(try store.unsent().isEmpty)
    }

    @Test func changesPageAndDeletionsTravel() throws {
        let store = try Store(url: nil)
        var items = (0..<5).map { entry(at(29, 9 + $0), at(29, 9 + $0, 20)) }
        for item in items { try store.accept(item) }
        let first = try store.changed(since: 0, limit: 3)
        let second = try store.changed(since: first.rev, limit: 3)
        #expect(first.entries.count == 3 && second.entries.count == 2)
        items[0].deleted = true
        items[0].version = 2
        try store.accept(items[0])
        #expect(try store.all().count == 4)
        #expect(try store.changed(since: second.rev).entries.first?.deleted == true)
    }
}

@Suite struct Stats {
    private let profile = Profile(claim: 8, interval: 20, wake: 8 * 60, sleep: 22 * 60, began: at(28, 0))

    @Test func addsUpADay() {
        let entries = [
            entry(at(28, 9), at(28, 10, 30), [(at(28, 9), at(28, 10, 30), "Build", .deep)], project: "Drift"),
            entry(at(28, 10, 30), at(28, 11, 30), [(at(28, 10, 30), at(28, 11), "Instagram", .drift), (at(28, 11), at(28, 11, 30), "Read", .learning)]),
            entry(at(28, 12), at(28, 13), [(at(28, 12), at(28, 13), "Lunch", .chores)])
        ]
        let report = Report(entries: entries, days: [Day(containing: at(28, 12), calendar: calendar)], profile: profile, now: at(29, 12), calendar: calendar)
        #expect(report.averageWork == 120)
        #expect(report.averageFocus == 120)
        #expect(report.averageDrift == 30)
        #expect(report.gap == 360)
        #expect(report.inflation == 3)
        #expect(report.longestBlock?.minutes == 90 && report.longestBlock?.title == "Drift")
        #expect(report.longBlocks == 1)
        #expect(report.switches == 2)
        #expect(report.sinks.first?.name == "Instagram")
        #expect(report.projects.first?.minutes == 90)
        #expect(report.driftHour == 10)
        #expect(abs(report.coverage - 210.0 / 840) < 0.001)
        #expect(report.expected == 42)
        // (90*100 + 30*85 + 30*0 + 60*40) / 210
        #expect(report.pulse == 66)
    }

    @Test func todayStaysOutOfAveragesWhileItRuns() {
        let entries = [entry(at(28, 9), at(28, 13), [(at(28, 9), at(28, 13), "Build", .deep)]),
                       entry(at(29, 9), at(29, 10), [(at(29, 9), at(29, 10), "Build", .deep)])]
        let days = Day(containing: at(29, 10), calendar: calendar).trailing(2, calendar: calendar)
        let report = Report(entries: entries, days: days, profile: profile, now: at(29, 10), calendar: calendar)
        #expect(report.averageWork == 240)
        #expect(report.total(.work) == 300)
    }

    @Test func workPastMidnightIsSplitAtFour() {
        let late = entry(at(29, 3), at(29, 5), [(at(29, 3), at(29, 5), "Build", .deep)])
        let days = Day(containing: at(29, 12), calendar: calendar).trailing(2, calendar: calendar)
        let report = Report(entries: [late], days: days, profile: profile, now: at(30, 12), calendar: calendar)
        #expect(report.days.map(\.work) == [60, 60])
    }

    @Test func emptyIsQuiet() {
        let report = Report(entries: [], days: Day(containing: at(29, 12), calendar: calendar).trailing(7, calendar: calendar), profile: profile, now: at(29, 12), calendar: calendar)
        #expect(report.isEmpty && report.pulse == nil && report.inflation == nil && report.bestHour == nil)
    }
}

@Suite struct Linking {
    @Test func pairingSurvivesItsLink() throws {
        let pairing = Pairing(key: Pairing.newKey(), hosts: ["home.example", "100.1.2.3"], port: 4000)
        #expect(Pairing(url: pairing.url) == pairing)
        #expect(Pairing(url: URL(string: "drift://pair?key=short&host=a")!) == nil)
    }

    @Test func aMessageSaysHowLongItIs() {
        #expect(Link.length(Link.framed(Data(count: 70_000)).prefix(4)) == 70_000)
        #expect(Link.length(Data([0, 0, 0, 0])) == nil && Link.length(Data([0xFF, 0xFF, 0xFF, 0xFF])) == nil)
    }

    #if canImport(Network)
    @Test func onlyTheRightKeyGetsAnAnswer() async throws {
        let key = Pairing.newKey()
        let port = UInt16.random(in: 20000...50000)
        let listener = try Link.listen(key: key, port: port) { request in
            Reply(server: "s", name: "server", rev: request.push.count, entries: request.push, more: false, waiting: 0)
        }
        defer { listener.cancel() }
        try await Task.sleep(for: .milliseconds(200))
        let many = (0..<200).map { _ in
            Entry(start: at(29, 9), end: at(29, 10), transcript: String(repeating: "words and more ", count: 200))
        }
        let reply = try await Link.send(Request(push: many, profile: Profile()), to: Pairing(key: key, hosts: ["127.0.0.1"], port: port))
        #expect(reply.entries == many)
        await #expect(throws: LinkError.self) {
            try await Link.send(Request(profile: Profile()), to: Pairing(key: Pairing.newKey(), hosts: ["127.0.0.1"], port: port))
        }
    }
    #endif
}

@Suite struct Tides {
    private func rule(_ answer: Date?, quiet: Date? = nil, began: Date = at(28, 4)) -> TideRule {
        TideRule(profile: Profile(interval: 20, wake: 480, sleep: 1320, began: began), grace: 5, lastAnswer: answer, quietUntil: quiet)
    }

    @Test func locksAfterGraceAndStaysUntilAnswered() {
        let r = rule(at(29, 9, 1))
        #expect(r.missed(at: at(29, 9, 24, 59), calendar: calendar) == nil)
        #expect(r.missed(at: at(29, 9, 25), calendar: calendar) == at(29, 9, 20))
        #expect(r.missed(at: at(29, 15), calendar: calendar) != nil)
        #expect(rule(at(29, 15)).missed(at: at(29, 15), calendar: calendar) == nil)
    }

    @Test func waitsOnlyFromTheCheckInUntilTheAnswer() {
        let r = rule(at(29, 9, 1))
        #expect(r.waiting(at: at(29, 9, 19, 59), calendar: calendar) == nil)
        #expect(r.upcoming(after: at(29, 9, 19, 59), calendar: calendar) == at(29, 9, 20))
        #expect(r.waiting(at: at(29, 9, 20), calendar: calendar) == at(29, 9, 20))
        #expect(r.waiting(at: at(29, 9, 26), calendar: calendar) == at(29, 9, 20))
        #expect(rule(at(29, 9, 22)).waiting(at: at(29, 9, 23), calendar: calendar) == nil)
        #expect(rule(at(29, 9, 12)).upcoming(after: at(29, 9, 13), calendar: calendar) == at(29, 9, 40))
        #expect(rule(nil, quiet: at(29, 12)).waiting(at: at(29, 9, 23), calendar: calendar) == nil)
        #expect(rule(nil, quiet: at(29, 12)).upcoming(after: at(29, 9, 23), calendar: calendar) == at(29, 12))
    }

    @Test func answeringALittleEarlyCounts() {
        #expect(rule(at(29, 9, 12)).missed(at: at(29, 9, 30), calendar: calendar) == nil)
        #expect(rule(at(29, 9, 12)).deadline(after: at(29, 9, 13), calendar: calendar) == at(29, 9, 45))
        #expect(rule(at(29, 9, 8)).deadline(after: at(29, 9, 13), calendar: calendar) == at(29, 9, 25))
    }

    @Test func nothingLocksBeforeDayOneOrWhileQuiet() {
        #expect(rule(nil, began: at(30, 4)).missed(at: at(29, 15), calendar: calendar) == nil)
        #expect(rule(nil, began: at(30, 4)).deadline(after: at(29, 15), calendar: calendar) == at(30, 8, 25))
        #expect(rule(at(29, 9), quiet: at(29, 12)).missed(at: at(29, 11), calendar: calendar) == nil)
        #expect(rule(at(29, 9), quiet: at(29, 12)).missed(at: at(29, 12, 6), calendar: calendar) == at(29, 12))
    }

    @Test func aMissedLastCheckInHoldsOvernight() {
        let r = rule(at(28, 21, 30))
        #expect(r.missed(at: at(29, 7), calendar: calendar) == at(28, 22))
        #expect(rule(at(28, 22)).missed(at: at(29, 7), calendar: calendar) == nil)
        #expect(rule(at(28, 22)).deadline(after: at(28, 23), calendar: calendar) == at(29, 8, 25))
    }

    @Test func waterRisesTowardTheLock() {
        let r = rule(at(29, 9))
        #expect(r.level(at: at(29, 9), calendar: calendar) == 0)
        #expect(abs(r.level(at: at(29, 9, 15), calendar: calendar) - 0.6) < 0.001)
        #expect(r.level(at: at(29, 10), calendar: calendar) == 1)
        #expect(rule(at(28, 22)).level(at: at(28, 23), calendar: calendar) == 0)
    }
}

@Suite struct Asking {
    @Test func answersGoBackToBeSorted() throws {
        var e = entry(at(29, 9), at(29, 9, 20))
        e.state = .sorted
        e.question = "Which project?"
        e.answer("Northline")
        #expect(e.state == .waiting && e.question == nil && e.said == "two words")
        #expect(e.transcript.hasSuffix("Asked: Which project?\nAnswer: Northline"))
    }

    @Test func entriesFromTheFirstVersionStillOpen() throws {
        var old = try #require(try JSONSerialization.jsonObject(with: JSONEncoder().encode(entry(at(29, 9), at(29, 9, 20)))) as? [String: Any])
        for key in ["focus", "plan", "question"] { old[key] = nil }
        let e = try JSONDecoder().decode(Entry.self, from: JSONSerialization.data(withJSONObject: old))
        #expect(e.focus == nil && e.question == nil)
    }

    @Test func theTrialStaysOutOfTheStats() {
        var trial = entry(at(29, 21), at(29, 22), [(at(29, 21), at(29, 22), "Build", .deep)])
        trial.focus = 3
        let profile = Profile(began: at(30, 4))
        let day = Day(containing: at(29, 21), calendar: calendar)
        #expect(Report(entries: [trial], days: [day], profile: profile, now: at(30, 12), calendar: calendar).isEmpty)
        let shown = Report(entries: [trial], days: [day], profile: profile, trial: true, now: at(30, 12), calendar: calendar)
        #expect(shown.total(.work) == 60 && shown.lockedIn == 1 && shown.onPlan == nil)
    }
}

@Suite struct Isles {
    private func isle(_ entries: [Entry], claim: Double = 8) -> Isle {
        let profile = Profile(claim: claim, interval: 60, began: at(28, 4))
        let days = [Day(containing: at(28, 12), calendar: calendar), Day(containing: at(29, 12), calendar: calendar)]
        return Isle(audit: Report(entries: entries, days: days, profile: profile, now: at(29, 23), calendar: calendar),
                    today: Report(entries: entries, days: [days[1]], profile: profile, now: at(29, 23), calendar: calendar))
    }

    @Test func startsBare() {
        #expect(isle([]).things.isEmpty)
        #expect(isle([]).bottles == 0)
    }

    @Test func aLongStretchLightsTheLighthouse() {
        let built = isle([entry(at(29, 9), at(29, 10, 30), [(at(29, 9), at(29, 10, 30), "Import bug", .deep)])])
        #expect(built.things == [.lighthouse])
        #expect(built.goals.first { $0.thing == .hut }?.share == 0.1)
    }

    @Test func workingTheClaimRaisesTheFlag() {
        #expect(isle([entry(at(29, 9), at(29, 11), [(at(29, 9), at(29, 11), "Email", .admin)])], claim: 2).things == [.flag])
    }

    @Test func onlyTodaysDriftWashesUp() {
        let built = isle([entry(at(28, 9), at(28, 12), [(at(28, 9), at(28, 12), "Reels", .drift)]),
                          entry(at(29, 9), at(29, 11, 50), [(at(29, 9), at(29, 11, 50), "Reels", .drift)])])
        #expect(built.bottles == 2)
    }

    @Test func answeringMostOfADayLightsTheFire() {
        let answers = (9...20).map { entry(at(29, $0 - 1), at(29, $0, 1)) }
        #expect(isle(answers).things.contains(.campfire))
        #expect(!isle(Array(answers.prefix(6))).things.contains(.campfire))
    }
}
