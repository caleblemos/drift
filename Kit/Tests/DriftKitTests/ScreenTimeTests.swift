import Foundation
import Testing
@testable import DriftKit

private let base = Date(timeIntervalSinceReferenceDate: 820_000_000)
private func after(_ minutes: Double) -> Date { base.addingTimeInterval(minutes * 60) }

private func bytes<T>(_ value: T) -> Data { withUnsafeBytes(of: value) { Data($0) } }

/// An "app in focus" record, with a field Drift doesn't know about in front.
private func change(_ minutes: Double, _ app: String, _ front: Bool) -> Data {
    Data([0x08, 0x96, 0x01, 0x18, front ? 1 : 0, 0x21]) + bytes((base.timeIntervalSinceReferenceDate + minutes * 60).bitPattern) + Data([0x32, UInt8(app.utf8.count)]) + Data(app.utf8)
}

private func newer(_ records: [Data], deleted: Set<Int> = []) -> Data {
    var body = Data(), index = Data()
    for (i, record) in records.enumerated() {
        body += bytes(ScreenTimeFiles.checksum(record)) + bytes(Int32(0)) + record
        index += bytes(Int32(body.count)) + bytes(Int32(deleted.contains(i) ? 3 : 1)) + bytes(0.0)
        while body.count % 4 != 0 { body.append(0) }
    }
    index += bytes(Int32(0)) + bytes(Int32(0)) + bytes(0.0)
    return Data("SEGB".utf8) + bytes(Int32(records.count + 1)) + bytes(0.0) + Data(count: 16) + body + index
}

private func older(_ records: [Data]) -> Data {
    var body = Data()
    for record in records {
        body += bytes(Int32(record.count)) + bytes(Int32(1)) + bytes(0.0) + bytes(0.0) + bytes(ScreenTimeFiles.checksum(record)) + bytes(Int32(0)) + record
        while (body.count + 56) % 8 != 0 { body.append(0) }
    }
    return bytes(UInt32(body.count + 56)) + Data(count: 48) + Data("SEGB".utf8) + body
}

private let instagram = "com.burbn.instagram", safari = "com.apple.mobilesafari"
private func use(_ app: String, _ from: Double, _ to: Double, _ device: AppUse.Device = .phone) -> AppUse { AppUse(device: device, app: app, start: after(from), end: after(to)) }

@Suite struct ScreenTimeReading {
    private let day = [change(0, instagram, true), change(5, instagram, false), change(5, safari, true), change(9, "com.apple.springboard.home-screen", true), change(12, instagram, true)]

    @Test func checksumIsTheStandardOne() { #expect(ScreenTimeFiles.checksum(Data("123456789".utf8)) == 0xCBF4_3926) }

    @Test func bothFileVersionsReadTheSame() {
        let want = [use(instagram, 0, 5), use(safari, 5, 9)]
        #expect(ScreenTimeFiles.sessions(in: [newer(day)], device: .phone) == want)
        #expect(ScreenTimeFiles.sessions(in: [older(day)], device: .phone) == want)
    }

    @Test func aSessionCarriesIntoTheNextFile() {
        #expect(ScreenTimeFiles.sessions(in: [newer(Array(day.prefix(1))), older(Array(day.dropFirst()))], device: .phone).first == use(instagram, 0, 5))
    }

    @Test func deletedAndDamagedRecordsAreLeftOut() {
        #expect(ScreenTimeFiles.records(newer(day, deleted: [1])).count == 4)
        var broken = newer(day)
        broken[45] ^= 0xFF
        #expect(ScreenTimeFiles.records(broken).count == 4)
        for length in stride(from: 0, to: broken.count, by: 3) {
            _ = ScreenTimeFiles.sessions(in: [Data(newer(day).prefix(length)), Data(older(day).prefix(length))], device: .phone)
        }
        #expect(ScreenTimeFiles.decode(Data([0x32, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0x01])) == nil)
    }

    @Test func aMissedSwitchIsNotAnAllDaySession() {
        #expect(ScreenTimeFiles.sessions(in: [newer([change(0, safari, true), change(800, safari, false)])], device: .phone).isEmpty)
    }
}

@Suite struct ScreenTimeKeeping {
    @Test func readingTheSameFilesAgainSendsNothingNew() throws {
        let store = try Store(url: nil)
        try store.save([use(instagram, 0, 5), use(safari, 5, 9)])
        let first = try store.uses(since: 0)
        #expect(first.uses.count == 2)
        try store.save([use(instagram, 0, 5), use(safari, 5, 9)])
        #expect(try store.uses(since: first.rev).uses.isEmpty)
        try store.save([use(safari, 5, 9), use(instagram, 20, 30)])
        #expect(try store.uses(since: first.rev).uses == [use(instagram, 20, 30)])
        #expect(try store.uses(from: after(6), to: after(21)) == [use(safari, 5, 9), use(instagram, 20, 30)])
    }

