#if DEBUG
import DriftKit
import SwiftUI

/// Made-up data for the simulator. DRIFT_DEMO=1 turns it on; DRIFT_SCREEN picks now, locked, listen, focus, result, day,
/// yesterday, stats, sorting, live, live-locked, unpicked, film, reveal or reveal1 to reveal4, setup or setup1 to setup3. DRIFT_MOOD holds dawn, day, dusk or
/// night, DRIFT_TILT leans the phone by some radians, and DRIFT_TIDE sets the water from 0 to 1.
enum Demo {
    private static let environment = ProcessInfo.processInfo.environment

    static let stage = environment["DRIFT_SCREEN"] ?? "now"
    static let heard = "Okay so the first half was the onboarding flow for northline, and then honestly I picked up my phone and lost like ten minutes to reels"
    /// DRIFT_MOOD=dusk DRIFT_SKY=storm DRIFT_WIND=40
    static let sky: Sky? = {
        guard environment["DRIFT_MOOD"] != nil || environment["DRIFT_SKY"] != nil else { return nil }
        var sky = Sky(mood: environment["DRIFT_MOOD"].flatMap(Mood.init) ?? .day)
        if let weather = environment["DRIFT_SKY"].flatMap(Weather.init) {
            sky.weather = weather
            sky.fall = [.rain, .snow, .storm].contains(weather) ? 0.75 : 0
        }
        if let wind = environment["DRIFT_WIND"].flatMap(Double.init) { sky.wind = wind }
        return sky
    }()
    static let tide = environment["DRIFT_TIDE"].flatMap(Double.init)
    /// DRIFT_THINGS=6 puts that many things on the island.
    static let built = environment["DRIFT_THINGS"].flatMap(Int.init).map { count in
        Isle(goals: Thing.allCases.enumerated().map { .init(thing: $1, task: "", have: $0 < count ? 1 : 0, need: 1) }, bottles: count / 2)
    }
    static var setupStep: Int? { stage.hasPrefix("setup") ? Int(stage.dropFirst(5)) ?? 0 : nil }

    @MainActor static func open(_ model: AppModel) {
        guard model.isDemo else { return }
        switch stage {
        case "listen", "focus", "result": model.listen(Window(start: .now.addingTimeInterval(-1200), end: .now))
        case "day": model.tab = .day
        case "yesterday": model.tab = .day; model.day = Day(containing: .now).adding(-1)
        case "live", "live-locked": Live.pretend(locked: stage == "live-locked")
        case "stats": model.tab = .stats
        case _ where stage.hasPrefix("reveal"): model.reveal()
        default: break
        }
    }

    private struct Dice: RandomNumberGenerator {
        var state: UInt64 = 42
        mutating func next() -> UInt64 {
            state &+= 0x9E3779B97F4A7C15
            var z = state
            z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9
            z = (z ^ (z >> 27)) &* 0x94D049BB133111EB
            return z ^ (z >> 31)
        }
    }

    /// Scrolling that was owned up to, and a few minutes here and there that weren't.
    static func phone(_ entries: [Entry]) -> [PhoneHour] {
        var dice = Dice(state: 7)
        let names = ["Instagram reels": "Instagram", "Scrolling in bed": "TikTok", "YouTube": "YouTube", "Group chat": "Messages"], feeds: Set = ["Instagram", "TikTok", "YouTube"]
        var hours = [Date: PhoneHour]()
        func add(_ name: String, _ from: Date, _ to: Date) {
            var at = from
            while at < to {
                let hour = Calendar.current.dateInterval(of: .hour, for: at)!, next = min(to, hour.end), minutes = next.timeIntervalSince(at) / 60
                var known = hours[hour.start] ?? PhoneHour(start: hour.start, minutes: 0)
                known.minutes += minutes
                known.pickups += at == from ? 1 : 0
                if minutes * 60 > known.longest?.duration ?? 0 { known.longest = DateInterval(start: at, end: next) }
                known.apps.append(.init(name: name, minutes: minutes, isFeed: feeds.contains(name)))
                hours[hour.start] = known
                at = next
            }
        }
        for s in entries.flatMap(\.segments) {
            if let app = names[s.title] { add(app, s.start.addingTimeInterval(60), s.end.addingTimeInterval(-30)); continue }
            var at = s.start
            for app in ["Messages", "Instagram", "Safari"] where Double.random(in: 0...1, using: &dice) < 0.4 {
                let end = min(s.end, at.addingTimeInterval(Double.random(in: 90...720, using: &dice)))
                add(app, at, end)
                at = end
            }
        }
        return Array(hours.values)
    }

