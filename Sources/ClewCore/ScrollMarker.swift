import Foundation

/// The timeline's scroll marker (user, 2026-12-06): Clew's own thin bar at the hours'
/// right edge in place of the system scroll bar, which with a mouse connected is a
/// heavy grey track. It shows only while the hours scroll. Its length is the share of
/// the day in view, its place how far down the view is.
public enum ScrollMarker {
    /// The bar's top and length in points from the view's top, for `content` points
    /// scrolled `offset` down inside a view `visible` points tall, with `inset` points
    /// kept free above and below. Never shorter than `minimum` (nor longer than the
    /// track). Nil when everything fits: there is nothing to scroll.
    public static func bar(offset: Double, visible: Double, content: Double,
                           inset: Double, minimum: Double) -> (top: Double, length: Double)? {
        guard content > visible, visible > 2 * inset else { return nil }
        let track = visible - 2 * inset
        let length = min(track, max(minimum, track * visible / content))
        // Past either end (the rubber band) the bar stays at that end.
        let share = min(max(offset / (content - visible), 0), 1)
        return (inset + share * (track - length), length)
    }
}
