import Foundation
import Testing
@testable import DriftKit

@Suite struct PhoneTime {
    private let day = Day(containing: Date(timeIntervalSinceReferenceDate: 820_000_000))
    private func at(_ hour: Double) -> Date { Calendar.current.startOfDay(for: day.start).addingTimeInterval(hour * 3600) }
    private func app(_ name: String, _ minutes: Double, feed: Bool = false) -> PhoneHour.App { .init(name: name, minutes: minutes, isFeed: feed) }

    @Test func daysHoursAndAppsAddUp() {
        let hours = [PhoneHour(start: at(9), minutes: 30, pickups: 4, apps: [app("Instagram", 20, feed: true), app("Safari", 9.5)]),
                     PhoneHour(start: at(10), minutes: 12, pickups: 2, apps: [app("Safari", 12)]),
                     PhoneHour(start: at(-10), minutes: 5, pickups: 1, apps: [app("Mail", 0.4)])]
        let r = ScreenReport(hours: hours, days: day.trailing(3), profile: Profile())
        #expect(r.bars.map(\.total) == [0, 5, 42] && r.bars.map(\.scrolling) == [0, 0, 20])
        #expect(r.total == 47 && r.scrolling == 20 && r.pickups == 7)
        #expect(r.hours[9] == 30 && r.hours[10] == 12 && r.hours.reduce(0, +) == 47)
        #expect(r.apps == [app("Safari", 21.5), app("Instagram", 20, feed: true)])
    }

    @Test func aLateNightBelongsToTheDayItStarted() {
        let hours = [PhoneHour(start: at(21), minutes: 10, apps: [app("TikTok", 10, feed: true)]), PhoneHour(start: at(22), minutes: 10, apps: [app("TikTok", 10, feed: true)]),
                     PhoneHour(start: at(25), minutes: 40, apps: [app("TikTok", 40, feed: true)]), PhoneHour(start: at(28), minutes: 9, apps: [app("TikTok", 9, feed: true)])]
        let r = ScreenReport(hours: hours, days: [day], profile: Profile(sleep: 22 * 60))
        #expect(r.total == 60 && r.late == 50)
    }

    @Test func aStretchOverTheHourIsOne() {
        func stretch(_ from: Double, _ to: Double) -> DateInterval { DateInterval(start: at(from), end: at(to)) }
        let hours = [PhoneHour(start: at(9), minutes: 20, longest: stretch(9.75, 10)), PhoneHour(start: at(10), minutes: 30, longest: stretch(10, 10.5)),
                     PhoneHour(start: at(12), minutes: 40, longest: stretch(12, 12.5))]
        #expect(ScreenReport(hours: hours, days: [day], profile: Profile()).longest == 45)
        #expect(ScreenReport(hours: [], days: [day], profile: Profile()).longest == 0)
    }

    @Test func unknownAppsGetAReadableName() {
        #expect(Apps.name("com.acme.PocketPlanner") == "Pocket Planner")
        #expect(Apps.name("com.acme.weather.ios") == "Weather")
        #expect(Apps.name("com.burbn.instagram") == "Instagram")
    }
}

@Suite struct Wording {
    @Test func timesReadTheSameOnEverySystem() {
        let noon = Calendar.current.date(from: DateComponents(year: 2026, month: 12, day: 30, hour: 13, minute: 5))!
        #expect(noon.plainly(time: .shortened) == "1:05 PM" && noon.plainly(date: .complete) == "Wednesday, December 30, 2026")
    }
}
