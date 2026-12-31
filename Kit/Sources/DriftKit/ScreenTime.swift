import Foundation

/// One stretch of one app on screen, as Apple's Screen Time recorded it.
public struct AppUse: Codable, Hashable, Sendable {
    public enum Device: String, Codable, Sendable { case phone, pad, mac }

    public var device: Device
    /// Bundle ID.
    public var app: String
    public var start: Date
    public var end: Date

    public init(device: Device, app: String, start: Date, end: Date) {
        self.device = device
        self.app = app
        self.start = start
        self.end = end
    }

    public var minutes: Double { max(0, end.timeIntervalSince(start) / 60) }

    func clipped(to from: Date, _ until: Date) -> AppUse? {
        var copy = self
        copy.start = max(start, from)
        copy.end = min(end, until)
        return copy.end > copy.start ? copy : nil
    }
}

/// How far the Mac has got with Screen Time.
public struct ScreenTimeStatus: Codable, Hashable, Sendable {
    public enum State: String, Codable, Sendable {
        case ready
        /// macOS hasn't been told to let the reader in.
        case denied
        /// Allowed, but no iPhone shares its Screen Time with this Mac.
        case empty
    }

    public var state: State
    public var checked: Date
    public init(state: State, checked: Date = .now) { self.state = state; self.checked = checked }
}

/// Reads the record of which app was in front, which macOS keeps for this Mac and for each iPhone that shares its Screen Time.
/// Apple doesn't document these files. The layout is from ccl-segb and nichtlegacy/screentime (both MIT).
public enum ScreenTimeFiles {
    struct Switch: Hashable { let time: Double, app: String, front: Bool }

    /// The app sessions in one device's files, oldest file first. A session still open at the end isn't included yet.
    public static func sessions(in files: [Data], device: AppUse.Device) -> [AppUse] {
        var open: (app: String, time: Double)?
        var found = [AppUse]()
        for change in files.flatMap(records).compactMap(decode) {
            if let now = open {
                if now.app == change.app, change.front { continue }
                guard change.front || now.app == change.app else { continue }
                let length = change.time - now.time
                // Half a day in one app is a missed switch, not a session.
                if (1...43200).contains(length), !isBackdrop(now.app) {
                    found.append(AppUse(device: device, app: now.app, start: Date(timeIntervalSinceReferenceDate: now.time),
                                        end: Date(timeIntervalSinceReferenceDate: change.time)))
                }
                open = nil
            }
            if change.front { open = (change.app, change.time) }
        }
        return found
    }

    /// The Home Screen, the Lock Screen, Control Center and the like.
    static func isBackdrop(_ app: String) -> Bool {
        let name = app.lowercased()
        return ["com.apple.springboard", "com.apple.loginwindow", "com.apple.screensaver", "com.apple.sleeplockscreen", "com.apple.carplay",
                "com.apple.control-center", "com.apple.headphoneproxservice", "com.apple.screenshotservicesservice", "com.apple.passbookuiservice"].contains { name.hasPrefix($0) }
    }

    /// The live records of a SEGB file, either version. Stops quietly where a file is cut short.
    static func records(_ data: Data) -> [Data] {
        let data = Data(data), magic = Data("SEGB".utf8)
        if data.count >= 32, data.prefix(4) == magic { return second(data) }
        if data.count >= 56, data[52..<56] == magic { return first(data) }
        return []
    }

    private static func number<T: FixedWidthInteger>(_ data: Data, _ at: Int, _: T.Type) -> T {
        data[at..<at + MemoryLayout<T>.size].enumerated().reduce(T.zero) { $0 | T(truncatingIfNeeded: $1.element) << T($1.offset * 8) }
    }

    private static func first(_ data: Data) -> [Data] {
        let finish = min(data.count, Int(number(data, 0, UInt32.self)))
        var at = 56, found = [Data]()
        while at + 32 <= finish {
            let length = Int(number(data, at, Int32.self)), state = number(data, at + 4, Int32.self), sum = number(data, at + 24, UInt32.self)
            at += 32
            guard length >= 0, at + length <= data.count else { break }
            let body = data[at..<at + length]
            if state == 1, checksum(body) == sum { found.append(Data(body)) }
            at += length
            at += (8 - at % 8) % 8
        }
        return found
    }

