import Foundation

public struct Named: Hashable, Sendable, Identifiable {
    public let name: String
    public let minutes: Double
    public let kind: Kind
    public var id: String { name }
}

public struct FocusBlock: Hashable, Sendable {
    public let start: Date
    public let end: Date
    public let minutes: Double
    public let title: String
}

public struct DayTotal: Hashable, Sendable, Identifiable {
    public let day: Day
    public var minutes: [Kind: Double] = [:]
    public var focus = 0.0
    public var firstWork: Date?
    public var lastWork: Date?
    public var checkIns = 0
    public var answered = 0
    public var expected = 0
    /// Share of the waking window so far that something accounts for.
    public var coverage = 0.0
    /// The waking window is still running, so averages leave this day out.
    public var running = false
    public var id: String { day.key }

    public var work: Double { minutes[.work] ?? 0 }
    public var drift: Double { minutes[.drift] ?? 0 }
    public var accounted: Double { minutes.values.reduce(0, +) }
    /// Enough was said to count the day.
    public var tracked: Bool { accounted >= 60 }
}

/// Everything the app shows about a stretch of days, worked out from sorted entries. It runs on the phone, so it needs no server.
public struct Report: Sendable {
    public let profile: Profile
    public private(set) var days: [DayTotal] = []
    public private(set) var categories: [Category: Double] = [:]
    public private(set) var projects: [Named] = []
    public private(set) var sinks: [Named] = []
    public private(set) var blocks: [FocusBlock] = []
    public private(set) var switches = 0
    public private(set) var words = 0
    /// Average minutes of work, and of drift, for each weekday (0 is Sunday) and hour.
    public private(set) var workGrid = Array(repeating: Array(repeating: 0.0, count: 24), count: 7)
    public private(set) var driftGrid = Array(repeating: Array(repeating: 0.0, count: 24), count: 7)
    /// Share of rated minutes that felt locked in, and that went to plan.
    public private(set) var lockedIn: Double?
    public private(set) var onPlan: Double?
    private var firstWork: [Double] = []
    private var lastWork: [Double] = []

