import ClewCore
import ClewDomain
import SwiftUI

/// How each Daruma looks and whose hand its word is in (SPEC "Daruma", 2026-12-10). The
/// images are made by design/daruma/make-daruma.swift; the sources are in design/daruma/.
struct DarumaArt {
    let asset: String
    let word: String
    let master: String
    let work: String
    let collection: LocalizedStringResource

    static let chuxin = DarumaArt(asset: "Daruma/done-1", word: "初", master: "智永", work: "《真草千字文》",
                                  collection: "National Diet Library, Japan")
    static let shi = DarumaArt(asset: "Daruma/done-10", word: "十", master: "黃庭堅", work: "《廉頗藺相如列傳》",
                               collection: "The Metropolitan Museum of Art, New York")
    static let bai = DarumaArt(asset: "Daruma/done-100", word: "百", master: "王羲之", work: "《集王聖教序》",
                               collection: "National Palace Museum, Taipei")
    static let qian = DarumaArt(asset: "Daruma/done-1000", word: "千", master: "顏真卿", work: "《多寶塔碑》",
                                collection: "Tokyo National Museum")
    static let wan = DarumaArt(asset: "Daruma/done-10000", word: "萬", master: "趙孟頫", work: "《前後赤壁賦》",
                               collection: "National Palace Museum, Taipei")
    static let dacheng = DarumaArt(asset: "Daruma/goal-round", word: "成", master: "文徵明", work: "《四體千字文》",
                                   collection: "National Palace Museum, Taipei")
    static let hengxin = DarumaArt(asset: "Daruma/habit-30", word: "恆", master: "柳公權", work: "《金剛經》",
                                   collection: "Bibliothèque nationale de France")
    static let nian = DarumaArt(asset: "Daruma/habit-365", word: "年", master: "蘇軾", work: "《黃州寒食詩帖》",
                                collection: "National Palace Museum, Taipei")
    static let fu = DarumaArt(asset: "Daruma/days-all-done-10", word: "福", master: "米芾", work: "《行書三札卷》",
                              collection: "Palace Museum, Beijing")
    static let mantang = DarumaArt(asset: "Daruma/goal-rounds-10", word: "滿", master: "懷素", work: "《自敘帖》",
                                   collection: "National Palace Museum, Taipei")

    /// In the SPEC table's order, for the credits.
    static let all = [chuxin, shi, bai, qian, wan, dacheng, hengxin, nian, fu, mantang]

    static func of(_ kind: Daruma.Kind) -> DarumaArt? {
        switch kind {
        case let .done(n): [1: chuxin, 10: shi, 100: bai, 1000: qian, 10000: wan][n]
        case .goalRound: dacheng
        case let .habitDays(_, n): [30: hengxin, 365: nian][n]
        case let .daysAllDone(n): n == 10 ? fu : nil
        case let .goalRounds(n): n == 10 ? mantang : nil
        }
    }

    /// "百 · 王羲之《集王聖教序》"
    var credit: String { String(localized: "\(word) · \(master)\(work)") }
}

extension Daruma {
    /// "100 done", "Walk · 30 days", "Read 2 books · round 2", "10 days all done", "10 goal rounds".
    var name: String {
        let title = self.title ?? ""
        switch kind {
        case let .done(n): return String(localized: "\(n.formatted()) done")
        case .goalRound: return round.map { String(localized: "\(title) · round \($0)") } ?? title
        case let .habitDays(_, n): return String(localized: "\(title) · \(n) days")
        case let .daysAllDone(n): return String(localized: "\(n) days all done")
        case let .goalRounds(n): return String(localized: "\(n) goal rounds")
        }
    }
}

/// The moment (SPEC "Daruma"): a Daruma just earned, for 4 seconds in the line above
/// Today's rows: the small Daruma and its name.
struct DarumaMomentLine: View {
    let daruma: Daruma

    var body: some View {
        HStack(spacing: 8) {
            if let art = DarumaArt.of(daruma.kind) {
                Image(art.asset)
                    .resizable()
                    .interpolation(.high)
                    .aspectRatio(contentMode: .fit)
                    .frame(width: 30, height: 30)
                    .help(art.credit)
            }
            Text(verbatim: daruma.name)
                .font(.callout.weight(.semibold))
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .center)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text("Daruma earned: \(daruma.name)"))
        .debugFrame("darumaMoment:\(daruma.id)")
    }
}

/// A goal round's Daruma (SPEC "Daruma", "The eye rite"): the left eye painted when the
/// round has begun, the right one when it is reached. On the congratulation, a round not
/// celebrated yet (`waits`) keeps its right eye blank until the moment paints it in front
/// of you (`paintsEye`: about half a second; with Reduce Motion it simply appears).
struct GoalDaruma: View {
    let reached: Bool
    let size: CGFloat
    var waits = false
    var paintsEye = false
    /// The model is reading whether there is news: one appearing now stays hidden until it
    /// knows, so a round about to be painted never shows both eyes first.
    var newsPending = false
    @State private var painted: Bool
    @State private var settled: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    #if DEBUG
    /// How each one first showed ("left" or "both"), for the moment's check: a flash of both
    /// eyes lasts one frame, too short to see from outside.
    @MainActor static var appeared: [String] = []
    #endif

    init(reached: Bool, size: CGFloat, waits: Bool = false, paintsEye: Bool = false, newsPending: Bool = false) {
        (self.reached, self.size, self.waits, self.paintsEye, self.newsPending) = (reached, size, waits, paintsEye, newsPending)
        _painted = State(initialValue: !(waits || paintsEye))
        _settled = State(initialValue: !newsPending)
    }

