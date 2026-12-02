import AppKit
import ApplicationServices
import TuckCore

/// Finds every app's status items through the Accessibility API.
/// Needs Accessibility permission.
enum ItemScanner {
    struct Result {
        var items: [MenuBarItem]
        /// Tuck's divider and chevron as MenuBarAgent places them, when it lists them.
        var divider: CGRect?
        var icon: CGRect?
        /// Tuck's spacers by number (1 is the rightmost when in place); one
        /// entry per menu bar until `scan` filters to Tuck's.
        var spacers: [(n: Int, frame: CGRect)] = []
    }

    static let dividerLabel = "Tuck hidden section divider"
    static let spacerLabel = "Tuck spacer"
    static func spacerLabel(_ n: Int) -> String { "\(spacerLabel) \(n)" }

    /// - Parameter menuBar: the strip of the menu bar Tuck is on (top-left
    ///   global coordinates). With several displays each has its own menu bar
    ///   and macOS draws a copy of the system items in each; only this one's
    ///   count, and only these can be dragged.
    static func scan(excludingPID ownPID: pid_t, menuBar: CGRect? = nil) -> Result {
        if var result = scanMenuBarAgent(ownPID: ownPID) {
            if let menuBar {
                let onBar = { (f: CGRect) in menuBar.contains(CGPoint(x: f.midX, y: f.midY)) }
                result.items = Layout.assignIDs(result.items.filter { onBar($0.frame) })
                result.spacers = result.spacers.filter { onBar($0.frame) }
            }
            return result
        }
        return Result(items: scanPerApp(excludingPID: ownPID), divider: nil, icon: nil)
    }

    /// macOS 27+: MenuBarAgent draws every status item. Its dialog windows
    /// hold one AXGroup per item, containing either a button from the owning
    /// app (its pid is the owner's) or a system menu extra. The windows repeat
    /// items, so they're de-duplicated by position.
    static func scanMenuBarAgent(ownPID: pid_t) -> Result? {
        guard let agent = NSWorkspace.shared.runningApplications
            .first(where: { $0.bundleIdentifier == "com.apple.MenuBarAgent" }) else { return nil }
        let root = AXUIElementCreateApplication(agent.processIdentifier)
        AXUIElementSetMessagingTimeout(root, 1)
        let windows: [AXUIElement] = AX.value(root, kAXChildrenAttribute) ?? []
        let groups = windows
            .filter { AX.string($0, kAXSubroleAttribute) == kAXDialogSubrole }
            .flatMap { (AX.value($0, kAXChildrenAttribute) as [AXUIElement]?) ?? [] }
        guard !groups.isEmpty else { return nil }

        var raw: [MenuBarItem] = []
        var seen = Set<String>()
        var divider: CGRect?, icon: CGRect?
        var spacerFrames: [(n: Int, frame: CGRect)] = []
        for group in groups {
            guard let frame = AX.frame(group), let content = firstContent(group) else { continue }
            let key = "\(Int(frame.minX.rounded())),\(Int(frame.width.rounded()))"
            guard !seen.contains(key) else { continue }
            seen.insert(key)

            var pid: pid_t = 0
            AXUIElementGetPid(content, &pid)
            if AX.string(content, kAXRoleAttribute) == kAXMenuBarItemRole,
               let ident = AX.string(content, kAXIdentifierAttribute) {
                // A system menu extra (Wi-Fi, Battery, Clock…). Its description
                // can carry live state ("Wi-Fi, connected, 3 bars"): keep the name.
                let name = AX.label(content).split(separator: ",").first.map(String.init) ?? ident
                raw.append(MenuBarItem(id: "", pid: pid, ownerName: name.trimmingCharacters(in: .whitespaces),
                                       bundleID: ident, title: "", frame: frame))
                continue
            }
            let label = AX.label(content)
            if pid == ownPID {
                if label == dividerLabel {
                    divider = frame
                } else if label.hasPrefix(spacerLabel) {
                    // Several menu bars each list the spacer; keep them all, the caller filters.
                    if let n = Int(label.dropFirst(spacerLabel.count + 1)) { spacerFrames.append((n, frame)) }
                } else {
                    icon = frame
                }
                continue
            }
            let app = NSRunningApplication(processIdentifier: pid)
            let owner = app?.localizedName ?? app?.bundleIdentifier ?? "pid \(pid)"
            raw.append(MenuBarItem(id: "", pid: pid, ownerName: owner, bundleID: app?.bundleIdentifier,
                                   title: label == owner ? "" : label, frame: frame))
        }
        return Result(items: Layout.assignIDs(raw), divider: divider, icon: icon, spacers: spacerFrames)
    }

