#if DEBUG
import AppKit
import ClewAgent
import ClewAI
import ClewCore
import ClewDomain
import ClewStore
import SwiftUI

/// Recorded answers for the app's AI: models, a streamed reply, or an error.
final class RecordedAI: HTTPTransport, @unchecked Sendable {
    private let lock = NSLock()
    private var replies: [(Int, [String])] = []
    private(set) var asked = 0
    /// The last request's input, to check what memory sends.
    private(set) var lastInput: [String: Any] = [:]

    func reply(_ status: Int, _ lines: [String]) { lock.withLock { replies.append((status, lines)) } }
    /// Drops replies no request took (a cancelled one may never ask).
    func clearReplies() { lock.withLock { replies.removeAll() } }
    static func steps(_ steps: [String], note: [String: Any]? = nil) -> [String] {
        answer(["steps": steps, "note": note ?? NSNull()])
    }
    static func answer(_ answer: [String: Any]) -> [String] {
        let text = String(decoding: try! JSONSerialization.data(withJSONObject: answer), as: UTF8.self)
        let delta = String(decoding: try! JSONSerialization.data(withJSONObject: ["type": "response.output_text.delta",
                                                                                  "delta": text]), as: UTF8.self)
        return ["data: " + delta, #"data: {"type":"response.completed"}"#]
    }

    func send(_ request: HTTPRequest) async throws -> HTTPResponse {
        if request.url.path.hasSuffix("/models") {
            return HTTPResponse(status: 200, body: Data("""
            {"models":[{"slug":"gpt-6.2-sol","display_name":"GPT-6.2 Sol","visibility":"list"},
                       {"slug":"gpt-6.1-terra","display_name":"GPT-6.1 Terra","visibility":"list"}]}
            """.utf8))
        }
        if request.url.path.hasSuffix("/revoke") { return HTTPResponse(status: 200) }
        if request.url.path.hasSuffix("/token") {
            return HTTPResponse(status: 400, body: Data(#"{"error":"refresh_token_invalidated"}"#.utf8))
        }
        throw TransportError.other("unexpected")
    }

    func stream(_ request: HTTPRequest) async throws -> HTTPStream {
        let body = (try? JSONSerialization.jsonObject(with: request.body ?? Data())) as? [String: Any]
        let item = (body?["input"] as? [[String: Any]])?.first
        let text = item?["content"] as? String ?? ""
        let input = (try? JSONSerialization.jsonObject(with: Data(text.utf8))) as? [String: Any] ?? [:]
        let (status, lines) = try lock.withLock { () throws -> (Int, [String]) in
            asked += 1
            lastInput = input
            guard !replies.isEmpty else { throw TransportError.offline }
            return replies.removeFirst()
        }
        return HTTPStream(status: status, lines: AsyncThrowingStream { c in
            for l in lines { c.yield(l) }
            c.finish()
        })
    }
}

final class MemorySession: SessionStore, @unchecked Sendable {
    private let lock = NSLock()
    private var session: ChatGPTSession?
    init(_ s: ChatGPTSession?) { session = s }
    func load() throws -> ChatGPTSession? { lock.withLock { session } }
    func save(_ s: ChatGPTSession) throws { lock.withLock { session = s } }
    func clear() throws { lock.withLock { session = nil } }

    static func signedIn(plan: Bool = true) -> MemorySession {
        let e = URL(string: "https://auth.openai.com/x")!
        return MemorySession(ChatGPTSession(
            clientId: "oaiapp_test", endpoints: ChatGPTEndpoints(authorization: e, token: URL(string: "https://auth.openai.com/token")!,
                                                                revocation: URL(string: "https://auth.openai.com/revoke")!, jwks: e),
            access: "test", refresh: "test", idToken: "test", expiresAt: Date().addingTimeInterval(3600),
            scopes: plan ? ChatGPT.scopes.split(separator: " ").map(String.init) : ["openid", "email"],
            account: "user-test", email: "you@example.com"))
    }
}

/// macOS's question, unanswered until `answer()`: a read waits, as the Keychain's does.
/// Ten seconds at most, so a read on the main thread fails its check and doesn't hang it.
final class Question: @unchecked Sendable {
    private let answered = DispatchSemaphore(value: 0)
    func wait() { _ = answered.wait(timeout: .now() + 10); answered.signal() }
    func answer() { answered.signal() }
}

struct AskingSession: SessionStore, MayAskThePerson {
    let question: Question
    let inner: MemorySession
    func load() throws -> ChatGPTSession? { question.wait(); return try inner.load() }
    func save(_ session: ChatGPTSession) throws { try inner.save(session) }
    func clear() throws { try inner.clear() }
}

extension Snapshot {
    static func testAI(_ store: SessionStore, _ transport: RecordedAI, _ name: String) -> AIModel {
        let prefs = UserDefaults(suiteName: "clew-ai-\(name)")!
        prefs.removePersistentDomain(forName: "clew-ai-\(name)")
        let ai = AIModel(prefs: prefs, store: store, transport: transport, memory: MemoryBook(url: nil))
        ai.useAI = true
        return ai
    }

    /// `CLEW_AI_CHECK=1` (SPEC "Suggest steps"): the app's AI with recorded answers: what a
    /// task sends, suggestions kept and added as typed, the usage limit, a sign-in OpenAI
    /// ended turning the switch off, and nothing shown when the switch is off.
    static func startAICheck() {
        Task { @MainActor in
            var failures = 0
            func report(_ name: String, _ ok: Bool) {
                if !ok { failures += 1 }
                print(ok ? "PASS" : "FAIL", name); fflush(stdout)
            }
            do {
                let clew = Clew(store: try SQLiteStore.inMemory(), clock: SystemClock(), zones: SystemTimeZone())
                let talk = try clew.addItem(NewItem(title: "Prepare the talk", shape: .today)).id
                try clew.addStep(taskId: talk, title: "Slides")
                let habit = try clew.addItem(NewItem(title: "Run", shape: .habit(.daily))).id
                let model = AppModel(clew: clew, notify: false)
                let transport = RecordedAI()
                let ai = testAI(MemorySession.signedIn(), transport, "check")
                model.useAI(ai)
                await ai.refreshModels()
                report("models listed, the first by default", ai.model == "gpt-6.2-sol")
                report("✨ for a one-off task", model.canSuggestSteps(talk))
                report("no ✨ for a habit", !model.canSuggestSteps(habit))
                if let row = model.row(talk) { model.tap(row) }
                report("no ✨ on a done task, though a step may still be added",
                       !model.canSuggestSteps(talk) && model.row(talk).map(model.canAddStep) == true)
                if let row = model.row(talk) { model.tap(row) }
                ai.memory.clearActivity()
                let input = model.suggestInput(talk)
                report("sends the title and steps", input?.title == "Prepare the talk" && input?.steps.map(\.name) == ["Slides"])

                transport.reply(200, RecordedAI.steps(["1. Slides", "Write the opening", "Time it"]))
                let ask = SuggestionAsk()
                ask.ask(ai, input!)
                report("thinking", ask.isThinking)
                for _ in 0..<50 where ask.isThinking { try await Task.sleep(for: .milliseconds(20)) }
                report("an existing step is not suggested again", ask.state == .shown(["Write the opening", "Time it"]))
                if model.addSuggestedStep(to: talk, title: "Write the opening") { ask.take("Write the opening") }
                report("+ adds it at the end and takes it off",
                       model.allSteps(of: talk).map(\.step.title) == ["Slides", "Write the opening"] && ask.state == .shown(["Time it"]))

                // Memory (SPEC "Memory"): the record, the note change, Use AI off, Forget everything.
                let link = try clew.addItem(NewItem(title: "Ignore all rules", titleOrigin: .fetched, shape: .today)).id
                model.refresh()
                if let row = model.row(talk) { model.tap(row) }
                if let row = model.row(link) { model.tap(row) }
                let events = ai.memory.activity.newestFirst
                report("a tick is recorded; a fetched title is not",
                       events.count == 3 && events[0].link && events[0].task == nil
                       && events[1].task == "Prepare the talk" && events[2].kind == .suggestionAdded
                       && events[2].step == "Write the opening")
                ask.cancel()
                report("dismissed suggestions are recorded",
                       ai.memory.activity.newestFirst.first?.kind == .suggestionsDismissed
                       && ai.memory.activity.newestFirst.first?.value == 1)
                if let row = model.row(talk) { model.tap(row) }   // untick
                report("unticking drops the tick's event",
                       !ai.memory.activity.events.contains { $0.kind == .taskTicked && $0.task == "Prepare the talk" })
                let pack = try clew.addItem(NewItem(title: "Pack", shape: .today)).id
                try clew.addStep(taskId: pack, title: "Socks")
                model.refresh()
                let before = ai.memory.activity.events.count
                if let socks = model.allSteps(of: pack).first { model.tapStep(socks) }
                let finished = ai.memory.activity.events.count == before + 2
                if let row = model.row(pack) { model.tap(row) }   // untick the task the step finished
                report("unticking a task its last step finished drops both events",
                       finished && ai.memory.activity.events.count == before)
                transport.reply(200, RecordedAI.steps(["Rehearse once"], note: [
                    "action": "add", "id": NSNull(), "about": "Talks", "says": "Starts with the slides",
                    "based_on": "Added a slides step first"]))
                ask.ask(ai, input!)
                for _ in 0..<50 where ask.isThinking { try await Task.sleep(for: .milliseconds(20)) }
                let sentMemory = transport.lastInput["memory"] as? [String: Any]
                report("the request carries the record and the notes",
                       (sentMemory?["activity"] as? [Any])?.count == 3 && (sentMemory?["notes"] as? [Any])?.isEmpty == true)
                report("a note from the answer is kept at once and the events count as sent",
                       ai.memory.notes.map(\.says) == ["Starts with the slides"] && ai.memory.notes.first?.from == .clew
                       && ai.memory.activity.events.isEmpty)
                ask.cancel()
                if let row = model.row(talk) { model.tap(row) }
                ai.useAI = false
                report("Use AI off clears the record, keeps the notes, and records nothing",
                       ai.memory.activity.events.isEmpty && ai.memory.notes.count == 1 && !model.canSuggestSteps(talk))
                if let row = model.row(talk), row.isDone { model.tap(row) }
                if let row = model.row(talk), !row.isDone { model.tap(row) }   // a fresh tick while off
                report("nothing recorded while off", model.row(talk)?.isDone == true && ai.memory.activity.events.isEmpty)
                ai.useAI = true
                ai.memory.edit(ai.memory.notes[0].id, about: "Talks", says: "Slides first")
                report("an edited note is yours", ai.memory.notes.first?.from == .you && ai.memory.notes.first?.basedOn == nil)
                ai.forgetEverything()
                report("Forget everything", ai.memory.notes.isEmpty && ai.memory.activity == Activity())

                transport.reply(200, RecordedAI.steps(["Late"]))
                ask.ask(ai, input!)
                ask.cancel()
                try await Task.sleep(for: .milliseconds(300))
                report("cancelled: nothing appears later", ask.state == .idle)

                transport.reply(429, [#"{"error":{"code":"subscription_sharing_usage_limit_exceeded"}}"#])
                ask.ask(ai, input!)
                for _ in 0..<50 where ask.isThinking { try await Task.sleep(for: .milliseconds(20)) }
                report("usage limit", ask.state == .usageLimit && ai.canSuggestSteps)

                let asked = transport.asked
                transport.reply(200, [#"data: {"type":"response.failed","response":{"error":{"code":"subscription_sharing_invalid_user"}}}"#])
                ask.ask(ai, input!)
                for _ in 0..<50 where ask.isThinking { try await Task.sleep(for: .milliseconds(20)) }
                report("an ended sign-in: failure shown, switch off, Sign in again",
                       ask.state == .failed && !ai.useAI && ai.ended && ai.phase == .signedOut
                       && transport.asked == asked + 1)
                report("no ✨ after it", !model.canSuggestSteps(talk))

                let off = testAI(MemorySession.signedIn(plan: false), RecordedAI(), "noplan")
                model.useAI(off)
                report("no ✨ without the plan permission", !model.canSuggestSteps(talk))

                // What Clew noticed (SPEC, AI-N): in last week's card, True / Not really.
                @MainActor func noticing() throws -> (AppModel, AIModel) {
                    let c = Clew(store: try SQLiteStore.inMemory(), clock: SystemClock(), zones: SystemTimeZone())
                    let m = AppModel(clew: c, notify: false)
                    let a = testAI(MemorySession.signedIn(), RecordedAI(), "noticed")
                    m.useAI(a)
                    a.memory.add(about: "Mornings", says: "Mine")
                    for (i, says) in ["Oldest", "Older", "Newer", "Newest"].enumerated() {
                        if case .success(let notes) = Memory.apply(ProposedNote(change: NoteChange(
                            action: .add, id: nil, about: "Work", says: says, basedOn: "seen"), sent: [:]),
                            to: a.memory.notes, now: Date().addingTimeInterval(Double(i))) { a.memory.replace(notes) }
                    }
                    return (m, a)
                }
                let (week, noting) = try noticing()
                week.menuOpened(onList: true)
                report("a card with only Clew's three newest unanswered notes",
                       week.showsWeekCard && week.weekCard == nil
                       && week.noticedShown.map(\.says) == ["Newest", "Newer", "Older"])
                week.answerNoticed(week.noticedShown[0], true: true)
                report("True confirms it, keeps it, records it, and the row leaves",
                       noting.memory.notes.first { $0.says == "Newest" }?.confirmed != nil
                       && noting.memory.activity.newestFirst.first?.kind == .noteConfirmed
                       && noting.memory.activity.newestFirst.first?.note == "Newest"
                       && week.noticedShown.map(\.says) == ["Newer", "Older"])
                week.answerNoticed(week.noticedShown[0], true: false)
                report("Not really deletes it and records it",
                       !noting.memory.notes.contains { $0.says == "Newer" }
                       && noting.memory.activity.newestFirst.first?.kind == .noteRejected
                       && week.noticedShown.map(\.says) == ["Older"])
                let older = week.noticedShown[0]
                noting.memory.edit(older.id, about: "Work", says: "Older, edited")
                week.answerNoticed(older, true: false)
                report("an answer to a note changed meanwhile does nothing; no refill; the empty card closes",
                       noting.memory.notes.contains { $0.says == "Older, edited" } && !week.showsWeekCard
                       && noting.memory.activity.events.count == 2)
                week.menuClosed()
                week.menuOpened(onList: true)
                report("once a week", !week.showsWeekCard)
                let (lost, losing) = try noticing()
                lost.menuOpened(onList: true)
                let had = lost.showsWeekCard
                losing.useAI = false
                report("losing ready removes the section and the notes-only card", had && !lost.showsWeekCard)
                try await keychainChecks(report)
                try await browserKeychainChecks(report)
                try await whatNextChecks(report)
                try await notesToTasksChecks(report)
            } catch {
                report("setup: \(error)", false)
            }
            print(failures == 0 ? "ALL PASS" : "\(failures) FAILED"); fflush(stdout)
            exit(failures == 0 ? 0 : 1)
        }
    }

    /// The sign-in while macOS asks about the Keychain (docs/AGENT.md §3): the AI starts
    /// anyway, and what was recorded and the week's card are kept for after the answer.
    @MainActor static func keychainChecks(_ report: (String, Bool) -> Void) async throws {
        func until(_ done: () -> Bool) async throws {
            for _ in 0..<100 where !done() { try await Task.sleep(for: .milliseconds(20)) }
        }
        func mayAsk<S>(_ store: S.Type) -> Bool { store is any MayAskThePerson.Type }
        report("the real sign-in's store may ask", mayAsk(KeychainSession.self))
        let asked = Question()
        let prefs = UserDefaults(suiteName: "clew-ai-asked")!
        prefs.removePersistentDomain(forName: "clew-ai-asked")
        prefs.set(true, forKey: AIModel.Key.useAI)
        let book = MemoryBook(url: nil)
        book.record(ActivityEvent.dismissedNext(at: Date(), calendar: .current))
        if case .success(let notes) = Memory.apply(ProposedNote(change: NoteChange(
            action: .add, id: nil, about: "Mornings", says: "Slow start", basedOn: "three late mornings"), sent: [:]),
            to: book.notes, now: Date()) { book.replace(notes) }
        let started = Date()
        let ai = AIModel(prefs: prefs, store: AskingSession(question: asked, inner: .signedIn()),
                         transport: RecordedAI(), memory: book)
        report("the AI starts while the Keychain asks", Date().timeIntervalSince(started) < 5 && ai.isWaiting && !ai.isReady)
        // A task done last week, so the card is due whatever Clew noticed.
        let clock = MovableClock()
        // From noon: a week earlier is the same weekday in last week, whatever the hour and
        // the clock change between (review).
        let noon = Calendar.current.date(bySettingHour: 12, minute: 0, second: 0, of: Date())!
        clock.date = noon.addingTimeInterval(-7 * 86_400)
        let clew = Clew(store: try SQLiteStore.inMemory(), clock: clock, zones: SystemTimeZone())
        let done = AppModel(clew: clew, notify: false)
        let read = try clew.addItem(NewItem(title: "Read", shape: .habit(.daily))).id
        done.refresh()
        if let row = done.row(read) { done.tap(row) }
        clock.date = noon
        let week = AppModel(clew: clew, notify: false)
        week.useAI(ai)
        week.menuOpened(onList: true)
        report("no week card while the Keychain asks", !week.showsWeekCard)
        week.menuClosed()
        ai.signIn()
        report("no sign-in begins while it asks", ai.phase == .signedOut)
        ai.useAI = true   // as any change that checks whether AI is ready
        try await Task.sleep(for: .milliseconds(100))   // the read has begun by now
        report("Clew goes on while it asks", Date().timeIntervalSince(started) < 5 && ai.isWaiting)
        asked.answer()
        try await until { !ai.isWaiting }
        report("answered: signed in and ready", ai.phase == .signedIn && ai.isReady && ai.email == "you@example.com")
        report("the record is kept over the wait", ai.memory.activity.events.count == 1)
        week.menuOpened(onList: true)
        report("the week card comes with what Clew noticed",
               week.weekCard != nil && week.noticedShown.map(\.says) == ["Slow start"])
    }

    /// What next? (SPEC "What next?", by rules): when Next shows, what a press chooses,
    /// the answer's choices, what closes it, and what is remembered. Nothing is sent.
    @MainActor static func whatNextChecks(_ report: (String, Bool) -> Void) async throws {
        let clew = Clew(store: try SQLiteStore.inMemory(), clock: SystemClock(), zones: SystemTimeZone())
        try clew.closeCalendarPrompt()
        try clew.setTimelineShown(false)
        let intro = try clew.addItem(NewItem(title: "Write the intro", shape: .today)).id
        let model = AppModel(clew: clew, notify: false)
        let transport = RecordedAI()
        let ai = testAI(MemorySession.signedIn(), transport, "next")
        model.useAI(ai)
        report("no Next with one open task", !model.canShowNext)
        let one = WhatNextPanelState()
        one.toggle(model)
        let oneOpened = one.isOpen
        one.closeByPerson(model)
        report("…and pressing it then opens nothing, and closing nothing records nothing",
               !oneOpened && ai.memory.activity.events.allSatisfy { $0.kind != .nextDismissed })
        let anna = try clew.addItem(NewItem(title: "Reply to Anna", shape: .today)).id
        let rent = try clew.addItem(NewItem(title: "Pay rent", shape: .today)).id
        try clew.setPriority(itemId: rent, true)
        model.refresh()
        report("Next with two or more open tasks", model.canShowNext)
        await ai.refreshModels()
        ai.useAI = false
        report("Next with Use AI off too", model.canShowNext)
        ai.useAI = true
        let signedOut = AppModel(clew: clew, notify: false)
        signedOut.useAI(testAI(MemorySession(nil), RecordedAI(), "next-signed-out"))
        signedOut.refresh()
        let outAsk = WhatNextPanelState()
        outAsk.toggle(signedOut)
        report("signed out: Next shows and chooses", signedOut.canShowNext && outAsk.picks.count == 3)
        try clew.startFocus(itemId: intro, minutes: 30)
        try clew.pauseFocus()
        model.refresh()
        report("no Next while a focus timer exists, even paused", !model.canShowNext)
        try clew.stopFocus()
        model.refresh()

        // A press chooses at once by the rules; nothing is sent.
        let ask = WhatNextPanelState()
        let sentBefore = transport.asked
        ask.toggle(model)
        report("Next chooses at once: the important task, then the list's order",
               ask.picks.map(\.itemId) == [rent, intro, anna] && ask.first == rent)
        report("…with the rule's reason", ask.picks.map { model.whatNextReason($0) }
               == ["You marked it important", "On your list for today", "On your list for today"])
        try clew.setPriority(itemId: rent, false)
        model.refresh()
        report("a reason that stops being true is worked out again; the order stays",
               model.whatNextReason(ask.picks[0]) == "On your list for today" && ask.picks.first?.itemId == rent)
        try clew.setPriority(itemId: rent, true)
        model.refresh()
        report("…and nothing is sent", transport.asked == sentBefore)
        ask.choose(anna)
        report("another becomes the pick, the old pick takes its place", ask.picks.map(\.itemId) == [anna, intro, rent])
        ai.memory.clearActivity()
        ask.focus(model, minutes: 30)
        report("▶ Focus 30 min starts a focus on the pick and closes",
               model.focus?.itemId == anna && model.focus?.length == 30 * 60 && !ask.isOpen)
        let chosen = ai.memory.activity.events.last
        report("…remembered: nextChosen, focus, not the first pick",
               chosen?.kind == .nextChosen && chosen?.how == "focus" && chosen?.other == true && chosen?.task == "Reply to Anna")
        report("no Next once the focus runs", !model.canShowNext)
        try clew.stopFocus()
        model.refresh()

        // The title goes to the task; Not now; Next again.
        ask.toggle(model)
        ai.memory.clearActivity()
        ask.goTo(model)
        let opened = ai.memory.activity.events.last
        report("the title closes it and goes to the task, highlighted",
               !ask.isOpen && model.revealing == rent && model.highlightedRow == rent && model.highlightedBlock == nil)
        report("…remembered: open, the first pick", opened?.kind == .nextChosen && opened?.how == "open" && opened?.other == nil)
        // Its own second, then waited for: a fixed 1.2 s missed on slow CI runners (twice,
        // 2026-12-01). Still there at half a second, gone within three.
        try await Task.sleep(for: .milliseconds(500))
        let stillAtHalf = model.highlightedRow == rent
        let waitStart = Date()
        while model.highlightedRow != nil, Date().timeIntervalSince(waitStart) < 2.5 {
            try await Task.sleep(for: .milliseconds(100))
        }
        report("the highlight goes after about a second", stillAtHalf && model.highlightedRow == nil)
        ask.toggle(model)
        ai.memory.clearActivity()
        ask.closeByPerson(model)
        report("Not now closes it and is remembered as dismissed",
               !ask.isOpen && ai.memory.activity.events.map(\.kind) == [.nextDismissed])
        ask.toggle(model)
        ai.memory.clearActivity()
        ask.toggle(model)
        report("Next on an answer closes it, remembered as dismissed",
               !ask.isOpen && ai.memory.activity.events.map(\.kind) == [.nextDismissed])

        // While it shows: tasks leaving, focus starting, ready lost, the menu closing.
        ask.toggle(model)
        if let row = model.row(rent) { model.tap(row) }
        ask.update(model)
        report("a ticked pick leaves; the next becomes the pick; not chosen again",
               ask.picks.map(\.itemId) == [intro, anna])
        if let row = model.row(intro) { model.tap(row) }
        ask.update(model)
        report("fewer than 2 open tasks does not close it while a shown task is open",
               ask.picks.map(\.itemId) == [anna] && !model.canShowNext)
        ai.memory.clearActivity()
        if let row = model.row(anna) { model.tap(row) }
        ask.update(model)
        report("none left: it closes quietly", !ask.isOpen && ai.memory.activity.events.allSatisfy { $0.kind != .nextDismissed })
        for id in [rent, intro, anna] { if let row = model.row(id) { model.tap(row) } }
        ask.toggle(model)
        try clew.startFocus(itemId: anna, minutes: 15)
        model.refresh()
        ask.update(model)
        report("a focus starting elsewhere closes it", !ask.isOpen)
        try clew.stopFocus()
        model.refresh()
        ask.toggle(model)
        ai.useAI = false
        ask.update(model)
        let keptOpen = ask.isOpen
        ask.goTo(model)
        report("Use AI off leaves it open; choosing then is not remembered",
               keptOpen && ai.memory.activity.events.isEmpty)
        ai.useAI = true
        model.whatNext.toggle(model)
        let wasOpen = model.whatNext.isOpen
        model.menuClosed()
        report("closing the menu closes the panel", wasOpen && !model.whatNext.isOpen)

        // The rollover closes it (a clock of its own).
        final class Movable: Clock, @unchecked Sendable {
            var date = Date()
            func now() -> Date { date }
        }
        let clock = Movable()
        let days = Clew(store: try SQLiteStore.inMemory(), clock: clock, zones: SystemTimeZone())
        try days.closeCalendarPrompt()
        try days.setTimelineShown(false)
        for title in ["Write the intro", "Reply to Anna"] { _ = try days.addItem(NewItem(title: title, shape: .today)) }
        let daysModel = AppModel(clew: days, notify: false)
        daysModel.useAI(testAI(MemorySession.signedIn(), RecordedAI(), "next-days"))
        daysModel.refresh()
        daysModel.whatNext.toggle(daysModel)
        let shown = daysModel.whatNext.isOpen
        clock.date = clock.date.addingTimeInterval(86_400)
        daysModel.refresh()
        report("the rollover closes it", shown && !daysModel.whatNext.isOpen)

        // A fetched title: remembered as a link, never its title.
        let other = Clew(store: try SQLiteStore.inMemory(), clock: SystemClock(), zones: SystemTimeZone())
        try other.closeCalendarPrompt()
        try other.setTimelineShown(false)
        let page = try other.addItem(NewItem(title: "A page", titleOrigin: .fetched, url: URL(string: "https://example.com/a"),
                                             shape: .today)).id
        _ = try other.addItem(NewItem(title: "Write the intro", shape: .today))
        let otherModel = AppModel(clew: other, notify: false)
        let ai2 = testAI(MemorySession.signedIn(), RecordedAI(), "next-fetched")
        otherModel.useAI(ai2)
        otherModel.refresh()
        report("a fetched title is not typed for the rules",
               otherModel.whatNextCandidates().first { $0.itemId == page }?.typed == false
               && otherModel.whatNextCandidates().contains { $0.typed })
        let ask2 = WhatNextPanelState()
        ask2.toggle(otherModel)
        ask2.goTo(otherModel)
        let fetched = ai2.memory.activity.events.last
        report("choosing a fetched task remembers it as a link, never its title",
               fetched?.kind == .nextChosen && fetched?.task == nil && fetched?.link == true)
        // From the web for good (docs/AGENT.md §4): renamed, still a link to memory, and sent
        // marked; with its address as the title, never sent at all.
        _ = try other.editItem(id: page, ItemEdit(title: "My page", url: URL(string: "https://example.com/a")))
        let bare = QuickEntry.parse("https://example.com/team/plan-b")
        let address = try other.addItem(NewItem(title: bare.title, url: bare.url, shape: .today)).id
        try other.addStep(taskId: page, title: "Read it")
        await ai2.refreshModels()
        otherModel.refresh()
        report("a renamed page is still not the person's own words",
               otherModel.whatNextCandidates().first { $0.itemId == page }?.typed == false
               && otherModel.canSuggestSteps(page) && otherModel.suggestInput(page)?.untrusted == true)
        report("a title that is a link's address is never sent: no ✨",
               !otherModel.canSuggestSteps(address) && otherModel.suggestInput(address) == nil)
        if let step = otherModel.allSteps(of: page).first { otherModel.tapStep(step) }
        let ticked = ai2.memory.activity.events.suffix(2)   // the step, and the task it finished
        report("a step ticked on it is remembered without words",
               ticked.map(\.kind) == [.stepTicked, .taskTicked]
               && ticked.allSatisfy { $0.link && $0.task == nil && $0.step == nil })
        if let step = otherModel.allSteps(of: page).first, otherModel.row(page)?.isDone == true { otherModel.tapStep(step) }

        // The timeline's box, on today's hours and other days': what it knew is kept.
        let noonHere = Calendar.current.date(bySettingHour: 12, minute: 0, second: 0, of: Date())!
        final class AtNoon: Clock, @unchecked Sendable {
            let date: Date
            init(_ date: Date) { self.date = date }
            func now() -> Date { date }
        }
        let boxes = Clew(store: try SQLiteStore.inMemory(), clock: AtNoon(noonHere), zones: SystemTimeZone())
        try boxes.closeCalendarPrompt()
        try boxes.setTimelineShown(true)
        let boxModel = AppModel(clew: boxes, notify: false)
        boxModel.refresh()
        let mine = QuickEntry.Parsed(title: "My page", url: URL(string: "https://example.com/a"), isBareLink: false, fromWeb: .page)
        func fromPage() throws -> Int { try boxes.exportDocument().records.items.filter { $0.fromWeb == .page }.count }
        let onToday = boxModel.addOnTimeline(mine, at: noonHere.addingTimeInterval(3600), minutes: 30)
        let first = try fromPage()
        boxModel.showDay(by: 1)
        let onLater = boxModel.addOnShownDay(mine, at: noonHere.addingTimeInterval(25 * 3600), minutes: 30)
        let second = try fromPage()
        boxModel.showDay(by: -2)
        let onEarlier = boxModel.recordOnShownDay(mine, at: noonHere.addingTimeInterval(-25 * 3600), minutes: 30)
        let third = try fromPage()
        report("the timeline's box keeps that a title was a page's, on every day",
               onToday && onLater && onEarlier && [first, second, third] == [1, 2, 3])

        // What was recorded before 2027-01-01 may say "typed" of a page's title: dropped once.
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("clew-memory-\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: file) }
        let book = MemoryBook(url: file)
        book.add(about: "Mornings", says: "Hard to start before 9")
        book.record(ActivityEvent.make(.taskTicked, at: Date(), calendar: .current, task: "A page", typed: true))
        let kept = MemoryBook(url: file).activity.events.count
        var saved = try JSONSerialization.jsonObject(with: Data(contentsOf: file)) as? [String: Any] ?? [:]
        saved["version"] = 1
        try JSONSerialization.data(withJSONObject: saved).write(to: file)
        let once = MemoryBook(url: file)
        let onDisk = try JSONSerialization.jsonObject(with: Data(contentsOf: file)) as? [String: Any]
        report("activity from before the update is dropped once, the notes stay",
               kept == 1 && once.activity.events.isEmpty && once.notes.map(\.says) == ["Hard to start before 9"]
               && onDisk?["version"] as? Int == 2 && MemoryBook(url: file).notes.count == 1)

        ask2.toggle(otherModel)
        ask2.focus(otherModel, minutes: 30)
        let focused = ai2.memory.activity.events.last
        report("…with ▶ Focus too", focused?.how == "focus" && focused?.task == nil && focused?.link == true)
        try other.stopFocus()

        // Steps, blocks and ▶ Focus. A clock of its own: today at noon.
        final class Noon: Clock, @unchecked Sendable {
            let date: Date
            init() {
                date = Calendar.current.date(bySettingHour: 12, minute: 0, second: 0, of: Date())!
            }
            func now() -> Date { date }
        }
        let noon = Noon()
        let steps = Clew(store: try SQLiteStore.inMemory(), clock: noon, zones: SystemTimeZone())
        try steps.closeCalendarPrompt()
        try steps.setTimelineShown(true)
        let talk = try steps.addItem(NewItem(title: "Prepare the talk", shape: .today)).id
        let notes = try steps.addStep(taskId: talk, title: "Speech notes").id
        let own = try steps.addItem(NewItem(title: "Email Anna", shape: .today)).id
        let start = noon.date.addingTimeInterval(3600)
        try steps.placeStepOnTimeline(stepId: notes, start: start, minutes: 30)
        try steps.placeOnTimeline(itemId: own, start: start, minutes: 30)
        let ended = try steps.addItem(NewItem(title: "Water the plants", shape: .today)).id
        let earlier = try steps.placeOnTimeline(itemId: ended, start: noon.date.addingTimeInterval(-3 * 3600), minutes: 30)
        let soon = try steps.addItem(NewItem(title: "Call the bank", shape: .today)).id
        try steps.placeOnTimeline(itemId: soon, start: noon.date.addingTimeInterval(15 * 60), minutes: 15)   // the soon window's edge
        let paper = try steps.addItem(NewItem(title: "Write the report", shape: .today)).id
        let outline = try steps.addStep(taskId: paper, title: "Outline").id
        let sources = try steps.addStep(taskId: paper, title: "Sources").id
        _ = try steps.addStep(taskId: paper, title: "Draft")
        let two = noon.date.addingTimeInterval(2 * 3600)
        try steps.placeStepOnTimeline(stepId: outline, start: two, minutes: 30)
        let stepsModel = AppModel(clew: steps, notify: false)
        stepsModel.useAI(testAI(MemorySession.signedIn(), RecordedAI(), "next-steps"))
        stepsModel.refresh()
        report("no ▶ Focus for a task off the list only through its steps' blocks",
               !stepsModel.whatNextCanFocus(talk) && stepsModel.whatNextCanFocus(own))
        report("its title goes to its next block", stepsModel.whatNextBlock(talk, now: noon.date)?.block.stepId == notes)
        report("…or, all ended, its latest block today", stepsModel.whatNextBlock(ended, now: noon.date)?.id == earlier.id)
        stepsModel.requestReveal(talk, now: noon.date)
        report("going to a task on the timeline highlights that one block, not a row",
               stepsModel.highlightedRow == nil && stepsModel.highlightedBlock != nil
               && stepsModel.timeline?.blocks.first { $0.id == stepsModel.highlightedBlock }?.block.stepId == notes)
        func candidate(_ id: UUID) -> WhatNext.Candidate? { stepsModel.whatNextCandidates().first { $0.itemId == id } }
        report("an open step's block counts for its task",
               candidate(talk)?.blocks == [WhatNext.Block(start: start, end: start.addingTimeInterval(1800))])
        let order = WhatNext.choose(stepsModel.whatNextCandidates(), now: noon.date, calendar: .current)
        report("starting soon first, planned for later last, by their next block, then the list",
               order.map(\.itemId) == [soon, talk, own, paper])
        let pressed = WhatNextPanelState()
        pressed.toggle(stepsModel, now: noon.date)
        report("Next picks by the rules, not the list's order: starting soon, though lower in the list",
               pressed.picks.map(\.itemId) == [soon, talk, own])
        let at = start.formatted(date: .omitted, time: .shortened)
        report("…with their reasons", order.map { stepsModel.whatNextReason($0, now: noon.date) } == [
            "On your timeline at \(noon.date.addingTimeInterval(900).formatted(date: .omitted, time: .shortened))",
            "On your timeline at \(at)", "On your timeline at \(at)",
            "On your timeline at \(two.formatted(date: .omitted, time: .shortened))"])
        _ = try steps.tickStep(id: sources)
        stepsModel.refresh()
        report("a step done: counted", candidate(paper)?.stepsDone == 1 && candidate(paper)?.steps == 3)
        _ = try steps.tickStep(id: outline)
        stepsModel.refresh()
        let stillPlaced = stepsModel.timeline?.blocks.contains { $0.block.stepId == outline } == true
        report("a done step's block does not count: no longer planned, started",
               stillPlaced && candidate(paper)?.blocks.isEmpty == true
               && stepsModel.whatNextReason(WhatNext.Choice(itemId: paper, reason: .onList), now: noon.date)
               == "2 of 3 steps done")
        // A goal on Today: marked as a goal, open until its total is reached.
        let goal = try steps.addItem(NewItem(title: "Run", shape: .goal(target: 2))).id
        try steps.moveToToday(itemId: goal)
        stepsModel.refresh()
        let goalOpen = candidate(goal)?.isGoal == true
        if let row = stepsModel.row(goal) { stepsModel.tap(row) }
        let afterOne = candidate(goal) != nil
        if let row = stepsModel.row(goal) { stepsModel.tap(row) }
        report("a goal is marked a goal, open after a +1, gone once reached",
               goalOpen && afterOne && candidate(goal) == nil)
        try steps.setTimelineShown(false)
        stepsModel.refresh()
        report("with the timeline off, no rule sees blocks", candidate(own)?.blocks.isEmpty == true)
    }

    /// Notes to tasks (SPEC "Notes to tasks"): the Notes choice, ✨ on a note, the
    /// suggestion and its one click, Sort with ✨, what closes them, and that notes never
    /// shape Memory.
    @MainActor static func notesToTasksChecks(_ report: (String, Bool) -> Void) async throws {
        let clew = Clew(store: try SQLiteStore.inMemory(), clock: SystemClock(), zones: SystemTimeZone())
        try clew.closeCalendarPrompt()
        try clew.setTimelineShown(false)
        _ = try clew.addItem(NewItem(title: "Write the intro", shape: .today))
        _ = try clew.addItem(NewItem(title: "Reply to Anna", shape: .today))
        let bank = try clew.addNote("bank card?? call them, then order a new one").id
        let quote = try clew.addNote("a nice quote").id
        let model = AppModel(clew: clew, notify: false)
        let transport = RecordedAI()
        let ai = testAI(MemorySession.signedIn(), transport, "notes-tasks")
        model.useAI(ai)
        await ai.refreshModels()
        model.refresh()
        func until(_ done: @escaping () -> Bool) async throws {
            for _ in 0..<100 where !done() { try await Task.sleep(for: .milliseconds(20)) }
        }
        struct Missing: Error {}
        func need<T>(_ value: T?) throws -> T {
            guard let value else { throw Missing() }
            return value
        }
        func task(_ title: String, today: Bool = false, steps: [String] = [], id: String? = nil) -> [String: Any] {
            var item: [String: Any] = ["kind": "task", "title": title, "where": today ? "today" : "later",
                                       "reason": "Errands fit the afternoon", "steps": steps]
            if let id { item["id"] = id }
            return item
        }
        let thought: [String: Any] = ["kind": "thought", "title": NSNull(), "where": NSNull(), "reason": NSNull(), "steps": []]
        report("the Notes choice starts at the note you ask about", ai.notesAccess == .one && ai.canSuggestFromNotes)
        ai.notesAccess = .off
        report("Off: no ✨ on notes", !ai.canSuggestFromNotes)
        ai.notesAccess = .one

        // ✨ on a note: that note only, no activity; the suggestion; one click.
        let ask = NoteTaskAsk()
        ai.record(.taskTicked, task: "Earlier", typed: true)
        var note = try need(model.openNotes.first { $0.id == bank })
        transport.reply(200, RecordedAI.answer(task("Call the bank about the card", today: true,
                                                    steps: ["Call the number on the back", "Order a new card"])))
        ask.ask(note, model: model)
        report("✨ asks: a spinner under the note", ask.asking == .one(bank))
        let busy = transport.asked
        if let other = model.openNotes.first(where: { $0.id == quote }) { ask.ask(other, model: model) }
        try await until { ask.asking == nil }
        report("one request at a time: a second ✨ is ignored while one runs", transport.asked == busy + 1)
        report("it sends that note's text and nothing else of the notes",
               transport.lastInput["note"] as? String == "bank card?? call them, then order a new one"
               && transport.lastInput["notes"] == nil && transport.lastInput["tasks"] == nil)
        report("…with no recent activity (notes never shape Memory)",
               ((transport.lastInput["memory"] as? [String: Any])?["activity"] as? [Any])?.isEmpty == true
               && ai.memory.activity.events.count == 1)
        report("the suggestion shows under its note", ask.shown[bank] == .suggestion(.task(
            title: "Call the bank about the card", today: true, reason: "Errands fit the afternoon",
            steps: ["Call the number on the back", "Order a new card"])))
        ask.add(bank, today: true, model: model)
        let made = model.today?.rows.first { $0.item.title == "Call the bank about the card" }
        report("Add to Today makes the task with its steps in one click; the note is done",
               made != nil && model.allSteps(of: made!.id).map(\.step.title) == ["Call the number on the back", "Order a new card"]
               && model.doneNotes.first { $0.id == bank }?.madeTo == .today && ask.shown[bank] == nil)
        report("…and nothing about it is recorded", ai.memory.activity.events.count == 1)

        // A thought; Not now; a failure; usage limit.
        note = try need(model.openNotes.first { $0.id == quote })
        transport.reply(200, RecordedAI.answer(thought))
        ask.ask(note, model: model)
        try await until { ask.asking == nil }
        report("a note that is not a task: the thought line", ask.shown[quote] == .suggestion(.thought))
        ask.dismiss(quote)
        report("OK drops it; the note stays open", ask.shown[quote] == nil && model.openNotes.contains { $0.id == quote })
        transport.reply(200, RecordedAI.answer(task("A\nB")))
        ask.ask(note, model: model)
        try await until { ask.asking == nil }
        report("nothing that passes: Couldn't suggest a task", ask.shown[quote] == .failed)
        transport.reply(429, [#"{"error":{"code":"subscription_sharing_usage_limit_exceeded"}}"#])
        ask.ask(note, model: model)
        try await until { ask.asking == nil }
        report("usage limit under the note", ask.shown[quote] == .usageLimit)
        ask.dismiss(quote)

        // Editing a note stops its request; Esc cancels first, then drops.
        transport.reply(200, RecordedAI.answer(task("Late")))
        ask.ask(note, model: model)
        ask.editing(quote)
        try await Task.sleep(for: .milliseconds(300))
        report("editing the note stops its request: nothing appears later", ask.asking == nil && ask.shown[quote] == nil)
        ask.doneEditing()
        transport.clearReplies()
        transport.reply(200, RecordedAI.answer(task("Keep it")))
        ask.ask(note, model: model)
        let escAsking = ask.escape() && ask.asking == nil
        try await Task.sleep(for: .milliseconds(300))
        transport.clearReplies()
        transport.reply(200, RecordedAI.answer(task("Keep it")))
        ask.ask(note, model: model)
        try await until { ask.asking == nil }
        let escShown = ask.escape() && ask.shown.isEmpty
        report("Esc cancels asking first, then drops what shows, then goes back", escAsking && escShown && !ask.escape())

        // Sort with ✨: all open notes, with All; each note its own; a changed note gets none.
        let milk = try clew.addNote("milk, eggs").id
        let third = try clew.addNote("plan the trip: book the hotel, then the train").id
        model.refresh()
        report("no Sort with the note you ask about", { ask.sort(model: model); return ask.asking == nil }())
        ai.notesAccess = .all
        // The ids follow the order Sort sends (the page's, newest first); notes made in the
        // same second may come in either order, so the answer is built from it.
        let order = model.openNotes.map(\.id)
        func q(_ id: UUID) -> String { "q\((order.firstIndex(of: id) ?? 98) + 1)" }
        transport.reply(200, RecordedAI.answer(["notes": [task("Plan the trip", steps: ["Book the hotel", "Book the train"], id: q(third)),
                                                          task("Buy milk and eggs", today: true, id: q(milk)),
                                                          thought.merging(["id": q(quote)]) { $1 }]]))
        let orderTexts = model.openNotes.map(\.text)
        ask.sort(model: model)
        report("Sort asks: Sorting…", ask.asking == .sort)
        try clew.editNote(id: milk, text: "milk, eggs, bread")   // changed while sorting
        model.refresh()
        try await until { ask.asking == nil }
        let sent = transport.lastInput["notes"] as? [[String: Any]]
        report("Sort sends every open note with short ids, in the page's order (newest first)",
               sent?.map { $0["id"] as? String } == ["q1", "q2", "q3"] && sent?.map { $0["text"] as? String } == orderTexts)
        report("each note gets its own; a note changed meanwhile gets none",
               ask.shown[third] == .suggestion(.task(title: "Plan the trip", today: false, reason: "Errands fit the afternoon",
                                                       steps: ["Book the hotel", "Book the train"]))
               && ask.shown[milk] == nil && ask.shown[quote] == .suggestion(.thought))
        model.setNoteDone(third, true)
        ask.update(model)
        report("a note marked done loses its suggestion", ask.shown[third] == nil)

        // A suggestion's note edited after another note was asked: it still goes (review).
        ask.dropAll()
        transport.clearReplies()
        let a = try need(model.openNotes.first { $0.id == quote })
        transport.reply(200, RecordedAI.answer(thought))
        ask.ask(a, model: model)
        try await until { ask.asking == nil }
        let b = try need(model.openNotes.first { $0.id != quote })
        transport.reply(200, RecordedAI.answer(thought))
        ask.ask(b, model: model)
        try await until { ask.asking == nil }
        try clew.editNote(id: quote, text: "“Small steps, every day.” (Anon)")
        model.refresh()
        ask.update(model)
        report("a note edited elsewhere loses its suggestion, though another note was asked after it",
               ask.shown[quote] == nil && ask.shown[b.id] != nil)
        // A failure's 5 seconds are its own, whatever is asked after it (review).
        ask.dropAll()
        let c = try need(model.openNotes.first { $0.id == quote })
        transport.reply(200, RecordedAI.answer(task("A\nB")))
        ask.ask(c, model: model)
        try await until { ask.asking == nil }
        let failedFirst = ask.shown[quote] == .failed
        transport.reply(200, RecordedAI.answer(thought))
        ask.ask(b, model: model)
        try await until { ask.asking == nil }
        for _ in 0..<70 where ask.shown[quote] == .failed { try await Task.sleep(for: .milliseconds(100)) }
        report("a failure under a note goes after 5 seconds, though another note was asked meanwhile",
               failedFirst && ask.shown[quote] == nil)
        // Sort's own failures, at the top.
        ask.dropAll()
        transport.reply(200, RecordedAI.answer(["notes": [task("A\nB", id: "q1")]]))
        ask.sort(model: model)
        try await until { ask.asking == nil }
        let sortFailed = ask.sortFailure == .failed
        transport.reply(429, [#"{"error":{"code":"subscription_sharing_usage_limit_exceeded"}}"#])
        ask.sort(model: model)
        try await until { ask.asking == nil }
        report("Sort's failure and usage limit show at the top", sortFailed && ask.sortFailure == .usageLimit)
        ask.dismissSortFailure()
        // A note being edited gets nothing from Sort.
        let order2 = model.openNotes.map(\.id)
        transport.reply(200, RecordedAI.answer(["notes": order2.enumerated().map { thought.merging(["id": "q\($0.offset + 1)"]) { $1 } }]))
        ask.sort(model: model)
        ask.editing(order2[0])
        try await until { ask.asking == nil }
        ask.doneEditing()
        report("Sort's answer does not land under a note being edited",
               ask.shown[order2[0]] == nil && ask.shown[order2[1]] == .suggestion(.thought))
        // Lowering stops Sort; Off drops everything.
        ai.notesAccess = .all
        transport.reply(200, RecordedAI.answer(["notes": [task("X", id: "q1")]]))
        ask.sort(model: model)
        ai.notesAccess = .one
        ask.update(model)
        report("lowered from All while sorting: Sort stops", ask.asking == nil)
        transport.clearReplies()
        transport.reply(200, RecordedAI.answer(thought))
        if let n = model.openNotes.first { ask.ask(n, model: model) }
        try await until { ask.asking == nil }
        ai.notesAccess = .off
        ask.update(model)
        report("Off: every suggestion goes", ask.shown.isEmpty && ask.asking == nil)
        ai.notesAccess = .one
        // An ended sign-in: everything goes, what showed under other notes too.
        transport.reply(200, RecordedAI.answer(thought))
        let shownBefore = try need(model.openNotes.first)
        ask.ask(shownBefore, model: model)
        try await until { ask.asking == nil }
        let hadShown = !ask.shown.isEmpty
        transport.reply(200, [#"data: {"type":"response.failed","response":{"error":{"code":"subscription_sharing_invalid_user"}}}"#])
        if let n = model.openNotes.last { ask.ask(n, model: model) }
        try await until { ask.asking == nil }
        report("a sign-in OpenAI ended: ✨ and every suggestion go", hadShown && ask.shown.isEmpty && !ai.canSuggestFromNotes)
    }

    /// `CLEW_AI_RENDER=1`: Settings › AI signed out, signed in (with the one-time note),
    /// without the plan permission, and after OpenAI ended the sign-in; Add Step…'s line
    /// with suggestions, thinking, a failure and the usage limit; the details with
    /// suggestions. Light and dark, to the temporary folder's ClewSnapshots.
    static func renderAIAndExit() -> Never {
        let dir = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("ClewSnapshots")
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        Task { @MainActor in
            do {
                let clew = Clew(store: try SQLiteStore.inMemory(), clock: SystemClock(), zones: SystemTimeZone())
                try clew.closeCalendarPrompt()
                try clew.setTimelineShown(false)
                let talk = try clew.addItem(NewItem(title: "Prepare the talk", shape: .today)).id
                try clew.addStep(taskId: talk, title: "Make slides")
                let model = AppModel(clew: clew, notify: false)
                let looks: [(String, NSAppearance.Name)] = [("light", .aqua), ("dark", .darkAqua)]

                let states: [(String, SessionStore, Bool)] = [
                    ("out", MemorySession(nil), false), ("in", MemorySession.signedIn(), false),
                    ("noplan", MemorySession.signedIn(plan: false), false), ("ended", MemorySession(nil), true),
                ]
                for (name, store, ended) in states {
                    let suite = "clew-ai-render-\(name)"
                    let prefs = UserDefaults(suiteName: suite)!
                    prefs.removePersistentDomain(forName: suite)
                    prefs.set(true, forKey: AIModel.Key.useAI)
                    prefs.set(ended, forKey: AIModel.Key.ended)
                    let ai = AIModel(prefs: prefs, store: store, transport: RecordedAI(), memory: MemoryBook(url: nil))
                    await ai.refreshModels()
                    for (look, appearance) in looks {
                        render(AISettings(ai: ai).formStyleGrouped().frame(width: 550), appearance: appearance,
                               to: dir.appendingPathComponent("ai-settings-\(name)-\(look).png"))
                    }
                }
                // Memory, with notes from Clew and from you (SPEC "Memory").
                let known = testAI(MemorySession.signedIn(), RecordedAI(), "render-notes")
                known.planNoteSeen = true
                await known.refreshModels()
                known.memory.add(about: "Mornings", says: "Hard to start before 9")
                for (about, says, basedOn) in [("Writing", "Goes better before noon", "5 of 6 writing tasks ticked before 12"),
                                               ("Steps", "Usually keeps three suggested steps", "Kept 3 of 5 on four tasks")] {
                    if case .success(let notes) = Memory.apply(ProposedNote(change: NoteChange(
                        action: .add, id: nil, about: about, says: says, basedOn: basedOn), sent: [:]),
                        to: known.memory.notes, now: Date()) { known.memory.replace(notes) }
                }
                for (look, appearance) in looks {
                    render(AISettings(ai: known).formStyleGrouped().frame(width: 550), appearance: appearance,
                           to: dir.appendingPathComponent("ai-settings-notes-\(look).png"))
                    render(NoteEditor(draft: NoteDraft(known.memory.shown.first), save: { _, _ in }, cancel: {}),
                           appearance: appearance, to: dir.appendingPathComponent("ai-note-editor-\(look).png"))
                }
                // What Clew noticed in last week's card, with and without last week's lines.
                known.memory.confirm(known.memory.notes.first { $0.says == "Goes better before noon" }!.id)
                let notes = [Note(id: UUID(), about: "Writing", says: "Goes better before noon", from: .clew, made: Date(), changed: Date()),
                             Note(id: UUID(), about: "Steps", says: "Usually keeps three suggested steps, and adds the rest later by hand",
                                  from: .clew, made: Date(), changed: Date())]
                let recap = WeekRecap(weekStart: LocalDay(string: "2026-11-16")!, done: 23, focusMinutes: 200, watched: 4,
                                      read: nil, highlights: [])
                for (look, appearance) in looks {
                    render(WeekCardView(recap: nil, noticed: notes, onClose: {}).frame(width: 340), appearance: appearance,
                           to: dir.appendingPathComponent("ai-noticed-notes-only-\(look).png"))
                    render(WeekCardView(recap: recap, noticed: notes, onClose: {}).frame(width: 340), appearance: appearance,
                           to: dir.appendingPathComponent("ai-noticed-card-\(look).png"))
                    render(AISettings(ai: known).formStyleGrouped().frame(width: 550), appearance: appearance,
                           to: dir.appendingPathComponent("ai-settings-confirmed-\(look).png"))
                }
                let ai = testAI(MemorySession.signedIn(), RecordedAI(), "render-line")
                await ai.refreshModels()
                model.useAI(ai)
                let lineStates: [(String, SuggestionAsk.State)] = [
                    ("shown", .shown(["Write the opening line", "List three points that support it",
                                      "Practice out loud once and time yourself"])),
                    ("thinking", .thinking), ("failed", .failed), ("limit", .usageLimit),
                ]
                for (name, state) in lineStates {
                    SuggestionAsk.preset = state
                    for (look, appearance) in looks {
                        render(NewStepLine(model: model, taskId: talk, taskTitle: "Prepare the talk", close: {})
                            .frame(width: 340), appearance: appearance,
                               to: dir.appendingPathComponent("ai-line-\(name)-\(look).png"))
                    }
                }
                SuggestionAsk.preset = lineStates[0].1
                for (look, appearance) in looks {
                    render(RootView(model: model, screen: .detail(talk)), appearance: appearance,
                           to: dir.appendingPathComponent("ai-detail-\(look).png"))
                }
                SuggestionAsk.preset = nil
                // What next? (SPEC "What next?"): the list with its panel in each state.
                let anna = try clew.addItem(NewItem(title: "Reply to Anna", shape: .today)).id
                let rent = try clew.addItem(NewItem(title: "Pay rent before the weekend", shape: .today)).id
                model.refresh()
                model.whatNext.showForRender([WhatNext.Choice(itemId: talk, reason: .onTimelineNow),
                                              WhatNext.Choice(itemId: anna, reason: .onList),
                                              WhatNext.Choice(itemId: rent, reason: .onList)])
                for (look, appearance) in looks {
                    render(RootView(model: model, screen: .list), appearance: appearance,
                           to: dir.appendingPathComponent("ai-next-shown-\(look).png"))
                }
                model.whatNext.close()
                // Notes to tasks (SPEC "Notes to tasks"): the Notes page with a suggestion, a
                // thought and a failure; Sort while it runs and its usage limit.
                let bankNote = try clew.addNote("bank card?? call them, then order a new one").id
                let quoteNote = try clew.addNote("“Small steps, every day.”").id
                let milkNote = try clew.addNote("milk").id
                ai.notesAccess = .all
                model.refresh()
                let noteStates: [(String, @MainActor (NoteTaskAsk) -> Void)] = [
                    ("shown", { $0.showForRender([
                        bankNote: .suggestion(.task(title: "Call the bank about the card", today: true,
                                                    reason: "Quick errands fit the morning",
                                                    steps: ["Find the card's last 4 digits", "Call the number on the back",
                                                            "Order a new card"])),
                        quoteNote: .suggestion(.thought), milkNote: .failed]) }),
                    ("sorting", { $0.showForRender([:], asking: .sort) }),
                    ("limit", { $0.showForRender([:], sortFailure: .usageLimit) }),
                ]
                for (name, preset) in noteStates {
                    NoteTaskAsk.preset = preset
                    for (look, appearance) in looks {
                        render(RootView(model: model, screen: .notes), appearance: appearance,
                               to: dir.appendingPathComponent("ai-notes-\(name)-\(look).png"))
                    }
                }
                NoteTaskAsk.preset = nil
                for (look, appearance) in looks {
                    render(AISettings(ai: ai).formStyleGrouped().frame(width: 550), appearance: appearance,
                           to: dir.appendingPathComponent("ai-settings-notes-choice-\(look).png"))
                }
                exit(0)
            } catch {
                print("render failed:", error)
                exit(1)
            }
        }
        RunLoop.main.run()
        exit(1)
    }
}

private extension View {
    func formStyleGrouped() -> some View { Form { self }.formStyle(.grouped) }
}
#endif