    /// Answers from before day 1 are a trial and count only when `trial` is set.
    public init(entries: [Entry], days span: [Day], profile: Profile, trial: Bool = false, now: Date = .now, calendar: Calendar = .current) {
        self.profile = profile
        var projectMinutes: [String: [Kind: Double]] = [:]
        var sinkMinutes: [String: (name: String, minutes: Double)] = [:]
        var weekdayDays = Array(repeating: 0, count: 7)
        let opening = trial ? .distantPast : Day(containing: profile.began, calendar: calendar).start
        let live = entries.filter { !$0.deleted && $0.end > opening }
        if let first = span.first, let last = span.last {
            func share(_ rating: KeyPath<Entry, Int?>) -> Double? {
                let rated = live.filter { $0.end > first.start && $0.end <= last.end && $0[keyPath: rating] != nil }
                let all = rated.reduce(0) { $0 + $1.end.timeIntervalSince($1.start) }
                return all > 0 ? rated.filter { $0[keyPath: rating] == 3 }.reduce(0) { $0 + $1.end.timeIntervalSince($1.start) } / all : nil
            }
            lockedIn = share(\.focus)
            onPlan = share(\.plan)
        }

        for day in span {
            var total = DayTotal(day: day)
            let weekday = calendar.component(.weekday, from: day.start) - 1
            let spoken = live.filter { $0.end > day.start && $0.end <= day.end }
            total.checkIns = spoken.count
            words += spoken.reduce(0) { $0 + $1.said.split(whereSeparator: \.isWhitespace).count }
            let segments = live.flatMap(\.segments).compactMap { $0.clipped(to: day.start, day.end) }.sorted { $0.start < $1.start }

            for segment in segments {
                let kind = segment.category.kind
                total.minutes[kind, default: 0] += segment.minutes
                categories[segment.category, default: 0] += segment.minutes
                if let project = segment.project, !project.isEmpty { projectMinutes[project, default: [:]][kind, default: 0] += segment.minutes }
                if kind == .drift {
                    sinkMinutes[segment.title.lowercased(), default: (segment.title, 0)].minutes += segment.minutes
                }
                if kind == .work {
                    total.firstWork = total.firstWork ?? segment.start
                    total.lastWork = max(total.lastWork ?? segment.end, segment.end)
                }
                if kind == .work || kind == .drift {
                    for (hour, minutes) in segment.byHour(calendar) {
                        if kind == .work { workGrid[weekday][hour] += minutes } else { driftGrid[weekday][hour] += minutes }
                    }
                }
            }
            if total.tracked { weekdayDays[weekday] += 1 }

            let found = Self.focus(segments)
            blocks += found
            total.focus = found.reduce(0) { $0 + $1.minutes }
            for (a, b) in zip(segments, segments.dropFirst())
            where b.start.timeIntervalSince(a.end) <= 300 && (a.category != b.category || a.project != b.project) { switches += 1 }

            let midnight = calendar.startOfDay(for: day.start)
            let opens = max(midnight.addingTimeInterval(Double(profile.wake) * 60), profile.began)
            let closes = midnight.addingTimeInterval(Double(profile.sleep) * 60)
            let until = min(closes, now)
            total.running = now > day.start && now < closes
            if until > opens {
                let covered = segments.compactMap { $0.clipped(to: opens, until) }.reduce(0) { $0 + $1.minutes }
                total.coverage = min(1, covered / (until.timeIntervalSince(opens) / 60))
            }
            for slot in profile.slots {
                let time = midnight.addingTimeInterval(Double(slot) * 60)
                guard time > profile.began, time <= now else { continue }
                total.expected += 1
                let next = time.addingTimeInterval(Double(profile.interval) * 60)
                if spoken.contains(where: { $0.end >= time && $0.end < next }) { total.answered += 1 }
            }
            if let first = total.firstWork, let last = total.lastWork {
                firstWork.append(first.timeIntervalSince(midnight) / 60)
                lastWork.append(last.timeIntervalSince(midnight) / 60)
            }
            days.append(total)
        }

        for weekday in 0..<7 where weekdayDays[weekday] > 1 {
            for hour in 0..<24 {
                workGrid[weekday][hour] /= Double(weekdayDays[weekday])
                driftGrid[weekday][hour] /= Double(weekdayDays[weekday])
            }
        }
        projects = projectMinutes.map { name, kinds in
            Named(name: name, minutes: kinds.values.reduce(0, +), kind: kinds.max { $0.value < $1.value }?.key ?? .work)
        }.sorted { ($0.minutes, $1.name) > ($1.minutes, $0.name) }
        sinks = sinkMinutes.values.map { Named(name: $0.name, minutes: $0.minutes, kind: .drift) }
            .sorted { ($0.minutes, $1.name) > ($1.minutes, $0.name) }
    }

    // MARK: Totals

    public func total(_ kind: Kind) -> Double { days.reduce(0) { $0 + ($1.minutes[kind] ?? 0) } }
    public var accounted: Double { days.reduce(0) { $0 + $1.accounted } }
    public var isEmpty: Bool { accounted == 0 }

    /// Finished days with enough said to count, or today when there is nothing else.
    public var countedDays: [DayTotal] {
        let tracked = days.filter(\.tracked)
        let finished = tracked.filter { !$0.running }
        return finished.isEmpty ? tracked : finished
    }

    private func average(_ value: (DayTotal) -> Double) -> Double {
        let counted = countedDays
        return counted.isEmpty ? 0 : counted.reduce(0) { $0 + value($1) } / Double(counted.count)
    }

    public var averageWork: Double { average(\.work) }
    public var averageFocus: Double { average(\.focus) }
    public var averageDrift: Double { average(\.drift) }

    // MARK: Claimed against real

    /// Minutes a day claimed beyond what was real. Negative when more was done than claimed.
    public var gap: Double { profile.claim * 60 - averageWork }
    /// 0.4 means the claim was 40% too high.
    public var inflation: Double? { averageWork > 0 ? profile.claim * 60 / averageWork - 1 : nil }

