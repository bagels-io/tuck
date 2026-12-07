import AppKit
import ServiceManagement
import SwiftUI
import TuckCore

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate {
    private var controls: ControlItems!
    private var model: MenuBarModel!
    private var settingsWindow: NSWindow?
    private var menuBarOwnerObservation: NSKeyValueObservation?
    /// What the menu bar showed before the settings window opened.
    private var stateBeforeSettings: ControlItems.State?
    private var autoHideTimer: Timer?

    func applicationDidFinishLaunching(_ notification: Notification) {
        controls = ControlItems()
        model = MenuBarModel(controls: controls)
        NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.controls.reapply(reason: "screens changed")
                Task { await self?.model.arrangeSpacers() }
            }
        }
        // The app whose menus are showing isn't always the frontmost one (an
        // accessory app like Tuck can be frontmost), so watch the menu bar's owner.
        menuBarOwnerObservation = NSWorkspace.shared.observe(\.menuBarOwningApplication) { [weak self] _, _ in
            DispatchQueue.main.async { self?.controls.reapply(reason: "menu bar owner changed") }
        }
        // Without a notch the room for status items depends on the frontmost
        // app's menus, so re-fit the dividers when it changes.
        NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main
        ) { [weak self] note in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.controls.reapply(reason: "app activated")
                // Moving on to another app is a cue to tuck the items away again.
                let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
                if app?.processIdentifier != ProcessInfo.processInfo.processIdentifier {
                    self.autoHideNow(reason: "app switch")
                }
            }
        }

        if let button = controls.icon.button {
            button.target = self
            button.action = #selector(iconClicked(_:))
            button.sendAction(on: [.leftMouseUp, .rightMouseUp])
        }

        // Test hooks for development, off unless switched on with
        // `defaults write io.bagels.tuck testHooks -bool YES`: any app can post
        // a distributed notification, so they mustn't be there by default.
        if UserDefaults.standard.bool(forKey: "testHooks") { installTestHooks() }
        let args = CommandLine.arguments
        if let i = args.firstIndex(of: "--dump"), i + 1 < args.count {
            let path = args[i + 1]
            Task {
                // Give macOS a moment to place the new status items.
                try? await Task.sleep(nanoseconds: 800_000_000)
                if !args.contains("--all") {
                    controls.apply(.collapsed)
                    try? await Task.sleep(nanoseconds: 600_000_000)
                }
                // --move <item id> <section>: move one item first, as the settings window would.
                if let m = args.firstIndex(of: "--move"), m + 2 < args.count,
                   let target = TuckCore.Section(rawValue: args[m + 2]) {
                    controls.dividerShownWhenExpanded = true
                    controls.apply(.expanded)
                    try? await Task.sleep(nanoseconds: 500_000_000)
                    await model.move(itemID: args[m + 1], to: target)
                    Diagnostics.log.append("move \(args[m + 1]) -> \(target.rawValue): message=\(model.message ?? "none")")
                }
                // --collapse-length N: collapse with a given divider length (experiment).
                Diagnostics.log.append("notch right area: \(NSScreen.screens.first?.auxiliaryTopRightArea.map { "\($0)" } ?? "none")")
                Diagnostics.dump(controls: controls, to: path)
                NSApp.terminate(nil)
            }
            return
        }
        if args.contains("--settings") || !UserDefaults.standard.bool(forKey: "hasLaunched") {
            UserDefaults.standard.set(true, forKey: "hasLaunched")
            openSettings()
        } else {
            Task {
                try? await Task.sleep(nanoseconds: 600_000_000)
                if stateBeforeSettings == nil {
                    controls.apply(.collapsed)
                    await model.arrangeSpacers()
                }
            }
        }
    }

    private func installTestHooks() {
        // Test hook: dump the live state without restarting, so a layout can
        // be inspected exactly as the user sees it. Write the request file
        // first; it names the output path.
        DistributedNotificationCenter.default().addObserver(
            forName: Notification.Name("io.bagels.tuck.dump"), object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                let request = NSTemporaryDirectory() + "tuck-dump-request"
                guard let path = try? String(contentsOfFile: request, encoding: .utf8)
                    .trimmingCharacters(in: .whitespacesAndNewlines), !path.isEmpty else { return }
                Diagnostics.dump(controls: self.controls, to: path)
            }
        }
        // Test hook: reorder as a drop in the settings window would. The
        // request file holds "<item id> <target id> <before|after>".
        DistributedNotificationCenter.default().addObserver(
            forName: Notification.Name("io.bagels.tuck.reorder"), object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self,
                      let line = try? String(contentsOfFile: NSTemporaryDirectory() + "tuck-reorder-request", encoding: .utf8)
                else { return }
                let parts = line.split(separator: " ").map { String($0).trimmingCharacters(in: .whitespacesAndNewlines) }
                guard parts.count == 3 else { return }
                Task { await self.model.move(itemID: parts[0], beside: parts[1], after: parts[2] == "after") }
            }
        }
        // Test hook: toggle as a click on the arrow would, check included.
        DistributedNotificationCenter.default().addObserver(
            forName: Notification.Name("io.bagels.tuck.toggle"), object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.controls.apply(self.controls.state == .collapsed ? .expanded : .collapsed, reason: "toggle hook")
                self.scheduleAutoHide()
                self.verifySoon()
            }
        }
        // Test hook: open the settings window and save a picture of it (no
        // Screen Recording needed: it's Tuck's own window). The request file
        // names the output path.
        DistributedNotificationCenter.default().addObserver(
            forName: Notification.Name("io.bagels.tuck.screenshot"), object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self,
                      let path = try? String(contentsOfFile: NSTemporaryDirectory() + "tuck-screenshot-request", encoding: .utf8)
                        .trimmingCharacters(in: .whitespacesAndNewlines), !path.isEmpty else { return }
                self.openSettings()
                Task {
                    try? await Task.sleep(nanoseconds: 1_500_000_000)
                    self.saveSettingsPicture(to: path)
                }
            }
        }
    }

    private func saveSettingsPicture(to path: String) {
        guard let window = settingsWindow, let frameView = window.contentView?.superview else { return }
        let bounds = frameView.bounds
        guard let rep = frameView.bitmapImageRepForCachingDisplay(in: bounds) else { return }
        frameView.cacheDisplay(in: bounds, to: rep)
        try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path))
    }

    @objc private func iconClicked(_ sender: NSStatusBarButton) {
        let event = NSApp.currentEvent
        Diagnostics.note("click type=\(event.map { "\($0.type.rawValue)" } ?? "nil") state=\(controls.state.rawValue)")
        if event?.type == .rightMouseUp || event?.modifierFlags.contains(.control) == true {
            showMenu()
            return
        }
        controls.apply(controls.state == .collapsed ? .expanded : .collapsed, reason: "click")
        scheduleAutoHide()
        verifySoon()
    }

    /// After collapsing, once macOS has laid the bar out, check nothing that
    /// should be hidden is showing (and repair Tuck's items if it is).
    private func verifySoon() {
        guard controls.state == .collapsed else { return }
        Task {
            try? await Task.sleep(nanoseconds: 700_000_000)
            await model.verifyCollapsed()
        }
    }

    // MARK: Hiding again automatically

    private var autoHideDelay: Int {
        UserDefaults.standard.object(forKey: AutoHide.defaultsKey) as? Int ?? AutoHide.defaultDelay
    }

    /// Whether Tuck showed the hidden items on a click and should tuck them
    /// away again (not while the settings window is open or a move runs).
    private var autoHideApplies: Bool {
        controls.state == .expanded && stateBeforeSettings == nil && autoHideDelay > 0 && !model.isBusy
    }

    private func scheduleAutoHide(after seconds: TimeInterval? = nil) {
        autoHideTimer?.invalidate()
        autoHideTimer = nil
        guard autoHideApplies else { return }
        autoHideTimer = Timer.scheduledTimer(withTimeInterval: seconds ?? TimeInterval(autoHideDelay),
                                             repeats: false) { [weak self] _ in
            MainActor.assumeIsolated { self?.autoHideNow(reason: "timer") }
        }
    }

    private func autoHideNow(reason: String) {
        guard autoHideApplies else { return }
        switch AutoHide.decide(mouseInMenuBar: Self.mouseInMenuBar, menuOpen: Self.menuOpen) {
        case .hide:
            autoHideTimer?.invalidate()
            autoHideTimer = nil
            controls.apply(.collapsed, reason: "auto-hide (\(reason))")
            verifySoon()
        case .wait:
            scheduleAutoHide(after: 2)
        }
    }

    private static var mouseInMenuBar: Bool {
        let p = NSEvent.mouseLocation
        return NSScreen.screens.contains { s in
            s.frame.contains(p) && p.y >= s.frame.maxY - max(NSStatusBar.system.thickness, 40)
        }
    }

    /// Whether a menu is open, e.g. one a hidden item showed. Menus sit at
    /// the pop-up menu window level; reading levels needs no permission.
    private static var menuOpen: Bool {
        let level = Int(CGWindowLevelForKey(.popUpMenuWindow))
        let windows = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID)
            as? [[String: Any]] ?? []
        return windows.contains { ($0[kCGWindowLayer as String] as? Int) == level }
    }

    private func showMenu() {
        let menu = NSMenu()
        let settings = NSMenuItem(title: "Settings…", action: #selector(openSettings), keyEquivalent: ",")
        settings.target = self
        menu.addItem(settings)
        let login = NSMenuItem(title: "Open at Login", action: #selector(toggleOpenAtLogin), keyEquivalent: "")
        login.target = self
        login.state = SMAppService.mainApp.status == .enabled ? .on : .off
        menu.addItem(login)
        menu.addItem(.separator())
        menu.addItem(NSMenuItem(title: "Quit Tuck", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q"))
        controls.icon.menu = menu
        controls.icon.button?.performClick(nil)
        controls.icon.menu = nil
    }

    /// Registers Tuck as a login item (it shows under System Settings →
    /// General → Login Items, where it can also be turned off).
    @objc private func toggleOpenAtLogin() {
        let service = SMAppService.mainApp
        do {
            if service.status == .enabled {
                try service.unregister()
            } else {
                try service.register()
            }
        } catch {
            let alert = NSAlert()
            alert.messageText = "Couldn't change Open at Login"
            alert.informativeText = error.localizedDescription
            alert.runModal()
        }
    }

    @objc func openSettings() {
        if settingsWindow == nil {
            let window = NSWindow(
                contentRect: NSRect(x: 0, y: 0, width: 660, height: 400),
                styleMask: [.titled, .closable, .miniaturizable, .resizable],
                backing: .buffered, defer: false
            )
            window.title = "Tuck"
            window.isReleasedWhenClosed = false
            window.contentView = NSHostingView(rootView: SettingsView(model: model))
            window.delegate = self
            window.center()
            settingsWindow = window
        }
        // Sections can only be read with every item on screen (a collapsed
        // divider reports a clamped frame), and it helps to see the real bar
        // while arranging it, so show everything while the window is open.
        autoHideTimer?.invalidate()
        autoHideTimer = nil
        if stateBeforeSettings == nil {
            stateBeforeSettings = controls.state
            controls.dividerShownWhenExpanded = true
            controls.apply(.expanded)
        }
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
        settingsWindow?.makeKeyAndOrderFront(nil)
        model.startWatchingTrust()
        Task {
            try? await Task.sleep(nanoseconds: 300_000_000)
            await model.refresh()
        }
    }

    func windowWillClose(_ notification: Notification) {
        model.stopWatchingTrust()
        controls.dividerShownWhenExpanded = false
        controls.apply(stateBeforeSettings ?? .collapsed)
        verifySoon()
        stateBeforeSettings = nil
        NSApp.setActivationPolicy(.accessory)
        scheduleAutoHide()
    }
}
