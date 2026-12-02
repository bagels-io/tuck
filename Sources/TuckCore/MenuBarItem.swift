import CoreGraphics
import Foundation

/// The two places a menu bar item can live.
public enum Section: String, Codable, CaseIterable, Identifiable, Sendable {
    /// Always shown.
    case visible
    /// Shown when the Tuck icon is clicked.
    case hidden

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .visible: "Visible"
        case .hidden: "Hidden"
        }
    }
}

/// One status item in the menu bar, owned by some app.
///
/// Frames are in global screen coordinates with the origin at the top left of
/// the main screen (the coordinate space of CGEvent and the Accessibility API).
public struct MenuBarItem: Identifiable, Hashable, Sendable {
    public var id: String
    public var pid: Int32
    public var ownerName: String
    public var bundleID: String?
    /// What the item calls itself (AXDescription / AXTitle / AXHelp), may be empty.
    public var title: String
    public var frame: CGRect

    public init(id: String, pid: Int32, ownerName: String, bundleID: String?, title: String, frame: CGRect) {
        self.id = id
        self.pid = pid
        self.ownerName = ownerName
        self.bundleID = bundleID
        self.title = title
        self.frame = frame
    }

    /// Name to show in the settings window.
    public var displayName: String {
        let t = title.trimmingCharacters(in: .whitespacesAndNewlines)
        if t.isEmpty || t == ownerName { return ownerName }
        // Background agents have unhelpful names; the item's own label is better.
        if ownerName.hasSuffix("Agent") { return t }
        return "\(ownerName) – \(t)"
    }

    /// macOS won't let these be Command-dragged, so Tuck doesn't offer to move them.
    public var isMovable: Bool {
        !Self.fixedIDs.contains(bundleID ?? "")
    }

    /// System menu extras pinned to the right end of the bar.
    public static let fixedIDs: Set<String> = ["com.apple.menuextra.clock", "com.apple.menuextra.controlcenter"]

    /// A stable id from the owner and title; `occurrence` tells apart an app's
    /// items that share a title (0 for the first, counted from the left).
    public static func makeID(bundleID: String?, ownerName: String, title: String, occurrence: Int) -> String {
        "\(bundleID ?? ownerName)|\(title)|\(occurrence)"
    }
}