    static func week() -> (entries: [Entry], profile: Profile, reviews: [String: Review]) {
        var dice = Dice()
        let today = Day(containing: .now)
        let profile = Profile(claim: 9, interval: 20, wake: 480, sleep: 1320, began: today.adding(-13).start)
        let plan: [(Double, String, DriftKit.Category, String?)] = [
            (0.5, "Shower and breakfast", .chores, nil), (0.4, "Scrolling in bed", .drift, nil), (1.6, "Onboarding flow", .deep, "Northline"),
            (0.3, "Instagram reels", .drift, nil), (0.7, "Email and messages", .admin, nil), (0.5, "Client call", .meetings, "Studio Vale"),
            (0.7, "Lunch", .chores, nil), (1.2, "Pricing page", .deep, "Studio Vale"), (0.9, "YouTube", .drift, nil),
            (1.1, "Gym", .health, nil), (0.8, "Chem lab write-up", .learning, "Chemistry"), (0.6, "Group chat", .drift, nil),
            (1.0, "Dinner with family", .people, nil), (1.1, "Import bug", .deep, "Northline"), (0.8, "Show with the lights off", .rest, nil), (0.6, "Instagram reels", .drift, nil)
        ]
        var entries = [Entry]()
        for back in (0...13).reversed() {
            let day = today.adding(-back)
            var at = day.start.addingTimeInterval(Double.random(in: 3.9...4.8, using: &dice) * 3600)
            for (hours, title, category, project) in plan {
                let end = at.addingTimeInterval((hours * Double.random(in: 0.55...1.5, using: &dice) * 60).rounded() * 60)
                defer { at = end.addingTimeInterval(Double.random(in: 0...1, using: &dice) < 0.12 ? 1800 : 0) }
                if Double.random(in: 0...1, using: &dice) < 0.1 { continue }
                guard end < Date.now.addingTimeInterval(-300) else { break }
                entries.append(Entry(start: at, end: end, transcript: "I was on \(title.lowercased()) for most of that", state: .sorted,
                                     segments: [Segment(start: at, end: end, title: title, category: category, project: project)],
                                     reply: category == .drift ? "\(title) won that round." : "\(title), start to finish."))
            }
        }
        for i in entries.indices { entries[i].focus = [3, 3, 2, 1][i % 4]; entries[i].plan = [3, 2, 3, 1, 3][i % 5] }
        if stage == "result" {
            let from = Date.now.addingTimeInterval(-1200), middle = from.addingTimeInterval(600)
            entries.append(Entry(start: from, end: .now, transcript: heard, state: .sorted, segments: [
                Segment(start: from, end: middle, title: "Onboarding flow", category: .deep, project: "Northline"),
                Segment(start: middle, end: .now, title: "Instagram reels", category: .drift)
            ], reply: "Half onboarding flow, half lost to reels."))
        }
        if stage == "sorting" {
            entries.append(Entry(start: .now.addingTimeInterval(-1500), end: .now.addingTimeInterval(-60), transcript: "Finished the import bug and then answered a few emails"))
        }
        let words = Review(text: "Scrolling took more of your week than any single project. Your best work came in the hour after ten, when Northline got a clean run. Tomorrow, leave the phone in another room until that block is done.", basis: "demo")
        return (entries, profile, [ReviewScope(day: today.key, count: 7).name: words, ReviewScope(day: today.adding(-1).key, count: 1).name: words])
    }
}

/// The scene through a day, for the picture in the README. scripts/film.sh records it.
struct Film: View {
    @State private var at = 0

    private static let shots: [(words: String, sky: Sky, tide: Double, things: Int, bottles: Int, tilt: Double)] = [
        ("Say what you did", Sky(mood: .dawn), 0.1, 0, 0, 0),
        ("Real work builds the island", Sky(mood: .day), 0.15, 3, 0, 0),
        ("Real work builds the island", Sky(mood: .day), 0.2, 6, 0, 0),
        ("Tilt it. The horizon stays level", Sky(mood: .day), 0.25, 6, 0, 0.12),
        ("Tilt it. The horizon stays level", Sky(mood: .day), 0.3, 6, 0, -0.12),
        ("Your weather is its weather", Sky(mood: .day, weather: .rain, fall: 0.8, wind: 30), 0.35, 6, 2, 0),
        ("Ignore it and the tide takes your apps", Sky(mood: .dusk), 1, 6, 6, 0),
        ("One sentence and it goes back out", Sky(mood: .night), 0.05, 6, 1, 0)
    ]

    var body: some View {
        let shot = Self.shots[at]
        IslandScene(tide: shot.tide, sky: shot.sky, things: Set(Thing.allCases.suffix(shot.things)), bottles: shot.bottles)
            .animation(.easeInOut(duration: 1.6), value: at)
            .overlay(alignment: .top) {
                Text(shot.words).font(.big(34, .bold)).multilineTextAlignment(.center).foregroundStyle(.white)
                    .frame(maxWidth: 330).padding(.top, 70).id(shot.words).transition(.opacity)
            }
            .task {
                for i in Self.shots.indices {
                    withAnimation(.easeInOut(duration: 0.6)) { at = i }
                    for _ in 0..<66 {
                        try? await Task.sleep(for: .milliseconds(33))
                        Motion.shared.tilt += (Self.shots[i].tilt - Motion.shared.tilt) * 0.08
                    }
                }
            }
    }
}
#endif
