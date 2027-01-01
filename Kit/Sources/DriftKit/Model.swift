import Foundation

/// The four ways an hour can go. Every chart colours by these, always in this order.
public enum Kind: String, Codable, CaseIterable, Sendable, Identifiable {
    case work, life, rest, drift
    public var id: Self { self }

    public var label: String {
        switch self {
        case .work: "Work"
        case .life: "Life"
        case .rest: "Rest"
        case .drift: "Drift"
        }
    }
}

public enum Category: String, Codable, CaseIterable, Sendable, Identifiable {
    case deep, learning, meetings, admin, health, people, chores, rest, sleep, drift
    public var id: Self { self }

    public var label: String {
        switch self {
        case .deep: "Deep work"
        case .learning: "Learning"
        case .meetings: "Meetings"
        case .admin: "Admin"
        case .health: "Health"
        case .people: "People"
        case .chores: "Chores"
        case .rest: "Rest"
        case .sleep: "Sleep"
        case .drift: "Drift"
        }
    }

    public var symbol: String {
        switch self {
        case .deep: "hammer"
        case .learning: "book"
        case .meetings: "person.2.wave.2"
        case .admin: "tray"
        case .health: "figure.run"
        case .people: "heart"
        case .chores: "basket"
        case .rest: "leaf"
        case .sleep: "moon.zzz"
        case .drift: "wind"
        }
    }

    public var kind: Kind {
        switch self {
        case .deep, .learning, .meetings, .admin: .work
        case .health, .people, .chores: .life
        case .rest, .sleep: .rest
        case .drift: .drift
        }
    }

    /// Time that moves something forward without a break in attention.
    public var isFocus: Bool { self == .deep || self == .learning }

    /// What a minute adds to the pulse, out of 100. Rest and sleep are left out, so a real break never costs anything.
    var weight: Double? {
        switch self {
        case .deep: 100
        case .learning, .health: 85
        case .meetings, .people: 65
        case .admin: 50
        case .chores: 40
        case .drift: 0
        case .rest, .sleep: nil
        }
    }
}

public struct Segment: Codable, Hashable, Sendable, Identifiable {
    public var id: UUID
    public var start: Date
    public var end: Date
    public var title: String
    public var category: Category
    public var project: String?

    public init(id: UUID = UUID(), start: Date, end: Date, title: String, category: Category, project: String? = nil) {
        self.id = id
        self.start = start
        self.end = end
        self.title = title
        self.category = category
        self.project = project
    }

    public var minutes: Double { max(0, end.timeIntervalSince(start) / 60) }
}

/// One thing said, and what it was sorted into. The phone creates and edits entries; the server only sorts them.
public struct Entry: Codable, Hashable, Sendable, Identifiable {
    public enum State: String, Codable, Sendable { case waiting, sorted, failed }

    public var id: UUID
    public var start: Date
    public var end: Date
    public var transcript: String
    public var timeZone: String
    public var state: State
    public var segments: [Segment]
    public var reply: String?
    /// How it felt, from 1 (gone) to 3 (locked in), and whether it was the plan, from 1 (no) to 3 (yes).
    public var focus: Int?
    public var plan: Int?
    /// Something the server wants to know before it can sort this honestly.
    public var question: String?
    /// Set once the segments were chosen by hand. The server never sorts these again and learns from them.
    public var edited: Bool
    public var deleted: Bool
    /// Goes up with each change on the phone, so a slow answer never overwrites a newer edit.
    public var version: Int

    public init(id: UUID = UUID(), start: Date, end: Date, transcript: String, timeZone: String = TimeZone.current.identifier,
                state: State = .waiting, segments: [Segment] = [], reply: String? = nil, edited: Bool = false,
                deleted: Bool = false, version: Int = 1) {
        self.id = id
        self.start = start
        self.end = end
        self.transcript = transcript
        self.timeZone = timeZone
        self.state = state
        self.segments = segments
        self.reply = reply
        self.edited = edited
        self.deleted = deleted
        self.version = version
    }

    /// Adds the answer to the server's question and sends the entry back to be sorted.
    public mutating func answer(_ words: String) {
        guard let asked = question else { return }
        transcript += "\nAsked: \(asked)\nAnswer: \(words)"
        question = nil
        reply = nil
        state = .waiting
    }

