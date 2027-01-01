import Foundation

/// One hour of the phone being used, as Apple's Screen Time counts it.
public struct PhoneHour: Hashable, Sendable {
    public struct App: Hashable, Sendable {
        public var name: String
        public var minutes: Double
        /// One made for scrolling, or one picked for the lock.
        public var isFeed: Bool
        public init(name: String, minutes: Double, isFeed: Bool) { self.name = name; self.minutes = minutes; self.isFeed = isFeed }
    }

    public var start: Date
    public var minutes: Double
    public var pickups: Int
    public var longest: DateInterval?
    public var apps: [App]

    public init(start: Date, minutes: Double, pickups: Int = 0, longest: DateInterval? = nil, apps: [App] = []) {
        self.start = start
        self.minutes = minutes
        self.pickups = pickups
        self.longest = longest
        self.apps = apps
    }
}

/// Some days on the phone. It is worked out inside Apple's report extension, which can draw it but never send it anywhere.
public struct ScreenReport: Hashable, Sendable {
    public struct Bar: Hashable, Sendable, Identifiable {
        public let day: Day
        public let scrolling: Double
        public let total: Double
        public var id: String { day.id }
    }

    /// One for every day asked for.
    public let bars: [Bar]
    /// Minutes in each hour of the clock, in all.
    public let hours: [Double]
    public let total: Double
    public let scrolling: Double
    public let pickups: Int
    /// Minutes without putting it down.
    public let longest: Double
    /// Scrolling in the hours after the last check-in.
    public let late: Double
    /// Most used first.
    public let apps: [PhoneHour.App]

    public init(hours phone: [PhoneHour], days: [Day], profile: Profile, calendar: Calendar = .current) {
        guard let first = days.first, let last = days.last else { preconditionFailure("No days") }
        let phone = phone.filter { $0.start >= first.start && $0.start < last.end }.sorted { $0.start < $1.start }
        func feeds(_ hour: PhoneHour) -> Double { min(hour.minutes, hour.apps.filter(\.isFeed).reduce(0) { $0 + $1.minutes }) }
        bars = days.map { day in
            let inside = phone.filter { $0.start >= day.start && $0.start < day.end }
            return Bar(day: day, scrolling: inside.reduce(0) { $0 + feeds($1) }, total: inside.reduce(0) { $0 + $1.minutes })
        }
        var clock = [Double](repeating: 0, count: 24)
        for hour in phone { clock[calendar.component(.hour, from: hour.start)] += hour.minutes }
        hours = clock
        total = bars.reduce(0) { $0 + $1.total }
        scrolling = bars.reduce(0) { $0 + $1.scrolling }
        pickups = phone.reduce(0) { $0 + $1.pickups }
        // A stretch over the top of an hour comes in two pieces.
        let stretches = phone.compactMap(\.longest).reduce(into: [DateInterval]()) { found, next in
            if let end = found.last?.end, abs(next.start.timeIntervalSince(end)) < 2 { found[found.count - 1].end = max(end, next.end) } else { found.append(next) }
        }
        longest = (stretches.map(\.duration).max() ?? 0) / 60
        late = phone.filter { hour in
            let day = Day(containing: hour.start, calendar: calendar)
            return hour.start >= calendar.startOfDay(for: day.start).addingTimeInterval(Double(profile.sleep) * 60)
        }.reduce(0) { $0 + feeds($1) }
        apps = Dictionary(grouping: phone.flatMap(\.apps), by: \.name)
            .map { PhoneHour.App(name: $0, minutes: $1.reduce(0) { $0 + $1.minutes }, isFeed: $1.contains(where: \.isFeed)) }
            .filter { $0.minutes >= 1 }.sorted { ($0.minutes, $1.name) > ($1.minutes, $0.name) }
    }
}