    private static func second(_ data: Data) -> [Data] {
        let count = Int(number(data, 4, Int32.self)), index = data.count - count * 16
        guard count >= 0, index >= 32 else { return [] }
        let slots = (0..<count).map { (end: Int(number(data, index + $0 * 16, Int32.self)), state: number(data, index + $0 * 16 + 4, Int32.self)) }
        var at = 32, last = -1, found = [Data]()
        for slot in slots.sorted(by: { $0.end < $1.end }) where slot.state == 1 || slot.state == 3 {
            let finish = slot.end + 32
            guard slot.end != last, finish - at >= 8 else { continue }
            guard finish <= index else { break }
            let body = data[at + 8..<finish]
            if slot.state == 1, checksum(body) == number(data, at, UInt32.self) { found.append(Data(body)) }
            last = slot.end
            at = finish + (4 - slot.end % 4) % 4
        }
        return found
    }

    /// The three parts that matter of an "app in focus" protobuf: 3 in front or not, 4 when, 6 which app.
    static func decode(_ data: Data) -> Switch? {
        let bytes = [UInt8](data)
        var at = 0, front = false, time: Double?, app: String?
        func varint() -> UInt64? {
            var value: UInt64 = 0, shift: UInt64 = 0
            while at < bytes.count, shift < 64 {
                let byte = bytes[at]
                at += 1
                value |= UInt64(byte & 0x7F) << shift
                if byte < 0x80 { return value }
                shift += 7
            }
            return nil
        }
        while at < bytes.count {
            guard let key = varint() else { return nil }
            switch key & 7 {
            case 0:
                guard let value = varint() else { return nil }
                if key >> 3 == 3 { front = value == 1 }
            case 1:
                guard at + 8 <= bytes.count else { return nil }
                if key >> 3 == 4 { time = Double(bitPattern: bytes[at..<at + 8].enumerated().reduce(0) { $0 | UInt64($1.element) << UInt64($1.offset * 8) }) }
                at += 8
            case 2:
                guard let size = varint(), size <= UInt64(bytes.count - at) else { return nil }
                if key >> 3 == 6 { app = String(bytes: bytes[at..<at + Int(size)], encoding: .utf8) }
                at += Int(size)
            case 5: at += 4
            default: return nil
            }
        }
        guard at == bytes.count, let time, time.isFinite, let app, !app.isEmpty else { return nil }
        return Switch(time: time, app: app, front: front)
    }

    private static let table: [UInt32] = (0..<256).map { (0..<8).reduce(UInt32($0)) { value, _ in value & 1 == 1 ? 0xEDB8_8320 ^ (value >> 1) : value >> 1 } }
    static func checksum(_ data: Data) -> UInt32 { ~data.reduce(~UInt32(0)) { table[Int(($0 ^ UInt32($1)) & 0xFF)] ^ ($0 >> 8) } }
}

