import ClewCore
import ClewDomain
import Foundation
import Testing

private struct Harness {
    let store = FakeStore()
    let clock = TestClock(ISO8601DateFormatter().date(from: "2026-11-10T14:00:00Z")!)   // 9:00 in New York
    let clew: Clew
    init() { clew = Clew(store: store, clock: clock, zones: FixedZone("America/New_York")) }
}

/// Words from the web stay so (docs/AGENT.md §4): what AI may see of a task and keep from it.
@Suite struct FromWebTests {
    private func url(_ s: String) -> URL { URL(string: s)! }

    @Test func aPagesTitleStaysFromTheWebWhenEdited() throws {
        let h = Harness()
        let item = try h.clew.addItem(NewItem(title: "A talk", titleOrigin: .fetched, url: url("https://youtu.be/x"), shape: .later))
        #expect(item.fromWeb == .page)
        let edited = try h.clew.editItem(id: item.id, ItemEdit(title: "My talk", url: nil))
        #expect(edited.titleOrigin == .typed && edited.fromWeb == .page)
        // Edited in the box, before it was saved.
        let early = try h.clew.addItem(NewItem(title: "My talk", fromWeb: .page, url: url("https://youtu.be/x"), shape: .today))
        #expect(early.titleOrigin == .typed && early.fromWeb == .page)
    }

    @Test func thePersonsOwnWordsAreNot() throws {
        let h = Harness()
        for new in [NewItem(title: "Call Dr. Lee: 10/12?", shape: .today), NewItem(title: "ML course", url: url("https://course.example/ml"), shape: .later)] {
            #expect(try h.clew.addItem(new).fromWeb == .no)
        }
        let note = try h.clew.addNote("Book the train"), task = try h.clew.makeTask(fromNote: note.id, in: .later)
        #expect(task.fromWeb == .no)
    }

    /// Every way of adding a bare link: its address is the title.
    @Test func aBareLinkIsItsAddress() throws {
        for text in ["https://www.youtube.com/watch?v=abc", "https://example.com/", "http://payroll-internal", "https://Example.com/Team/Plan-B/",
                     "http://localhost:8080/a", "https://example.com/a%20b/%C3%BC", "https://user:pw@example.com/x#part",
                     "http://[fd00::1]/secret", "http://[fd00::1]:8080/secret", "https://müller.example/plan", "https://xn--mller-kva.example/plan",
                     "https://example.com/" + String(repeating: "a", count: 200), "https://example.com/?q=" + String(repeating: "b", count: 200),
                     "https://example.com/blog/example.com-" + String(repeating: "a", count: 90),
                     "https://" + String(repeating: "h", count: 45) + "." + String(repeating: "i", count: 45) + ".example/secret",
                     "https://example.com/a/?q=" + String(repeating: "c", count: 200)] {
            let h = Harness()
            let p = QuickEntry.parse(text)
            #expect(p.isBareLink)
            #expect(try h.clew.addItem(NewItem(title: p.title, url: p.url, shape: .today)).fromWeb == .address, "\(text)")
        }
        let h = Harness(), p = QuickEntry.parse("https://example.com/team/plan-b")
        let start = h.clock.now().addingTimeInterval(3600)
        #expect(try h.clew.addOnTimeline(title: p.title, url: p.url, start: start).item.fromWeb == .address)
    }

    /// The timeline's box says what it knows, on today's hours and other days'.
    @Test func theTimelineKeepsWhatTheBoxKnew() throws {
        let h = Harness()
        let today = try h.clew.today().day
        func at(_ days: Int) -> Date { h.clock.now().addingTimeInterval(Double(days) * 86_400) }
        let link = url("https://example.com/a")
        #expect(try h.clew.addOnTimeline(title: "Mine now", fromWeb: .page, url: link, start: at(0)).item.fromWeb == .page)
        #expect(try h.clew.addOnDay(title: "Mine now", fromWeb: .page, url: link, day: today.adding(days: 1), start: at(1)).item.fromWeb == .page)
        #expect(try h.clew.addRecordedOnDay(title: "Mine now", fromWeb: .page, url: link, day: today.adding(days: -1), start: at(-1)).item.fromWeb == .page)
    }

