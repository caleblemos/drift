import Foundation

/// Something that turns up on the island once the days earn it.
public enum Thing: String, CaseIterable, Sendable, Identifiable {
    case campfire, chair, boat, hut, lighthouse, flag
    public var id: Self { self }

    public var name: String {
        switch self {
        case .campfire: "Campfire"
        case .chair: "Beach chair"
        case .boat: "Rowing boat"
        case .hut: "Hut"
        case .lighthouse: "Lighthouse"
        case .flag: "Flag"
        }
    }
}

/// What the audit has built so far. It is worked out from the entries every time, so fixing an entry fixes the island.
public struct Isle: Hashable, Sendable {
    public struct Goal: Hashable, Sendable, Identifiable {
        public let thing: Thing
        public let task: String
        public let have: Double
        public let need: Double
        public var id: Thing { thing }

        public init(thing: Thing, task: String, have: Double, need: Double) {
            self.thing = thing
            self.task = task
            self.have = have
            self.need = need
        }

        public var isMet: Bool { have >= need }
        public var share: Double { min(1, max(0, have / need)) }
    }

    public static let bottleLimit = 6

    public let goals: [Goal]
    /// One bottle in the sea for each hour drifted today.
    public let bottles: Int

    public var things: Set<Thing> { Set(goals.filter(\.isMet).map(\.thing)) }

    public init(goals: [Goal], bottles: Int) { self.goals = goals; self.bottles = bottles }

    /// `audit` runs from day 1 to today.
    public init(audit: Report, today: Report) {
        let claim = audit.profile.claim * 60
        // A handful of check-ins isn't a day yet.
        let honest = audit.days.filter { $0.expected >= 10 }.map { Double($0.answered) / Double($0.expected) }.max() ?? 0
        goals = [
            Goal(thing: .campfire, task: "Answer 80% of a day’s check-ins", have: honest, need: 0.8),
            Goal(thing: .chair, task: "Take 2 hours of real breaks", have: audit.categories[.rest] ?? 0, need: 120),
            Goal(thing: .boat, task: "Spend 8 hours on life", have: audit.total(.life), need: 480),
            Goal(thing: .hut, task: "Put in 15 hours of real work", have: audit.total(.work), need: 900),
            Goal(thing: .lighthouse, task: "Stay focused for 90 minutes", have: audit.longestBlock?.minutes ?? 0, need: 90),
            Goal(thing: .flag, task: "Work the \(audit.profile.claim.formatted(.number.precision(.fractionLength(0...1)))) hours you claimed in one day",
                 have: audit.days.map(\.work).max() ?? 0, need: max(60, claim))
        ]
        bottles = min(Self.bottleLimit, Int(today.total(.drift) / 60))
    }
}
