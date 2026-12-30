import Foundation

/// When the scrolling apps are locked. A check-in that goes unanswered past its grace brings the tide in, and it stays in
/// until something is said. The app and its extensions all decide from this, so a late or repeated wake-up changes nothing.
public struct TideRule: Codable, Hashable, Sendable {
    public var profile: Profile
    /// Minutes after a check-in before the apps lock.
    public var grace: Int
    public var lastAnswer: Date?
    public var quietUntil: Date?

    public init(profile: Profile, grace: Int = 5, lastAnswer: Date? = nil, quietUntil: Date? = nil) {
        self.profile = profile
        self.grace = grace
        self.lastAnswer = lastAnswer
        self.quietUntil = quietUntil
    }

    /// Speaking up a little before a check-in answers it too.
    private func isAnswered(_ slot: Date) -> Bool {
        guard let lastAnswer else { return false }
        return lastAnswer >= slot.addingTimeInterval(-Double(profile.interval) * 30)
    }

    private func counts(_ slot: Date) -> Bool { slot >= profile.began && slot >= quietUntil ?? .distantPast }

    private func slots(around date: Date, _ days: ClosedRange<Int>, _ calendar: Calendar) -> [Date] {
        let midnight = calendar.startOfDay(for: date)
        return days.flatMap { offset -> [Date] in
            guard let day = calendar.date(byAdding: .day, value: offset, to: midnight) else { return [] }
            return profile.slots.compactMap { calendar.date(bySettingHour: $0 / 60 % 24, minute: $0 % 60, second: 0, of: day) }
        }.filter(counts)
    }

    /// The check-in that locked the apps, or nil when they are free.
    public func missed(at now: Date, calendar: Calendar = .current) -> Date? {
        let due = slots(around: now, -1...0, calendar).last { $0.addingTimeInterval(Double(grace) * 60) <= now }
        return due.flatMap { isAnswered($0) ? nil : $0 }
    }

    /// The check-in that wants an answer now, from the moment it is due until something is said.
    public func waiting(at now: Date, calendar: Calendar = .current) -> Date? {
        missed(at: now, calendar: calendar) ?? slots(around: now, -1...0, calendar).last { $0 <= now }.flatMap { isAnswered($0) ? nil : $0 }
    }

    /// The next check-in that hasn't been answered ahead of time.
    public func upcoming(after now: Date, calendar: Calendar = .current) -> Date? {
        slots(around: now, 0...2, calendar).first { $0 > now && !isAnswered($0) }
    }

    /// The next moment the apps lock if nothing is said.
    public func deadline(after now: Date, calendar: Calendar = .current) -> Date? {
        slots(around: now, 0...2, calendar).first { !isAnswered($0) && $0.addingTimeInterval(Double(grace) * 60) > now }?
            .addingTimeInterval(Double(grace) * 60)
    }

    /// How far the water has come, 0 just after an answer and 1 when the apps lock.
    public func level(at now: Date, calendar: Calendar = .current) -> Double {
        if missed(at: now, calendar: calendar) != nil { return 1 }
        guard let deadline = deadline(after: now, calendar: calendar) else { return 0 }
        let span = Double(profile.interval + grace) * 60
        return min(1, max(0, 1 - deadline.timeIntervalSince(now) / span))
    }
}
