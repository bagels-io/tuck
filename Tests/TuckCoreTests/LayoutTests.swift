import CoreGraphics
import Testing
@testable import TuckCore

private func item(_ name: String, x: CGFloat, w: CGFloat = 30, bundle: String? = nil, title: String = "") -> MenuBarItem {
    MenuBarItem(id: name, pid: 1, ownerName: name, bundleID: bundle, title: title,
                frame: CGRect(x: x, y: 0, width: w, height: 24))
}

// Menu bar: [b c] |divider at 300| [d e]
private let divider = CGRect(x: 300, y: 0, width: 30, height: 24)

@Test func sectionsFollowDivider() {
    #expect(Layout.section(of: item("b", x: 150).frame, divider: divider) == .hidden)
    #expect(Layout.section(of: item("d", x: 400).frame, divider: divider) == .visible)
}

@Test func groupsAreLeftToRight() {
    let groups = Layout.group([item("e", x: 450), item("d", x: 400), item("c", x: 200), item("b", x: 150)], divider: divider)
    #expect(groups[.visible]?.map(\.ownerName) == ["d", "e"])
    #expect(groups[.hidden]?.map(\.ownerName) == ["b", "c"])
}

private let icon = CGRect(x: 330, y: 0, width: 38, height: 24)

@Test func dropPointsLandBesideDividerAndChevron() {
    let v = Layout.dropPoint(for: .visible, divider: divider, icon: icon)
    let h = Layout.dropPoint(for: .hidden, divider: divider, icon: icon)
    // Visible: right half of the chevron, so the item lands right of it.
    #expect(v.x > icon.midX && v.x < icon.maxX)
    // Hidden: left half of the divider, so the item lands left of it.
    #expect(h.x < divider.midX && h.x > divider.minX)
    #expect(v.y == icon.midY)
}

@Test func itemsBetweenDividerAndChevronAreStranded() {
    #expect(!Layout.isStranded(CGRect(x: 250, y: 0, width: 30, height: 24), divider: divider, icon: icon))
    let between = Layout.isStranded(CGRect(x: 331, y: 0, width: 4, height: 24),
                                    divider: CGRect(x: 300, y: 0, width: 30, height: 24),
                                    icon: CGRect(x: 340, y: 0, width: 38, height: 24))
    #expect(between)
    #expect(!Layout.isStranded(CGRect(x: 400, y: 0, width: 30, height: 24), divider: divider, icon: icon))
}

/// Lays Tuck's items out the way macOS 27 does on a screen with `room` left
/// of the toggle (at its base size): from the right, until one doesn't fit.
/// Returns the blank shown left of the dots and the room left for the menus,
/// or nil if the divider fits (nothing hidden).
private func simulate(_ p: Layout.CollapsePlan, room: CGFloat, base: CGFloat = 22, pad: CGFloat = 16)
    -> (blank: CGFloat, menus: CGFloat)? {
    var rem = room - (p.icon - base)
    var blank = p.icon - base
    for s in p.spacers {
        if s + pad > rem { return (blank, rem) }
        rem -= s + pad
        blank += s + pad
    }
    return p.divider + pad > rem ? (blank, rem) : nil
}

// Built-in 1710 and LG 3008, toggle 394 from the right edge: room = width - 394 - 38.
private let builtIn: CGFloat = 1710 - 394 - 38
private let lg: CGFloat = 3008 - 394 - 38
private let maxItem: CGFloat = 1710 / 2 - 24   // half the narrowest screen

@Test func planOnOneScreenGrowsTheToggleOnly() {
    let p = Layout.collapsePlan(rooms: [builtIn], maxItem: maxItem, padding: 16, iconBase: 22)
    #expect(p.divider == maxItem)
    #expect(p.spacers.isEmpty)
    let r = try! #require(simulate(p, room: builtIn))
    #expect(r.menus > maxItem - 30)   // the menus keep nearly all the room the divider can't use
}

