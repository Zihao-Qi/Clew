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
    let meaning: LocalizedStringResource
    let excerpt: String
    let source: URL

    // The scan and page the tracing came from (design/daruma/SOURCES.md).
    private static func commons(_ file: String, page: Int? = nil) -> URL {
        let name = file.replacingOccurrences(of: " ", with: "_")
        let query = page.map { "?page=\($0)" } ?? ""
        return URL(string: "https://commons.wikimedia.org/wiki/File:\(name)\(query)")!
    }

    static let chuxin = DarumaArt(asset: "Daruma/done-1", word: "初", master: "智永", work: "《真草千字文》",
                                  collection: "National Diet Library, Japan",
                                  meaning: "Beginning", excerpt: "「篤初誠美」",
                                  source: commons("NDL853671 真草千字文.pdf", page: 19))
    static let shi = DarumaArt(asset: "Daruma/done-10", word: "十", master: "黃庭堅", work: "《廉頗藺相如列傳》",
                               collection: "The Metropolitan Museum of Art, New York",
                               meaning: "Ten", excerpt: "「趙惠文王十六年」",
                               source: URL(string: "https://images.metmuseum.org/CRDImages/as/original/DP-18548-003.jpg")!)
    static let bai = DarumaArt(asset: "Daruma/done-100", word: "百", master: "王羲之", work: "《集王聖教序》",
                               collection: "National Palace Museum, Taipei",
                               meaning: "One hundred", excerpt: "「凡六百五十七部」",
                               source: commons("NPM-贈拓000445 唐懷仁集王聖教序.pdf", page: 10))
    static let deng = DarumaArt(asset: "Daruma/done-500", word: "登", master: "俞和", work: "《篆隸千文》",
                                collection: "National Palace Museum, Taipei",
                                meaning: "Ascend", excerpt: "「學優登仕」",
                                source: commons("NPM-故書000175 元俞和篆隸千文 冊.pdf", page: 12))
    static let qian = DarumaArt(asset: "Daruma/done-1000", word: "千", master: "顏真卿", work: "《多寶塔碑》",
                                collection: "Tokyo National Museum",
                                meaning: "One thousand", excerpt: "「流注千福」",
                                source: commons("多宝塔碑.唐.颜真卿.书.清中晚期拓片.东京国立博物馆藏.jpg"))
    static let yuan = DarumaArt(asset: "Daruma/done-5000", word: "遠", master: "康熙", work: "《御書千字文》",
                                collection: "National Palace Museum, Taipei",
                                meaning: "Far", excerpt: "「曠遠綿邈」",
                                source: commons("NPM-故書001125 清康熙御書千字文 卷.pdf", page: 13))
    static let wan = DarumaArt(asset: "Daruma/done-10000", word: "萬", master: "趙孟頫", work: "《前後赤壁賦》",
                               collection: "National Palace Museum, Taipei",
                               meaning: "Ten thousand", excerpt: "「凌萬頃之茫然」",
                               source: commons("NPM-故書000081 元趙孟頫書前後赤壁賦 卷.pdf", page: 2))
    static let dacheng = DarumaArt(asset: "Daruma/goal-round", word: "成", master: "文徵明", work: "《四體千字文》",
                                   collection: "National Palace Museum, Taipei",
                                   meaning: "Achievement", excerpt: "「閏餘成歲」",
                                   source: commons("NPM-故書000103 明文徵明書四體千文 卷.pdf", page: 4))
    static let qi = DarumaArt(asset: "Daruma/habit-7", word: "起", master: "祝允明", work: "《千字文》",
                              collection: "National Palace Museum, Taipei",
                              meaning: "Begin", excerpt: "「起翦頗牧」",
                              source: commons("NPM-故書000177 明祝允明書千字文 冊.pdf", page: 17))
    static let hengxin = DarumaArt(asset: "Daruma/habit-30", word: "恆", master: "柳公權", work: "《金剛經》",
                                   collection: "Bibliothèque nationale de France",
                                   meaning: "Constancy (written 恒)", excerpt: "「如恒河」",
                                   source: commons("唐 柳公权 金刚经拓本.pdf", page: 17))
    static let chang = DarumaArt(asset: "Daruma/habit-100", word: "常", master: "文彭", work: "《千文》",
                                 collection: "National Palace Museum, Taipei",
                                 meaning: "Steadiness", excerpt: "「四大五常」",
                                 source: commons("NPM-故書000183 明文彭書千文 冊.pdf", page: 3))
    static let nian = DarumaArt(asset: "Daruma/habit-365", word: "年", master: "蘇軾", work: "《黃州寒食詩帖》",
                                collection: "National Palace Museum, Taipei",
                                meaning: "Year", excerpt: "「何殊病少年」",
                                source: commons("NPM-購書001001 北宋蘇東坡書黃州寒食詩 卷.pdf", page: 4))
    static let fu = DarumaArt(asset: "Daruma/days-all-done-10", word: "福", master: "米芾", work: "《行書三札卷》",
                              collection: "Palace Museum, Beijing",
                              meaning: "Good fortune", excerpt: "「台候起居萬福」",
                              source: commons("米芾行书三札卷.png"))
    static let he = DarumaArt(asset: "Daruma/days-all-done-100", word: "和", master: "董其昌", work: "《楷書千文》",
                              collection: "National Palace Museum, Taipei",
                              meaning: "Harmony", excerpt: "「上和下睦」",
                              source: commons("NPM-故書000204 明董其昌楷書千文 冊.pdf", page: 2))
    static let sui = DarumaArt(asset: "Daruma/days-all-done-365", word: "歲", master: "王寵", work: "《千字文》",
                               collection: "National Palace Museum, Taipei",
                               meaning: "A year", excerpt: "「閏餘成歲」",
                               source: commons("NPM-中書000003 明王寵千字文 卷.pdf", page: 2))
    static let mantang = DarumaArt(asset: "Daruma/goal-rounds-10", word: "滿", master: "懷素", work: "《自敘帖》",
                                   collection: "National Palace Museum, Taipei",
                                   meaning: "Fullness", excerpt: "「滿座失聲看不及」",
                                   source: commons("NPM-故書000062 唐懷素自敘帖 卷.pdf", page: 21))
    static let da = DarumaArt(asset: "Daruma/goal-rounds-50", word: "達", master: "邊武", work: "《千文》",
                              collection: "National Palace Museum, Taipei",
                              meaning: "Reach", excerpt: "「左達承明」",
                              source: commons("NPM-故書000169 元邊武書千文 冊.pdf", page: 14))
    static let gong = DarumaArt(asset: "Daruma/goal-rounds-100", word: "功", master: "張照", work: "《千字文》",
                                collection: "National Palace Museum, Taipei",
                                meaning: "Accomplishment", excerpt: "「策功茂實」",
                                source: commons("NPM-故書000695 清張照書千字文 冊.pdf", page: 6))

    static let yong = DarumaArt(asset: "Daruma/active-days-1000", word: "永", master: "趙雍", work: "《草書千文》",
                                collection: "National Palace Museum, Taipei",
                                meaning: "Enduring", excerpt: "「永綏吉劭」",
                                source: commons("NPM-故書000161 元趙雍草書千文 冊.pdf", page: 7))

    // 省 (user, 2026-12-13): white, the word in ink; 歐陽詢 for 30 days, 宋高宗 for 100.
    static let xing30 = DarumaArt(asset: "Daruma/looked-back-30", word: "省", master: "歐陽詢", work: "《行書千字文》",
                                  collection: "Liaoning Provincial Museum",
                                  meaning: "Reflection", excerpt: "「省躬譏誡」",
                                  source: commons("欧阳询行书《千字文》.jpg"))
    static let xing100 = DarumaArt(asset: "Daruma/looked-back-100", word: "省", master: "宋高宗", work: "《千文》",
                                   collection: "National Palace Museum, Taipei",
                                   meaning: "Reflection", excerpt: "「省躬譏誡」",
                                   source: commons("NPM-故書000149 宋高宗千文 冊.pdf", page: 8))

    /// In the SPEC table's order, for the credits.
    static let all = [chuxin, shi, bai, deng, qian, yuan, wan, dacheng, qi, hengxin, chang, nian, fu, he, sui, mantang, da, gong, yong,
                      xing30, xing100]

    static func of(_ kind: Daruma.Kind) -> DarumaArt? {
        switch kind {
        case let .done(n): [1: chuxin, 10: shi, 100: bai, 500: deng, 1000: qian, 5000: yuan, 10000: wan][n]
        case .goalRound: dacheng
        case let .habitDays(_, n): [7: qi, 30: hengxin, 100: chang, 365: nian][n]
        case let .daysAllDone(n): [10: fu, 100: he, 365: sui][n]
        case let .goalRounds(n): [10: mantang, 50: da, 100: gong][n]
        case .activeDays(1000): yong
        case .activeDays: nil
        case let .lookedBack(n): [30: xing30, 100: xing100][n]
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
        case let .activeDays(n): return String(localized: "\(n.formatted()) active days")
        case let .lookedBack(n): return String(localized: "\(n) days looked back")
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
                    .debugFrame("darumaMomentImage:\(art.asset)")
            }
            Text(verbatim: daruma.name)
                .font(.callout.weight(.semibold))
                .lineLimit(1)
                .debugFrame("darumaMomentName:\(daruma.name)")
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

/// Settings › History › Daruma: newest earned year first (SPEC "Daruma").
struct DarumaShelfSection: View {
    let model: AppModel
    /// Bumped by Settings when it reads the pane again.
    let reads: Int
    @State private var years: [Int: [Daruma]] = [:]
    @State private var failure: String?
    @State private var selected: Daruma?
    @State private var anchor = CGRect.zero

    var body: some View {
        Section {
            content
                .coordinateSpace(name: "darumaShelf")
                .popover(item: $selected, attachmentAnchor: .rect(.rect(anchor))) { _ in
                    DarumaCard(selected: $selected)
                }
        } header: {
            Text("Daruma")
        }
        .onAppear(perform: read)
        .onChange(of: reads) { _, _ in read() }
        // Earned or taken back while History stays open, as the month; a change that
        // leaves Today as it was too (a goal reached earlier, deleted on the Board).
        .onChange(of: model.refreshGeneration) { _, _ in read() }
        // A face picked or cleared counts toward days looked back (GPT 6.3 review).
        .onChange(of: model.feeling) { _, _ in read() }
    }

    private var content: some View {
        VStack {
            if years.isEmpty && failure == nil {
                Text("Daruma come from what you get done.")
                    .foregroundStyle(.secondary)
                    .debugFrame("darumaEmpty")
            }
            if !years.isEmpty {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 104, maximum: 120), spacing: 10, alignment: .top)],
                          alignment: .leading, spacing: 14) {
                    ForEach(years.keys.sorted(by: >), id: \.self) { year in
                        Section {
                            ForEach(years[year] ?? []) { daruma in
                                DarumaCell(daruma: daruma, thisYear: model.today?.day.year,
                                           selected: $selected, anchor: $anchor)
                            }
                        } header: {
                            if years.count > 1 {
                                let title = year.formatted(.number.grouping(.never))
                                Text(verbatim: title)
                                    .font(.subheadline.weight(.semibold))
                                    .accessibilityAddTraits(.isHeader)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .debugFrame("darumaYear:\(title)")
                            }
                        }
                    }
                }
                .padding(.vertical, 6)
            }
            if let failure {
                Text(verbatim: failure).font(.caption).foregroundStyle(.red)
            }
        }
    }

    private func read() {
        let read = model.darumaShelf()
        let shelf = (read ?? []).filter { DarumaArt.of($0.kind) != nil }
        // Group after filtering, preserving the domain's order within each earned year.
        years = Dictionary(grouping: shelf, by: \.day.year)
        failure = read == nil ? String(localized: "Couldn't read your Daruma. Try again.") : nil
        if let selected {
            self.selected = shelf.first { $0.id == selected.id }
        }
    }
}