    /// What was said, without the question that followed.
    public var said: String { transcript.components(separatedBy: "\nAsked: ")[0] }

    /// The latest moment this entry accounts for.
    public var covered: Date { segments.map(\.end).max() ?? end }
}

public struct Profile: Codable, Hashable, Sendable {
    /// Hours of real work a day, guessed before anything was tracked.
    public var claim: Double
    /// Minutes between check-ins.
    public var interval: Int
    /// Minutes after midnight when check-ins begin and end.
    public var wake: Int
    public var sleep: Int
    public var began: Date

    public init(claim: Double = 8, interval: Int = 20, wake: Int = 8 * 60, sleep: Int = 22 * 60, began: Date = .now) {
        self.claim = claim
        self.interval = interval
        self.wake = wake
        self.sleep = sleep
        self.began = began
    }

    /// iOS keeps at most 64 scheduled notifications for an app.
    public static let slotLimit = 60

    /// Minutes after midnight for each check-in of a day.
    public var slots: [Int] {
        guard interval > 0, sleep > wake else { return [] }
        return Array(stride(from: wake + interval, through: sleep, by: interval).prefix(Self.slotLimit))
    }

    public func nextSlot(after date: Date, calendar: Calendar = .current) -> Date? {
        for offset in 0...1 {
            guard let day = calendar.date(byAdding: .day, value: offset, to: calendar.startOfDay(for: date)) else { continue }
            for slot in slots {
                if let time = calendar.date(bySettingHour: slot / 60 % 24, minute: slot % 60, second: 0, of: day), time > date { return time }
            }
        }
        return nil
    }
}

/// A day runs from 4 AM to 4 AM, so a late night belongs to the day it started.
public struct Day: Hashable, Sendable, Comparable, Identifiable {
    public static let rollover = 4
    public let key: String
    public let start: Date
    public let end: Date
    public var id: String { key }

    public init(containing date: Date, calendar: Calendar = .current) {
        let shifted = date.addingTimeInterval(-Double(Self.rollover) * 3600)
        let midnight = calendar.startOfDay(for: shifted)
        start = calendar.date(bySettingHour: Self.rollover, minute: 0, second: 0, of: midnight) ?? midnight
        let next = calendar.date(byAdding: .day, value: 1, to: midnight) ?? midnight.addingTimeInterval(86400)
        end = calendar.date(bySettingHour: Self.rollover, minute: 0, second: 0, of: next) ?? next
        let parts = calendar.dateComponents([.year, .month, .day], from: midnight)
        key = String(format: "%04d-%02d-%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
    }

    public init?(key: String, calendar: Calendar = .current) {
        let parts = key.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3,
              let noon = calendar.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2], hour: 12)) else { return nil }
        self.init(containing: noon, calendar: calendar)
    }

    public func adding(_ days: Int, calendar: Calendar = .current) -> Day {
        let noon = start.addingTimeInterval(8 * 3600)
        return Day(containing: calendar.date(byAdding: .day, value: days, to: noon) ?? noon, calendar: calendar)
    }

    /// The last `count` days, oldest first, ending with this one.
    public func trailing(_ count: Int, calendar: Calendar = .current) -> [Day] {
        (0..<max(1, count)).reversed().map { adding(-$0, calendar: calendar) }
    }

    public static func < (a: Day, b: Day) -> Bool { a.start < b.start }
}

public extension Double {
    /// Minutes as "2h 05m", "45m" or "0m".
    var asDuration: String {
        let total = Int(self.rounded())
        return total >= 60 ? "\(total / 60)h \(String(format: "%02d", total % 60))m" : "\(total)m"
    }
}

public extension Date {
    /// The way the prompts and the phone are written, whatever language the server is set to.
    func plainly(date: Date.FormatStyle.DateStyle = .omitted, time: Date.FormatStyle.TimeStyle = .omitted) -> String {
        formatted(Date.FormatStyle(date: date, time: time, locale: Locale(identifier: "en_US"), timeZone: NSTimeZone.default))
            .replacingOccurrences(of: "\u{202F}", with: " ")
    }
}
