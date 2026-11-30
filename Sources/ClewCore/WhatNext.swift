import Foundation

/// What next? (SPEC "What next?", *changed* 2026-11-26): Today's open tasks put in order
/// by fixed rules on this Mac, each with the reason its rule gives. Pure: the time, the
/// calendar (its time zone), the tasks, their blocks and the rules are all given.
public enum WhatNext {
    /// The rules that may be reordered. "In your list's order" always comes after them,
    /// and tasks planned for later after that, so neither is one of these.
    public enum Rule: String, CaseIterable, Sendable {
        case blockNow, blockSoon, started, important, hint
    }

    /// The rules as one value (SPEC "The rules as data"). Only `defaults` is used for now.
    public struct Rules: Equatable, Sendable {
        public struct Hint: Equatable, Sendable {
            /// Folded (case and accents) when the rules are read.
            public var words: [String]
            /// Minutes since midnight: `from` inclusive, `to` exclusive; `from` after `to`
            /// runs across midnight.
            public var from: Int
            public var to: Int
            public init(words: [String], from: Int, to: Int) {
                self.words = words
                self.from = from
                self.to = to
            }
        }

        public var order: [Rule]
        public var soonMinutes: Int
        public var hints: [Hint]

        public static let defaults = Rules(order: [.blockNow, .blockSoon, .started, .important, .hint],
                                           soonMinutes: 15, hints: [])

        /// The rules from their JSON form, or nil: anything but exactly this form is
        /// refused whole (the caller keeps the defaults).
        public static func parse(_ data: Data) -> Rules? {
            guard let top = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  Set(top.keys) == ["order", "soonMinutes", "hints"],
                  let names = top["order"] as? [String], names.count == Rule.allCases.count,
                  Set(names).count == names.count
            else { return nil }
            let order = names.compactMap(Rule.init(rawValue:))
            guard order.count == names.count,
                  let soon = wholeNumber(top["soonMinutes"]), (5...60).contains(soon),
                  let rawHints = top["hints"] as? [Any], rawHints.count <= 10
            else { return nil }
            var hints: [Hint] = []
            for raw in rawHints {
                guard let hint = raw as? [String: Any], Set(hint.keys) == ["words", "from", "to"],
                      let words = hint["words"] as? [String], (1...5).contains(words.count),
                      words.allSatisfy({ (1...30).contains($0.count) && $0.allSatisfy(WhatNext.isWordCharacter) }),
                      let from = minutes(hint["from"]), let to = minutes(hint["to"]), from != to
                else { return nil }
                hints.append(Hint(words: words.map(WhatNext.folded), from: from, to: to))
            }
            return Rules(order: order, soonMinutes: soon, hints: hints)
        }

        /// A JSON number that is a whole number, never a fraction (portable: no
        /// CoreFoundation, so Linux CI builds it). true and false read as 1 and 0, which
        /// the range refuses.
        private static func wholeNumber(_ value: Any?) -> Int? {
            guard let number = value as? NSNumber else { return nil }
            return Int(exactly: number.doubleValue)
        }

        /// Exactly `HH:mm`, from 00:00 to 23:59, as minutes since midnight.
        private static func minutes(_ value: Any?) -> Int? {
            guard let text = value as? String else { return nil }
            let c = Array(text.unicodeScalars)
            let digits = [0, 1, 3, 4]
            guard c.count == 5, c[2] == ":", digits.allSatisfy({ ("0"..."9").contains(c[$0]) }) else { return nil }
            let value = { (i: Int) in Int(c[i].value) - 48 }
            let hour = value(0) * 10 + value(1), minute = value(3) * 10 + value(4)
            guard hour < 24, minute < 60 else { return nil }
            return hour * 60 + minute
        }
    }

    /// A block of the task or of one of its open steps, today, with the timeline on.
    public struct Block: Equatable, Sendable {
        public var start: Date
        public var end: Date
        public init(start: Date, end: Date) {
            self.start = start
            self.end = end
        }
    }

    /// One open task on Today, in Today's order.
    public struct Candidate: Equatable, Sendable {
        public var itemId: UUID
        public var title: String
        /// False for a fetched or imported title: hints never read it.
        public var typed: Bool
        /// Goals never count as started.
        public var isGoal: Bool
        public var priority: Bool
        public var stepsDone: Int
        public var steps: Int
        public var blocks: [Block]

