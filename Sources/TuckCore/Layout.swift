import CoreGraphics

/// Reading left to right the menu bar is:
///
///     [hidden items] |divider| (Tuck icon) [visible items] … clock
///
/// Tuck hides the hidden section by widening the divider until nothing to
/// its left fits. Order never changes when hiding, so sections are worked out
/// from order alone.
public enum Layout {
    /// The section an item at `frame` is in, given the divider's frame.
    public static func section(of frame: CGRect, divider: CGRect) -> Section {
        frame.midX > divider.midX ? .visible : .hidden
    }

    /// Items grouped by section, each group in menu bar order (left to right).
    public static func group(_ items: [MenuBarItem], divider: CGRect) -> [Section: [MenuBarItem]] {
        var out: [Section: [MenuBarItem]] = [.visible: [], .hidden: []]
        for item in items.sorted(by: { $0.frame.minX < $1.frame.minX }) {
            out[section(of: item.frame, divider: divider), default: []].append(item)
        }
        return out
    }

    /// Where to Command-drag an item so it lands in `target`.
    ///
    /// macOS puts a dragged item on the side of the item under the cursor that
    /// the cursor is nearer to, so dropping on an edge of an item puts the
    /// dragged one just beside it. Hidden items go just left of the divider;
    /// visible ones just right of the chevron, never between the divider and
    /// the chevron, where the chevron's stretched blank part would push them
    /// away from the other visible items.
    public static func dropPoint(for target: Section, divider: CGRect, icon: CGRect) -> CGPoint {
        let inset: CGFloat = 1
        switch target {
        case .visible: return CGPoint(x: icon.maxX - inset, y: icon.midY)
        case .hidden: return CGPoint(x: divider.minX + inset, y: divider.midY)
        }
    }

    /// Where to Command-drag an item so it lands just before (left of) or
    /// after (right of) the item at `target`.
    public static func dropPoint(beside target: CGRect, after: Bool) -> CGPoint {
        CGPoint(x: after ? target.maxX - 1 : target.minX + 1, y: target.midY)
    }

    /// Whether an item sits between the divider and the chevron: visible, but
    /// cut off from the other visible items while Tuck is collapsed.
    public static func isStranded(_ frame: CGRect, divider: CGRect, icon: CGRect) -> Bool {
        frame.midX > divider.midX && frame.midX < icon.midX
    }

    /// Lengths for Tuck's items while collapsed. `spacers` are blank items
    /// between the divider and the toggle, listed right to left.
    public struct CollapsePlan: Equatable, Sendable {
        public var divider: CGFloat
        public var icon: CGFloat
        public var spacers: [CGFloat]
        public init(divider: CGFloat, icon: CGFloat, spacers: [CGFloat] = []) {
            self.divider = divider; self.icon = icon; self.spacers = spacers
        }
    }

    /// How wide to make the divider, the toggle and any spacers so the
    /// divider, and so everything left of it, ends up behind macOS's overflow
    /// button on every screen.
    ///
    /// What macOS 27 does (measured): it lays status items out from the right;
    /// an item that doesn't fit the room left is dropped together with every
    /// item left of it. An item wider than half its screen is ignored outright
    /// and hides nothing. Status items also win over the app's menus, so room
    /// is measured from the screen's left edge.
    ///
    /// Each screen has its own copy of the menu bar but the lengths are shared,
    /// so nothing may be wider than half the narrowest screen (`maxItem`). The
    /// toggle grows (blank, dots at its right end) until the divider no longer
    /// fits on the narrowest screen. A wider screen needs more blank: first a
    /// full-width spacer, which can't fit on the narrower screens and so ends
    /// the layout there, then one sized so the divider no longer fits on it.
    /// Every screen keeps just under `maxItem` for its menus.
    ///
    /// - Parameters:
    ///   - rooms: per screen, the room left of the toggle at its base length,
    ///     measured from the screen's left edge, or from the notch's right
    ///     edge on a notched screen (the toggle mustn't reach behind it).
    ///   - maxItem: the widest length macOS will lay out on every screen.
    ///   - padding: what macOS adds around each item's length.
    ///   - iconBase: the toggle's normal length.
    public static func collapsePlan(rooms: [CGFloat], maxItem: CGFloat,
                                    padding: CGFloat, iconBase: CGFloat) -> CollapsePlan {
        let margin: CGFloat = 24
        let step = maxItem + padding
        let sorted = rooms.sorted()
        guard let narrowest = sorted.first else { return CollapsePlan(divider: maxItem, icon: iconBase) }
        let ext = min(max(0, narrowest - step + margin), maxItem - iconBase)
        var spacers: [CGFloat] = []
        for room in sorted {
            var rem = room - ext
            var hidden = false
            for s in spacers {
                if s + padding > rem { hidden = true; break }
                rem -= s + padding
            }
            if hidden { continue }
            var first = true
            while rem >= step {
                let s = first ? maxItem : min(maxItem, rem - step + margin)
                spacers.append(s)
                rem -= s + padding
                first = false
            }
        }
        return CollapsePlan(divider: maxItem, icon: iconBase + ext, spacers: spacers)
    }

    /// Assigns stable ids to raw items from one scan: same owner and title are
    /// numbered left to right.
    public static func assignIDs(_ items: [MenuBarItem]) -> [MenuBarItem] {
        var seen: [String: Int] = [:]
        return items.sorted(by: { $0.frame.minX < $1.frame.minX }).map { item in
            let key = "\(item.bundleID ?? item.ownerName)|\(item.title)"
            let n = seen[key, default: 0]
            seen[key] = n + 1
            var copy = item
            copy.id = MenuBarItem.makeID(bundleID: item.bundleID, ownerName: item.ownerName, title: item.title, occurrence: n)
            return copy
        }
    }
}
