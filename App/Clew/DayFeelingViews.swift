import ClewCore
import ClewDomain
import SwiftUI

/// "How did today feel?" (SPEC 2026-12-13): the five faces, their names, the bar's
/// button and the panel above the bottom bar.
enum Feeling {
    /// Heavy, Mixed, Okay, Happy, Delighted.
    static func name(_ level: Int) -> String {
        switch level {
        case 1: String(localized: "Heavy")
        case 2: String(localized: "Mixed")
        case 3: String(localized: "Okay")
        case 4: String(localized: "Happy")
        default: String(localized: "Delighted")
        }
    }
}

/// A face's eyes and mouth (GPT 6.3's drawing, chosen by the user), on a 20 × 20 grid,
/// with its circle when `circle`; nil level: the empty circle ("Not yet"). Stroked, never
/// filled, in the text colour.
struct FeelingFaceShape: Shape {
    let level: Int?
    var circle = true

    func path(in rect: CGRect) -> Path {
        let s = min(rect.width, rect.height) / 20
        let o = CGPoint(x: rect.midX - 10 * s, y: rect.midY - 10 * s)
        func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: o.x + x * s, y: o.y + y * s) }
        var path = Path()
        if circle { path.addEllipse(in: CGRect(origin: p(1.75, 1.75), size: CGSize(width: 16.5 * s, height: 16.5 * s))) }
        guard let level else { return path }
        func dotEyes() {
            path.move(to: p(6.8, 7.5)); path.addLine(to: p(6.8, 8.5))
            path.move(to: p(13.2, 7.5)); path.addLine(to: p(13.2, 8.5))
        }
        switch level {
        case 1:   // Heavy: eyes closed, a gentle sigh.
            path.move(to: p(5.5, 8)); path.addQuadCurve(to: p(8.3, 8), control: p(6.9, 9.4))
            path.move(to: p(11.7, 8)); path.addQuadCurve(to: p(14.5, 8), control: p(13.1, 9.4))
            path.addEllipse(in: CGRect(origin: p(8.65, 11.65), size: CGSize(width: 2.7 * s, height: 2.1 * s)))
        case 2:   // Mixed: a wavy mouth.
            dotEyes()
            path.move(to: p(6.7, 12.7))
            path.addQuadCurve(to: p(10, 12.7), control: p(8.35, 10.9))
            path.addQuadCurve(to: p(13.3, 12.7), control: p(11.65, 14.5))
        case 3:   // Okay: a straight mouth.
            dotEyes()
            path.move(to: p(7.3, 12.5)); path.addLine(to: p(12.7, 12.5))
        case 4:   // Happy: a smile.
            dotEyes()
            path.move(to: p(6.3, 11.6)); path.addQuadCurve(to: p(13.7, 11.6), control: p(10, 16.1))
        default:  // Delighted: smiling eyes, an open smile.
            path.move(to: p(5.3, 8.4)); path.addQuadCurve(to: p(8.3, 8.4), control: p(6.8, 5.6))
            path.move(to: p(11.7, 8.4)); path.addQuadCurve(to: p(14.7, 8.4), control: p(13.2, 5.6))
            path.move(to: p(6.2, 11)); path.addLine(to: p(13.8, 11))
            path.addCurve(to: p(6.2, 11), control1: p(13, 16.3), control2: p(7, 16.3))
            path.closeSubpath()
        }
        return path
    }
}

/// A face at `size` points, its lines scaled with it (1.55 on the 20-point grid).
struct FeelingFace: View {
    let level: Int?
    var size: CGFloat = 18
    var circle = true

    var body: some View {
        FeelingFaceShape(level: level, circle: circle)
            .stroke(style: StrokeStyle(lineWidth: 1.55 * size / 20, lineCap: .round, lineJoin: .round))
            .frame(width: size, height: size)
            .accessibilityHidden(true)
    }
}

/// The bottom bar's button, right after Next (after Note without it; user, 2026-12-13):
/// "Reflect" with a sunset, drawn as Add, Note and Next (user: not a circle), and the
/// evening dot.
struct FeelingButton: View {
    let model: AppModel

