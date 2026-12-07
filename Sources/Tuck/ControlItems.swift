import AppKit
import ApplicationServices
import TuckCore

/// Tuck's own two status items: the chevron you click, and the divider that
/// marks where the hidden section ends.
///
/// Left to right: [hidden items] |divider| (chevron) [visible items] …
///
/// To hide, the divider grows as wide as macOS allows (just under half the
/// screen) so it no longer fits; macOS then tucks it, and every item left of
/// it, behind its own "Show Hidden Menu Bar Items" button. On a wide screen
/// with short menus the chevron grows too (blank, arrow at its right end)
/// until the divider can't fit. See `Layout.collapsePlan`.
@MainActor
final class ControlItems {
    enum State: String {
        case collapsed  // only visible items
        case expanded   // everything
    }

    /// Blank and narrow while expanded; still wide enough to drop items on either side of.
    static let dividerLength: CGFloat = 8
    static let iconLength: CGFloat = 22
    /// macOS pads each status item by this much in total around its length.
    static let itemPadding: CGFloat = 16

    let icon: NSStatusItem
    let divider: NSStatusItem
    /// Blank items between the divider and the toggle, right to left. The
    /// ones the screens need stay in the bar, at `idleSpacerLength` while
    /// expanded: macOS loses track of where a hidden (`isVisible = false`)
    /// status item belongs when others move, and putting it back takes a
    /// Command-drag, which moves the pointer. Each one in the bar costs a
    /// little blank space (macOS pads every item), so the rest are hidden.
    let spacers: [NSStatusItem]
    static let spacerCount = 3
    /// A spacer's length while it isn't needed.
    static let idleSpacerLength: CGFloat = 0
    private(set) var state: State = .expanded
    /// Show the divider while expanded (the settings window reads sections
    /// from it and drops items beside it). Otherwise it's hidden then: even
    /// a narrow one leaves a gap, as macOS pads every item.
    var dividerShownWhenExpanded = false {
        didSet { if state == .expanded { apply(.expanded, reason: "divider shown: \(dividerShownWhenExpanded)") } }
    }
    /// Where the chevron's right edge sits. Status items are laid out from
    /// the right, so this doesn't move when Tuck's items grow.
    private var iconRightEdge: CGFloat?

    init() {
        // A new status item appears left of the ones before it, so make them
        // right to left. autosaveName keeps each where the user leaves it.
        icon = NSStatusBar.system.statusItem(withLength: Self.iconLength)
        icon.autosaveName = "TuckIcon"
        spacers = (1...Self.spacerCount).map { n in
            let item = NSStatusBar.system.statusItem(withLength: Self.dividerLength)
            item.autosaveName = "TuckSpacer\(n)"
            item.button?.setAccessibilityLabel(ItemScanner.spacerLabel(n))
            item.isVisible = false
            return item
        }
        divider = NSStatusBar.system.statusItem(withLength: Self.dividerLength)
        divider.autosaveName = "TuckHiddenDivider"

        // The label lets the scanner find the divider in MenuBarAgent's tree.
        // No image: the chevron is enough of a marker. The label still lets the
        // scanner find the divider in MenuBarAgent's tree.
        divider.button?.setAccessibilityLabel(ItemScanner.dividerLabel)
        // Start expanded: the items must be placed once before Tuck knows
        // how wide to make them. The app delegate collapses shortly after.
        apply(.expanded)
    }

    func apply(_ newState: State, reason: String = "") {
        Diagnostics.note("apply \(newState.rawValue) (was \(state.rawValue)) \(reason)")
        rememberIconEdge()
        state = newState
        // macOS's menu bar slides items into place when Tuck resizes its own;
        // that animation runs in MenuBarAgent and can't be turned off from here.
        switch newState {
        case .collapsed:
            let plan = collapsePlan()
            let needed = neededSpacers
            divider.isVisible = true
            for (i, spacer) in spacers.enumerated() {
                spacer.length = i < plan.spacers.count ? plan.spacers[i] : Self.idleSpacerLength
                spacer.isVisible = i < needed
            }
            divider.length = plan.divider
            icon.length = plan.icon
            icon.button?.image = Self.glyph(expanded: false, width: plan.icon)
        case .expanded:
            // Keep the spacers the screens need in the bar, idle; while items
            // may be moved (settings window open), wide enough to find and
            // drop beside.
            let needed = neededSpacers
            for (i, spacer) in spacers.enumerated() {
                spacer.length = dividerShownWhenExpanded ? Self.dividerLength : Self.idleSpacerLength
                spacer.isVisible = i < needed
            }
            divider.length = Self.dividerLength
            divider.isVisible = dividerShownWhenExpanded
            icon.length = Self.iconLength
            icon.button?.image = Self.glyph(expanded: true, width: Self.iconLength)
        }
    }

    /// Shows the first `count` spacers, narrow, so they can be found and
    /// dragged into place. Call while expanded; `apply` shrinks them again.
    func showSpacersForArranging(_ count: Int) {
        for (i, spacer) in spacers.enumerated() {
            spacer.length = Self.dividerLength
            spacer.isVisible = i < count
        }
    }

    /// How many spacers the screens need, which stay in the bar. Until macOS
    /// has placed the toggle (just after launch) the plan can't be worked
    /// out, so the count from last time is used: hiding a spacer then would
    /// lose its place.
    var neededSpacers: Int {
        let key = "spacersNeeded"
        guard iconRightEdge != nil else { return min(UserDefaults.standard.integer(forKey: key), spacers.count) }
        let n = min(collapsePlan().spacers.count, spacers.count)
        if UserDefaults.standard.integer(forKey: key) != n { UserDefaults.standard.set(n, forKey: key) }
        return n
    }