    // MARK: Quality

    /// 0 to 100. Minutes weighted by what they were spent on; rest and sleep are left out.
    public var pulse: Int? {
        let scored = categories.compactMap { category, minutes in category.weight.map { ($0 * minutes, minutes) } }
        let minutes = scored.reduce(0) { $0 + $1.1 }
        return minutes > 0 ? Int((scored.reduce(0) { $0 + $1.0 } / minutes).rounded()) : nil
    }

    public var longestBlock: FocusBlock? { blocks.max { $0.minutes < $1.minutes } }
    public var averageBlock: Double { blocks.isEmpty ? 0 : blocks.reduce(0) { $0 + $1.minutes } / Double(blocks.count) }
    public var longBlocks: Int { blocks.count { $0.minutes >= 60 } }
    public var switchesPerHour: Double { accounted > 0 ? Double(switches) / (accounted / 60) : 0 }

    /// Full 24-hour days a year at this rate of drift.
    public var driftDaysPerYear: Double { averageDrift * 365 / 60 / 24 }

    // MARK: Rhythm

    private func peak(_ grid: [[Double]]) -> Int? {
        let hours = (0..<24).map { hour in grid.reduce(0) { $0 + $1[hour] } }
        guard let best = hours.max(), best > 0 else { return nil }
        return hours.firstIndex(of: best)
    }

    public var bestHour: Int? { peak(workGrid) }
    public var driftHour: Int? { peak(driftGrid) }
    /// Minutes after midnight, averaged. Work after midnight counts past 24 hours.
    public var usualStart: Double? { firstWork.isEmpty ? nil : firstWork.reduce(0, +) / Double(firstWork.count) }
    public var usualFinish: Double? { lastWork.isEmpty ? nil : lastWork.reduce(0, +) / Double(lastWork.count) }
    public var bestDay: DayTotal? { days.filter(\.tracked).max { $0.work < $1.work } }

    public var answered: Int { days.reduce(0) { $0 + $1.answered } }
    public var expected: Int { days.reduce(0) { $0 + $1.expected } }
    public var checkIns: Int { days.reduce(0) { $0 + $1.checkIns } }
    public var coverage: Double {
        let seen = days.filter { $0.checkIns > 0 }
        return seen.isEmpty ? 0 : seen.reduce(0) { $0 + $1.coverage } / Double(seen.count)
    }

    private static func focus(_ segments: [Segment]) -> [FocusBlock] {
        var blocks = [FocusBlock]()
        var run = [Segment]()
        func close() {
            if let first = run.first, let last = run.last {
                let main = Dictionary(grouping: run) { $0.project ?? $0.title }
                    .max { a, b in a.value.reduce(0) { $0 + $1.minutes } < b.value.reduce(0) { $0 + $1.minutes } }
                blocks.append(FocusBlock(start: first.start, end: last.end, minutes: run.reduce(0) { $0 + $1.minutes }, title: main?.key ?? first.title))
            }
            run = []
        }
        for segment in segments {
            if let last = run.last, !segment.category.isFocus || segment.start.timeIntervalSince(last.end) > 300 { close() }
            if segment.category.isFocus { run.append(segment) }
        }
        close()
        return blocks
    }
}

extension Segment {
    func clipped(to from: Date, _ until: Date) -> Segment? {
        var copy = self
        copy.start = max(start, from)
        copy.end = min(end, until)
        return copy.end > copy.start ? copy : nil
    }

    func byHour(_ calendar: Calendar) -> [(hour: Int, minutes: Double)] {
        var parts = [(hour: Int, minutes: Double)]()
        var from = start
        while from < end {
            let next = calendar.dateInterval(of: .hour, for: from)?.end ?? end
            let until = min(next, end)
            parts.append((calendar.component(.hour, from: from), until.timeIntervalSince(from) / 60))
            from = until
        }
        return parts
    }
}