private struct DarumaCell: View {
    let daruma: Daruma
    let thisYear: Int?
    @Binding var selected: Daruma?
    @Binding var anchor: CGRect
    @State private var frame = CGRect.zero

    var body: some View {
        if let art = DarumaArt.of(daruma.kind) {
            Button {
                anchor = frame
                selected = daruma
            } label: {
                label(art).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .named("darumaShelf")) } action: { newFrame in
                frame = newFrame
                // A correction can move the open card's doll into another year.
                if selected?.id == daruma.id { anchor = newFrame }
            }
            .help(art.credit)
            .accessibilityLabel(Text(Self.spoken(daruma, art: art)))
            .accessibilityHint(Text("Shows Daruma details"))
            .debugFrame("daruma:\(daruma.id)")
        }
    }

    private func label(_ art: DarumaArt) -> some View {
        VStack(spacing: 3) {
            Image(art.asset)
                .resizable()
                .interpolation(.high)
                .aspectRatio(contentMode: .fit)
                .frame(width: 64, height: 64)
                .debugFrame("darumaImage:\(daruma.id)")
            Text(verbatim: daruma.name)
                .font(.caption)
                .lineLimit(2)
                .multilineTextAlignment(.center)
            Text(verbatim: Self.date(daruma.day, thisYear: thisYear))
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
        .frame(width: 104)
    }

    /// "Dec 7", with the year when not this year.
    static func date(_ day: LocalDay, thisYear: Int?) -> String {
        let short = Date.FormatStyle.dateTime.month(.abbreviated).day()
        return formatted(day, day.year == thisYear ? short : short.year())
    }

    /// "Daruma, 100 done, earned Monday, December 7, the word 百 by 王羲之".
    static func spoken(_ d: Daruma, art: DarumaArt) -> String {
        let when = formatted(d.day, .dateTime.weekday(.wide).month(.wide).day())
        return String(localized: "Daruma, \(d.name), earned \(when), the word \(art.word) by \(art.master)")
    }

    /// Use the same Gregorian year as the heading, with the user's date order and language.
    private static func formatted(_ day: LocalDay, _ format: Date.FormatStyle) -> String {
        var c = DateComponents()
        (c.year, c.month, c.day, c.hour) = (day.year, day.month, day.day, 12)
        var style = format
        style.calendar = Calendar(identifier: .gregorian)
        style.calendar.timeZone = style.timeZone
        return style.calendar.date(from: c)?.formatted(style) ?? day.description
    }
}