/// Names for bundle IDs, and which apps are made for scrolling.
public enum Apps {
    private static let feeds: [String: String] = [
        "com.burbn.instagram": "Instagram", "com.burbn.barcelona": "Threads", "com.zhiliaoapp.musically": "TikTok", "com.google.ios.youtube": "YouTube",
        "com.atebits.Tweetie2": "X", "com.reddit.Reddit": "Reddit", "com.toyopagroup.picaboo": "Snapchat", "com.facebook.Facebook": "Facebook",
        "pinterest": "Pinterest", "tv.twitch": "Twitch", "xyz.blueskyweb.app": "Bluesky", "com.linkedin.LinkedIn": "LinkedIn", "com.tumblr.tumblr": "Tumblr",
        "com.netflix.Netflix": "Netflix", "com.hulu.plus": "Hulu", "com.disney.disneyplus": "Disney+", "com.cardify.tinder": "Tinder",
        "co.hinge.mobile.ios": "Hinge", "AlexisBarreyat.BeReal": "BeReal"
    ]
    private static let others: [String: String] = [
        "com.apple.mobilesafari": "Safari", "com.apple.Safari": "Safari", "com.google.chrome.ios": "Chrome", "com.google.Chrome": "Chrome",
        "company.thebrowser.Browser": "Arc", "com.apple.MobileSMS": "Messages", "com.apple.mobilephone": "Phone", "com.apple.mobilemail": "Mail", "com.apple.mail": "Mail",
        "com.google.Gmail": "Gmail", "com.google.GoogleMobile": "Google", "com.apple.InCallService": "Phone", "com.apple.findmy": "Find My",
        "com.life360.safetymap": "Life360", "com.withopal.opal": "Opal", "com.apple.camera": "Camera", "com.apple.mobileslideshow": "Photos", "com.apple.Maps": "Maps", "com.google.Maps": "Google Maps",
        "com.apple.mobilenotes": "Notes", "com.apple.mobilecal": "Calendar", "com.apple.iCal": "Calendar", "com.apple.mobiletimer": "Clock", "com.apple.Preferences": "Settings",
        "com.apple.systempreferences": "Settings", "com.apple.facetime": "FaceTime", "com.apple.podcasts": "Podcasts", "com.apple.finder": "Finder", "com.apple.dt.Xcode": "Xcode",
        "com.apple.iphonesimulator": "Simulator", "com.googlecode.iterm2": "iTerm", "com.microsoft.VSCode": "VS Code", "com.todesktop.230313mzl4w4u92": "Cursor",
        "com.facebook.Messenger": "Messenger", "net.whatsapp.WhatsApp": "WhatsApp", "ph.telegra.Telegraph": "Telegram", "com.hammerandchisel.discord": "Discord",
        "com.hnc.Discord": "Discord", "com.tinyspeck.chatlyio": "Slack", "com.tinyspeck.slackmacgap": "Slack", "com.spotify.client": "Spotify", "com.openai.chat": "ChatGPT",
        "com.anthropic.claude": "Claude", "com.anthropic.claudefordesktop": "Claude", "notion.id": "Notion", "com.duolingo.DuolingoMobile": "Duolingo", "com.amazon.Amazon": "Amazon"
    ]

    public static func isFeed(_ app: String) -> Bool { feeds[app] != nil }

    public static func name(_ app: String) -> String {
        if let known = feeds[app] ?? others[app] { return known }
        let vague: Set = ["app", "ios", "iphone", "mobile", "client", "mac", "macos", "prod", "release"]
        let parts = app.split(separator: ".").map(String.init)
        let word = parts.last { !vague.contains($0.lowercased()) } ?? app
        let spaced = word.replacingOccurrences(of: "([a-z])([A-Z])", with: "$1 $2", options: .regularExpression).replacingOccurrences(of: "[-_]", with: " ", options: .regularExpression)
        return spaced.prefix(1).uppercased() + spaced.dropFirst()
    }
}

/// What the phone saw over some days, held against what was said.
public struct ScreenReport: Sendable {
    public struct App: Hashable, Sendable, Identifiable {
        public let name: String
        public let minutes: Double
        public let isFeed: Bool
        public var id: String { name }
    }

    public struct Bar: Sendable, Identifiable {
        public let day: Day
        public let scrolling: Double
        public let other: Double
        public var total: Double { scrolling + other }
        public var id: String { day.id }
    }

    /// The phone, one bar for every day asked for.
    public let bars: [Bar]
    /// Minutes on the phone in each hour of the clock, in all.
    public let hours: [Double]
    /// Until when the phone's record goes.
    public let latest: Date?
    /// Minutes a day on the phone, for days it recorded anything.
    public let average: Double
    public let scrolling: Double
    /// Times a day it was picked up: a new stretch after a minute away.
    public let pickups: Double
    public let apps: [App]
    public let macApps: [App]
    public let longestScroll: AppUse?
    /// Minutes a day of scrolling after the last check-in.
    public let late: Double
    /// Scrolling inside time that was said to be work or life, in all, and how much of the scrolling was owned up to.
    public let unsaid: Double
    public let admitted: Double

    public var isEmpty: Bool { apps.isEmpty && macApps.isEmpty }
    /// Share of the scrolling during logged time that was said out loud.
    public var honesty: Double? { admitted + unsaid >= 5 ? admitted / (admitted + unsaid) : nil }