    var body: some View {
        ZStack {
            image(DarumaArt.dacheng.asset + "-begun")
            image(DarumaArt.dacheng.asset).opacity(reached && painted ? 1 : 0)
        }
        .frame(width: size, height: size)
        .opacity(settled ? 1 : 0)
        .help(DarumaArt.dacheng.credit)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(reached && painted ? Text("Daruma, both eyes painted") : Text("Daruma, left eye painted"))
        .accessibilityHidden(!settled)
        .debugFrame(!settled ? "goalDaruma:hidden" : reached && painted ? "goalDaruma:both" : "goalDaruma:left")
        .onAppear { if settled { shown() } }
        .onChange(of: newsPending) { _, now in
            guard !now, !settled else { return }
            painted = !(waits || paintsEye)
            settled = true
            shown()
        }
        .onChange(of: paintsEye) { _, now in
            if now { painted = false; paint() }
        }
        .onChange(of: waits) { _, now in
            // Waiting again (the menu closed before it showed), or added quietly instead.
            if now { painted = false } else if !paintsEye { painted = true }
        }
    }

    private func image(_ name: String) -> some View {
        Image(name).resizable().interpolation(.high).aspectRatio(contentMode: .fit)
    }

    private func shown() {
        #if DEBUG
        Self.appeared.append(reached && painted ? "both" : "left")
        #endif
        if paintsEye { paint() }
    }

    private func paint() {
        guard !painted else { return }
        if reduceMotion { painted = true; return }
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(150))
            withAnimation(.easeIn(duration: 0.5)) { painted = true }
        }
    }
}

/// Settings › History › Daruma: every Daruma earned, the newest first (SPEC "Daruma").
struct DarumaShelfSection: View {
    let model: AppModel
    /// Bumped by Settings when it reads the pane again.
    let reads: Int
    @State private var shelf: [Daruma] = []
    @State private var failure: String?

    var body: some View {
        Section {
            if shelf.isEmpty && failure == nil {
                Text("Daruma come from what you get done.")
                    .foregroundStyle(.secondary)
                    .debugFrame("darumaEmpty")
            }
            if !shelf.isEmpty {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 104, maximum: 120), spacing: 10, alignment: .top)],
                          alignment: .leading, spacing: 14) {
                    ForEach(shelf) { daruma in
                        DarumaCell(daruma: daruma, thisYear: model.today?.day.year)
                    }
                }
                .padding(.vertical, 6)
            }
            if let failure {
                Text(verbatim: failure).font(.caption).foregroundStyle(.red)
            }
        } header: {
            Text("Daruma")
        }
        .onAppear(perform: read)
        .onChange(of: reads) { _, _ in read() }
        // Earned or taken back while History stays open, as the month.
        .onChange(of: model.today) { _, _ in read() }
    }

    private func read() {
        if let read = model.darumaShelf() {
            shelf = read.filter { DarumaArt.of($0.kind) != nil }
            failure = nil
        } else {
            shelf = []
            failure = String(localized: "Couldn't read your Daruma. Try again.")
        }
    }
}

private struct DarumaCell: View {
    let daruma: Daruma
    let thisYear: Int?

    var body: some View {
        let art = DarumaArt.of(daruma.kind)
        VStack(spacing: 3) {
            if let art {
                Image(art.asset)
                    .resizable()
                    .interpolation(.high)
                    .aspectRatio(contentMode: .fit)
                    .frame(width: 64, height: 64)
                    .debugFrame("darumaImage:\(daruma.id)")
            }
            Text(verbatim: daruma.name)
                .font(.caption)
                .lineLimit(2)
                .multilineTextAlignment(.center)
            Text(verbatim: Self.date(daruma.day, thisYear: thisYear))
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
        .frame(width: 104)
        .help(art?.credit ?? "")
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(Self.spoken(daruma, art: art)))
        .debugFrame("daruma:\(daruma.id)")
    }

    /// "Dec 7", with the year when not this year.
    static func date(_ day: LocalDay, thisYear: Int?) -> String {
        guard let date = noon(day) else { return day.description }
        return day.year == thisYear
            ? date.formatted(.dateTime.month(.abbreviated).day())
            : date.formatted(.dateTime.month(.abbreviated).day().year())
    }

    /// "Daruma, 100 done, earned Monday, December 7, the word 百 by 王羲之".
    static func spoken(_ d: Daruma, art: DarumaArt?) -> String {
        let when = noon(d.day).map { $0.formatted(.dateTime.weekday(.wide).month(.wide).day()) } ?? d.day.description
        guard let art else { return String(localized: "Daruma, \(d.name), earned \(when)") }
        return String(localized: "Daruma, \(d.name), earned \(when), the word \(art.word) by \(art.master)")
    }

    /// A LocalDay is a Gregorian date, whatever the system's calendar (GPT Astra review).
    private static func noon(_ day: LocalDay) -> Date? {
        var c = DateComponents()
        (c.year, c.month, c.day, c.hour) = (day.year, day.month, day.day, 12)
        var gregorian = Calendar(identifier: .gregorian)
        gregorian.timeZone = .current
        return gregorian.date(from: c)
    }
}

/// Settings › About: each Daruma's word, its master and work, and where the scan is from.
struct DarumaCredits: View {
    var body: some View {
        Section {
            ForEach(DarumaArt.all, id: \.word) { art in
                LabeledContent {
                    Text(art.collection).foregroundStyle(.secondary)
                } label: {
                    Text(verbatim: art.credit)
                }
                .debugFrame("darumaCredit:\(art.credit)")
            }
        } header: {
            Text("Daruma calligraphy")
        } footer: {
            Text("Each Daruma's word is traced from a public-domain scan of the master's own work.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }
}
