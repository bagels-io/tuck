/// When Tuck tucks the hidden items away again after they've been shown.
public enum AutoHide {
    public enum Decision: Equatable, Sendable { case hide, wait }

    /// Delays offered in the settings window, in seconds; 0 is off.
    public static let delays: [Int] = [0, 5, 10, 30, 60]
    public static let defaultDelay = 10
    public static let defaultsKey = "autoHideDelay"

    /// Hiding now would yank items from under the pointer or close a menu
    /// someone is using, so wait while the menu bar is in use.
    public static func decide(mouseInMenuBar: Bool, menuOpen: Bool) -> Decision {
        mouseInMenuBar || menuOpen ? .wait : .hide
    }
}