    public init(uses: [AppUse], entries: [Entry], days: [Day], profile: Profile, calendar: Calendar = .current) {
        guard let first = days.first, let last = days.last else { preconditionFailure("No days") }
        let inside = uses.compactMap { $0.clipped(to: first.start, last.end) }.filter { !ScreenTimeFiles.isBackdrop($0.app) }.sorted { $0.start < $1.start }
        let phone = inside.filter { $0.device != .mac }
        func ranked(_ uses: [AppUse]) -> [App] {
            Dictionary(grouping: uses) { Apps.name($0.app) }
                .map { App(name: $0, minutes: $1.reduce(0) { $0 + $1.minutes }, isFeed: Apps.isFeed($1[0].app)) }
                .filter { $0.minutes >= 1 }.sorted { ($0.minutes, $1.name) > ($1.minutes, $0.name) }
        }
        apps = ranked(phone)
        macApps = ranked(inside.filter { $0.device == .mac })
        let used = Double(max(1, days.count { day in phone.contains { $0.end > day.start && $0.start < day.end } }))
        average = phone.reduce(0) { $0 + $1.minutes } / used
        let feeds = phone.filter { Apps.isFeed($0.app) }
        scrolling = feeds.reduce(0) { $0 + $1.minutes } / used
        func minutes(_ uses: [AppUse], in day: Day) -> Double { uses.compactMap { $0.clipped(to: day.start, day.end) }.reduce(0) { $0 + $1.minutes } }
        bars = days.map { day in
            let all = minutes(phone, in: day), feed = minutes(feeds, in: day)
            return Bar(day: day, scrolling: feed, other: all - feed)
        }
        var clock = [Double](repeating: 0, count: 24)
        for use in phone {
            var at = use.start
            while at < use.end {
                let next = min(use.end, calendar.dateInterval(of: .hour, for: at)?.end ?? use.end)
                clock[calendar.component(.hour, from: at)] += next.timeIntervalSince(at) / 60
                at = next
            }
        }
        hours = clock
        latest = phone.map(\.end).max()
        var stretches = 0, reached = Date.distantPast
        for use in phone {
            if use.start.timeIntervalSince(reached) > 60 { stretches += 1 }
            reached = max(reached, use.end)
        }
        pickups = Double(stretches) / used
        longestScroll = Self.joined(feeds).max { $0.minutes < $1.minutes }
        late = days.reduce(0) { sum, day in
            let bed = calendar.startOfDay(for: day.start).addingTimeInterval(Double(profile.sleep) * 60)
            return sum + feeds.compactMap { $0.clipped(to: max(bed, day.start), day.end) }.reduce(0) { $0 + $1.minutes }
        } / used
        var hidden = 0.0, owned = 0.0
        for segment in entries.flatMap(\.segments) {
            let overlap = feeds.compactMap { $0.clipped(to: segment.start, segment.end) }.reduce(0) { $0 + $1.minutes }
            if segment.category.kind == .work || segment.category.kind == .life { hidden += overlap } else { owned += overlap }
        }
        unsaid = hidden
        admitted = owned
    }

    /// The same app with less than a minute between is one stretch.
    public static func joined(_ uses: [AppUse]) -> [AppUse] {
        uses.sorted { $0.start < $1.start }.reduce(into: []) { found, use in
            if let last = found.last, last.app == use.app, last.device == use.device, use.start.timeIntervalSince(last.end) < 60 {
                found[found.count - 1].end = max(last.end, use.end)
            } else { found.append(use) }
        }
    }

    /// Scrolling the phone recorded in a stretch of time, most first.
    public static func scrolls(_ uses: [AppUse], from start: Date, to end: Date) -> [App] {
        let seen = uses.filter { $0.device != .mac && Apps.isFeed($0.app) }.compactMap { $0.clipped(to: start, end) }
        return Dictionary(grouping: seen, by: \.app).map { App(name: Apps.name($0), minutes: $1.reduce(0) { $0 + $1.minutes }, isFeed: true) }
            .filter { $0.minutes >= 1 }.sorted { $0.minutes > $1.minutes }
    }
}