@Test func planHidesOnBothScreensWithNothingOverHalfTheNarrowest() {
    let p = Layout.collapsePlan(rooms: [lg, builtIn], maxItem: maxItem, padding: 16, iconBase: 22)
    #expect(p.icon <= maxItem && p.divider <= maxItem && p.spacers.allSatisfy { $0 <= maxItem })
    let small = try! #require(simulate(p, room: builtIn))
    let big = try! #require(simulate(p, room: lg))
    #expect(small.menus > maxItem - 30)
    #expect(big.menus > maxItem - 30)
}

@Test func planKeepsTheToggleClearOfTheNotch() {
    // Built-in's room ends at the notch (right edge 959): nothing extra needed
    // there, so the toggle stays its base size and the LG gets spacers.
    let notched = builtIn - 959
    let p = Layout.collapsePlan(rooms: [lg, notched], maxItem: maxItem, padding: 16, iconBase: 22)
    #expect(p.icon == 22)
    #expect(p.spacers.count <= 3)
    #expect(simulate(p, room: notched) != nil)
    #expect(try! #require(simulate(p, room: lg)).menus > maxItem - 30)
}

@Test func planWorksForThreeScreens() {
    let rooms: [CGFloat] = [builtIn, lg, 5120 - 432]
    let p = Layout.collapsePlan(rooms: rooms, maxItem: maxItem, padding: 16, iconBase: 22)
    for room in rooms {
        let r = try! #require(simulate(p, room: room))
        #expect(r.menus > 0)
    }
}

@Test func planNeedsNothingWhenRoomIsShort() {
    let p = Layout.collapsePlan(rooms: [300], maxItem: maxItem, padding: 16, iconBase: 22)
    #expect(p.icon == 22 && p.spacers.isEmpty)
    #expect(simulate(p, room: 300) != nil)
}

@Test func idsNumberDuplicatesLeftToRight() {
    let raw = [
        item("Zoom", x: 300, bundle: "us.zoom", title: ""),
        item("Zoom", x: 100, bundle: "us.zoom", title: ""),
        item("Wi", x: 200, bundle: "com.apple.controlcenter", title: "Wi-Fi"),
    ]
    let ids = Layout.assignIDs(raw).map(\.id)
    #expect(ids == ["us.zoom||0", "com.apple.controlcenter|Wi-Fi|0", "us.zoom||1"])
}

@Test func clockAndControlCenterAreFixed() {
    #expect(!item("Clock", x: 0, bundle: "com.apple.menuextra.clock").isMovable)
    #expect(!item("Control Centre", x: 0, bundle: "com.apple.menuextra.controlcenter").isMovable)
    #expect(item("Wi-Fi", x: 0, bundle: "com.apple.menuextra.wifi").isMovable)
    #expect(item("Things", x: 0, bundle: "com.culturedcode.ThingsMac").isMovable)
}

@Test func displayNameSkipsRedundantTitle() {
    #expect(item("Things", x: 0, title: "Things").displayName == "Things")
    #expect(item("Control Center", x: 0, title: "Wi-Fi").displayName == "Control Center – Wi-Fi")
    #expect(item("TextInputMenuAgent", x: 0, title: "British").displayName == "British")
}

@Test func dropPointBesideAnItemPicksTheNearSide() {
    let target = CGRect(x: 500, y: 0, width: 40, height: 24)
    let before = Layout.dropPoint(beside: target, after: false)
    let after = Layout.dropPoint(beside: target, after: true)
    #expect(before.x > target.minX && before.x < target.midX)
    #expect(after.x > target.midX && after.x < target.maxX)
    #expect(before.y == target.midY && after.y == target.midY)
}

@Test func autoHideWaitsWhileTheMenuBarIsInUse() {
    #expect(AutoHide.decide(mouseInMenuBar: false, menuOpen: false) == .hide)
    #expect(AutoHide.decide(mouseInMenuBar: true, menuOpen: false) == .wait)
    #expect(AutoHide.decide(mouseInMenuBar: false, menuOpen: true) == .wait)
}
