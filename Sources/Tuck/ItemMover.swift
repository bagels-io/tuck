import AppKit
import Carbon.HIToolbox
import TuckCore

/// Moves a status item the way a person would: Command-drag it.
/// Posting events needs Accessibility permission.
enum ItemMover {
    static func drag(from start: CGPoint, to end: CGPoint) async {
        let savedCursor = CGEvent(source: nil)?.location
        let source = CGEventSource(stateID: .hidSystemState)

        func mouse(_ type: CGEventType, _ p: CGPoint) {
            guard let e = CGEvent(mouseEventSource: source, mouseType: type, mouseCursorPosition: p, mouseButton: .left)
            else { return }
            e.flags = .maskCommand
            e.post(tap: .cghidEventTap)
        }
        // The menu bar checks the real modifier state, not just the flags on
        // the mouse events, so hold Command down for the whole drag.
        func command(down: Bool) {
            guard let e = CGEvent(keyboardEventSource: source, virtualKey: CGKeyCode(kVK_Command), keyDown: down)
            else { return }
            e.flags = down ? .maskCommand : []
            e.post(tap: .cghidEventTap)
        }
        func pause(_ ms: UInt64) async { try? await Task.sleep(nanoseconds: ms * 1_000_000) }

        command(down: true)
        await pause(50)
        mouse(.mouseMoved, start)
        await pause(80)
        mouse(.leftMouseDown, start)
        await pause(250)
        let steps = 25
        for i in 1...steps {
            let t = CGFloat(i) / CGFloat(steps)
            mouse(.leftMouseDragged, CGPoint(x: start.x + (end.x - start.x) * t, y: start.y + (end.y - start.y) * t))
            await pause(20)
        }
        await pause(200)
        mouse(.leftMouseUp, end)
        await pause(100)
        command(down: false)
        await pause(200)
        if let savedCursor { CGWarpMouseCursorPosition(savedCursor) }
    }
}