/// The shelf owns the popover: a lazy grid cell may disappear before it can
/// dismiss it. Read the current selection, not the snapshot from when it opened.
private struct DarumaCard: View {
    @Binding var selected: Daruma?

    var body: some View {
        VStack {
            if let selected, let art = DarumaArt.of(selected.kind) {
                card(selected, art: art)
            }
        }
        .debugFrame("darumaCard")
    }

    private func card(_ daruma: Daruma, art: DarumaArt) -> some View {
        let date = DarumaCell.date(daruma.day, thisYear: nil)
        let meaning = String(localized: art.meaning)
        return VStack(spacing: 8) {
            ViewThatFits(in: .vertical) {
                Text(verbatim: daruma.name).fixedSize(horizontal: false, vertical: true)
                ScrollView { Text(verbatim: daruma.name).frame(maxWidth: .infinity) }
            }
            .font(.title3.weight(.semibold))
            .frame(maxHeight: 72)
            .accessibilityAddTraits(.isHeader)
            .debugFrame("darumaTitle:\(daruma.name)")
            Text(verbatim: date)
                .foregroundStyle(.secondary)
                .debugFrame("darumaDate:\(date)")
            Image(art.asset)
                .resizable()
                .interpolation(.high)
                .scaledToFit()
                .frame(width: 144, height: 144)
                .accessibilityHidden(true)
                .debugFrame("darumaPortrait:\(art.asset)")
            Divider().padding(.vertical, 4)
            Text("\(art.word) · \(meaning)")
                .font(.headline)
                .debugFrame("darumaMeaning:\(art.word):\(meaning)")
            Text(verbatim: art.excerpt)
                .font(.title3)
            Text(verbatim: art.master + art.work)
            Text(art.collection)
                .font(.callout)
                .foregroundStyle(.secondary)
            Link("View original", destination: art.source)
                .accessibilityLabel(Text("View original calligraphy in browser"))
                .debugFrame("darumaSource:\(art.source.absoluteString)")
        }
        .multilineTextAlignment(.center)
        .frame(width: 272)
        .padding(20)
        .fixedSize()
    }
}

/// Settings › About: each Daruma's word, its master and work, and where the scan is from.
struct DarumaCredits: View {
    var body: some View {
        Section {
            ForEach(DarumaArt.all, id: \.asset) { art in   // 省 twice: two hands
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
            Text("Each character is traced and recolored from a public-domain or openly licensed scan. National Palace Museum, Taipei: [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/).")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }
}
