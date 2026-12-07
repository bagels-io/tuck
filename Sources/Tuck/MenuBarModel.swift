import AppKit
import Combine
import TuckCore

/// What the settings window shows, and the moves it asks for.
@MainActor
final class MenuBarModel: ObservableObject {
    @Published private(set) var groups: [Section: [MenuBarItem]] = [:]
    @Published private(set) var isTrusted = AX.isTrusted
    @Published private(set) var isBusy = false
    @Published var message: String?

    let controls: ControlItems
    private var trustTimer: Timer?

    init(controls: ControlItems) {
        self.controls = controls
    }

    func items(in section: Section) -> [MenuBarItem] { groups[section] ?? [] }

    /// Watches for the user granting Accessibility while the window is open.
    func startWatchingTrust() {
        trustTimer?.invalidate()
        trustTimer = Timer.scheduledTimer(withTimeInterval: 1.5, repeats: true) { [weak self] _ in
            Task { @MainActor in
                guard let self else { return }
                let now = AX.isTrusted
                if now != self.isTrusted {
                    self.isTrusted = now
                    if now { await self.refresh() }
                }
            }
        }
    }

    func stopWatchingTrust() {
        trustTimer?.invalidate()
        trustTimer = nil
    }

    /// Reads the menu bar. Call with every section showing: a collapsed
    /// divider's frame is clamped by macOS and can't be compared.
    func refresh() async {
        isTrusted = AX.isTrusted
        guard isTrusted else { groups = [:]; return }
        guard controls.state == .expanded else {
            message = "Show hidden items to read the menu bar."
            return
        }
        let result = await scan()
        guard let divider = result.divider ?? controls.dividerFrame else {
            message = "Tuck's divider isn't in the menu bar yet."
            return
        }
        groups = Layout.group(result.items, divider: divider)
        message = nil
    }

    func move(itemID: String, to target: Section) async {
        guard isTrusted, !isBusy else { return }
        isBusy = true
        defer { isBusy = false }

        // Everything has to be on screen to be dragged.
        let before = controls.state
        if before != .expanded {
            controls.apply(.expanded)
            try? await Task.sleep(nanoseconds: 350_000_000)
        }

        let result = await scan()
        guard let item = result.items.first(where: { $0.id == itemID }),
              let divider = result.divider ?? controls.dividerFrame,
              let iconFrame = result.icon ?? ControlItems.frame(of: controls.icon) else {
            message = "Couldn't find that item any more."
            controls.apply(before)
            await refresh()
            return
        }
        guard item.isMovable else {
            message = "macOS doesn't let \(item.displayName) be moved."
            controls.apply(before)
            return
        }
        let stranded = target == .visible && Layout.isStranded(item.frame, divider: divider, icon: iconFrame)
        if Layout.section(of: item.frame, divider: divider) != target || stranded {
            let start = CGPoint(x: item.frame.midX, y: item.frame.midY)
            await ItemMover.drag(from: start, to: Layout.dropPoint(for: target, divider: divider, icon: iconFrame))
            try? await Task.sleep(nanoseconds: 250_000_000)
        }

        controls.apply(before)
        try? await Task.sleep(nanoseconds: 250_000_000)
        await refresh()
        if let landed = groups.first(where: { $0.value.contains { $0.id == itemID } })?.key, landed != target {
            message = "\(item.displayName) didn't move. Try Command-dragging it in the menu bar."
        }
    }

    /// macOS puts new status items at the far left, so the spacers start out
    /// left of the hidden items instead of between the divider and the
    /// toggle. Command-drags any that are out of place to just left of the
    /// toggle, rightmost (spacer 1) last. macOS remembers where they end up.
    func arrangeSpacers() async {
        guard AX.isTrusted, !isBusy else { return }
        let count = controls.neededSpacers
        guard count > 0 else { return }
        isBusy = true
        defer { isBusy = false }

        let before = controls.state
        controls.apply(.expanded, reason: "arrange spacers")
        controls.dividerShownWhenExpanded = true
        controls.showSpacersForArranging(count)
        try? await Task.sleep(nanoseconds: 400_000_000)

        func inPlace(_ r: ItemScanner.Result) -> Bool {
            guard let divider = r.divider, let icon = r.icon else { return true }
            let found = Dictionary(r.spacers.map { ($0.n, $0.frame) }, uniquingKeysWith: { a, _ in a })
            var right = icon.minX
            for n in 1...count {   // 1 is rightmost: walk right to left
                guard let f = found[n], f.maxX <= right + 1, f.minX >= divider.maxX - 1 else { return false }
                right = f.minX
            }
            return true
        }

        var result = await scan()
        if !inPlace(result) {
            Diagnostics.note("arranging \(count) spacers")
            for n in stride(from: count, through: 1, by: -1) {
                guard let icon = result.icon,
                      let f = result.spacers.first(where: { $0.n == n })?.frame else { break }
                Diagnostics.note("drag spacer \(n) \(f) -> icon \(icon) divider \(result.divider.map { "\($0)" } ?? "nil")")
                await ItemMover.drag(from: CGPoint(x: f.midX, y: f.midY), to: CGPoint(x: icon.minX + 1, y: icon.midY))
                try? await Task.sleep(nanoseconds: 300_000_000)
                result = await scan()
            }
            Diagnostics.note("spacers in place: \(inPlace(result)) \(result.spacers) icon \(result.icon.map { "\($0)" } ?? "nil") divider \(result.divider.map { "\($0)" } ?? "nil")")
        }

        // An item between the divider and the toggle counts as visible but
        // would show far left of the toggle, past the spacers, once collapsed:
        // put it with the other visible items, right of the toggle.
        if let divider = result.divider, let icon = result.icon {
            for item in result.items where item.isMovable && item.frame.midX > divider.maxX && item.frame.midX < icon.minX {
                Diagnostics.note("moving stranded \(item.id) right of the toggle")
                await ItemMover.drag(from: CGPoint(x: item.frame.midX, y: item.frame.midY),
                                     to: Layout.dropPoint(for: .visible, divider: divider, icon: icon))
                try? await Task.sleep(nanoseconds: 300_000_000)
                result = await scan()
                guard result.icon != nil else { break }
            }
        }

        controls.dividerShownWhenExpanded = false
        controls.apply(before, reason: "spacers arranged")
    }

