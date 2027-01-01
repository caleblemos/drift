import DeviceActivity
import DriftKit
import ExtensionKit
import ManagedSettings
import SwiftUI

/// The only place iOS shows an app Screen Time numbers. It can read what Drift shares with it, but can't save or send anything.
@main
struct DriftReport: DeviceActivityReportExtension {
    var body: some DeviceActivityReportScene {
        DaysScene { ScreenDays(report: $0) }
        DayScene { ScreenDay(report: $0) }
    }
}

struct DaysScene: DeviceActivityReportScene {
    let context = DeviceActivityReport.Context.days
    let content: (ScreenReport) -> ScreenDays
    func makeConfiguration(representing data: DeviceActivityResults<DeviceActivityData>) async -> ScreenReport { await ScreenReport(data) }
}

struct DayScene: DeviceActivityReportScene {
    let context = DeviceActivityReport.Context.day
    let content: (ScreenReport) -> ScreenDay
    func makeConfiguration(representing data: DeviceActivityResults<DeviceActivityData>) async -> ScreenReport { await ScreenReport(data) }
}

extension ScreenReport {
    init(_ data: DeviceActivityResults<DeviceActivityData>) async {
        let tide = TideStore.load()
        var hours = [PhoneHour](), asked: DateInterval?
        for await person in data {
            if case let .hourly(span) = person.segmentInterval { asked = span }
            for await segment in person.activitySegments {
                var apps = [PhoneHour.App](), pickups = segment.totalPickupsWithoutApplicationActivity
                for await category in segment.categories {
                    let picked = category.category.token.map { tide?.apps.categoryTokens.contains($0) == true } ?? false
                    for await use in category.applications {
                        let id = use.application.bundleIdentifier ?? ""
                        pickups += use.numberOfPickups
                        apps.append(.init(name: use.application.localizedDisplayName ?? Apps.name(id), minutes: use.totalActivityDuration / 60,
                                          isFeed: picked || Apps.isFeed(id) || use.application.token.map { tide?.apps.applicationTokens.contains($0) == true } ?? false))
                    }
                }
                hours.append(PhoneHour(start: segment.dateInterval.start, minutes: segment.totalActivityDuration / 60, pickups: pickups, longest: segment.longestActivity, apps: apps))
            }
        }
        // iOS can hand back a span it has trimmed, so the days come from the app where it left them.
        let first = Day(containing: asked?.start ?? .now), last = Day(containing: asked.map { $0.end.addingTimeInterval(-1) } ?? .now)
        var days = [first]
        while let day = days.last, day < last { days.append(day.adding(1)) }
        self.init(hours: hours, days: days, profile: tide?.rule.profile ?? Profile())
    }
}
