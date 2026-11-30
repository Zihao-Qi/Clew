import ClewCore
import Foundation
import Testing

/// SPEC "What next?" (*changed* 2026-11-26): the rules, their order, the reasons, and the
/// rules' checked form.
@Suite struct WhatNextTests {
    typealias C = WhatNext.Candidate
    typealias B = WhatNext.Block
    /// 2027-01-15 10:00 UTC, a Friday.
    let now = Date(timeIntervalSince1970: 1_800_000_000 - 1_800_000_000.truncatingRemainder(dividingBy: 86_400) + 10 * 3600)
    var utc: Calendar {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "UTC")!
        return c
    }
    func min(_ m: Double) -> Date { now.addingTimeInterval(m * 60) }
    func block(_ from: Double, _ to: Double) -> B { B(start: min(from), end: min(to)) }
    func task(_ title: String, typed: Bool = true, goal: Bool = false, priority: Bool = false,
              done: Int = 0, of steps: Int = 0, blocks: [B] = []) -> C {
        C(itemId: UUID(), title: title, typed: typed, isGoal: goal, priority: priority, stepsDone: done, steps: steps, blocks: blocks)
    }
    func order(_ tasks: [C], at time: Date? = nil, calendar: Calendar? = nil,
               rules: WhatNext.Rules = .defaults) -> [String] {
        let titles = Dictionary(uniqueKeysWithValues: tasks.map { ($0.itemId, $0.title) })
        return WhatNext.choose(tasks, now: time ?? now, calendar: calendar ?? utc, rules: rules).map { titles[$0.itemId]! }
    }
    func reasons(_ tasks: [C], rules: WhatNext.Rules = .defaults) -> [WhatNext.Reason] {
        WhatNext.choose(tasks, now: now, calendar: utc, rules: rules).map(\.reason)
    }
    func rules(_ json: String) -> WhatNext.Rules? { WhatNext.Rules.parse(Data(json.utf8)) }
    let morning = #"{"order":["blockNow","blockSoon","started","important","hint"],"soonMinutes":15,"hints":[{"words":["write","Écrire"],"from":"06:00","to":"12:00"}]}"#

    @Test func eachRuleInItsPlaceWithItsReason() throws {
        let hinted = try #require(rules(morning))
        let tasks = [
            task("Plain"),
            task("Write the intro"),
            task("Pay rent", priority: true),
            task("Talk", done: 1, of: 3),
            task("Soon", blocks: [block(10, 40)]),
            task("Now", blocks: [block(-5, 25)]),
            task("Evening", priority: true, blocks: [block(480, 510)]),
        ]
        #expect(order(tasks, rules: hinted) == ["Now", "Soon", "Talk", "Pay rent", "Write the intro", "Plain", "Evening"])
        #expect(reasons(tasks, rules: hinted) == [.onTimelineNow, .onTimelineAt(min(10)), .stepsDone(done: 1, of: 3),
                                                  .important, .goodTime, .onList, .onTimelineAt(min(480))])
        // Without hints (the defaults), the hinted task is just on the list, in its place.
        #expect(order(tasks) == ["Now", "Soon", "Talk", "Pay rent", "Plain", "Write the intro", "Evening"])
    }

    @Test func aTaskTakesOnlyItsFirstRule() {
        let both = task("Both", priority: true, done: 1, of: 2, blocks: [block(-5, 25)])
        #expect(reasons([both, task("Other")]) == [.onTimelineNow, .onList])
        let started = task("Started and important", priority: true, done: 1, of: 2)
        #expect(reasons([started, task("Other")]) == [.stepsDone(done: 1, of: 2), .onList])
    }

    @Test func plannedForLaterComesLastAndTakesNoOtherRule() {
        let later = task("Later", priority: true, done: 1, of: 2, blocks: [block(15.0 + 1.0 / 60, 60)])
        let edge = task("Edge", blocks: [block(15, 45)])
        #expect(order([later, edge, task("Plain")]) == ["Edge", "Plain", "Later"])
        #expect(reasons([later, edge]) == [.onTimelineAt(min(15)), .onTimelineAt(min(15.0 + 1.0 / 60))])
        // A block under way keeps it out of "planned", even with a later one too.
        let busy = task("Busy", blocks: [block(-5, 5), block(120, 150)])
        #expect(reasons([busy, task("Plain")]) == [.onTimelineNow, .onList])
        // Only ended blocks: nothing planned, just the list.
        let ended = task("Ended", blocks: [block(-60, -30)])
        #expect(reasons([ended]) == [.onList])
        // Planned tasks among themselves: next block first, then the list's order.
        let a = task("A", blocks: [block(-60, -30), block(300, 330)])
        let b = task("B", blocks: [block(200, 230)])
        let c = task("C", blocks: [block(200, 260)])
        #expect(order([a, b, c]) == ["B", "C", "A"])
        // Its next block is its earliest one to come, wherever it sits in the list.
        let d = task("D", blocks: [block(400, 430), block(100, 130), block(250, 280)])
        #expect(order([a, d]) == ["D", "A"])
        #expect(reasons([d]) == [.onTimelineAt(min(100))])
        let soonAndLater = task("Soon and later", blocks: [block(300, 330), block(10, 20)])
        #expect(reasons([soonAndLater]) == [.onTimelineAt(min(10))])
    }

    @Test func aBlockUnderWayIsFromItsStartUntilJustBeforeItsEnd() {
        let starts = task("Starts", blocks: [block(0, 30)])
        let ends = task("Ends", blocks: [block(-30, 0)])
        #expect(reasons([starts, ends]) == [.onTimelineNow, .onList])
    }

    @Test func withinARuleByTimeThenTheList() {
        let late = task("Late", blocks: [block(-5, 30)])
        let early = task("Early", blocks: [block(-20, 30)])
        let tie = task("Tie", blocks: [block(-20, 10), block(-2, 40)])
        #expect(order([late, early, tie]) == ["Early", "Tie", "Late"])
        let soon2 = task("Soon2", blocks: [block(12, 20)])
        let soon1 = task("Soon1", blocks: [block(3, 20)])
        #expect(order([soon2, soon1]) == ["Soon1", "Soon2"])
        let p1 = task("P1", priority: true), p2 = task("P2", priority: true)
        #expect(order([p2, p1]) == ["P2", "P1"])
    }

    @Test func startedMeansStepsSomeDoneSomeOpenAndNeverAGoal() {
        let tasks = [task("None done", done: 0, of: 3), task("All done", done: 2, of: 2),
                     task("Goal", goal: true, done: 1, of: 3), task("Half", done: 1, of: 2)]
        #expect(order(tasks) == ["Half", "None done", "All done", "Goal"])
    }

    @Test func hintsMatchWholeWordsFoldedOnlyInTypedTitlesWithinTheirHours() throws {
        let hinted = try #require(rules(morning))
        let titles = ["Rewrite notes", "WRITE it", "écrire la lettre", "Write-up", "A page"]
        var tasks = titles.map { task($0) }
        tasks.append(task("write a fetched one", typed: false))
        #expect(order(tasks, rules: hinted).prefix(3) == ["WRITE it", "écrire la lettre", "Write-up"])
        #expect(reasons(tasks, rules: hinted).filter { $0 == .goodTime }.count == 3)   // never the fetched one
        let w = [task("Plain"), task("Write")]
        #expect(order(w, at: min(-240), rules: hinted) == ["Write", "Plain"])     // 06:00: inclusive
        #expect(order(w, at: min(120), rules: hinted) == ["Plain", "Write"])      // 12:00: exclusive
        // The time zone is given: 10:00 UTC is 04:00 in Chicago, outside the hours.
        var chicago = Calendar(identifier: .gregorian)
        chicago.timeZone = TimeZone(identifier: "America/Chicago")!
        #expect(order(w, calendar: chicago, rules: hinted) == ["Plain", "Write"])
        let night = try #require(rules(#"{"order":["blockNow","blockSoon","started","important","hint"],"soonMinutes":15,"hints":[{"words":["sleep"],"from":"22:00","to":"02:00"}]}"#))
        let s = [task("Plain"), task("Sleep early")]
        #expect(order(s, at: min(13 * 60 + 30), rules: night) == ["Sleep early", "Plain"])   // 23:30
        #expect(order(s, at: min(15 * 60 + 30), rules: night) == ["Sleep early", "Plain"])   // 01:30
        #expect(order(s, at: min(2 * 60), rules: night) == ["Plain", "Sleep early"])         // 12:00
        #expect(order(s, at: min(12 * 60), rules: night) == ["Sleep early", "Plain"])        // 22:00: inclusive
        #expect(order(s, at: min(16 * 60), rules: night) == ["Plain", "Sleep early"])        // 02:00: exclusive
        #expect(order(s, at: min(16 * 60 - 1), rules: night) == ["Sleep early", "Plain"])    // 01:59
        // Digits make words too: "q4" is a word of "Plan Q4-budget", not of "Q42".
        let q4 = try #require(rules(#"{"order":["blockNow","blockSoon","started","important","hint"],"soonMinutes":15,"hints":[{"words":["q4"],"from":"06:00","to":"12:00"}]}"#))
        #expect(order([task("Q42"), task("Plan Q4-budget")], rules: q4) == ["Plan Q4-budget", "Q42"])
    }

    @Test func otherRulesChangeTheOrderAndTheSoonWindow() throws {
        let swapped = try #require(rules(#"{"order":["important","blockNow","blockSoon","started","hint"],"soonMinutes":30,"hints":[]}"#))
        let tasks = [task("Plain"), task("Now", blocks: [block(-5, 25)]), task("Pay rent", priority: true),
                     task("Half hour", blocks: [block(25, 40)])]
        #expect(order(tasks, rules: swapped) == ["Pay rent", "Now", "Half hour", "Plain"])
        #expect(order(tasks) == ["Now", "Pay rent", "Plain", "Half hour"])   // 25 min away: planned by default
    }

    @Test func theRulesFormIsCheckedWhole() {
        #expect(rules(morning)?.hints == [WhatNext.Rules.Hint(words: ["write", "ecrire"], from: 360, to: 720)])
        let base = #"{"order":["blockNow","blockSoon","started","important","hint"],"soonMinutes":15,"hints":[]}"#
        #expect(rules(base) == .defaults)
        func with(_ old: String, _ new: String) -> WhatNext.Rules? { rules(base.replacingOccurrences(of: old, with: new)) }
        func hint(_ body: String) -> WhatNext.Rules? { with(#""hints":[]"#, #""hints":["# + body + "]") }
        let refused: [WhatNext.Rules?] = [
            rules("not json"), rules("[]"),
            with(#","hints":[]"#, ""),                                     // a key missing
            with(#""hints":[]"#, #""hints":[],"extra":1"#),                // a key more
            with(#""hint"]"#, #""important"]"#),                           // a rule twice
            with(#""hint"]"#, #""fits"]"#),                                // a rule unknown
            with(#","hint"]"#, "]"),                                       // a rule missing
            with(#""hint"]"#, #""hint","listOrder"]"#),                    // one too many
            with("15", "4"), with("15", "61"), with("15", "15.5"), with("15", "true"), with("15", #""15""#),
            hint(#"{"words":["a"],"from":"06:00","to":"12:00","x":1}"#),
            hint(#"{"words":[],"from":"06:00","to":"12:00"}"#),
            hint(#"{"words":["a","b","c","d","e","f"],"from":"06:00","to":"12:00"}"#),
            hint(#"{"words":[""],"from":"06:00","to":"12:00"}"#),
            hint(#"{"words":[""# + String(repeating: "a", count: 31) + #""],"from":"06:00","to":"12:00"}"#),
            hint(#"{"words":["two words"],"from":"06:00","to":"12:00"}"#),
            hint(#"{"words":["write-up"],"from":"06:00","to":"12:00"}"#),
            hint(#"{"words":["a"],"from":"6:00","to":"12:00"}"#),
            hint(#"{"words":["a"],"from":"06:00","to":"24:00"}"#),
            hint(#"{"words":["a"],"from":"06:00","to":"12:60"}"#),
            hint(#"{"words":["a"],"from":"06-00","to":"12:00"}"#),
            hint(#"{"words":["a"],"from":"０6:00","to":"12:00"}"#),
            hint(#"{"words":["a"],"from":"06:0/","to":"12:00"}"#),
            hint(#"{"words":["a"],"from":"06:00","to":"06:00"}"#),
            hint(Array(repeating: #"{"words":["a"],"from":"06:00","to":"12:00"}"#, count: 11).joined(separator: ",")),
        ]
        for (n, r) in refused.enumerated() { #expect(r == nil, "case \(n)") }
        #expect(with("15", "5")?.soonMinutes == 5 && with("15", "60")?.soonMinutes == 60)
        #expect(with("15", "20.0")?.soonMinutes == 20)   // a whole number, however written
        #expect(hint(Array(repeating: #"{"words":["a"],"from":"23:59","to":"00:00"}"#, count: 10).joined(separator: ","))?.hints.count == 10)
        #expect(hint(#"{"words":["a","b","c","d","e"],"from":"06:00","to":"12:00"}"#) != nil)
        #expect(hint(#"{"words":[""# + String(repeating: "a", count: 30) + #""],"from":"06:00","to":"12:00"}"#) != nil)
    }
}