    /// Checks, while collapsed, that nothing but Tuck's own items sits left
    /// of the toggle (every other item there should have been hidden), and
    /// puts the spacers back in order if something got through.
    ///
    /// MenuBarAgent's Accessibility tree lags what it draws: for a while
    /// after a hide it still lists the hidden items where they were. So a
    /// leak only counts once it has lasted for several scans in a row.
    func verifyCollapsed() async {
        let start = Date()
        var leaked: [MenuBarItem] = []
        var dividerShowing = false
        for attempt in 0..<Self.verifyScans {
            if attempt > 0 { try? await Task.sleep(nanoseconds: Self.verifyInterval) }
            guard AX.isTrusted, !isBusy, controls.state == .collapsed else { return }
            let result = await scan()
            guard let icon = result.icon else { return }
            leaked = result.items.filter { $0.frame.maxX <= icon.minX + 1 }
            dividerShowing = result.divider != nil
            if leaked.isEmpty && !dividerShowing {
                if attempt > 0 {
                    Diagnostics.note(String(format: "collapse settled after %.1fs", Date().timeIntervalSince(start)))
                }
                return
            }
        }
        Diagnostics.note("collapsed but showing \(leaked.map(\.id)) divider showing: \(dividerShowing); rearranging")
        await arrangeSpacers()
    }

    /// How long `verifyCollapsed` gives the Accessibility tree to catch up.
    private static let verifyScans = 8
    private static let verifyInterval: UInt64 = 400_000_000

    /// Moves an item to just before or after another one, in either section.
    func move(itemID: String, beside targetID: String, after: Bool) async {
        guard isTrusted, !isBusy, itemID != targetID else { return }
        isBusy = true
        defer { isBusy = false }

        let before = controls.state
        if before != .expanded {
            controls.apply(.expanded)
            try? await Task.sleep(nanoseconds: 350_000_000)
        }
        let result = await scan()
        guard let item = result.items.first(where: { $0.id == itemID }),
              let target = result.items.first(where: { $0.id == targetID }) else {
            message = "Couldn't find that item any more."
            controls.apply(before)
            await refresh()
            return
        }
        guard item.isMovable else {
            message = "macOS doesn't let \(item.displayName) be moved."
            controls.apply(before)
            return
        }
        Diagnostics.note("reorder \(itemID) \(after ? "after" : "before") \(targetID): \(item.frame) -> \(target.frame)")
        await ItemMover.drag(from: CGPoint(x: item.frame.midX, y: item.frame.midY),
                             to: Layout.dropPoint(beside: target.frame, after: after))
        try? await Task.sleep(nanoseconds: 250_000_000)

        controls.apply(before)
        try? await Task.sleep(nanoseconds: 250_000_000)
        await refresh()
        let order = (groups[.hidden] ?? []) + (groups[.visible] ?? [])
        if let i = order.firstIndex(where: { $0.id == itemID }), let t = order.firstIndex(where: { $0.id == targetID }),
           i != (after ? t + 1 : t - 1) {
            message = "\(item.displayName) didn't land where expected. Try Command-dragging it in the menu bar."
        }
    }

    private func scan() async -> ItemScanner.Result {
        let pid = ProcessInfo.processInfo.processIdentifier
        let strip = controls.menuBarStrip
        return await Task.detached(priority: .userInitiated) { ItemScanner.scan(excludingPID: pid, menuBar: strip) }.value
    }
}