        public init(itemId: UUID, title: String, typed: Bool, isGoal: Bool = false, priority: Bool = false,
                    stepsDone: Int = 0, steps: Int = 0, blocks: [Block] = []) {
            self.itemId = itemId
            self.title = title
            self.typed = typed
            self.isGoal = isGoal
            self.priority = priority
            self.stepsDone = stepsDone
            self.steps = steps
            self.blocks = blocks
        }
    }

    /// Why a task is where it is: one per rule, each true whenever shown.
    public enum Reason: Hashable, Sendable {
        /// "It's on your timeline now"
        case onTimelineNow
        /// "On your timeline at 15:00": starting soon, or planned for later.
        case onTimelineAt(Date)
        /// "2 of 4 steps done"
        case stepsDone(done: Int, of: Int)
        /// "You marked it important"
        case important
        /// "A good time of day for it"
        case goodTime
        /// "On your list for today"
        case onList
    }

    public struct Choice: Equatable, Sendable {
        public var itemId: UUID
        public var reason: Reason
        public init(itemId: UUID, reason: Reason) {
            self.itemId = itemId
            self.reason = reason
        }
    }

    /// Every candidate once, best first: the first is the pick, the next two the others.
    public static func choose(_ candidates: [Candidate], now: Date, calendar: Calendar,
                              rules: Rules = .defaults) -> [Choice] {
        let soon = TimeInterval(rules.soonMinutes * 60)
        let time = calendar.dateComponents([.hour, .minute], from: now)
        let minute = (time.hour ?? 0) * 60 + (time.minute ?? 0)
        let hintsNow = rules.hints.filter { h in
            h.from < h.to ? (h.from <= minute && minute < h.to) : (minute >= h.from || minute < h.to)
        }
        let listPlace = rules.order.count, plannedPlace = rules.order.count + 1

        struct Placed {
            let place: Int
            let at: Date?
            let index: Int
            let choice: Choice
        }
        var placed: [Placed] = []
        for (index, task) in candidates.enumerated() {
            let underWay = task.blocks.filter { $0.start <= now && now < $0.end }.map(\.start).min()
            let next = task.blocks.filter { $0.start > now }.map(\.start).min()
            func put(_ place: Int, _ at: Date?, _ reason: Reason) {
                placed.append(Placed(place: place, at: at, index: index, choice: Choice(itemId: task.itemId, reason: reason)))
            }
            // Planned for later: taken out first, and last of all.
            if underWay == nil, let next, next.timeIntervalSince(now) > soon {
                put(plannedPlace, next, .onTimelineAt(next))
                continue
            }
            var found = false
            for (place, rule) in rules.order.enumerated() {
                switch rule {
                case .blockNow:
                    if let underWay { put(place, underWay, .onTimelineNow); found = true }
                case .blockSoon:
                    if let next, next.timeIntervalSince(now) <= soon { put(place, next, .onTimelineAt(next)); found = true }
                case .started:
                    if !task.isGoal, task.stepsDone >= 1, task.stepsDone < task.steps {
                        put(place, nil, .stepsDone(done: task.stepsDone, of: task.steps)); found = true
                    }
                case .important:
                    if task.priority { put(place, nil, .important); found = true }
                case .hint:
                    if task.typed, !hintsNow.isEmpty {
                        let words = Set(task.title.split { !isWordCharacter($0) }.map { folded(String($0)) })
                        if hintsNow.contains(where: { $0.words.contains(where: words.contains) }) {
                            put(place, nil, .goodTime); found = true
                        }
                    }
                }
                if found { break }
            }
            if !found { put(listPlace, nil, .onList) }
        }
        return placed.sorted { a, b in
            if a.place != b.place { return a.place < b.place }
            if let x = a.at, let y = b.at, x != y { return x < y }
            return a.index < b.index
        }.map(\.choice)
    }

    static func isWordCharacter(_ c: Character) -> Bool { c.isLetter || c.isNumber }

    /// Case and accents ignored by Unicode rules, never the Mac's language.
    static func folded(_ word: String) -> String {
        word.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
    }
}