    var body: some View {
        let level = model.feeling?.level
        Button { model.toggleFeeling() } label: {
            // As BarLabel, the dot on the icon (as the gear's update dot).
            HStack(spacing: 3) {
                Image(systemName: "sunset")
                    .overlay(alignment: .topTrailing) {
                        if model.lookBackInvite {
                            Circle().fill(Color.accentColor).frame(width: 6, height: 6).offset(x: 3, y: -2)
                                .debugFrame("feelingDot")
                        }
                    }
                Text("Reflect")
            }
        }
        .help(Text("How did today feel?"))
        .accessibilityLabel(Text("How did today feel?"))
        .accessibilityValue(level.map { Text(verbatim: Feeling.name($0)) } ?? Text(verbatim: ""))
        .accessibilityHint(model.lookBackInvite ? Text("Evening: a moment to look back") : Text(verbatim: ""))
        .debugFrame("feelingButton")
    }
}

/// The panel above the bottom bar, where What next?'s shows (one at a time).
struct FeelingPanel: View {
    let model: AppModel
    @State private var hovered: Int?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// The chips' own height, measured: past `allHeight` they scroll.
    @State private var chipsHeight: CGFloat = 0

    var body: some View {
        let feeling = model.feeling
        VStack(spacing: 8) {
            HStack(spacing: 0) {
                ForEach(Array(DayReflection.levels), id: \.self) { level in
                    face(level, picked: feeling?.level == level)
                    if level < DayReflection.levels.upperBound { Spacer(minLength: 0) }
                }
            }
            .padding(.horizontal, 6)
            // Always the question, never a face's name (user, 2026-12-15): a name that
            // followed the mouse flickered back to the question in the gaps between faces.
            let caption = String(localized: "How did today feel?")
            Text(verbatim: caption)
                .font(.callout)
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)
                .debugFrame("feelingCaption:\(caption)")
            if let feeling, feeling.level != nil, !feeling.candidates.isEmpty {
                Divider()
                best(feeling)
            }
            // No line above: the tinted box sets it apart, and a line too was one layer
            // more (user, 2026-12-15).
            diary
        }
        .buttonStyle(.borderless)
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .padding(.horizontal, 8)
        .background {
            // Esc closes it (SPEC: as What next?'s).
            Button { model.closeFeeling() } label: { EmptyView() }
                .keyboardShortcut(.cancelAction)
                .opacity(0)
                .accessibilityHidden(true)
        }
        .accessibilityElement(children: .contain)
        .debugFrame("feelingPanel")
    }

    private func face(_ level: Int, picked: Bool) -> some View {
        Button { model.pickFeeling(level) } label: {
            FeelingFace(level: level, size: 30)
                .padding(6)
                .background(RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(picked ? Color.primary.opacity(0.12) : hovered == level ? Color.primary.opacity(0.06) : .clear))
                .offset(y: hovered == level && !reduceMotion ? -2 : 0)
                .scaleEffect(model.feelingBounce == level && !reduceMotion ? 1.15 : 1)
                .animation(reduceMotion ? nil : .spring(response: 0.25, dampingFraction: 0.5), value: model.feelingBounce)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { inside in
            if inside { hovered = level } else if hovered == level { hovered = nil }
        }
        .animation(reduceMotion ? nil : .easeOut(duration: 0.15), value: hovered)
        .accessibilityLabel(Text(verbatim: Feeling.name(level)))
        .accessibilityAddTraits(picked ? .isSelected : [])
        .accessibilityHint(picked ? Text("Click again to clear") : Text(verbatim: ""))
        .debugFrame("feelingFace:\(level)")
    }

    private func best(_ feeling: FeelingToday) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Today's best?")
                .font(.callout.weight(.semibold))
                .foregroundStyle(.secondary)
                .accessibilityAddTraits(.isHeader)
            // With More… pressed they scroll past a few rows, so the panel always fits in
            // the menu (GPT 6.3 review).
            if model.feelingShowsAll && chipsHeight > Self.allHeight {
                ScrollView { chips(feeling) }
                    .frame(height: Self.allHeight)
                    .debugFrame("feelingScroll")
            } else {
                chips(feeling)
            }
        }
    }

    /// A few words about today (SPEC, *user* 2026-12-15): level or not, saved as typed.
    private var diary: some View {
        let text = model.diaryText
        return VStack(alignment: .trailing, spacing: 2) {
            NoteEditorField(text: Binding(get: { model.diaryText }, set: { model.editDiary($0) }),
                            placeholder: String(localized: "A few words about today…"),
                            maxLines: 6, maxLength: DayDiary.maxLength, font: Self.diaryFont,
                            returnMakesNewLine: true, takesFocus: false, minLines: 3,
                            onSubmit: {}, onCancel: { model.closeFeeling() })
                .padding(6)
                .background(Color.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                .accessibilityLabel(Text("A few words about today"))
                .debugFrame("feelingDiary")
            // Near the end only: how much is left is no business before.
            if text.utf16.count >= DayDiary.maxLength - 100 {
                Text(verbatim: "\(text.utf16.count)/\(DayDiary.maxLength)")
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(.secondary)
                    .debugFrame("feelingDiaryCount")
            }
        }
    }

    static let diaryFont = NSFont.systemFont(ofSize: NSFont.systemFontSize)

    /// The most the chips take with More… pressed: about five rows.
    static let allHeight: CGFloat = 130

    private func chips(_ feeling: FeelingToday) -> some View {
        FlowLayout(spacing: 6) {
            ForEach(feeling.shownCandidates(all: model.feelingShowsAll)) { c in
                let isBest = feeling.best == c.id
                Button { model.pickBest(c.id) } label: {
                    HStack(spacing: 4) {
                        if isBest {
                            Image(systemName: "star.fill").font(.caption2).foregroundStyle(PriorityGold.color)
                                .accessibilityHidden(true)
                        }
                        Text(verbatim: c.title).lineLimit(1).truncationMode(.tail)
                    }
                    .font(.callout)
                    .padding(.horizontal, 9)
                    .padding(.vertical, 3)
                    .background {
                        let shape = Capsule(style: .circular)
                        shape.fill(isBest ? PriorityGold.color.opacity(0.16) : Color.clear)
                        shape.strokeBorder(Color.primary.opacity(0.15), lineWidth: 0.5)
                    }
                    .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(isBest ? Text("\(c.title), today's best") : Text(verbatim: c.title))
                .debugFrame("feelingBest:\(c.id)")
            }
            if feeling.hasMore && !model.feelingShowsAll {
                Button("More…") { model.feelingShowsAll = true }
                    .font(.callout)
                    .debugFrame("feelingMore")
            }
        }
        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { chipsHeight = $0 }
    }
}

/// Lays its children in rows, wrapping at the width given; a child wider than
/// `maxItemWidth` (or the row) is given that width, so a long title truncates.
struct FlowLayout: Layout {
    var spacing: CGFloat = 6
    var maxItemWidth: CGFloat = 200

    private func size(_ view: LayoutSubview, width: CGFloat) -> CGSize {
        let ideal = view.sizeThatFits(.unspecified)
        let cap = min(maxItemWidth, width)
        guard ideal.width > cap else { return ideal }
        return view.sizeThatFits(ProposedViewSize(width: cap, height: nil))
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let rows = rows(width: proposal.width ?? .infinity, subviews)
        let height = rows.map(\.height).reduce(0, +) + spacing * CGFloat(max(0, rows.count - 1))
        let width = rows.map(\.width).max() ?? 0
        return CGSize(width: proposal.width ?? width, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var y = bounds.minY
        for row in rows(width: bounds.width, subviews) {
            var x = bounds.minX
            for i in row.indices {
                let size = size(subviews[i], width: bounds.width)
                subviews[i].place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(size))
                x += size.width + spacing
            }
            y += row.height + spacing
        }
    }

    private struct Row { var indices: [Int] = []; var width: CGFloat = 0; var height: CGFloat = 0 }

    private func rows(width: CGFloat, _ subviews: Subviews) -> [Row] {
        var rows: [Row] = [Row()]
        for (i, view) in subviews.enumerated() {
            let size = size(view, width: width)
            let next = rows[rows.count - 1].indices.isEmpty ? size.width : rows[rows.count - 1].width + spacing + size.width
            if next > width, !rows[rows.count - 1].indices.isEmpty {
                rows.append(Row(indices: [i], width: min(size.width, width), height: size.height))
            } else {
                rows[rows.count - 1].indices.append(i)
                rows[rows.count - 1].width = min(next, width)
                rows[rows.count - 1].height = max(rows[rows.count - 1].height, size.height)
            }
        }
        return rows.filter { !$0.indices.isEmpty }
    }
}