    @Test func pagesDontSkip() throws {
        let store = try Store(url: nil)
        try store.save((0..<25).map { use(safari, Double($0), Double($0) + 0.5) })
        var seen = 0, rev = 0
        while true {
            let page = try store.uses(since: rev, limit: 10)
            if page.uses.isEmpty { break }
            seen += page.uses.count
            rev = page.rev
        }
        #expect(seen == 25)
    }
}

@Suite struct SaidAgainstSeen {
    private func report(_ uses: [AppUse], _ said: [(Double, Double, DriftKit.Category)]) -> ScreenReport {
        let entry = Entry(start: after(0), end: after(60), transcript: "", state: .sorted, segments: said.map { Segment(start: after($0.0), end: after($0.1), title: "x", category: $0.2) })
        return ScreenReport(uses: uses, entries: [entry], days: [Day(containing: base)], profile: Profile(began: .distantPast))
    }

    @Test func scrollingDuringWorkIsUnsaid() {
        let r = report([use(instagram, 10, 22), use(instagram, 40, 46), use(safari, 25, 30), use(instagram, 30, 32, .mac)], [(0, 35, .deep), (35, 60, .drift)])
        #expect(r.unsaid == 12 && r.admitted == 6)
        #expect(abs((r.honesty ?? 0) - 1.0 / 3) < 0.001)
        #expect(r.apps.map(\.name) == ["Instagram", "Safari"] && r.macApps.map(\.name) == ["Instagram"])
        #expect(r.average == 23 && r.scrolling == 18 && r.pickups == 3)
    }

    @Test func daysAndHoursAddUpToTheSame() {
        let day = Day(containing: base), from = day.start.addingTimeInterval(5.75 * 3600)
        let uses = [AppUse(device: .phone, app: instagram, start: from, end: from.addingTimeInterval(1800)),
                    AppUse(device: .phone, app: safari, start: from.addingTimeInterval(-86400), end: from.addingTimeInterval(-86400 + 600)),
                    AppUse(device: .phone, app: "com.apple.control-center", start: from.addingTimeInterval(3600), end: from.addingTimeInterval(3660))]
        let r = ScreenReport(uses: uses, entries: [], days: day.trailing(3), profile: Profile(began: .distantPast))
        #expect(r.bars.map(\.scrolling) == [0, 0, 30] && r.bars.map(\.other) == [0, 10, 0])
        #expect(r.hours[9] == 25 && r.hours[10] == 15 && r.hours.reduce(0, +) == 40)
        #expect(r.latest == from.addingTimeInterval(1800) && r.average == 20)
    }

    @Test func nothingLoggedMeansNothingToCompare() {
        #expect(report([use(instagram, 10, 22)], []).honesty == nil)
        #expect(report([], []).isEmpty)
    }

    @Test func quickReturnsAreOneStretch() {
        #expect(ScreenReport.joined([use(instagram, 0, 5), use(instagram, 5.5, 9), use(instagram, 12, 13)]).map(\.minutes) == [9, 1])
    }

    @Test func theSorterIsToldWhatThePhoneSaw() {
        let entry = Entry(start: after(0), end: after(20), transcript: "worked the whole time")
        let prompt = Sorting.prompt(for: entry, floor: after(0), projects: [], examples: [], uses: [use(instagram, 4, 12), use(safari, 12, 12.4), use(instagram, 30, 40)])
        #expect(prompt.contains("Instagram (scrolling app)") && !prompt.contains("Safari"))
        #expect(prompt.components(separatedBy: "Instagram").count == 2)
        #expect(!Sorting.prompt(for: entry, floor: after(0), projects: [], examples: []).contains("Phone use"))
    }

    @Test func unknownAppsGetAReadableName() {
        #expect(Apps.name("com.acme.PocketPlanner") == "Pocket Planner")
        #expect(Apps.name("com.acme.weather.ios") == "Weather")
        #expect(Apps.name(instagram) == "Instagram")
    }
}
