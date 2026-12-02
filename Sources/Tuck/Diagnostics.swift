import AppKit
import ApplicationServices
import TuckCore

/// `Tuck --dump <file>` writes what Tuck can see of the menu bar, for
/// checking item discovery on a new macOS without a screen.
@MainActor
enum Diagnostics {
    /// Lines added by test hooks, written at the top of the dump.
    static var log: [String] = []
    /// Recent state changes, newest last.
    private static var history: [String] = []

    static func note(_ line: String) {
        let t = String(format: "%.2f", Date().timeIntervalSince1970.truncatingRemainder(dividingBy: 1000))
        history.append("\(t) \(line)")
        if history.count > 40 { history.removeFirst(history.count - 40) }
    }

    static func dump(controls: ControlItems, to path: String) {
        var out: [String] = log
        out.append("macOS \(ProcessInfo.processInfo.operatingSystemVersionString)")
        out.append("accessibility trusted: \(AX.isTrusted)")
        out.append("main screen: \(NSScreen.screens.first.map { "\($0.frame)" } ?? "none")")
        out.append("state: \(controls.state.rawValue), divider length: \(controls.divider.length)")
        out.append("divider window: \(controls.dividerFrame.map { "\($0)" } ?? "nil")")
        out.append("icon: \(ControlItems.frame(of: controls.icon).map { "\($0)" } ?? "nil")")
        if let screen = controls.icon.button?.window?.screen {
            out.append("screen: \(screen.localizedName) \(screen.frame), notch: \(StatusArea.notch(of: screen).map { "\($0)" } ?? "none"), menus end: \(StatusArea.menusEnd(on: screen)) (\(NSWorkspace.shared.menuBarOwningApplication?.localizedName ?? "?"))")
        }
        out.append("icon length: \(controls.icon.length), spacers: \(controls.spacers.map { $0.isVisible ? "\($0.length)" : "-" })")

        out.append("menu bar strip: \(controls.menuBarStrip.map { "\($0)" } ?? "nil")")
        let result = ItemScanner.scan(excludingPID: ProcessInfo.processInfo.processIdentifier,
                                      menuBar: controls.menuBarStrip)
        let divider = result.divider ?? controls.dividerFrame
        out.append("\ndivider from AX: \(result.divider.map { "\($0)" } ?? "nil")")
        out.append("items found: \(result.items.count)")
        for item in result.items {
            let section = divider.map { Layout.section(of: item.frame, divider: $0).rawValue } ?? "?"
            out.append("  [\(section)] \(item.id)  \(item.frame)  movable=\(item.isMovable)")
        }

        out.append("\nstatus-level windows (layer 25):")
        let windows = CGWindowListCopyWindowInfo([.optionAll], kCGNullWindowID) as? [[String: Any]] ?? []
        for w in windows where (w[kCGWindowLayer as String] as? Int) == 25 {
            out.append("  \(w[kCGWindowOwnerName as String] ?? "?") \(w[kCGWindowBounds as String] ?? "")")
        }

        // Full Accessibility tree of the process that draws the menu bar.
        if let agent = NSWorkspace.shared.runningApplications.first(where: { $0.bundleIdentifier == "com.apple.MenuBarAgent" }) {
            out.append("\nMenuBarAgent AX tree (pid \(agent.processIdentifier)):")
            let root = AXUIElementCreateApplication(agent.processIdentifier)
            AXUIElementSetMessagingTimeout(root, 1)
            tree(root, depth: 0, into: &out)
        }

        out.append("\nhistory:")
        out.append(contentsOf: history)
        try? out.joined(separator: "\n").write(toFile: path, atomically: true, encoding: .utf8)
    }

    private static func tree(_ el: AXUIElement, depth: Int, into out: inout [String]) {
        guard depth < 7, out.count < 4000 else { return }
        var names: CFArray?
        AXUIElementCopyAttributeNames(el, &names)
        let attrs = (names as? [String]) ?? []
        let role = AX.string(el, kAXRoleAttribute) ?? "?"
        let sub = AX.string(el, kAXSubroleAttribute) ?? ""
        var pid: pid_t = 0
        AXUIElementGetPid(el, &pid)
        var line = String(repeating: "  ", count: depth + 1) + "\(role) \(sub) pid=\(pid)"
        for a in ["AXTitle", "AXDescription", "AXHelp", "AXIdentifier", "AXValue"] {
            if let v = AX.string(el, a) { line += " \(a)=\"\(v)\"" }
        }
        if let f = AX.frame(el) { line += " \(f)" }
        out.append(line)
        if depth < 2 { out.append(String(repeating: "  ", count: depth + 2) + "attrs: \(attrs.joined(separator: ","))") }
        var kids: [AXUIElement] = AX.value(el, kAXChildrenAttribute) ?? []
        if depth == 0, let extras: AXUIElement = AX.value(el, "AXExtrasMenuBar") { kids.append(extras) }
        for kid in kids { tree(kid, depth: depth + 1, into: &out) }
    }
}