    /// The button or menu extra inside an item's group (it may be wrapped in a hosting view).
    /// Doesn't descend into another app's tree (its windows have buttons too).
    private static func firstContent(_ el: AXUIElement, depth: Int = 0) -> AXUIElement? {
        let kids: [AXUIElement] = (AX.value(el, kAXChildrenAttribute) ?? []).filter {
            let role = AX.string($0, kAXRoleAttribute)
            return role != kAXApplicationRole && role != kAXWindowRole && role != kAXMenuBarRole
        }
        for kid in kids {
            let role = AX.string(kid, kAXRoleAttribute)
            if role == kAXButtonRole || role == kAXMenuBarItemRole { return kid }
        }
        guard depth < 3 else { return nil }
        for kid in kids { if let found = firstContent(kid, depth: depth + 1) { return found } }
        return nil
    }

    /// Before macOS 27 each app lists its own items under its `AXExtrasMenuBar`.
    static func scanPerApp(excludingPID ownPID: pid_t) -> [MenuBarItem] {
        var raw: [MenuBarItem] = []
        for app in NSWorkspace.shared.runningApplications {
            let pid = app.processIdentifier
            guard pid > 0, pid != ownPID else { continue }
            let owner = app.localizedName ?? app.bundleIdentifier ?? "pid \(pid)"
            for el in extrasItems(pid: pid) {
                guard let frame = AX.frame(el), frame.width > 0 else { continue }
                raw.append(MenuBarItem(id: "", pid: pid, ownerName: owner, bundleID: app.bundleIdentifier,
                                       title: AX.label(el), frame: frame))
            }
        }
        return Layout.assignIDs(raw)
    }

    static func extrasItems(pid: pid_t) -> [AXUIElement] {
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, 0.25)
        guard let bar: AXUIElement = AX.value(app, "AXExtrasMenuBar") else { return [] }
        return AX.value(bar, kAXChildrenAttribute) ?? []
    }
}

/// Small wrappers over the C Accessibility API.
enum AX {
    static func value<T>(_ el: AXUIElement, _ attr: String) -> T? {
        var ref: CFTypeRef?
        guard AXUIElementCopyAttributeValue(el, attr as CFString, &ref) == .success, let ref else { return nil }
        return ref as? T
    }

    static func string(_ el: AXUIElement, _ attr: String) -> String? {
        guard let s: String = value(el, attr), !s.isEmpty else { return nil }
        return s
    }

    static func label(_ el: AXUIElement) -> String {
        string(el, kAXDescriptionAttribute) ?? string(el, kAXTitleAttribute)
            ?? string(el, kAXHelpAttribute) ?? string(el, kAXIdentifierAttribute) ?? ""
    }

    static func frame(_ el: AXUIElement) -> CGRect? {
        guard let posRef: AXValue = value(el, kAXPositionAttribute),
              let sizeRef: AXValue = value(el, kAXSizeAttribute) else { return nil }
        var p = CGPoint.zero, s = CGSize.zero
        guard AXValueGetValue(posRef, .cgPoint, &p), AXValueGetValue(sizeRef, .cgSize, &s) else { return nil }
        return CGRect(origin: p, size: s)
    }

    static var isTrusted: Bool { AXIsProcessTrusted() }

    /// Shows the system prompt that sends the user to Privacy settings.
    static func requestTrust() {
        let key = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
        _ = AXIsProcessTrustedWithOptions([key: true] as CFDictionary)
    }

    static func openPrivacySettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
            NSWorkspace.shared.open(url)
        }
    }
}