    /// Re-fits the items, e.g. after the frontmost app (and so the width of
    /// its menus) changed.
    func reapply(reason: String = "reapply") { apply(state, reason: reason) }

    private func rememberIconEdge() {
        // Only trust a frame macOS has actually placed in a menu bar.
        guard let window = icon.button?.window, let screen = window.screen else { return }
        let f = window.frame
        guard f.maxY >= screen.frame.maxY - 2, f.width < screen.frame.width / 2 else { return }
        iconRightEdge = f.maxX
    }

    func collapsePlan() -> Layout.CollapsePlan {
        let base = Layout.CollapsePlan(divider: Self.dividerLength, icon: Self.iconLength)
        guard let right = iconRightEdge, let home = icon.button?.window?.screen else { return base }
        // Every screen's menu bar has a copy of Tuck's items, the same
        // distance from its right edge, but they all share these lengths.
        let fromRight = home.frame.maxX - right
        let screens = NSScreen.screens
        // On a notched screen the room ends at the notch: if the toggle's blank
        // part reaches behind it, macOS draws its own "«" over the dots. Items
        // as wide as Tuck's can't fit left of the notch either.
        let rooms = screens.map { s in
            let start = StatusArea.notch(of: s).map { $0.upperBound - s.frame.minX } ?? 0
            return s.frame.width - fromRight - (Self.iconLength + Self.itemPadding) - start
        }
        let narrowest = screens.map(\.frame.width).min() ?? home.frame.width
        let plan = Layout.collapsePlan(
            rooms: rooms, maxItem: narrowest / 2 - Self.itemPadding - 8,
            padding: Self.itemPadding, iconBase: Self.iconLength)
        if plan.spacers.count > spacers.count {
            Diagnostics.note("collapse plan wants \(plan.spacers.count) spacers, have \(spacers.count)")
        }
        return plan
    }

    /// The menu bar strip of the screen Tuck's items are on, in top-left
    /// global coordinates.
    var menuBarStrip: CGRect? {
        guard let screen = icon.button?.window?.screen else { return nil }
        let f = Self.topLeft(screen.frame)
        return CGRect(x: f.minX, y: f.minY - 4, width: f.width, height: 48)
    }

    /// The divider's frame in top-left global coordinates, or nil if macOS
    /// hasn't placed it.
    var dividerFrame: CGRect? { Self.frame(of: divider) }

    static func frame(of item: NSStatusItem) -> CGRect? {
        guard let window = item.button?.window else { return nil }
        return topLeft(window.frame)
    }

    /// Converts an AppKit (bottom-left origin) frame to CGEvent/AX coordinates.
    static func topLeft(_ r: NSRect) -> CGRect {
        let mainHeight = NSScreen.screens.first?.frame.height ?? 0
        return CGRect(x: r.minX, y: mainHeight - r.maxY, width: r.width, height: r.height)
    }

    /// Tuck's toggle: three dots, solid while items are hidden and faded
    /// while they're shown, drawn at the right end of an image `width` wide
    /// (the toggle widens to fill room while collapsed).
    private static func glyph(expanded: Bool, width: CGFloat) -> NSImage? {
        let config = NSImage.SymbolConfiguration(pointSize: 13, weight: .semibold)
        guard let dots = NSImage(systemSymbolName: "ellipsis",
                                 accessibilityDescription: expanded ? "Hide menu bar items" : "Show hidden menu bar items")?
            .withSymbolConfiguration(config) else { return nil }
        let size = NSSize(width: max(width, dots.size.width), height: max(dots.size.height, 16))
        let image = NSImage(size: size, flipped: false) { rect in
            let d = dots.size
            dots.draw(in: NSRect(x: rect.maxX - (Self.iconLength + d.width) / 2, y: (rect.height - d.height) / 2,
                                 width: d.width, height: d.height),
                      from: .zero, operation: .sourceOver, fraction: expanded ? 0.45 : 1)
            return true
        }
        image.isTemplate = true
        image.accessibilityDescription = dots.accessibilityDescription
        return image
    }

    private static func symbol(_ name: String, _ label: String) -> NSImage? {
        let image = NSImage(systemSymbolName: name, accessibilityDescription: label)
        image?.isTemplate = true
        return image
    }
}

/// The menu bar's layout on a screen. Frames are global, bottom-left origin
/// for x (AppKit and Accessibility agree on x).
@MainActor
enum StatusArea {
    /// The notch's horizontal span, if the screen has one.
    static func notch(of screen: NSScreen) -> ClosedRange<CGFloat>? {
        guard let left = screen.auxiliaryTopLeftArea, let right = screen.auxiliaryTopRightArea else { return nil }
        return left.maxX...right.minX
    }

    /// Where the frontmost app's menus end on `screen`, read through Accessibility.
    static func menusEnd(on screen: NSScreen) -> CGFloat {
        let range = screen.frame.minX...screen.frame.maxX
        let fallback = screen.frame.midX
        guard let app = NSWorkspace.shared.menuBarOwningApplication else { return fallback }
        let el = AXUIElementCreateApplication(app.processIdentifier)
        AXUIElementSetMessagingTimeout(el, 0.25)
        guard let bar: AXUIElement = AX.value(el, kAXMenuBarAttribute),
              let items: [AXUIElement] = AX.value(bar, kAXChildrenAttribute) else { return fallback }
        let ends = items.compactMap { AX.frame($0) }
            .filter { $0.width > 0 && range.contains($0.minX) }
            .map(\.maxX)
        guard let end = ends.max() else { return fallback }
        return end + 8
    }
}
