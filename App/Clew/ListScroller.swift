import AppKit
import SwiftUI

/// The long list's scroll view, so a drag near its edge can scroll it (user, 2026-11-18).
/// SwiftUI's ScrollView on macOS is an NSScrollView underneath; `ScrollViewFinder`, put
/// inside its content, hands it over.
@MainActor final class ListScroller {
    weak var scrollView: NSScrollView?
    /// The rows moved, by the user or by themselves (the list got taller or its rows fewer).
    var onScroll: (() -> Void)?

    /// How far the list is scrolled down, in points (0 at the top).
    var offset: CGFloat {
        get { scrollView?.contentView.bounds.origin.y ?? 0 }
        set {
            guard let scrollView else { return }
            let clip = scrollView.contentView
            clip.scroll(to: NSPoint(x: clip.bounds.origin.x, y: newValue))
            scrollView.reflectScrolledClipView(clip)
        }
    }

    /// The furthest it can scroll.
    var maxOffset: CGFloat {
        guard let scrollView, let document = scrollView.documentView else { return 0 }
        return document.frame.height - scrollView.contentView.bounds.height
    }
}

/// Finds the NSScrollView around it and gives it to `scroller`.
struct ScrollViewFinder: NSViewRepresentable {
    let scroller: ListScroller

    func makeNSView(context: Context) -> NSView { FinderView(scroller: scroller) }
    func updateNSView(_ view: NSView, context: Context) {
        guard let view = view as? FinderView else { return }
        view.scroller = scroller
        view.find()
    }

    final class FinderView: NSView {
        var scroller: ListScroller
        init(scroller: ListScroller) {
            self.scroller = scroller
            super.init(frame: .zero)
        }
        required init?(coder: NSCoder) { fatalError("not used") }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            find()
        }

        func find() {
            // Out of the window (the list was left): it watches nothing, and never hands over a
            // scroll view that is going away.
            let found = window == nil ? nil : enclosingScrollView
            if let found { scroller.scrollView = found }
            guard watched !== found?.contentView else { return }
            if let watched { NotificationCenter.default.removeObserver(self, name: NSView.boundsDidChangeNotification, object: watched) }
            watched = found?.contentView
            // The imported lists' rows scroll too: the peek beside one closes.
            guard let found else { return }
            lastOffset = scroller.offset
            found.contentView.postsBoundsChangedNotifications = true
            NotificationCenter.default.addObserver(self, selector: #selector(scrolled), name: NSView.boundsDidChangeNotification,
                                                   object: found.contentView)
        }
        private weak var watched: NSClipView?
        private var lastOffset: CGFloat = 0
        /// Also told when only the list's size changed: that is no scrolling.
        @objc private func scrolled() {
            guard scroller.offset != lastOffset else { return }
            lastOffset = scroller.offset
            PeekController.shared.listScrolled()
            // Not inside the layout that may have moved them.
            Task { @MainActor [scroller] in scroller.onScroll?() }
        }
        override func hitTest(_ point: NSPoint) -> NSView? { nil }
    }
}

/// A list as tall as its rows, up to `limit`; exactly `limit` when it `fills`. Holds one
/// ScrollView, whose own height without a limit is its content's.
struct CappedHeight: Layout {
    var limit: CGFloat
    var fills = false

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        guard let list = subviews.first else { return .zero }
        let rows = list.sizeThatFits(ProposedViewSize(width: proposal.width, height: nil))
        return CGSize(width: proposal.width ?? rows.width, height: fills ? limit : min(rows.height, limit))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        subviews.first?.place(at: bounds.origin, proposal: ProposedViewSize(bounds.size))
    }
}