    @Test func anAddressAmongOtherWordsIsOneToo() {
        func least(_ title: String, _ link: String) -> FromWeb { .least(title: title, titleOrigin: .fetched, url: url(link)) }
        let link = "https://www.example.com/team/plan-b?key=1"
        for title in ["example.com/team/plan-b", "Plan B (EXAMPLE.com/Team/plan-b) – Example", "See https://other.org/x", "www.example.com/team/plan-b/",
                      "Plans, all of them: example.com/team/pl…"] {
            #expect(least(title, link) == .address, "\(title)")
        }
        for title in ["Plan B", "Plan B | example.com", "team/plan-b", "Plans, all of them…", "Why the exam…"] { #expect(least(title, link) == .page, "\(title)") }
        #expect(least("[fd00::1]/secret", "http://[fd00::1]/secret") == .address && least("fd00::1/secret", "http://[fd00::1]/secret") == .address)
        #expect(least("bücher.example/secret", "https://xn--bcher-kva.example/secret") == .address)
        #expect(least("xn--bcher-kva.example/secret", "https://bücher.example/secret") == .address)
        #expect(least("Example.com – news", "https://example.com/") == .address)
        // A whole address needs no link of its own: typed in brackets, or a task made from a note.
        #expect(FromWeb.least(title: "Read (https://other.org/x)", titleOrigin: .typed, url: nil) == .address)
        #expect(FromWeb.least(title: "Read other.org", titleOrigin: .typed, url: nil) == .no)
    }

    @Test func editingCanRaiseItAndNeverLowersIt() throws {
        let h = Harness()
        let item = try h.clew.addItem(NewItem(title: "Plan", shape: .today))
        let raised = try h.clew.editItem(id: item.id, ItemEdit(title: "example.com/plan", url: url("https://example.com/plan")))
        #expect(raised.fromWeb == .address)
        #expect(try h.clew.editItem(id: item.id, ItemEdit(title: "Plan", url: nil)).fromWeb == .address)
        // The address moved from Link into the title, in one save.
        let linked = try h.clew.addItem(NewItem(title: "Plan", url: url("https://example.com/plan"), shape: .today))
        #expect(linked.fromWeb == .no)
        #expect(try h.clew.editItem(id: linked.id, ItemEdit(title: "Plan example.com/plan", url: nil)).fromWeb == .address)
    }

    @Test func importedTitlesAre() throws {
        let h = Harness()
        func scan(_ title: String) throws -> Item {
            try h.clew.importExternal(ImportBatch(source: .extensionYouTube, entries: [ExternalEntry(externalRef: "aaaaaaaaaaa", title: title)], listTotal: 1))
            return try #require(h.store.state.items.values.first)
        }
        #expect(try scan("How bridges stand").fromWeb == .page)
        #expect(try scan("See https://other.org/x").fromWeb == .address)   // a rescan's new title
        _ = try h.clew.saveArticle(address: "https://example.com/long-read", canonical: nil, title: "https://example.com/long-read")
        #expect(h.store.state.items.values.first { $0.source == .extensionArticles }?.fromWeb == .address)   // a page without a title
    }

    /// The box: a page's title and the pasted link, read apart.
    @Test func theBoxReadsItsPageTitleAndLinkApart() {
        let link = url("https://example.com/secret")
        let page = QuickEntry.Filled(title: "Notes on https://other.org/a and more", url: link)
        let p = QuickEntry.parse(page.text, filled: page)
        #expect(p == .init(title: page.title, url: link, isBareLink: false, titleOrigin: .fetched, fromWeb: .address))
        // Without the title it knows, the link inside it would have been taken and the address left as words.
        #expect(QuickEntry.parse(page.text).title.contains("example.com/secret"))

        let birds = QuickEntry.Filled(title: "Birds", url: link)
        #expect(QuickEntry.parse("My birds \(link)", filled: birds) == .init(title: "My birds", url: link, isBareLink: false, titleOrigin: .typed, fromWeb: .page))
        #expect(QuickEntry.parse("Birds", filled: birds) == .init(title: "Birds", url: nil, isBareLink: false, titleOrigin: .fetched, fromWeb: .page))
        #expect(QuickEntry.parse("Birds of mine", filled: birds).fromWeb == .page)
        #expect(QuickEntry.parse("\(link)", filled: birds).isBareLink)
        #expect(QuickEntry.parse("Birds \(link)", filled: nil).fromWeb == .no)
        // What is left of the pasted address when its space or its https:// is deleted.
        for text in ["Birds\(link)", "Birds example.com/secret"] {
            #expect(QuickEntry.parse(text, filled: birds).fromWeb == .address, "\(text)")
        }
        // The pasted link edited or deleted: the one in the page's title is still not it.
        #expect(QuickEntry.parse("\(page.title) https://example.com/new", filled: page).url == url("https://example.com/new"))
        #expect(QuickEntry.parse("\(page.title) https://example.com/new", filled: page).title == page.title)
        #expect(QuickEntry.parse(page.title, filled: page) == .init(title: page.title, url: nil, isBareLink: false, titleOrigin: .fetched, fromWeb: .address))
        // A page titled with its own address, its link deleted.
        let own = QuickEntry.Filled(title: "example.com/secret", url: link)
        #expect(QuickEntry.parse(own.title, filled: own).fromWeb == .address)
        #expect(QuickEntry.parse("\(birds.title) \(link) today", filled: birds) == .init(title: "Birds today", url: link, isBareLink: false, fromWeb: .page))
        let twice = QuickEntry.Filled(title: "See \(link)", url: link)
        #expect(QuickEntry.parse(twice.title, filled: twice).title == twice.title && QuickEntry.parse(twice.title, filled: twice).url == nil)
        let changed = QuickEntry.parse("\(twice.title) https://example.com/b", filled: twice)
        #expect(changed.title == twice.title && changed.url == url("https://example.com/b"))
        // A word before the title: the link in the title is still not it.
        let before = QuickEntry.parse("My \(page.title) \(link)", filled: page)
        #expect(before.title == "My \(page.title)" && before.url == link)
        let beforeNew = QuickEntry.parse("My \(page.title) https://example.com/new", filled: page)
        #expect(beforeNew.title == "My \(page.title)" && beforeNew.url == url("https://example.com/new"))
        // Another link typed before the pasted one: the pasted one stays the link.
        #expect(QuickEntry.parse("\(birds.title) https://b.org \(link)", filled: birds).url == link)
        // Shortened with its link deleted: one new word, still the page's.
        let chinese = QuickEntry.Filled(title: "机器学习入门教程", url: link)
        #expect(QuickEntry.parse("机器学习入门", filled: chinese) == .init(title: "机器学习入门", url: nil, isBareLink: false, fromWeb: .page))
        // The page's title is its own link.
        let itself = QuickEntry.Filled(title: link.absoluteString, url: link)
        #expect(QuickEntry.parse(itself.text, filled: itself).title == link.absoluteString)
    }

    /// Before it was recorded: what can't be told is taken as from the web.
    @Test func olderItems() throws {
        func old(_ title: String, _ origin: TitleOrigin = .typed, _ source: Source = .user, _ link: String? = nil) -> FromWeb {
            .ofOldItem(title: title, titleOrigin: origin, source: source, url: link.flatMap(URL.init(string:)))
        }
        #expect(old("Write the intro") == .no && old("Write the intro", .typed, .notification) == .no)
        for title in ["example.com", "a/b", "watch?v", "host:80"] { #expect(old(title) == .address, "\(title)") }
        #expect(old("payroll-internal", .typed, .user, "http://payroll-internal/") == .address)
        #expect(old("Birds", .fetched) == .page && old("Birds", .typed, .user, "https://example.com/b") == .page)
        for source in [Source.extensionYouTube, .extensionX, .extensionArticles, .dayflow, .import] { #expect(old("Birds", .typed, source) == .page, "\(source)") }

        // An export from before has no `fromWeb`; one from now keeps it.
        let h = Harness()
        let item = try h.clew.addItem(NewItem(title: "Birds", fromWeb: .page, shape: .today))
        let data = try JSONEncoder().encode(item)
        #expect(try JSONDecoder().decode(Item.self, from: data) == item)
        var object = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        object["fromWeb"] = nil
        object["source"] = "extension.x"
        #expect(try JSONDecoder().decode(Item.self, from: JSONSerialization.data(withJSONObject: object)).fromWeb == .page)
        object["source"] = "user"
        #expect(try JSONDecoder().decode(Item.self, from: JSONSerialization.data(withJSONObject: object)).fromWeb == .no)
    }
}
